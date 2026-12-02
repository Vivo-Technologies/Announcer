-- Offline runtime test for Announcer.qplug with a Named Component player
-- Covers: missing / unknown player name, cached message played on the named component, Built-in pins absent.

Properties = {
  ["Audio Player"] = {Value = "Named Component"},
  ["Max Message Length"] = {Value = 500}, ["Cached Messages"] = {Value = 50}, ["Debug Print"] = {Value = false},
}
dir = {get = function() return {} end, create = function() end}
Mock.strict = true
PA = Mock.DefineComponent("PA Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played = 0
PA.play.EventHandler = function() Played = Played + 1; PA.playing.Boolean = true end
Controls.Rate.Value = 100
Controls.CommaPause.Value = 200  -- Designer DefaultValues (the mock starts at 0)
Controls.SentencePause.Value = 380
Controls.Smoothing.Value = 7
Controls.Melody.Value = 80
Mock.LoadScript("../Announcer.qplug")

local props = {["Audio Player"] = {Value = "Named Component"}}
AssertEq(#GetPins(props), 0, "no output pin when named")
AssertEq(#GetComponents(props), 0, "no embedded player when named")
local hasName = false
for _, c in ipairs(GetControls(props)) do
  if c.Name == "PlayerName" then hasName = true end
end
Assert(hasName, "PlayerName control")

Files = {}
FsExists = function(p) return Files[p] ~= nil end
FsRead = function(p) return Files[p] end
FsWrite = function(p, d) Files[p] = d; return true end
FsRemove = function(p) Files[p] = nil end
VoiceList = {{"Heart (US, female)", "heart"}}
SetVoiceChoices()

-- a message that is already cached plays without a library build
local file = CacheFile("heart", 100, "Fire drill at noon")
Files["media/Audio/Announce/" .. file] = "RIFF" .. string.rep("\0", 100)
Mock.Press(Controls.Message, "Fire drill at noon")

Mock.Press(Controls.Announce)
AssertEq(StatusCode, 2, "no player name -> fault")
Assert(Controls.Status.String:find("Code Name", 1, true), "says to set the name")

Controls.PlayerName.String = "Nope"
Mock.Press(Controls.Announce)
AssertEq(StatusCode, 2, "unknown player -> fault")
Assert(Controls.Status.String:find("not found", 1, true), "says not found")

Controls.PlayerName.String = "PA Player"
Mock.Press(Controls.Announce)
AssertEq(PA.filename.String, "Announce/" .. file, "named player filename")
AssertEq(PA.root.String, "Audio/", "named player root")
Mock.Advance(0.5)
AssertEq(Played, 1, "named player plays")
