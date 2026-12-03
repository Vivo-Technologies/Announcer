-- Offline test: Announcer ducker with a Named player whose Code Name breaks mid-play
-- (run: py <KIT>/tools/run_test.py tests/Announcer_ducker_named_test.lua)
-- The program audio must never stay ducked: losing the player ends Announcing, restores the program and faults.

dofile("helpers.lua")
Properties = {["Audio Player"] = {Value = "Named Component"}, ["Message Slots"] = {Value = 5},
  ["Ducker"] = {Value = "Stereo"}, ["Ducker Channels"] = {Value = 4}, ["Max Message Length"] = {Value = 200},
  ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false}}
local P = Mock.DefineComponent("MyPlayer", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
P.play.EventHandler = function() P.playing.Boolean = true end
local names = {}
for i = 1, 2 do
  for o = 1, 2 do
    names[#names + 1] = "input." .. i .. ".output." .. o .. ".mute"
    names[#names + 1] = "input." .. i .. ".output." .. o .. ".gain"
  end
  names[#names + 1] = "input." .. i .. ".gain"
  names[#names + 1] = "input." .. i .. ".mute"
end
for o = 1, 2 do
  names[#names + 1] = "output." .. o .. ".gain"
  names[#names + 1] = "output." .. o .. ".mute"
end
Duck = Mock.DefineComponent("Duck", names)
Mock.strict = true   -- Component.New of an unknown name fails, as on a Core
Controls.APIKey.String = "K"
Controls.ChimeStyle.String = "None"
Controls.DuckLevel.Value = -20
Controls.PlayerName.String = "MyPlayer"
Mock.LoadScript("../Announcer.qplug")
Mock.Advance(0.01)

AssertEq(DuckMsgIn, nil, "named player: no message input")
AssertEq(Duck["input.1.output.1.mute"].Boolean, false, "program passes")
PlayFile("x.wav", "test", 5, false)
Mock.Advance(2)
AssertEq(Controls.Announcing.Boolean, true, "announcing")
AssertEq(Duck["input.1.gain"].Value, -20, "program ducked")
Controls.PlayerName.String = "Typo"   -- edited mid-play (a script-side change: no handler)
Mock.Advance(5)
AssertEq(Controls.Announcing.Boolean, false, "losing the player ends Announcing")
AssertEq(Duck["input.1.gain"].Value, 0, "losing the player restores the program")
AssertEq(Duck["input.2.gain"].Value, 0, "both channels restored")
AssertEq(StatusCode, 2, "losing the player is a fault")
