-- Offline test for the Announcer 1.2 Schedule page
-- (run: py <KIT>/tools/run_test.py tests/Announcer_schedule_test.lua)
-- Covers: time and date parsing, next-play maths for every repeat rule, the Schedule page controls,
-- firing at the right minute, two schedules at once (queued), skipping a missed play, and schedules.json.

dofile("helpers.lua")
Properties = {
  ["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 5}, ["Max Message Length"] = {Value = 200},
  ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false},
}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played = 0
Player.play.EventHandler = function() Played = Played + 1; Player.playing.Boolean = true end
Player.stop.EventHandler = function() Player.playing.Boolean = false end
Controls.Rate.Value = 100
Controls.APIKey.String = "K"
Controls.Region.String = "eastus"

local function T(y, mo, d, h, mi, s)
  return os.time({year = y, month = mo, day = d, hour = h, min = mi, sec = s or 0})
end

LoadPlugin()

--*** pure: time ***
AssertEq(ParseTime("17:00"), 1020, "24 h")
AssertEq(ParseTime("5pm"), 1020, "5pm")
AssertEq(ParseTime("5:30 PM"), 1050, "5:30 PM")
AssertEq(ParseTime("12 am"), 0, "midnight")
AssertEq(ParseTime("12:15pm"), 735, "12:15 pm")
AssertEq(ParseTime("0730"), 450, "0730")
AssertEq(ParseTime("7"), 420, "bare hour")
AssertEq(ParseTime("7 a.m."), 420, "a.m.")
AssertEq(ParseTime("25:00"), nil, "bad hour")
AssertEq(ParseTime("13pm"), nil, "13pm")
AssertEq(ParseTime("5:75"), nil, "bad minutes")
AssertEq(ParseTime("noon"), nil, "words")
AssertEq(ParseTime(""), nil, "empty")
AssertEq(TimeText(1020), "5:00 PM", "time text pm")
AssertEq(TimeText(5), "12:05 AM", "time text midnight")
AssertEq(TimeText(720), "12:00 PM", "time text noon")

--*** pure: dates ***
local d = ParseDate("12/24/2026")
Assert(d and d.y == 2026 and d.m == 12 and d.d == 24, "m/d/yyyy")
d = ParseDate("2026-01-05")
Assert(d and d.y == 2026 and d.m == 1 and d.d == 5, "iso")
d = ParseDate("7/4/27")
Assert(d and d.y == 2027, "2-digit year")
d = ParseDate("12/25")
Assert(d and d.y == nil and d.m == 12, "every year")
Assert(ParseDate("2/29") ~= nil, "Feb 29 every year allowed")
AssertEq(ParseDate("2/30/2026"), nil, "Feb 30")
AssertEq(ParseDate("13/1/2026"), nil, "month 13")
AssertEq(ParseDate("hello"), nil, "not a date")
local list, bad = ParseDates("12/24/2026, 12/31; 1/1/2027")
AssertEq(#list, 3, "date list")
list, bad = ParseDates("12/24/2026, xmas")
AssertEq(list, nil, "bad list")
AssertEq(bad, "xmas", "bad token named")

--*** pure: next play (2026-12-07 is a Monday) ***
local function S(rule, mins, days, dates)
  local s = NewSchedule()
  s.on, s.slot, s.rule, s.time, s.dates = true, 1, rule, mins, dates or ""
  for _, i in ipairs(days or {}) do s.days[i] = true end
  return s
end
local mon1659 = T(2026, 12, 7, 16, 59)
AssertEq(NextRun(S(RuleWeekly, 1020, {1}), mon1659), T(2026, 12, 7, 17, 0), "Mondays 5 PM: today")
AssertEq(NextRun(S(RuleWeekly, 1020, {1}), T(2026, 12, 7, 17, 0)), T(2026, 12, 14, 17, 0), "at 5 PM -> next week")
AssertEq(NextRun(S(RuleWeekly, 720, {2, 4}), mon1659), T(2026, 12, 8, 12, 0), "Tue/Thu noon -> Tue")
AssertEq(NextRun(S(RuleWeekdays, 480), T(2026, 12, 11, 9, 0)), T(2026, 12, 14, 8, 0), "weekdays: Fri 9 AM -> Mon 8 AM")
AssertEq(NextRun(S(RuleWeekdays, 480), T(2026, 12, 8, 7, 0)), T(2026, 12, 8, 8, 0), "weekdays: same morning")
AssertEq(NextRun(S(RuleWeekends, 600), mon1659), T(2026, 12, 12, 10, 0), "weekends -> Sat")
AssertEq(NextRun(S(RuleDaily, 600), mon1659), T(2026, 12, 8, 10, 0), "every day -> tomorrow")
local at, why = NextRun(S(RuleWeekly, 1020, {}), mon1659)
AssertEq(at, nil, "no days")
AssertEq(why, "Pick days", "no days reason")
at, why = NextRun(S(RuleDaily, nil), mon1659)
Assert(at == nil and why:find("Bad time"), "bad time reason")
-- every other week, start week of 12/7
AssertEq(NextRun(S(RuleBiweekly, 1020, {1}, "12/07/2026"), mon1659), T(2026, 12, 7, 17, 0), "biweekly: this week")
AssertEq(NextRun(S(RuleBiweekly, 1020, {1}, "12/07/2026"), T(2026, 12, 7, 18, 0)), T(2026, 12, 21, 17, 0),
  "biweekly: skips a week")
AssertEq(NextRun(S(RuleBiweekly, 1020, {1}, "12/09/2026"), T(2026, 12, 7, 18, 0)), T(2026, 12, 21, 17, 0),
  "biweekly: start date mid-week counts its whole week")
AssertEq(NextRun(S(RuleBiweekly, 1020, {3}, "12/30/2026"), mon1659), T(2026, 12, 30, 17, 0), "biweekly: future start")
AssertEq(NextRun(S(RuleBiweekly, 1020, {1, 5}, "12/07/2026"), T(2026, 12, 12, 9, 0)), T(2026, 12, 21, 17, 0),
  "biweekly: off week skipped")
at, why = NextRun(S(RuleBiweekly, 1020, {1}, ""), mon1659)
Assert(at == nil and why:find("start date"), "biweekly needs a start date")
-- dates
AssertEq(NextRun(S(RuleDates, 720, nil, "12/24/2026, 12/31"), mon1659), T(2026, 12, 24, 12, 0), "dates: first")
AssertEq(NextRun(S(RuleDates, 720, nil, "12/24/2026, 12/31"), T(2026, 12, 25, 0, 0)), T(2026, 12, 31, 12, 0),
  "dates: next")
AssertEq(NextRun(S(RuleDates, 720, nil, "12/31"), T(2027, 1, 2, 0, 0)), T(2027, 12, 31, 12, 0), "dates: every year")
AssertEq(NextRun(S(RuleDates, 720, nil, "2/29"), mon1659), T(2028, 2, 29, 12, 0), "Feb 29 -> next leap year")
at, why = NextRun(S(RuleDates, 720, nil, "1/1/2020"), mon1659)
Assert(at == nil and why:find("past"), "past dates")
at, why = NextRun(S(RuleDates, 720, nil, ""), mon1659)
Assert(at == nil and why:find("dates"), "no dates")
AssertEq(WhenText(T(2026, 12, 7, 17, 0)), "Mon 12/7 5:00 PM", "when text")

--*** page controls ***
AssertEq(#Controls.SchedRepeat[1].Choices, 6, "repeat choices")
AssertEq(Controls.SchedNext[1].String, "Off", "off by default")
Assert(Controls.SchedDay[1].IsDisabled, "day buttons disabled for Every day")

-- make messages 1 and 2
Mock.Press(Controls.MsgText, "Store closes in fifteen minutes.")
Mock.Press(Controls.Make)
Reply(200, MakeWav(2))
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[2])
Mock.Press(Controls.MsgName, "Pool")
Mock.Press(Controls.MsgText, "The pool is closing.")
Mock.Press(Controls.Make)
Reply(200, MakeWav(2))
Mock.Advance(3)
Player.playing.Boolean = false
Mock.Advance(1)
AssertEq(#Controls.SchedMsg[1].Choices, 3, "message choices: (none) + 2 made")

-- fixed clock from here: Mon 12/7/2026 4:58:30 PM, moving with mock time
local base, t0 = T(2026, 12, 7, 16, 58, 30), Mock.clock
Clock = function() return base + math.floor(Mock.clock - t0) end
Mock.Advance(1)
AssertEq(Controls.Clock.String, "Mon 12/07/2026 4:58 PM", "Core time shown")

Mock.Press(Controls.SchedMsg[1], Controls.SchedMsg[1].Choices[2])
Mock.Press(Controls.SchedTime[1], "5pm")
Mock.Press(Controls.SchedRepeat[1], RuleWeekly)
Assert(not Controls.SchedDay[1].IsDisabled, "day buttons on for Weekly")
Mock.Press(Controls.SchedDay[1], true)
for dd = 2, 7 do Assert(not Controls.SchedDay[dd].Boolean, "switching Every day -> Weekly starts with no days " .. dd) end
AssertEq(Controls.SchedNext[1].String, "Off", "still off")
Mock.Press(Controls.SchedOn[1], true)
AssertEq(Controls.SchedTime[1].String, "5:00 PM", "time tidied")
AssertEq(Controls.SchedNext[1].String, "Next Mon 12/7 5:00 PM", "next play shown")
Assert(Files["media/Audio/Announcements/schedules.json"], "schedules saved")

-- schedule 2: the same minute, message 2 -> waits for schedule 1
Mock.Press(Controls.SchedMsg[2], Controls.SchedMsg[2].Choices[3])
Mock.Press(Controls.SchedTime[2], "17:00")
Mock.Press(Controls.SchedRepeat[2], RuleWeekdays)
Mock.Press(Controls.SchedOn[2], true)
AssertEq(Controls.SchedNext[2].String, "Next Mon 12/7 5:00 PM", "weekdays next")
Assert(Controls.SchedDay[8].Boolean and not Controls.SchedDay[13].Boolean, "weekday buttons shown Mon-Fri")

Played = 0
Mock.Advance(85)   -- 4:59:55 PM
AssertEq(Played, 0, "nothing before 5 PM")
Mock.Advance(6)
AssertEq(Played, 1, "schedule 1 plays at 5 PM")
Assert(Player.filename.String:find("Msg01_"), "message 1 first")
AssertEq(#SchedQueue, 1, "schedule 2 waits")
Mock.Advance(2)
Player.playing.Boolean = false   -- message 1 ends
Mock.Advance(LoopGap + 1)
AssertEq(Played, 2, "schedule 2 plays after schedule 1")
Assert(Player.filename.String:find("Msg02_"), "then message 2")
AssertEq(Controls.SchedNext[1].String, "Next Mon 12/14 5:00 PM", "schedule 1 moves to next week")
AssertEq(Controls.SchedNext[2].String, "Next Tue 12/8 5:00 PM", "schedule 2 moves to tomorrow")
Player.playing.Boolean = false
Mock.Advance(2)

-- a scheduled message interrupts a loop
Controls.LoopHold.Value = 1
Mock.Press(Controls.PlayButton[2], true)
Mock.Advance(1.2)
AssertEq(LoopSlot, 2, "looping")
Mock.Press(Controls.PlayButton[2], false)
Mock.Press(Controls.SchedTime[1], "5:05 PM")
AssertEq(Controls.SchedNext[1].String, "Next Mon 12/7 5:05 PM", "edited time")
Played = 0
Mock.Advance(5 * 60)
Assert(LoopSlot == nil, "scheduled message ended the loop")
Assert(Played >= 1 and Player.filename.String:find("Msg01_"), "scheduled message played")
Player.playing.Boolean = false
Mock.Advance(2)

-- not made -> warning in Next, skipped with a status
Mock.Press(Controls.SchedMsg[3], "04  (empty)")
AssertEq(Controls.SchedNext[3].String, "Off", "schedule 3 off")
Mock.Press(Controls.SchedOn[3], true)
AssertEq(Controls.SchedNext[3].String, "Message 4 is not made", "unmade message named")
AssertEq(SchedNextAt[3], nil, "unmade message never fires")

-- a missed play (clock jumped past it) is skipped, not played late
Mock.Press(Controls.SchedOn[2], false)
Mock.Press(Controls.SchedTime[1], "5:20 PM")
Played = 0
base = base + 20 * 60      -- clock set forward 20 minutes, past 5:20
Mock.Advance(2)
AssertEq(Played, 0, "missed play skipped")
AssertEq(Controls.SchedNext[1].String, "Next Mon 12/14 5:20 PM", "moves on to the next one")

-- review finding 1: schedules minutes apart, nothing pressed in between, all play
local function MinsFromNow(n)
  local tt = os.date("*t", Clock() + n * 60)
  return tt.hour * 60 + tt.min
end
local t1, t2 = MinsFromNow(2), MinsFromNow(4)
Mock.Press(Controls.SchedOn[3], false)
Mock.Press(Controls.SchedTime[1], TimeText(t1))
Mock.Press(Controls.SchedRepeat[2], RuleDaily)
Mock.Press(Controls.SchedTime[2], TimeText(t2))
Mock.Press(Controls.SchedOn[2], true)
Assert(Controls.SchedNext[2].String:find(TimeText(t2), 1, true), "schedule 2 set")
Played = 0
Mock.Advance(2 * 60 + 5)       -- just past t1 (the clock was mid-minute, so t1 is 1.5-2 min away)
AssertEq(Played, 1, "first schedule plays")
Mock.Advance(3)
Player.playing.Boolean = false -- it ends on its own
Mock.Advance(2)
Assert(not SchedPlaying, "scheduled flag cleared when the message ends")
Mock.Advance(2 * 60)           -- past t2
AssertEq(Played, 2, "the next schedule still plays (no manual press in between)")
Assert(Player.filename.String:find("Msg02_"), "schedule 2 played message 2")
Player.playing.Boolean = false
Mock.Advance(2)
Mock.Advance(24 * 3600)        -- next day: daily schedule 2 again (weekly schedule 1 is Monday only)
AssertEq(Played, 3, "daily schedule plays the next day")
Player.playing.Boolean = false
Mock.Advance(2)
Mock.Press(Controls.SchedOn[2], false)

-- review finding 3: Stop while a Play button is held cancels the hold
Controls.LoopHold.Value = 2
Played = 0
Mock.Press(Controls.PlayButton[2], true)
Mock.Advance(0.5)
Mock.Press(Controls.Stop)
Mock.Advance(3)
Assert(LoopSlot == nil, "no loop after Stop during a hold")
Mock.Press(Controls.PlayButton[2], false)
Mock.Advance(1)
AssertEq(Played, 0, "the release after Stop plays nothing")

-- review finding 5: overlapping presses (A down, B down, A up) do not play A
Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[2], true)
Mock.Press(Controls.PlayButton[1], false)
Mock.Advance(0.5)
AssertEq(Played, 0, "A's release after B took over plays nothing")
Mock.Press(Controls.PlayButton[2], false)
Mock.Advance(0.5)
AssertEq(Played, 1, "B plays on its short press")
Assert(Player.filename.String:find("Msg02_"), "B is message 2")
Assert(not PulseNoted, "no false 'not momentary' warning")
Player.playing.Boolean = false
Mock.Advance(2)

-- review finding 6: remaking the looping message stops the loop first
Controls.LoopHold.Value = 1
Mock.Press(Controls.PlayButton[2], true)
Mock.Advance(1.2)
Mock.Press(Controls.PlayButton[2], false)
AssertEq(LoopSlot, 2, "looping before remake")
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[2])
Mock.Press(Controls.MsgText, "The pool is now closed.")
Mock.Press(Controls.Make)
Reply(200, MakeWav(2))
Assert(LoopSlot == nil or Player.filename.String:find(Bank[2].file, 1, true), "loop not left on a deleted file")
Mock.Press(Controls.Stop)
Mock.Advance(1)
Player.playing.Boolean = false
Mock.Advance(1)
Controls.LoopHold.Value = 2

-- Stop clears waiting schedules
SchedQueue = {{k = 2, t = Clock()}}
Mock.Press(Controls.Stop)
AssertEq(#SchedQueue, 0, "Stop clears the schedule queue")

-- biweekly gets this week as the start date when left blank
Mock.Press(Controls.SchedRepeat[4], RuleBiweekly)
AssertEq(Controls.SchedDate[4].String, os.date("%m/%d/%Y", Clock()), "start date filled in (today)")
Assert(not Controls.SchedDate[4].IsDisabled, "date box on for every other week")
Mock.Press(Controls.SchedRepeat[4], RuleDaily)
Assert(Controls.SchedDate[4].IsDisabled, "date box off for every day")

--*** restart: schedules.json comes back ***
Controls.SchedOn[1].Boolean = false
Controls.SchedTime[1].String = ""
LoadPlugin()
Clock = function() return base + math.floor(Mock.clock - t0) end
ShowSchedules()
Assert(Controls.SchedOn[1].Boolean, "schedule 1 on after restart")
AssertEq(Controls.SchedTime[1].String, TimeText(t1), "time after restart")
AssertEq(Controls.SchedRepeat[1].String, RuleWeekly, "rule after restart")
Assert(Controls.SchedDay[1].Boolean, "Monday after restart")
AssertEq(Controls.SchedNext[1].String, "Next Mon 12/14 " .. TimeText(t1), "next after restart")
Assert(not Controls.SchedOn[2].Boolean, "schedule 2 off after restart")


--*** review finding 2: a schedule set in Designer (no schedules.json yet) keeps its days ***
Files["media/Audio/Announcements/schedules.json"] = nil
Files["media/Audio/Announcements/schedules.json.bak"] = nil
Controls.SchedOn[5].Boolean = true
Controls.SchedMsg[5].String = "01  Store closes in fifteen..."
Controls.SchedTime[5].String = "5pm"
Controls.SchedRepeat[5].String = RuleWeekly
for dd = 1, 7 do Controls.SchedDay[28 + dd].Boolean = (dd == 1 or dd == 3) end
LoadPlugin()
Clock = function() return base + math.floor(Mock.clock - t0) end
ShowSchedules()
Assert(Sched[5].days[1] and Sched[5].days[3] and not Sched[5].days[2], "design's Mon/Wed kept")
Assert(Controls.SchedDay[29].Boolean and Controls.SchedDay[31].Boolean, "Mon/Wed buttons still lit")
Assert(Controls.SchedNext[5].String:find("^Next "), "design schedule has a next play: " .. Controls.SchedNext[5].String)

Done()
