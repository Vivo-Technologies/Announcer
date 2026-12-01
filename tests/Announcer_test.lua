-- Offline runtime test for Announcer.qplug, Piper engine + Built-in player
-- (run: py <KIT>\tools\run_test.py tests\Announcer_test.lua)
-- Covers: SHA-256 / HMAC / AWS SigV4 against Python hashlib vectors, CleanText, XmlEscape, BuildRequest for all
-- four engines, ParseAudio, ParseVoices, init + Piper voice refresh, Announce -> POST -> save -> play,
-- cache hit (no HTTP), cache prune, Stop drops a late reply, error replies, empty message.

Properties = {
  ["Voice Engine"] = {Value = "Piper (Local Server)"}, ["Audio Player"] = {Value = "Built-in"},
  ["Max Message Length"] = {Value = 40}, ["Cached Messages"] = {Value = 2}, ["Debug Print"] = {Value = false},
}

-- HttpClient: record every request, reply later with Reply(code, data)
Requests = {}
HttpClient.Upload = function(t) Requests[#Requests + 1] = t end
HttpClient.Download = function(t) Requests[#Requests + 1] = t end
HttpClient.EncodeString = function(s) return (s:gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end)) end
function Reply(code, data, err)
  local t = table.remove(Requests, 1)
  t.EventHandler(t, code, data, err, {})
end
Crypto = {Base64Decode = function(s) return (s:gsub("^B64:", "")) end}
dir = {get = function() return {} end, create = function() end}

-- embedded Audio Player "Player" (control names read from Designer 10.5 QSysComponents.dll)
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played, Stopped = 0, 0
Player.play.EventHandler = function() Played = Played + 1; Player.playing.Boolean = true end
Player.stop.EventHandler = function() Stopped = Stopped + 1; Player.playing.Boolean = false end

-- Designer DefaultValues (the mock starts every control at 0)
Controls.Rate.Value = 100
Controls.Port.String = "5050"

Mock.LoadScript("../Announcer.qplug")

-- in-memory file system in place of media/
Files = {}
FsExists = function(p) return Files[p] ~= nil end
FsRead = function(p) return Files[p] end
FsWrite = function(p, d) Files[p] = d; return true end
FsRemove = function(p) Files[p] = nil end

--*** pure: hashing ***
AssertEq(ToHex(Sha256("")), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855", "sha256 empty")
AssertEq(ToHex(Sha256("abc")), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha256 abc")
AssertEq(ToHex(Sha256(string.rep("x", 1000))), "44f8354494a5ba03ba1792a8d3e9c534c47a9181980fde7a3f44b06ef2ae7c7f", "sha256 1000 bytes")
AssertEq(ToHex(Sha256(string.rep("a", 55))), "9f4390f8d30c2dd92ec9f095b65e2b9ae9b0a925a5258e241c9f1e910f734318", "sha256 55 (pad edge)")
AssertEq(ToHex(Sha256(string.rep("a", 56))), "b35439a4ac6f0948b6d6f9e3c6af0f5f590ce20f1bde7090ef7970686ec6738a", "sha256 56 (pad edge)")
AssertEq(ToHex(Sha256(string.rep("a", 64))), "ffe054fe7ae0cb6dc65c3af9b61d5209f439851db43d0ba5997337df154668eb", "sha256 64")
AssertEq(ToHex(HmacSha256("Jefe", "what do ya want for nothing?")),
  "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843", "hmac RFC 4231 #2")
AssertEq(ToHex(HmacSha256(string.rep("k", 100), "data")),
  "09380ee4b802da2363bc96e8e0d133ba275458ea8ddbc564f986fc12b31f8cb1", "hmac long key")
do
  local k = HmacSha256("AWS4wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEY", "20120215")
  k = HmacSha256(HmacSha256(HmacSha256(k, "us-east-1"), "iam"), "aws4_request")
  AssertEq(ToHex(k), "f4780e2d9f65fa895f9c67b32ce1baf0b0d8a43505a000a1a9e090d414db404d", "AWS documented signing key")
end
do
  local h = PollySign("us-east-1", "AKID", "SECRETKEY", "polly.us-east-1.amazonaws.com", "/v1/speech", '{"a":1}', 1764504000)
  AssertEq(h["X-Amz-Date"], "20251130T120000Z", "amz date UTC")
  AssertEq(h["Authorization"], "AWS4-HMAC-SHA256 Credential=AKID/20251130/us-east-1/polly/aws4_request, "
    .. "SignedHeaders=content-type;host;x-amz-date, Signature=c6f771071b747cd5249c9107dc8ae47d0e6caa874dddbe019d544eacf01a8812",
    "SigV4 header matches Python")
end

--*** pure: text ***
AssertEq(CleanText("  Hello\r\n  world\t! ", 100), "Hello world !", "clean whitespace")
AssertEq(CleanText("abcdefghij", 5), "abcde", "cut to max")
AssertEq(CleanText("abc\195\169def", 4), "abc", "cut never splits a UTF-8 char")
AssertEq(XmlEscape([[A&B <x> "q" 'a']]), "A&amp;B &lt;x&gt; &quot;q&quot; &apos;a&apos;", "xml escape")
AssertEq(LangOf("en-GB-RyanNeural"), "en-GB", "lang of voice")

--*** pure: requests ***
do
  local r, e = BuildRequest(EnginePiper, {host = "", port = ""}, "hi", "v", 100, 0)
  Assert(r == nil and e:find("Piper server IP"), "piper needs IP")
  r = BuildRequest(EnginePiper, {host = " 10.0.0.5 ", port = ""}, "hi", "en_US-lessac-medium", 120, 0)
  AssertEq(r.Url, "http://10.0.0.5:5050/tts", "piper url default port")
  local body = rapidjson.decode(r.Data)
  Assert(body.text == "hi" and body.voice == "en_US-lessac-medium" and body.rate == 120, "piper body")

  r, e = BuildRequest(EngineAzure, {key = "K", region = ""}, "hi", "v", 100, 0)
  Assert(r == nil, "azure needs region")
  r = BuildRequest(EngineAzure, {key = "K", region = "eastus"}, "Fish & chips", "en-GB-RyanNeural", 120, 0)
  AssertEq(r.Url, "https://eastus.tts.speech.microsoft.com/cognitiveservices/v1", "azure url")
  AssertEq(r.Headers["Ocp-Apim-Subscription-Key"], "K", "azure key header")
  AssertEq(r.Headers["X-Microsoft-OutputFormat"], "riff-48khz-16bit-mono-pcm", "azure 48k wav")
  Assert(r.Data:find("xml:lang='en-GB'", 1, true) and r.Data:find("rate='+20%'", 1, true)
    and r.Data:find("Fish &amp; chips", 1, true), "azure ssml: lang, rate, escaped text")

  r = BuildRequest(EngineGoogle, {key = "a b"}, "hi", "en-US-Neural2-J", 150, 0)
  AssertEq(r.Url, "https://texttospeech.googleapis.com/v1/text:synthesize?key=a%20b", "google url, key escaped")
  body = rapidjson.decode(r.Data)
  Assert(body.voice.name == "en-US-Neural2-J" and body.voice.languageCode == "en-US"
    and body.audioConfig.audioEncoding == "LINEAR16" and body.audioConfig.speakingRate == 1.5, "google body")

  r, e = BuildRequest(EnginePolly, {accessKey = "A", secretKey = "", region = "us-east-1"}, "hi", "Joanna", 100, 0)
  Assert(r == nil, "polly needs secret")
  r = BuildRequest(EnginePolly, {accessKey = "A", secretKey = "S", region = "us-west-2"}, "hi", "Joanna", 90, 1764504000)
  AssertEq(r.Url, "https://polly.us-west-2.amazonaws.com/v1/speech", "polly url")
  Assert(r.Headers.Authorization:find("Credential=A/20251130/us-west-2/polly/aws4_request", 1, true), "polly credential scope")
  body = rapidjson.decode(r.Data)
  Assert(body.VoiceId == "Joanna" and body.OutputFormat == "mp3" and body.TextType == "ssml"
    and body.Text:find("rate='90%'", 1, true), "polly body")
end

--*** pure: replies ***
do
  local wav = "RIFF" .. string.rep("\0", 60)
  AssertEq(ParseAudio(EnginePiper, 200, wav), wav, "wav ok")
  local a, e = ParseAudio(EngineAzure, 401, '{"error":{"message":"bad key"}}')
  Assert(a == nil and e == "HTTP 401: bad key", "error message from json (" .. tostring(e) .. ")")
  a, e = ParseAudio(EnginePiper, 200, "<html>")
  Assert(a == nil and e:find("not a WAV"), "html is not audio")
  AssertEq(ParseAudio(EngineGoogle, 200, '{"audioContent":"B64:RIFFxxxx"}'), "RIFFxxxx", "google base64 audio")
  a = ParseAudio(EnginePolly, 200, "ID3" .. string.rep("\255", 200))
  Assert(a ~= nil, "polly mp3 ok")
  a = ParseAudio(EnginePolly, 200, '{"message":"x"}')
  Assert(a == nil, "polly json is not audio")
  local v = ParseVoices('[{"id":"en_US-ryan-medium","label":"Ryan (US, male)"},"en_GB-alan-medium"]')
  Assert(#v == 2 and v[1][1] == "Ryan (US, male)" and v[2][2] == "en_GB-alan-medium", "parse voices")
  Assert(ParseVoices("[]") == nil and ParseVoices("junk") == nil, "bad voices -> nil")
end

--*** init: no IP yet ***
AssertEq(Controls.Voice.String, "Lessac (US, female)", "default voice")
AssertEq(StatusCode, 3, "no Piper IP -> not present")
AssertEq(#Requests, 0, "no request without IP")

--*** setting the IP fetches voices ***
Mock.Press(Controls.IPAddress, "10.0.0.5")
AssertEq(#Requests, 1, "voices request")
AssertEq(Requests[1].Url, "http://10.0.0.5:5050/voices", "voices url")
Reply(200, '[{"id":"en_US-lessac-medium","label":"Lessac (US, female)"},{"id":"en_US-ryan-medium","label":"Ryan (US, male)"}]')
AssertEq(#Controls.Voice.Choices, 2, "voice list from server")
AssertEq(StatusCode, 0, "online")
Mock.Press(Controls.Voice, "Ryan (US, male)")

--*** empty message ***
Mock.Press(Controls.Message, "   ")
Mock.Press(Controls.Announce)
AssertEq(#Requests, 0, "empty message sends nothing")
AssertEq(StatusCode, 1, "empty message warning")

--*** announce: POST, save, play ***
Mock.Press(Controls.Message, "Lobby closes in ten minutes")
Mock.Press(Controls.Announce)
AssertEq(#Requests, 1, "tts request")
AssertEq(Requests[1].Method, "POST", "POST")
AssertEq(rapidjson.decode(Requests[1].Data).voice, "en_US-ryan-medium", "selected voice sent")
Assert(Controls.Busy.Boolean, "busy while generating")
local wav = "RIFF" .. string.rep("\1", 100)
Reply(200, wav)
Assert(not Controls.Busy.Boolean, "busy off")
local file = CacheFile(EnginePiper, "en_US-ryan-medium", 100, "Lobby closes in ten minutes")
AssertEq(Files["media/Audio/Announce/" .. file], wav, "audio saved to media/Audio/Announce")
AssertEq(Player.root.String, "Audio/", "player root")
AssertEq(Player.filename.String, "Announce/" .. file, "player filename")
AssertEq(Played, 0, "play waits for the file to load")
Mock.Advance(0.5)
AssertEq(Played, 1, "play triggered")
Mock.Advance(0.3)
Assert(Controls.Playing.Boolean, "playing LED follows player")
Player.playing.Boolean = false
Mock.Advance(0.3)
Assert(not Controls.Playing.Boolean, "playing LED off at end")
AssertEq(Controls.Status.String, "Ready", "ready after playing")

--*** same message again: cached, no HTTP ***
Mock.Press(Controls.Announce)
AssertEq(#Requests, 0, "cache hit sends nothing")
Mock.Advance(0.5)
AssertEq(Played, 2, "cache hit plays")
Player.playing.Boolean = false
Mock.Advance(0.5)

--*** Level drives player gain ***
Mock.Press(Controls.Level, -12)
AssertEq(Player.gain.Value, -12, "level -> player gain")

--*** prune to Cached Messages = 2 ***
for _, msg in ipairs({"Second message", "Third message"}) do
  Mock.Press(Controls.Message, msg)
  Mock.Press(Controls.Announce)
  Reply(200, wav)
  Mock.Advance(0.5)
  Player.playing.Boolean = false
  Mock.Advance(0.5)
end
AssertEq(Files["media/Audio/Announce/" .. file], nil, "oldest file pruned")
AssertEq(#CacheIndex, 2, "two cached")
Assert(Files["media/Audio/Announce/index.json"] ~= nil, "index saved")

--*** Stop drops a late reply ***
Mock.Press(Controls.Message, "Fourth message")
Mock.Press(Controls.Announce)
local before = Played
Mock.Press(Controls.Stop)
Assert(not Controls.Busy.Boolean, "stop clears busy")
Reply(200, wav)
Mock.Advance(1)
AssertEq(Played, before, "late reply after Stop does not play")

--*** server error ***
Mock.Press(Controls.Message, "Fifth message")
Mock.Press(Controls.Announce)
Reply(500, '{"error":"voice not installed"}')
AssertEq(StatusCode, 2, "error status")
Assert(Controls.Status.String:find("voice not installed", 1, true), "error text shown")

--*** timeout (no code) ***
Mock.Press(Controls.Announce)
Reply(nil, "", "timeout")
AssertEq(StatusCode, 2, "timeout is a fault")
Assert(not Controls.Busy.Boolean, "busy off after timeout")

--*** player that never starts ***
Player.play.EventHandler = function() Played = Played + 1 end
Mock.Press(Controls.Message, "Second message")
Mock.Press(Controls.Announce)
Mock.Advance(4)
AssertEq(StatusCode, 1, "player did not start -> warning")

--*** Clear Cache ***
Mock.Press(Controls.ClearCache)
AssertEq(#CacheIndex, 0, "cache cleared")
local left = 0
for p in pairs(Files) do if p ~= "media/Audio/Announce/index.json" then left = left + 1 end end
AssertEq(left, 0, "cached files removed")

--*** native Crypto self-test: hex output, raw output, wrong output ***
do
  local saved = Crypto
  Crypto = {Digest = function(a, m) return ToHex(LuaSha256(m)) end, HMAC = function(a, k, m) return LuaHmacSha256(k, m) end}
  NativeSha, NativeHmac = nil, nil
  NativeCrypto()
  Assert(NativeSha ~= nil and NativeHmac ~= nil, "native hex and raw both accepted")
  AssertEq(ToHex(Sha256("abc")), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "native hex -> raw")
  AssertEq(ToHex(HmacSha256("Jefe", "what do ya want for nothing?")),
    "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843", "native raw hmac")
  Crypto = {Digest = function() return "nonsense" end, HMAC = function() error("no") end}
  NativeSha, NativeHmac = nil, nil
  NativeCrypto()
  Assert(NativeSha == nil and NativeHmac == nil, "bad native output -> pure Lua")
  AssertEq(ToHex(Sha256("abc")), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "pure Lua fallback")
  Crypto = saved
end
