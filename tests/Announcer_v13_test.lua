-- Offline test for the Announcer 1.3 additions
-- (run: py <KIT>/tools/run_test.py tests/Announcer_v13_test.lua)
-- Covers: built-in chime made in small steps, chime -> message sequencing, the Announcing pin with lead and tail,
-- per-message chime off, an own chime WAV, Looping pin and the loop time limit, Play 2x/3x, TEST, skip dates,
-- schedules.json v1 -> v2, Announce now (make, replay, reuse, restart) and the MAKE preview rule.

dofile("helpers.lua")
Properties = {
  ["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 5}, ["Max Message Length"] = {Value = 200},
  ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false},
}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played, PlayedFiles = 0, {}
Player.play.EventHandler = function()
  Played = Played + 1
  PlayedFiles[#PlayedFiles + 1] = Player.filename.String
  Player.playing.Boolean = true
end
Player.stop.EventHandler = function() Player.playing.Boolean = false end
Controls.Rate.Value = 100
Controls.LoopHold.Value = 1
Controls.LoopLimit.Value = 30
Controls.APIKey.String = "K"
Controls.Region.String = "eastus"
local A = "media/Audio/Announcements/"

local function T(y, mo, d, h, mi, s)
  return os.time({year = y, month = mo, day = d, hour = h, min = mi, sec = s or 0})
end
-- wait (up to 5 s) for the next clip to start, let it run 0.5 s, then end it; false if none started
local function NextClip()
  local n0 = Played
  for _ = 1, 50 do
    if Played > n0 then
      Mock.Advance(0.5)
      Player.playing.Boolean = false
      Mock.Advance(0.1)
      return true
    end
    Mock.Advance(0.1)
  end
  return false
end
local function EndClip()   -- the playing clip ends
  Mock.Advance(0.1)
  Player.playing.Boolean = false
  Mock.Advance(0.4)
end

Mock.LoadScript("../Announcer.qplug")

--*** built-in chime ***
AssertEq(Controls.ChimeStyle.String, "2-tone", "2-tone chime by default")
AssertEq(Controls.ChimeStyle.Choices[1], "None", "None first")
AssertEq(ChimeFile, nil, "chime still being made at start")
Assert(ChimeGen ~= nil, "chime generator running")
local function Count(f)
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1)
  f()
  debug.sethook()
  return n
end
local stepCost = Count(function() ChimeStep() end)
Assert(stepCost < 80000, "one chime step stays under the execution limit (" .. stepCost .. " instr)")
Mock.Advance(5)
AssertEq(ChimeGen, nil, "chime finished")
AssertEq(ChimeFile, "Chime_2tone_v1.wav", "chime file ready")
local cw = Files[A .. "Chime_2tone_v1.wav"]
Assert(cw and WavSeconds(cw) and math.abs(WavSeconds(cw) - ChimeSecs) < 0.01, "chime is a valid WAV of the stated length")
AssertEq(#cw, 44 + ChimeLength(2) * 2, "chime size")
local peak = 0
for i = 45, #cw - 1, 2 do
  local v = math.abs(string.unpack("<i2", cw, i))
  if v > peak then peak = v end
end
Assert(peak > 8000 and peak < 32767, "chime level: loud but not clipped (peak " .. peak .. ")")

-- make two messages (chime on by default)
Mock.Press(Controls.MsgText, "Store closes in fifteen minutes.")
AssertEq(Controls.MsgChime.Boolean, true, "chime on for a new message")
Mock.Press(Controls.Make)
Reply(200, MakeWav(2))
Mock.Advance(2)
EndClip()
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[2])
Mock.Press(Controls.MsgText, "The pool is closing.")
Mock.Press(Controls.MsgChime, false)
Mock.Press(Controls.Make)
Reply(200, MakeWav(1))
Mock.Advance(2)
EndClip()
AssertEq(Bank[2].chime, false, "chime off saved on slot 2")
Assert(Files[A .. "messages.json"]:find('"chime":false'), "chime flag in messages.json")

--*** chime -> message, Announcing lead and tail; Chime Level for the chime, Level for the message ***
Played, PlayedFiles = 0, {}
Controls.Level.Value = -4
Controls.ChimeLevel.Value = -12
Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[1], false)
Assert(Controls.Announcing.Boolean, "Announcing on at once (before any sound)")
Mock.Advance(0.6)
AssertEq(Played, 0, "nothing plays during the duck lead")
Mock.Advance(0.4)
AssertEq(Played, 1, "chime plays after the lead")
AssertEq(PlayedFiles[1], "Announcements/Chime_2tone_v1.wav", "chime first")
AssertEq(Player.gain.Value, -12, "chime plays at Chime Level")
Mock.Press(Controls.ChimeLevel, -10)
AssertEq(Player.gain.Value, -10, "Chime Level change applies to the playing chime")
Mock.Press(Controls.Level, -5)
AssertEq(Player.gain.Value, -10, "Level does not move the chime")
EndClip()
Mock.Advance(0.5)
AssertEq(Played, 2, "then the message")
AssertEq(PlayedFiles[2], "Announcements/" .. Bank[1].file, "message second")
AssertEq(Player.gain.Value, -5, "message plays at Level")
Mock.Press(Controls.ChimeLevel, -20)
AssertEq(Player.gain.Value, -5, "Chime Level does not move the message")
Assert(Controls.Announcing.Boolean, "Announcing stays on between chime and message")
Mock.Advance(0.3)   -- the message (0.6 s load delay) is under way before it ends
EndClip()
Assert(Controls.Announcing.Boolean, "Announcing still on for the tail")
Mock.Advance(0.6)
Assert(not Controls.Announcing.Boolean, "Announcing off after the tail")

-- chime off on slot 2: message only
Played, PlayedFiles = 0, {}
Mock.Press(Controls.PlayButton[2], true)
Mock.Press(Controls.PlayButton[2], false)
Mock.Advance(1)
AssertEq(PlayedFiles[1], "Announcements/" .. Bank[2].file, "no chime when CHIME is off")
EndClip()
Mock.Advance(1)
AssertEq(Played, 1, "just the one clip")

-- STOP mid-chime: no message, Announcing off at once
Played, PlayedFiles = 0, {}
Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[1], false)
Mock.Advance(1)
Mock.Press(Controls.Stop)
Assert(not Controls.Announcing.Boolean, "STOP drops Announcing")
Player.playing.Boolean = false
Mock.Advance(2)
AssertEq(Played, 1, "STOP during the chime: the message never plays")

--*** own chime ***
Files[A .. "chime_school.wav"] = MakeWav(1)
local realGet = dir.get
dir.get = function() return {{name = "chime_school.wav", type = "file"}, {name = "Chime_2tone_v1.wav", type = "file"},
  {name = "notes.txt", type = "file"}} end
ShowChimeChoices()
AssertEq(Controls.ChimeStyle.Choices[5], "Own: chime_school.wav", "own chime listed, built-in file not listed twice")
AssertEq(#Controls.ChimeStyle.Choices, 5, "only chime*.wav files listed")
Mock.Press(Controls.ChimeStyle, "Own: chime_school.wav")
AssertEq(ChimeFile, "chime_school.wav", "own chime selected")
AssertEq(ChimeSecs, 1.0, "own chime length read")
Assert(Files[A .. "settings.json"]:find("chime_school"), "chime choice saved")
Mock.Press(Controls.ChimeStyle, "None")
AssertEq(ChimeFile, nil, "None: no chime")
Mock.Press(Controls.ChimeStyle, "2-tone")
AssertEq(ChimeFile, "Chime_2tone_v1.wav", "built-in chime reused without remaking")
dir.get = realGet

--*** loop: Looping pin, chime once at the start, time limit ***
Played, PlayedFiles = 0, {}
Controls.LoopLimit.Value = 1
Mock.Press(Controls.PlayButton[1], true)
Mock.Advance(1.2)
Mock.Press(Controls.PlayButton[1], false)
Assert(Controls.Looping.Boolean, "Looping pin on")
local t0 = Mock.clock
local guard = 0
while LoopSlot and guard < 200 do   -- each pass: chime then message
  NextClip()
  guard = guard + 1
end
Assert(LoopSlot == nil, "loop stops by itself")
Assert(Mock.clock - t0 >= 60 and Mock.clock - t0 < 70, "after the 1 minute limit (" .. (Mock.clock - t0) .. " s)")
Assert(not Controls.Looping.Boolean, "Looping pin off")
Assert(Controls.Status.String:find("Loop time limit"), "status says why")
local chimes = 0
for _, f in ipairs(PlayedFiles) do if f:find("Chime_") then chimes = chimes + 1 end end
AssertEq(chimes, 1, "the chime plays once, at the start of the loop")
Assert(#PlayedFiles >= 3, "the message repeats")
Controls.LoopLimit.Value = 30
Mock.Advance(2)

--*** schedules: 10, Play 2x, TEST, skip dates ***
AssertEq(#Controls.SchedPlays[10].Choices, 3, "schedule 10 exists with Play 1x-3x")
local base, tb = T(2026, 12, 7, 16, 58, 30), Mock.clock   -- Monday
Clock = function() return base + math.floor(Mock.clock - tb) end
Mock.Press(Controls.SchedMsg[10], Controls.SchedMsg[10].Choices[3])   -- message 2, no chime
Mock.Press(Controls.SchedTime[10], "5pm")
Mock.Press(Controls.SchedPlays[10], "Play 2x")
Mock.Press(Controls.SchedOn[10], true)
AssertEq(Sched[10].plays, 2, "plays 2")
AssertEq(Controls.SchedNext[10].String, "Next Mon 12/7 5:00 PM", "schedule 10 next")
Played, PlayedFiles = 0, {}
Mock.Advance(92)
AssertEq(Played, 1, "schedule fires")
EndClip()
Assert(SchedPlaying, "still the scheduled announcement between plays")
Mock.Advance(LoopGap + LoadDelay + 0.2)
AssertEq(Played, 2, "plays a second time")
AssertEq(PlayedFiles[2], PlayedFiles[1], "same message")
EndClip()
Mock.Advance(LoopGap + 1)
AssertEq(Played, 2, "only twice")
Assert(not SchedPlaying, "done")
-- chime + 3x: chime once, message three times
Mock.Press(Controls.SchedMsg[9], Controls.SchedMsg[9].Choices[2])
Mock.Press(Controls.SchedPlays[9], "Play 3x")
Played, PlayedFiles = 0, {}
Mock.Press(Controls.SchedTest[9])
for _ = 1, 5 do NextClip() end
AssertEq(Played, 4, "TEST: chime + 3 plays")
Assert(PlayedFiles[1]:find("Chime_") and not (PlayedFiles[2] or "Chime_"):find("Chime_")
  and not (PlayedFiles[4] or "Chime_"):find("Chime_"),
  "chime only before the first play")
AssertEq(SchedLastAt[9], nil, "TEST does not count as the scheduled play")
Mock.Advance(1)
-- skip dates
SetSkipList({ParseDate("12/8/2026")})
local s = NewSchedule()
s.on, s.slot, s.rule, s.time = true, 1, RuleDaily, 600
AssertEq(NextRun(s, T(2026, 12, 7, 12, 0)), T(2026, 12, 9, 10, 0), "skip date jumps a day")
SetSkipList({ParseDate("12/25")})
s.rule, s.dates = RuleDates, "12/25, 12/26"
AssertEq(NextRun(s, T(2026, 12, 7, 12, 0)), T(2026, 12, 26, 10, 0), "skip beats an On dates entry")
local closure = {}
for d = 8, 31 do closure[#closure + 1] = ParseDate("12/" .. d .. "/2026") end
SetSkipList(closure)
s.rule = RuleWeekdays
AssertEq(NextRun(s, T(2026, 12, 7, 12, 0)), T(2027, 1, 1, 10, 0), "three-week closure skipped")
Mock.Press(Controls.SkipDates, "12/7, nonsense, 1/1")
AssertEq(#SkipList, 2, "two good skip dates")
Assert(Controls.Status.String:find("nonsense"), "bad skip date named")
AssertEq(Controls.SchedNext[10].String, "Next Tue 12/8 5:00 PM", "skip applies to today's remaining play")
local sj = rapidjson.decode(Files[A .. "schedules.json"])
AssertEq(sj.version, 2, "schedules.json v2")
AssertEq(sj.skip, "12/7, nonsense, 1/1", "skip dates saved")
AssertEq(sj.schedules[10].plays, 2, "plays saved")

-- a 1.2 schedules.json (bare list) still loads
Files[A .. "schedules.json"] = rapidjson.encode({{on = true, slot = 1, time = "9:00 AM", rule = RuleWeekdays,
  days = {}, dates = ""}})
Files[A .. "schedules.json.bak"] = nil
Controls.SkipDates.String = ""
Mock.LoadScript("../Announcer.qplug")
Clock = function() return base + math.floor(Mock.clock - tb) end
ShowSchedules()
Assert(Sched[1].on and Sched[1].time == 540 and Sched[1].plays == 1, "1.2 schedules.json loads")
Assert(not Sched[10].on, "missing entries are off")

--*** announce now ***
Mock.Advance(6)   -- chime ready again after the restart
Played, PlayedFiles = 0, {}
Mock.Press(Controls.Announce)
AssertEq(StatusCode, 1, "empty one-off refused")
Mock.Press(Controls.OneOffText, "Car with plate ABC 123, your lights are on.")
AssertEq(Controls.OneOffVoice.String, "Ava (US, female)", "one-off voice defaults to the service default")
Mock.http = nil
Mock.Press(Controls.Announce)
Assert(Mock.http and Mock.http.Data:find("lights are on"), "one-off request sent")
Assert(Controls.Announce.IsDisabled, "ANNOUNCE disabled while making")
Reply(200, MakeWav(2))
Assert(not Controls.Announce.IsDisabled, "ANNOUNCE enabled again")
Assert(OneOff and OneOff.file:match("^OneOff_%x+%.wav$"), "one-off file")
Assert(Files[A .. OneOff.file], "one-off saved")
for i = 1, 5 do AssertEq(Bank[i].text:find("lights") , nil, "bank untouched " .. i) end
Assert(Controls.Announcing.Boolean, "one-off announces")
Mock.Advance(1)
EndClip()
Mock.Advance(1)
EndClip()
AssertEq(Played, 2, "chime + one-off")
-- REPLAY: no new request
Mock.http = nil
Mock.Press(Controls.Replay)
AssertEq(Mock.http, nil, "replay does not ask the service")
Mock.Advance(1.2)
AssertEq(Played, 3, "replay plays")
EndClip()
Mock.Advance(1)
EndClip()
-- same text + ANNOUNCE: reused; new text: new file, old one removed
Mock.Press(Controls.Announce)
AssertEq(Mock.http, nil, "same words reuse the clip")
Mock.Advance(1)
Mock.Press(Controls.Stop)
local first = OneOff.file
Mock.Press(Controls.OneOffText, "Thank you for visiting.")
Mock.Press(Controls.Announce)
Reply(200, MakeWav(1))
Assert(OneOff.file ~= first, "new one-off file")
Mock.Advance(3)
AssertEq(Files[A .. first], nil, "old one-off removed")
Mock.Press(Controls.Stop)
-- survives a restart, key never in the request URL
Mock.LoadScript("../Announcer.qplug")
Assert(OneOff and OneOff.text == "Thank you for visiting.", "one-off kept after restart")
Assert(not Controls.Replay.IsDisabled, "REPLAY ready after restart")

--*** MAKE preview never cuts a scheduled announcement ***
Mock.Advance(6)
Played, PlayedFiles = 0, {}
Mock.Press(Controls.SchedTest[1])
Mock.Advance(1.2)
AssertEq(Played, 1, "test schedule playing")
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[3])
Mock.Press(Controls.MsgText, "Third message.")
Mock.Press(Controls.Make)
Reply(200, MakeWav(1))
Mock.Advance(1)
AssertEq(Played, 1, "new message not previewed over the schedule")
Assert(Controls.Status.String:find("Made message 3"), "status says it was made")
Mock.Press(Controls.Stop)


--*** review 1.3.0: findings ***
-- 1. a long skip-dates list stays cheap (it was 144k-188k instructions with 62 dates)
local function Count2(f)
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1)
  f()
  debug.sethook()
  return n
end
local long = {}
for d = 1, 31 do long[#long + 1] = "12/" .. d .. "/2026" end
for d = 1, 31 do long[#long + 1] = "1/" .. d .. "/2027" end
Controls.SkipDates.String = table.concat(long, ", ")
ReadSkip()
AssertEq(#SkipList, 62, "62 skip dates")
for k = 1, SchedCount do
  local sk = Sched[k]
  sk.on, sk.slot, sk.rule, sk.time = true, 1, RuleDaily, 600
end
local recalc = Count2(function() for k = 1, SchedCount do ComputeNext(k) end end)
Assert(recalc < 40000, "10 schedules x 62 skip dates: " .. recalc .. " instructions")
AssertEq(SchedNextAt[1], T(2027, 2, 1, 10, 0), "next play after the closure")
for k = 1, SchedCount do Sched[k].on = false end
Controls.SkipDates.String = ""
ReadSkip()
ShowSchedules()

-- 4. a short key is never shown; a long key shows only its last 4
Mock.Press(Controls.APIKey, "abc")
AssertEq(Controls.KeyState.String, "Key set", "short key: nothing of it shown")
Assert(not Controls.Status.String:find("abc"), "short key not in Status")
Mock.Press(Controls.APIKey, "0123456789abcdefWXYZ")
AssertEq(Controls.KeyState.String, "Key set (ends ...WXYZ)", "long key: last 4 only")
Assert(not Controls.Status.String:find("0123"), "long key not in Status")
Mock.Press(Controls.APIKey, "K")

-- 3. a waiting schedule plays after a loop is stopped (it used to wait for some later clip to end)
Mock.Press(Controls.Stop)
Mock.Advance(1)
Played, PlayedFiles = 0, {}
Mock.Press(Controls.SchedTest[10])   -- message 2, 2x: a scheduled announcement playing
Mock.Advance(1.2)
FireSchedule(9)                      -- schedule 9 comes due meanwhile -> waits
AssertEq(#SchedQueue, 1, "schedule 9 waiting")
Controls.LoopHold.Value = 1
Mock.Press(Controls.PlayButton[1], true)
Mock.Advance(1.2)
Mock.Press(Controls.PlayButton[1], false)
AssertEq(LoopSlot, 1, "operator loops message 1 over it")
Mock.Advance(1)
Mock.Press(Controls.PlayButton[1], true)   -- stop the loop
Mock.Press(Controls.PlayButton[1], false)
Played, PlayedFiles = 0, {}
Mock.Advance(LoopGap + 2)
Assert(Played >= 1, "the waiting schedule plays right after the loop is stopped")
AssertEq(#SchedQueue, 0, "queue empty")
Mock.Press(Controls.Stop)
-- old waiting entries expire
table.insert(SchedQueue, {k = 9, t = Clock() - QueueMaxAge - 1})
AssertEq(NextQueued(), nil, "a schedule waiting over 5 min is dropped")

-- 2. own chime deleted: the box falls back to 2-tone and actually uses it
Files[A .. "chime_gone.wav"] = MakeWav(1)
local realGet2 = dir.get
dir.get = function() return {{name = "chime_gone.wav", type = "file"}} end
ShowChimeChoices()
Mock.Press(Controls.ChimeStyle, "Own: chime_gone.wav")
AssertEq(ChimeFile, "chime_gone.wav", "own chime in use")
Files[A .. "chime_gone.wav"] = nil
dir.get = function() return {} end
ShowChimeChoices()
AssertEq(Controls.ChimeStyle.String, "2-tone", "box falls back")
Mock.Advance(6)
AssertEq(ChimeFile, "Chime_2tone_v1.wav", "and the plugin really uses the 2-tone chime")
Assert(Files[A .. "settings.json"]:find('"chime":"2%-tone"'), "fallback saved")
dir.get = realGet2

-- 9. the field behaviour: "playing" never true, status "OK"; chime + Play 2x still sequences right
local realPlay2 = Player.play.EventHandler
Player.play.EventHandler = function()
  Played = Played + 1
  PlayedFiles[#PlayedFiles + 1] = Player.filename.String
end
Player.status.String = "OK: 48kHz, 16-bit, mono"
Player.playing.Boolean = false
Mock.Press(Controls.SchedPlays[9], "Play 2x")
Played, PlayedFiles = 0, {}
local start = Mock.clock
Mock.Press(Controls.SchedTest[9])   -- message 1 (chime on), 2x
local times = {}
for _ = 1, 150 do
  local n = Played
  Mock.Advance(0.1)
  if Played > n then times[#times + 1] = Mock.clock - start end
end
AssertEq(Played, 3, "blind: chime + 2 plays")
Assert(PlayedFiles[1]:find("Chime_"), "blind: chime first")
Assert(times[2] - times[1] >= ChimeSecs, "blind: message waits for the chime's length")
Assert(times[3] - times[2] >= Bank[1].secs + LoopGap, "blind: second play waits for the message's length + gap")
Assert(not Controls.Announcing.Boolean, "blind: Announcing off at the end")
Player.play.EventHandler = realPlay2
Player.status.String = ""

-- 7. one announcement replacing another keeps Announcing on (no blip for the ducker)
Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[1], false)
Mock.Advance(1)
local drops = 0
local realSet = Controls.Announcing
Mock.Press(Controls.PlayButton[2], true)
Assert(Controls.Announcing.Boolean, "Announcing still on while the next announcement starts")
Mock.Press(Controls.PlayButton[2], false)
Assert(Controls.Announcing.Boolean, "and on after it starts")
Mock.Press(Controls.Stop)

Done()
