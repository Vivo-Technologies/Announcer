-- Offline runtime test for Announcer.qplug (Natural Voice only) with the Built-in player
-- (run: py <KIT>\tools\run_test.py tests\Announcer_test.lua)
-- Covers: no services left, Setup controls, CleanText, CacheFile, no library -> status, Rescan finds a library, old-type library
-- skipped, empty message, Announce -> build -> save -> play, cache hit, prune, Level, Stop cancels a build,
-- player that never starts, Clear Cache.

TMP = TMP or "."
Properties = {
  ["Audio Player"] = {Value = "Built-in"},
  ["Max Message Length"] = {Value = 40}, ["Cached Messages"] = {Value = 2}, ["Debug Print"] = {Value = false},
}
Requests = 0
HttpClient.Upload = function() Requests = Requests + 1 end
HttpClient.Download = function() Requests = Requests + 1 end
Folders = {}
dir = {get = function(p) return Folders[p] or {} end, create = function() end}

Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played, Stopped = 0, 0
Player.play.EventHandler = function() Played = Played + 1; Player.playing.Boolean = true end
Player.stop.EventHandler = function() Stopped = Stopped + 1; Player.playing.Boolean = false end
Controls.Rate.Value = 100  -- Designer DefaultValues (the mock starts at 0)
Controls.CommaPause.Value = 200
Controls.SentencePause.Value = 380
Controls.Smoothing.Value = 7
Controls.Melody.Value = 80

Mock.LoadScript("../Announcer.qplug")

-- in-memory media/ (the voice.wav itself is a real file in TMP, read with io.open by the renderer)
Files = {}
FsExists = function(p) return Files[p] ~= nil end
FsRead = function(p) return Files[p] end
FsWrite = function(p, d) Files[p] = d; return true end
FsRemove = function(p) Files[p] = nil end

--*** only the on-Core engine is left ***
for _, g in ipairs({"Engines", "EnginePiper", "EngineAzure", "EngineGoogle", "EnginePolly", "EngineWordLib",
  "BuildRequest", "PollySign", "RefreshPiperVoices", "BuildSpeech"}) do
  AssertEq(_G[g], nil, g .. " removed")
end
local propNames = {}
for _, p in ipairs(GetProperties()) do propNames[#propNames + 1] = p.Name end
AssertEq(table.concat(propNames, ","), "Audio Player,Max Message Length,Cached Messages,Debug Print",
  "no Voice Engine property")
for _, c in ipairs(GetControls({["Audio Player"] = {Value = "Built-in"}})) do
  Assert(({IPAddress = 1, Port = 1, APIKey = 1, Region = 1, AccessKey = 1, SecretKey = 1})[c.Name] == nil,
    "no service control " .. c.Name)
end

--*** pure ***
AssertEq(CleanText("  Hello\r\n  world\t! ", 100), "Hello world !", "clean whitespace")
AssertEq(CleanText("abc\195\169def", 4), "abc", "cut never splits a UTF-8 char")
local f1 = CacheFile("kokoro_heart", 100, "Lobby closes")
Assert(f1:match("^A_%x+%.wav$"), "cache name form " .. f1)
AssertEq(CacheFile("kokoro_heart", 100, "Lobby closes"), f1, "same input, same file")
Assert(CacheFile("kokoro_heart", 110, "Lobby closes") ~= f1, "rate changes the file")
Assert(CacheFile("kokoro_heart", 100, "Lobby closed") ~= f1, "text changes the file")

--*** no library yet ***
AssertEq(StatusCode, 3, "no library -> not present")
Assert(Controls.Status.String:find("WordLib", 1, true) ~= nil, "status says where to upload")
Mock.Press(Controls.Message, "hello")
Mock.Press(Controls.Announce)
AssertEq(StatusCode, 3, "announce without a library")

--*** a tiny v2 library (tests/nv_tinylib.lua): "the lobby will close.", "the pool will open.", "hello." ***
dofile("nv_tinylib.lua")
local j, units, di, wo = MakeTinyLib(TMP)
Folders[WordLibDir] = {{name = "heart", type = "directory"}, {name = "lessac", type = "directory"},
  {name = "kokoro_old", type = "directory"}, {name = "readme.txt", type = "file"}}
Files[WordLibDir .. "/heart/index.json"] = rapidjson.encode(j)
Files[WordLibDir .. "/heart/units.bin"] = units
Files[WordLibDir .. "/heart/di.bin"] = di
Files[WordLibDir .. "/heart/wo.bin"] = wo
Files[WordLibDir .. "/lessac/index.json"] = rapidjson.encode({rate = 22050, words = {hi = {44, 100}}})  -- old type
Files[WordLibDir .. "/kokoro_old/index.json"] = rapidjson.encode({type = "units", rate = 24000, u = {s = {}}})  -- 0.5
Mock.Press(Controls.RefreshVoices)
AssertEq(StatusCode, 0, "library found")
AssertEq(Controls.Status.String, "Ready, 1 voice", "old Word Library and 0.5 word-based folders are skipped")
AssertEq(#Controls.Voice.Choices, 1, "one voice")
AssertEq(Controls.Voice.String, "Heart (US, female)", "voice selected")
PhoneLibs.heart.path = TMP .. "/tiny_voice.wav"
PhoneLibs.heart.dictPath = TMP .. "/tiny_dict.txt"

--*** empty message ***
Mock.Press(Controls.Message, "   ")
Mock.Press(Controls.Announce)
AssertEq(StatusCode, 1, "empty message warning")

--*** announce: build, save, play ***
local function Finish()
  for _ = 1, 300 do
    if not Controls.Busy.Boolean then break end
    Mock.Advance(0.01)
  end
end
Mock.Press(Controls.Message, "The lobby will close.")
Mock.Press(Controls.Announce)
Assert(Controls.Busy.Boolean, "busy while building")
Finish()
Assert(not Controls.Busy.Boolean, "busy off")
local file = CacheFile("heart", 100, "The lobby will close.")
local wav = Files["media/Audio/Announce/" .. file]
Assert(wav ~= nil and wav:sub(1, 4) == "RIFF", "speech saved to media/Audio/Announce")
AssertEq(Player.root.String, "Audio/", "player root")
AssertEq(Player.filename.String, "Announce/" .. file, "player filename")
Mock.Advance(0.5)
AssertEq(Played, 1, "play triggered")
Mock.Advance(0.3)
Assert(Controls.Playing.Boolean, "playing LED follows player")
Player.playing.Boolean = false
Mock.Advance(0.3)
Assert(not Controls.Playing.Boolean, "playing LED off at end")
AssertEq(Controls.Status.String, "Ready", "ready after playing")
AssertEq(Requests, 0, "no network request, ever")

--*** same message again: cached ***
Mock.Press(Controls.Announce)
Assert(not Controls.Busy.Boolean, "cache hit is instant")
Mock.Advance(0.5)
AssertEq(Played, 2, "cache hit plays")
Player.playing.Boolean = false
Mock.Advance(0.5)

--*** Level drives player gain ***
Mock.Press(Controls.Level, -12)
AssertEq(Player.gain.Value, -12, "level -> player gain")

--*** prune to Cached Messages = 2 ***
for _, msg in ipairs({"Hello.", "Hello, the lobby."}) do
  Mock.Press(Controls.Message, msg)
  Mock.Press(Controls.Announce)
  Finish()
  Mock.Advance(0.5)
  Player.playing.Boolean = false
  Mock.Advance(0.5)
end
AssertEq(Files["media/Audio/Announce/" .. file], nil, "oldest file pruned")
AssertEq(#CacheIndex, 2, "two cached")
Assert(Files["media/Audio/Announce/index.json"] ~= nil, "cache index saved")

--*** Stop cancels a build ***
Mock.Press(Controls.Message, "The lobby will close. Hello.")
Mock.Press(Controls.Announce)
local before = Played
Mock.Press(Controls.Stop)
Assert(not Controls.Busy.Boolean, "stop clears busy")
Mock.Advance(2)
AssertEq(Played, before, "cancelled build does not play")
AssertEq(Controls.Status.String, "Stopped", "stopped")

--*** player that never starts ***
Player.play.EventHandler = function() Played = Played + 1 end
Mock.Press(Controls.Message, "Hello.")
Mock.Press(Controls.Announce)
Mock.Advance(4)
AssertEq(StatusCode, 1, "player did not start -> warning")

--*** Clear Cache ***
Mock.Press(Controls.ClearCache)
AssertEq(#CacheIndex, 0, "cache cleared")
local left = 0
for p in pairs(Files) do
  if p:find("^media/Audio/Announce/A_") then left = left + 1 end
end
AssertEq(left, 0, "cached files removed")
RemoveTinyLib(TMP)
