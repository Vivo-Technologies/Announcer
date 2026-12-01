-- Offline runtime test for Announcer.qplug, Amazon Polly engine + Named Component player
-- Covers: cloud voice list, missing credentials, missing / unknown player name, Polly request + mp3 save,
-- named player driven by Component.New, and the Lua instruction cost of one signed Polly announce.

Properties = {
  ["Voice Engine"] = {Value = "Amazon Polly"}, ["Audio Player"] = {Value = "Named Component"},
  ["Max Message Length"] = {Value = 500}, ["Cached Messages"] = {Value = 50}, ["Debug Print"] = {Value = false},
}
Requests = {}
HttpClient.Upload = function(t) Requests[#Requests + 1] = t end
HttpClient.Download = function(t) Requests[#Requests + 1] = t end
function Reply(code, data, err)
  local t = table.remove(Requests, 1)
  t.EventHandler(t, code, data, err, {})
end
dir = {get = function() return {} end, create = function() end}

Mock.strict = true
PA = Mock.DefineComponent("PA Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played = 0
PA.play.EventHandler = function() Played = Played + 1; PA.playing.Boolean = true end

Controls.Rate.Value = 100
Controls.Region.String = "us-east-1"
Mock.LoadScript("../Announcer.qplug")
Files = {}
FsExists = function(p) return Files[p] ~= nil end
FsRead = function(p) return Files[p] end
FsWrite = function(p, d) Files[p] = d; return true end
FsRemove = function(p) Files[p] = nil end

AssertEq(#Controls.Voice.Choices, #VoiceLists[EnginePolly], "polly voice list")
AssertEq(Controls.Voice.String, "Joanna (US, female)", "default polly voice")
AssertEq(StatusCode, 0, "ready")

-- no credentials
Mock.Press(Controls.Message, "Fire drill at noon")
Mock.Press(Controls.Announce)
AssertEq(#Requests, 0, "no creds -> no request")
AssertEq(StatusCode, 3, "no creds status")

-- creds; Polly reply but no player name
Controls.AccessKey.String = "AKID"
Controls.SecretKey.String = "SECRET"
Mock.Press(Controls.Voice, "Brian (UK, male)")
-- 255k per event tripped the Core watchdog (Dynamic EQ); 50-85k ran fine. Pure-Lua worst case here
-- (the mock's rapidjson is Lua too; on the Core it is C, and Crypto is native when its self-test passes).
function Cost(f)
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1)
  f()
  debug.sethook()
  return n
end
local n0 = Cost(function() Mock.Press(Controls.Announce) end)
AssertEq(#Requests, 0, "first announce of the day: key derived, request not sent yet")
Assert(Controls.Busy.Boolean, "busy while deriving")
local n0b = Cost(function() Mock.Advance(0.05) end)
Mock.realprint("Lua instructions, first Polly announce: derive key " .. n0 .. ", sign + send " .. n0b)
Assert(n0 < 100000, "key-derivation event stays under 100k (" .. n0 .. ")")
Assert(n0b < 100000, "sign + send event stays under 100k (" .. n0b .. ")")
AssertEq(#Requests, 1, "polly request")
Assert(Requests[1].Headers.Authorization:find("^AWS4%-HMAC%-SHA256 Credential=AKID/"), "signed")
AssertEq(rapidjson.decode(Requests[1].Data).VoiceId, "Brian", "voice id sent")
Reply(200, "ID3" .. string.rep("\255", 300))
local file = CacheFile(EnginePolly, "Brian", 100, "Fire drill at noon")
Assert(file:match("%.mp3$"), "polly file is mp3")
Assert(Files["media/Audio/Announce/" .. file] ~= nil, "mp3 saved")
AssertEq(StatusCode, 2, "no player name -> fault")

-- second message the same day reuses the signing key
Mock.Press(Controls.Message, "Second drill at one")
local n1 = Cost(function() Mock.Press(Controls.Announce) end)
Mock.realprint("Lua instructions, later Polly announce (one event): " .. n1)
AssertEq(#Requests, 1, "same day: sent in the same event")
Assert(n1 < 100000, "later announce stays under 100k (" .. n1 .. ")")
Reply(200, "ID3" .. string.rep("\255", 300))
Mock.Press(Controls.Message, "Fire drill at noon")

-- unknown player
Controls.PlayerName.String = "Nope"
Mock.Press(Controls.Announce)
AssertEq(StatusCode, 2, "unknown player -> fault")
Assert(Controls.Status.String:find("not found", 1, true), "says not found")

-- real player: cached file plays on the named component
Controls.PlayerName.String = "PA Player"
Mock.Press(Controls.Announce)
AssertEq(#Requests, 0, "cached, no request")
AssertEq(PA.filename.String, "Announce/" .. file, "named player filename")
AssertEq(PA.root.String, "Audio/", "named player root")
Mock.Advance(0.5)
AssertEq(Played, 1, "named player plays")
