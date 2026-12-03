-- Offline test: Announcer 1.5 volume upgrade and per-clip gain
-- (run: py <KIT>/tools/run_test.py tests/Announcer_levels_test.lua)
-- A Core that ran 1.4 or older (settings.json with no "levels") gets Chime Level = Level once, so the chime keeps
-- its old loudness; after a Stop mid-chime a Level change applies Level, not the chime's gain.

dofile("helpers.lua")
Properties = {["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 5},
  ["Max Message Length"] = {Value = 200}, ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false}}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
local S = "media/Audio/Announcements/settings.json"
Files[S] = '{"service":"Azure Speech","region":"eastus","chime":"None","key":"K"}'   -- written by 1.4
Controls.Level.Value = -20
Controls.ChimeLevel.Value = 0
Mock.LoadScript("../Announcer.qplug")

AssertEq(Controls.ChimeLevel.Value, -20, "1.4 Core: Chime Level follows Level once")
Assert(Files[S]:find('"levels"') ~= nil, "settings.json marked, so it never happens again")
Mock.Press(Controls.ChimeLevel, -6)
LoadSettings()
AssertEq(Controls.ChimeLevel.Value, -6, "a marked Core keeps its own Chime Level")

-- stale chime gain after Stop
ClipIsChime = true
Player.gain.Value = -6
StopPlayer()
Mock.Press(Controls.Level, -5)
AssertEq(Player.gain.Value, -5, "after Stop a Level change applies Level")
