-- Offline test: hold-to-loop with a Core-like player and a misbehaving timer
-- (run: py <KIT>/tools/run_test.py tests/Announcer_hold_core_test.lua)
-- From the 1.5.6.0 Core log: a 3.9 s hold only played once, then the next press looped 6 ms after "down".
-- The hold is now decided by measured time. The player here behaves like the Core's: "playing" is never true,
-- status reads "OK: ..." once a file plays, and a play less than 0.45 s after a new filename is ignored.

dofile("helpers.lua")
Properties = {["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 5},
  ["Max Message Length"] = {Value = 200}, ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false}}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Heard = {}
Player.play.EventHandler = function()
  if Mock.clock - (PlayerLoadedAt or -100) >= 0.45 then
    Heard[#Heard + 1] = Player.filename.String
    Player.status.String = "OK: 48kHz, 16-bit, mono"
  end
end
Player.stop.EventHandler = function() end
Controls.APIKey.String = "K"
Controls.Region.String = "eastus"
Controls.ChimeStyle.String = "None"
Controls.LoopHold.Value = 2
Controls.LoopLimit.Value = 30
local A = "media/Audio/Announcements/"
Files[A .. "Msg01_aaaaaaaa.wav"] = MakeWav(2)
Files[A .. "messages.json"] = '{"slots":[{"name":"One","text":"Hello","voice":"en-US-ChristopherNeural","rate":100,' ..
  '"file":"Msg01_aaaaaaaa.wav","secs":2,"chime":false,"made":{"text":"Hello","voice":"en-US-ChristopherNeural",' ..
  '"rate":100,"service":"Azure Speech"}}]}'
Mock.LoadScript("../Announcer.qplug")
Assert(Bank[1] and Bank[1].file, "message 1 made")

-- the player notes when its filename changes (the load time starts then)
local realLoad = LoadClip
LoadClip = function(file, secs, delay)
  PlayerLoadedAt = Mock.clock
  return realLoad(file, secs, delay)
end

--*** a hold timer that never fires: a 3.9 s hold must still loop (at release) ***
local realStart = HoldTickTimer.Start
HoldTickTimer.Start = function() end
Mock.Press(Controls.PlayButton[1], true)
Mock.Advance(3.9)
Mock.Press(Controls.PlayButton[1], false)
AssertEq(LoopSlot, 1, "a 3.9 s hold loops even if the timer never fired")
Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[1], false)
Assert(LoopSlot == nil, "press stops it")
HoldTickTimer.Start = realStart

--*** a timer that fires at once: a press must not loop before the hold time ***
HoldTickTimer.Start = function(self) self.EventHandler(self) end
Mock.Advance(2)
Mock.Press(Controls.PlayButton[1], true)
Assert(LoopSlot == nil, "no loop 0 s into a press, whatever the timer does")
Mock.Press(Controls.PlayButton[1], false)
Assert(LoopSlot == nil, "a short press plays once")
HoldTickTimer.Start = realStart
Mock.Advance(4)

--*** a real hold with the Core-like player: every pass is heard ***
Heard = {}
Mock.Press(Controls.PlayButton[1], true)
Mock.Advance(1.0)
AssertEq(Controls.PlayButton[1].Legend, "Loop in 1", "countdown shows")
Mock.Advance(1.1)
AssertEq(LoopSlot, 1, "loop starts at the hold time while still held")
Mock.Press(Controls.PlayButton[1], false)
AssertEq(LoopSlot, 1, "letting go keeps it looping")
for _ = 1, 150 do Mock.Advance(0.1) end   -- 15 s: 2 s clip + 0.25 poll + 1 s gap + 0.6 s load per pass
Assert(#Heard >= 4, "every loop pass is actually heard (" .. #Heard .. " in 15 s)")
Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[1], false)
Assert(LoopSlot == nil, "and it stops")
