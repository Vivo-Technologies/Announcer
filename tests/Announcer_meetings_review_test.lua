-- Offline test: the 1.7 review findings stay fixed
-- (run: py <KIT>/tools/run_test.py tests/Announcer_meetings_review_test.lua)
-- 1 skipped queued alert ends the duck, 2 short lead times still alert, 3 iCal stays inside the execution limit,
-- 4 a check that errors or never answers does not stop later checks, 5 quoted TZID, 6 secret typed in Designer,
-- 7 long COUNT series, 8 an alert waits for a manual message, 9 UTC times across DST, 11 queued alert for a room
-- turned off, alerted meetings remembered over a restart.

dofile("helpers.lua")
Properties = {
  ["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 5}, ["Max Message Length"] = {Value = 200},
  ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false},
  ["Meeting Rooms"] = {Value = 3}, ["Room Announce"] = {Value = "Announce all (with duck)"},
}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played = 0
Player.play.EventHandler = function() Played = Played + 1; Player.playing.Boolean = true end
Player.stop.EventHandler = function() Player.playing.Boolean = false end
HID1 = Mock.DefineComponent("HID1", {"spk.led.off.hook"})
HID2 = Mock.DefineComponent("HID2", {"spk.led.off.hook"})
Controls.Rate.Value = 100
Controls.APIKey.String = "K"
Controls.Region.String = "eastus"
Controls.CalLead.Value = 15
Controls.CalSecret.String = "DESIGN-SECRET-xyz"   -- typed in Designer before deploy

local function T(y, mo, d, h, mi, s) return os.time({year = y, month = mo, day = d, hour = h, min = mi, sec = s or 0}) end
local function L(t) return os.date("%Y%m%dT%H%M%S", t) end
local function Ev(lines) return "BEGIN:VEVENT\r\n" .. table.concat(lines, "\r\n") .. "\r\nEND:VEVENT\r\n" end
local function Cal(evs) return "BEGIN:VCALENDAR\r\n" .. table.concat(evs) .. "END:VCALENDAR\r\n" end

LoadPlugin()
Mock.Advance(0.01)
local base, t0 = T(2026, 12, 7, 9, 0), Mock.clock
Clock = function() return base + math.floor(Mock.clock - t0) end
while Mock.http do Reply(503, "") end
CalPoll = 1e9

--*** 6: secret typed in Designer ***
AssertEq(Controls.CalSecret.String, "", "design secret cleared from the box")
AssertEq(CalSecret, "DESIGN-SECRET-xyz", "design secret adopted")
Assert(Files["media/Audio/Announcements/settings.json"]:find("DESIGN%-SECRET%-xyz"), "moved into settings.json")
Mock.Press(Controls.CalClear)
AssertEq(CalSecret, "", "Clear removes the secret")
AssertEq(Controls.CalSecretState.String, "No secret set", "secret state after Clear")
Assert(not Files["media/Audio/Announcements/settings.json"]:find("DESIGN", 1, true), "settings.json no longer has it")

--*** 9: UTC times across DST changes (no zone maths at all now) ***
AssertEq(UtcEpoch(1970, 1, 1, 0, 0, 0), 0, "epoch")
AssertEq(UtcEpoch(2000, 3, 1, 0, 0, 0), 951868800, "leap year")
for _, c in ipairs({{2026, 3, 8, 1, 0}, {2026, 3, 8, 6, 30}, {2026, 11, 1, 0, 30}, {2026, 11, 1, 6, 0}}) do
  local g = os.date("!*t", UtcEpoch(c[1], c[2], c[3], c[4], c[5], 0))
  Assert(g.month == c[2] and g.day == c[3] and g.hour == c[4] and g.min == c[5],
    string.format("UtcEpoch %d/%d %02d:%02d", c[2], c[3], c[4], c[5]))
end

-- message 1 made, every room on with message 1
Mock.Press(Controls.MsgText, "Your meeting starts soon.")
Mock.Press(Controls.Make)
Reply(200, MakeWav(2))
Mock.Advance(3); Player.playing.Boolean = false; Mock.Advance(6)
for k, hid in ipairs({"HID1", "HID2", "HID1"}) do
  Mock.Press(Controls.RoomHid[k], hid)
  Mock.Press(Controls.RoomMsg[k], Controls.RoomMsg[k].Choices[2])
  Mock.Press(Controls.RoomOn[k], true)
end
while Mock.http do Reply(503, "") end
CalBusy = false

--*** 1: announce all, room 1 ducked, room 2 queued but in a call: the duck ends ***
HID2["spk.led.off.hook"].Boolean = true
FireMeeting(1)
Mock.Advance(1.5)
Assert(Controls.Announcing.Boolean, "room 1 alert ducks (announce all)")
FireMeeting(2)
AssertEq(#SchedQueue, 1, "room 2 waits")
Player.playing.Boolean = false
Mock.Advance(10)
AssertEq(#SchedQueue, 0, "queue empty")
Assert(not Controls.Announcing.Boolean, "duck ends after the skipped alert")
HID2["spk.led.off.hook"].Boolean = false

--*** 8: an alert waits for a manual message instead of cutting it off ***
Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[1], false)
Mock.Advance(1.5)
local p0 = Played
FireMeeting(1)
AssertEq(Played, p0, "manual message not cut off")
AssertEq(#SchedQueue, 1, "alert queued behind it")
Player.playing.Boolean = false
Mock.Advance(6)
AssertEq(Played, p0 + 1, "alert plays after the manual message")
Player.playing.Boolean = false
Mock.Advance(6)

--*** 11: a queued alert for a room turned off since is dropped ***
Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[1], false)
Mock.Advance(1.5)
FireMeeting(3)
Mock.Press(Controls.RoomOn[3], false)
local p1 = Played
Player.playing.Boolean = false
Mock.Advance(6)
AssertEq(Played, p1, "room turned off: queued alert dropped")
Assert(not Controls.Announcing.Boolean, "and the duck ends")
Mock.Press(Controls.RoomOn[3], true)
CalBusy = false
Mock.http = nil

--*** 2: lead 1 and 2 minutes still alert, even with a missed tick ***
for _, lead in ipairs({1, 2}) do
  for _, miss in ipairs({false, true}) do
    Controls.CalLead.Value = lead
    local r = Rooms[1]
    r.alerted = {}
    local st = Clock() + 600
    r.events = {{start = st, key = "x" .. lead .. tostring(miss) .. "|" .. st}}
    local fired, real = 0, FireMeeting
    FireMeeting = function() fired = fired + 1 end
    for now = st - 700, st do
      if not (miss and now == st - lead * 60) then MeetingTick(now) end
    end
    FireMeeting = real
    AssertEq(fired, 1, "lead " .. lead .. " min" .. (miss and ", a tick missed" or "") .. ": one alert")
  end
  Rooms[1].events = {}
end
Controls.CalLead.Value = 15

--*** 5: quoted TZID with a colon ***
local got
ParseIcs(Cal({Ev({"UID:q", 'DTSTART;TZID="(UTC-06:00) Central Time (US & Canada)":' .. L(Clock() + 3600),
  'DESCRIPTION:"a: b"'})}), function(l, e) got = l or e end)
Mock.Advance(0.01)
AssertEq(type(got) == "table" and #got, 1, "quoted TZID meeting found")
AssertEq(got[1].start, Clock() + 3600, "quoted TZID time")

--*** 7: COUNT larger than 800, started 900 days ago ***
got = nil
ParseIcs(Cal({Ev({"UID:dc", "DTSTART:" .. L(T(2026, 12, 7, 15, 0) - 900 * 86400), "RRULE:FREQ=DAILY;COUNT=1000"})}),
  function(l, e) got = l or e end)
Mock.Advance(0.01)
AssertEq(type(got) == "table" and #got, 1, "long COUNT series: today's meeting")
got = nil
ParseIcs(Cal({Ev({"UID:dd", "DTSTART:" .. L(T(2026, 12, 7, 15, 0) - 900 * 86400), "RRULE:FREQ=DAILY;COUNT=900"})}),
  function(l, e) got = l or e end)
Mock.Advance(0.01)
AssertEq(type(got) == "table" and #got, 0, "COUNT used up before today: none")
got = nil   -- weekly COUNT: 3 a week from Mon 11/2/2026; 15 = up to Fri 11/27 (none on 12/7)
ParseIcs(Cal({Ev({"UID:wc", "DTSTART:" .. L(T(2026, 11, 2, 15, 0)), "RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT=15"}),
  Ev({"UID:wd", "DTSTART:" .. L(T(2026, 11, 2, 16, 0)), "RRULE:FREQ=WEEKLY;BYDAY=MO,WE,FR;COUNT=16"})}),
  function(l, e) got = l or e end)
Mock.Advance(0.01)
AssertEq(type(got) == "table" and #got, 1, "weekly COUNT counted across the jump")
AssertEq(got[1] and got[1].start, T(2026, 12, 7, 16, 0), "16th instance is Mon 12/7")
got = nil   -- every weekday written as DAILY;BYDAY: none on Sunday
base = T(2026, 12, 5, 23, 0) - math.floor(Mock.clock - t0)   -- Sat 11 PM
ParseIcs(Cal({Ev({"UID:wk", "DTSTART:" .. L(T(2026, 1, 5, 9, 0)), "RRULE:FREQ=DAILY;BYDAY=MO,TU,WE,TH,FR"})}),
  function(l, e) got = l or e end)
Mock.Advance(0.01)
AssertEq(type(got) == "table" and #got, 0, "DAILY;BYDAY weekdays: nothing on Sunday")
got = nil   -- a date-only UNTIL includes that day
base = T(2026, 12, 7, 9, 0) - math.floor(Mock.clock - t0)
ParseIcs(Cal({Ev({"UID:un", "DTSTART:" .. L(T(2026, 12, 1, 15, 0)), "RRULE:FREQ=DAILY;UNTIL=20261207"})}),
  function(l, e) got = l or e end)
Mock.Advance(0.01)
AssertEq(type(got) == "table" and #got, 1, "date-only UNTIL includes the day")

--*** 3: execution limit: max instructions in any one event ***
local function Cost(text)
  local maxc, origCA = 0, Timer.CallAfter
  local function Measure(fn, ...)
    local c = 0
    debug.sethook(function() c = c + 1 end, "", 100)
    fn(...)
    debug.sethook()
    if c * 100 > maxc then maxc = c * 100 end
  end
  Timer.CallAfter = function(fn, d) origCA(function() Measure(fn) end, d) end
  local finished = false
  Measure(ParseIcs, text, function() finished = true end)
  Mock.Advance(1)
  Timer.CallAfter = origCA
  return maxc, finished
end
local evs = {}
for i = 1, 3000 do evs[#evs + 1] = Ev({"UID:h" .. i, "DTSTART:" .. L(T(2025, 1, 1, 9, 0) + i * 3600), "SUMMARY:old"}) end
local c, fin = Cost(Cal(evs))
Assert(c > 1000 and fin and c < 60000, "3000 old meetings: " .. c .. " instructions in the busiest event")
evs = {}
for i = 1, 60 do
  evs[#evs + 1] = Ev({"UID:s" .. i, "DTSTART:" .. L(T(2025, 1, 1, 8, 0) + i * 60),
    i % 3 == 0 and "RRULE:FREQ=DAILY;COUNT=700" or i % 3 == 1 and "RRULE:FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR" or
      "RRULE:FREQ=MONTHLY;BYDAY=2TU;COUNT=300"})
end
c, fin = Cost(Cal(evs))
Assert(c > 1000 and fin and c < 60000, "60 repeating series: " .. c .. " instructions in the busiest event")

--*** 4: an error inside the check, or no answer at all, does not stop later checks ***
Mock.Press(Controls.CalService, "iCal link")
Mock.Press(Controls.RoomCal[1], "https://example.test/a.ics")
Controls.RoomOn[2].Boolean = false
Controls.RoomOn[3].Boolean = false
Mock.http = nil
CalBusy = false
CheckCalendars()
Reply(200, Cal({Ev({"UID:bad", "DTSTART:" .. L(T(2026, 1, 1, 9, 0)), "RRULE:FREQ=MONTHLY;INTERVAL=1e300"})}))
Mock.Advance(0.1)
Assert(not CalBusy, "odd RRULE: check finished")
local realParse = ParseIcs
ParseIcs = function() error("boom") end
CheckCalendars()
Reply(200, "BEGIN:VCALENDAR")
ParseIcs = realParse
Assert(not CalBusy, "error inside the handler: check finished")
Assert(Controls.RoomNext[1].String:find("calendar error"), "error shown: " .. Controls.RoomNext[1].String)
CheckCalendars()
Assert(Mock.http, "request out")
Mock.http = nil   -- never answers
CalPoll = 300
Mock.Advance(2 * HttpTimeout + 40)
Assert(Mock.http ~= nil, "watchdog: checked again after no answer")
Mock.http.EventHandler(Mock.http, 200, Cal({}))   -- the new request answers
Mock.Advance(0.1)
Assert(not CalBusy, "watchdog: new check finished")
CalPoll = 1e9

--*** 11: alerted meetings are remembered over a restart ***
local st = Clock() + 600
Rooms[1].events = {{start = st, key = "keep|" .. st}}
Controls.RoomOn[1].Boolean = true
Mock.Advance(1)   -- inside the lead time: alerts
Assert(Rooms[1].alerted["keep|" .. st], "alerted")
Player.playing.Boolean = false
Mock.Advance(6)
LoadPlugin()
Mock.Advance(0.01)
Assert(Rooms[1].alerted["keep|" .. st], "still alerted after restart")


--*** 1.7.4: a link is iCal even with Microsoft 365 chosen; a good check clears that room's old error ***
Mock.Press(Controls.CalService, "Microsoft 365")
Mock.Press(Controls.RoomCal[1], "not a calendar")
Controls.RoomOn[1].Boolean = true
Controls.RoomOn[2].Boolean = false
Controls.RoomOn[3].Boolean = false
Mock.http = nil
CalBusy = false
Mock.Press(Controls.CalCheck)
Assert(Controls.Status.String:find("Room 1.*paste the room's iCal link"), "bad calendar explained: " .. Controls.Status.String)
Mock.Press(Controls.RoomCal[1], "https://outlook.office365.com/owa/calendar/x/calendar.ics")
CalBusy = false
Mock.Press(Controls.CalCheck)
Assert(Mock.http and Mock.http.Url:find("calendar.ics", 1, true), "link fetched as iCal with Microsoft 365 chosen")
Reply(200, Cal({Ev({"UID:z", "DTSTART:" .. L(Clock() + 7200)})}))
Mock.Advance(0.001)
Assert(not Controls.Status.String:find("Room 1", 1, true), "old room error cleared: " .. Controls.Status.String)
Assert(Controls.RoomNext[1].String:find("^Next meeting"), "next meeting shown: " .. Controls.RoomNext[1].String)
AssertEq(Controls.RoomNext[1].Color, "#46C878", "green bar")


--*** 1.7.6: an iCal link is private: the box shows only the site, logs and Status never show it ***
local Logs = {}
local rp = print
print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
  Logs[#Logs + 1] = table.concat(t, " ") end
local link = "https://outlook.office365.com/owa/calendar/abc123/person@vivo.tech/def456/calendar.ics"
Mock.Press(Controls.RoomCal[1], link)
AssertEq(Controls.RoomCal[1].String, "outlook.office365.com/... (link hidden)", "box shows only the site")
AssertEq(Rooms[1].cal, link, "link kept")
Mock.Press(Controls.RoomCal[1], Controls.RoomCal[1].String)   -- Enter on the masked text
AssertEq(Rooms[1].cal, link, "Enter on the mask keeps the link")
local mj = Files["media/Audio/Announcements/meetings.json"]
Assert(mj:find("person@vivo.tech", 1, true), "link saved on the Core (meetings.json)")
CalBusy = false
Mock.http = nil
Mock.Press(Controls.CalCheck)
AssertEq(Mock.http and Mock.http.Url, link, "the real link is fetched")
Reply(404, "", "nf " .. link)
Assert(not Controls.Status.String:find("person@vivo", 1, true), "Status never shows the link: " .. Controls.Status.String)
for _, l in ipairs(Logs) do Assert(not l:find("person@vivo", 1, true), "no link in the log: " .. l) end
-- restart: still masked, still used
LoadPlugin()
Mock.Advance(0.01)
AssertEq(Controls.RoomCal[1].String, "outlook.office365.com/... (link hidden)", "masked after restart")
AssertEq(Rooms[1].cal, link, "link back after restart")
-- typed in Designer (offline): moved out of the box at start-up
Files["media/Audio/Announcements/meetings.json"] = nil
Files["media/Audio/Announcements/meetings.json.bak"] = nil
Controls.RoomCal[2].String = "webcal://calendar.google.com/calendar/ical/me%40gmail.com/private-xyz/basic.ics"
LoadPlugin()
Mock.Advance(0.01)
AssertEq(Controls.RoomCal[2].String, "calendar.google.com/... (link hidden)", "design link masked")
Assert(Files["media/Audio/Announcements/meetings.json"]:find("private-xyz", 1, true), "design link moved to meetings.json")
-- clearing the box removes it
Mock.Press(Controls.RoomCal[2], "")
AssertEq(Rooms[2].cal, nil, "cleared")
print = rp


--*** 1.7.8: time zones: a meeting's TZID (often the organizer's zone) is honoured; checked in UTC, any PC zone ***
local function U(y, mo, d, h, mi) return UtcEpoch(y, mo, d, h, mi, 0) end
Clock = function() return base + math.floor(Mock.clock - t0) end   -- (the restarts above put the real clock back)
base = U(2026, 12, 3, 14, 0) - math.floor(Mock.clock - t0)   -- Thu 12/3 14:00 UTC (9:00 AM Eastern)
local function VTZ(id, stdOff, dstOff, google)
  local d0 = google and "19700308T020000" or "16010101T020000"
  local s0 = google and "19701101T020000" or "16010101T020000"
  return "BEGIN:VTIMEZONE\r\nTZID:" .. id .. "\r\n" .. (google and "X-LIC-LOCATION:" .. id .. "\r\n" or "") ..
    "BEGIN:STANDARD\r\nDTSTART:" .. s0 .. "\r\nTZOFFSETFROM:" .. dstOff .. "\r\nTZOFFSETTO:" .. stdOff ..
    "\r\nRRULE:FREQ=YEARLY;BYMONTH=11;BYDAY=1SU\r\nEND:STANDARD\r\n" ..
    "BEGIN:DAYLIGHT\r\nDTSTART:" .. d0 .. "\r\nTZOFFSETFROM:" .. stdOff .. "\r\nTZOFFSETTO:" .. dstOff ..
    "\r\nRRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=2SU\r\nEND:DAYLIGHT\r\nEND:VTIMEZONE\r\n"
end
local function Starts(text)
  got = nil
  ParseIcs(text, function(l, e) got = l or e end)
  Mock.Advance(0.01)
  local out = {}
  for _, e in ipairs(type(got) == "table" and got or {}) do out[#out + 1] = e.start end
  table.sort(out)
  return out
end
-- the user's case: a weekly Thursday 9:30 set up in Mountain time (since October, in daylight time) = 16:30 UTC now
local st = Starts("BEGIN:VCALENDAR\r\n" .. VTZ("Mountain Standard Time", "-0700", "-0600") ..
  Ev({"RRULE:FREQ=WEEKLY;UNTIL=20270415T153000Z;INTERVAL=1;BYDAY=TH;WKST=SU", "UID:avp", "SUMMARY:Busy",
    'DTSTART;TZID="Mountain Standard Time":20261022T093000'}) ..
  Ev({"UID:lunch", 'DTSTART;TZID=Eastern Standard Time:20261203T120000'}) ..   -- no VTIMEZONE: built-in table
  Ev({"UID:utc", "DTSTART:20261203T200000Z"}) .. "END:VCALENDAR\r\n")
AssertEq(st[1], U(2026, 12, 3, 16, 30), "Mountain organizer's 9:30 = 16:30 UTC (11:30 Eastern)")
AssertEq(st[2], U(2026, 12, 3, 17, 0), "Eastern noon from the built-in table = 17:00 UTC")
AssertEq(st[3], U(2026, 12, 3, 20, 0), "UTC time")
-- the same series in daylight time (October): 9:30 MDT = 15:30 UTC
base = U(2026, 10, 29, 12, 0) - math.floor(Mock.clock - t0)
st = Starts("BEGIN:VCALENDAR\r\n" .. VTZ("Mountain Standard Time", "-0700", "-0600") ..
  Ev({"RRULE:FREQ=WEEKLY;INTERVAL=1;BYDAY=TH", "UID:avp", 'DTSTART;TZID="Mountain Standard Time":20261022T093000'}) ..
  "END:VCALENDAR\r\n")
AssertEq(st[1], U(2026, 10, 29, 15, 30), "same series in daylight time = 15:30 UTC")
-- Google style (IANA name, 1970 rules), Central; and a moved occurrence in another zone
base = U(2026, 12, 3, 18, 0) - math.floor(Mock.clock - t0)   -- window 17:00 UTC today to 18:00 UTC tomorrow
st = Starts("BEGIN:VCALENDAR\r\n" .. VTZ("America/Chicago", "-0600", "-0500", true) ..
  Ev({"RRULE:FREQ=DAILY", "UID:g1", "DTSTART;TZID=America/Chicago:20260601T110000"}) ..
  Ev({"UID:g1", "RECURRENCE-ID;TZID=America/Chicago:20261203T110000", "DTSTART:20261203T190000Z"}) ..
  "END:VCALENDAR\r\n")
AssertEq(#st, 2, "daily Central series: today moved, tomorrow kept")
AssertEq(st[1], U(2026, 12, 3, 19, 0), "moved occurrence (UTC)")
AssertEq(st[2], U(2026, 12, 4, 11 + 6, 0), "tomorrow 11:00 CST = 17:00 UTC")
-- zone maths: US 2027 changes (Mar 14, Nov 7), Phoenix no DST
local mtn = BuiltinZones["America/Denver"]
AssertEq(ZTime({year = 2027, month = 3, day = 13, hour = 9, min = 0}, mtn), U(2027, 3, 13, 16, 0), "before spring change")
AssertEq(ZTime({year = 2027, month = 3, day = 15, hour = 9, min = 0}, mtn), U(2027, 3, 15, 15, 0), "after spring change")
AssertEq(ZTime({year = 2027, month = 11, day = 8, hour = 9, min = 0}, mtn), U(2027, 11, 8, 16, 0), "after fall change")
AssertEq(ZTime({year = 2027, month = 7, day = 1, hour = 9, min = 0}, BuiltinZones["America/Phoenix"]),
  U(2027, 7, 1, 16, 0), "Phoenix: no DST")
AssertEq(ZDate(U(2027, 7, 1, 15, 30), mtn).hour, 9, "UTC -> Mountain wall time in summer")

Done()
