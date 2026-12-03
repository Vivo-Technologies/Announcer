-- Offline runtime test for Announcer.qplug 1.0 with a Named Component Audio Player
-- (run: py <KIT>/tools/run_test.py tests/Announcer_named_test.lua)

dofile("helpers.lua")
Properties = {
  ["Audio Player"] = {Value = "Named Component"}, ["Message Slots"] = {Value = 3},
  ["Max Message Length"] = {Value = 1500}, ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false},
}
Controls.Rate.Value = 100
Controls.APIKey.String = "K"   -- typed in Designer before deploying
Controls.Region.String = "eastus"

Mock.LoadScript("../Announcer.qplug")
AssertEq(Controls.Status.String, "Ready, 0 of 3 messages made", "key from Designer -> ready")
local names = {}
for _, c in ipairs(GetControls({["Audio Player"] = {Value = "Named Component"}, ["Message Slots"] = {Value = 3}})) do
  names[c.Name] = true
end
Assert(names.PlayerName, "player name control for a named player")

Mock.Press(Controls.MsgText, "Testing one two.")
Mock.Press(Controls.Make)
Reply(200, MakeWav(1))
AssertEq(StatusCode, 2, "no player name -> fault")
Assert(Controls.Status.String:find("Code Name"), "asks for the Code Name")
Assert(Bank[1].file, "the clip is still saved")

Lobby = Mock.DefineComponent("LobbyPlayer", {"root", "filename", "play", "stop", "playing", "status", "gain"})
Played = 0
Lobby.play.EventHandler = function() Played = Played + 1; Lobby.playing.Boolean = true end
Controls.PlayerName.String = "LobbyPlayer"
Controls.Level.Value = -6
Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[1], false)
Mock.Advance(0.6)
AssertEq(Played, 1, "named player plays")
AssertEq(Lobby.filename.String, "Announcements/" .. Bank[1].file, "named player file")
AssertEq(Lobby.gain.Value, -6, "level applied")
Lobby.playing.Boolean = false
Mock.Advance(1)
AssertEq(Controls.Status.String, "Ready, 1 of 3 messages made", "ready after playing")

Done()
