-- Offline test for the Announcer 1.7 meeting alerts
-- (run: py <KIT>/tools/run_test.py tests/Announcer_meetings_test.lua)
-- Covers: Microsoft 365 (Graph) and iCal parsing (repeats, exceptions, moved meetings, all-day / cancelled / Free),
-- the HID gate (in a call = skip, no HID = no alert), late bookings, one alert per meeting, per-room routing vs
-- announce all, the shared queue, the client secret staying out of controls, logs and meetings.json.

dofile("helpers.lua")
local PerRoom, All = "Announce per room (no duck)", "Announce all (with duck)"
Properties = {
  ["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 5}, ["Max Message Length"] = {Value = 200},
  ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false},
  ["Meeting Rooms"] = {Value = 3}, ["Room Announce"] = {Value = PerRoom},
}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played = 0
Player.play.EventHandler = function() Played = Played + 1; Player.playing.Boolean = true end
Player.stop.EventHandler = function() Player.playing.Boolean = false end
local function RouteNames(n)
  local t = {"input.1.gain", "input.1.mute"}
  for o = 1, n + 1 do
    for _, x in ipairs({"input.1.output." .. o .. ".gain", "input.1.output." .. o .. ".mute", "output." .. o .. ".gain",
      "output." .. o .. ".mute"}) do
      t[#t + 1] = x
    end
  end
  return t
end
Route = Mock.DefineComponent("Route", RouteNames(3))
HID1 = Mock.DefineComponent("HID1", {"spk.led.off.hook"})
HID2 = Mock.DefineComponent("HID2", {"spk.led.off.hook"})
Mock.components["NoHook"] = {}   -- a component without spk.led.off.hook (wrong Code Name typed)
Controls.Rate.Value = 100
Controls.APIKey.String = "K"
Controls.Region.String = "eastus"
Controls.CalLead.Value = 15   -- Designer gives the control its default; the mock starts at 0

local Logs = {}
local realPrint = print
print = function(...)
  local t = {}
  for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
  Logs[#Logs + 1] = table.concat(t, " ")
  realPrint(...)
end

local function T(y, mo, d, h, mi, s)
  return os.time({year = y, month = mo, day = d, hour = h, min = mi, sec = s or 0})
end

LoadPlugin()
Mock.Advance(0.01)   -- deferred RouteInit
local Statuses = {}
local realSetStatus = SetStatus
SetStatus = function(code, text)
  Statuses[#Statuses + 1] = tostring(text)
  return realSetStatus(code, text)
end
local function Said(pattern)
  for _, t in ipairs(Statuses) do
    if t:find(pattern) then return true end
  end
  return false
end

--*** pure: UTC times ***
local at = UtcEpoch(2026, 12, 7, 22, 0, 0)
local g = os.date("!*t", at)
Assert(g.year == 2026 and g.month == 12 and g.day == 7 and g.hour == 22 and g.min == 0, "UtcEpoch winter")
at = UtcEpoch(2026, 7, 1, 13, 30, 0)
g = os.date("!*t", at)
Assert(g.month == 7 and g.hour == 13 and g.min == 30, "UtcEpoch summer")
AssertEq(IsoUtc(UtcEpoch(2026, 12, 7, 22, 0, 5)), "2026-12-07T22:00:05Z", "IsoUtc")

--*** pure: Graph ***
local function GJ(id, at2, extra)
  return '{"id":"' .. id .. '","start":{"dateTime":"' .. os.date("!%Y-%m-%dT%H:%M:%S", at2) ..
    '.0000000","timeZone":"UTC"}' .. (extra or "") .. '}'
end
local now0 = T(2026, 12, 7, 9, 0)
local list = ParseGraph('{"value":[' .. table.concat({
  GJ("a", now0 + 3600), GJ("b", now0 + 7200, ',"isAllDay":true'), GJ("c", now0 + 7200, ',"isCancelled":true'),
  GJ("d", now0 + 7200, ',"showAs":"free"'), GJ("e", now0 + 9000, ',"showAs":"tentative"')}, ",") .. ']}')
AssertEq(#list, 2, "Graph: all-day, cancelled and Free left out")
AssertEq(list[1].start, now0 + 3600, "Graph start in UTC read right")
AssertEq(list[2].start, now0 + 9000, "tentative still alerts")
Assert(list[1].key ~= list[2].key, "keys differ")
AssertEq(ParseGraph("nonsense"), nil, "bad Graph reply")
Assert(ValidMailbox("conf.room-1@contoso.com"), "mailbox ok")
Assert(not ValidMailbox("https://x.com/a.ics"), "url is not a mailbox")
Assert(not ValidMailbox("a@b.com/../users"), "no path tricks")

--*** pure: iCal ***
local base, t0 = T(2026, 12, 7, 9, 0), Mock.clock   -- Mon 12/7/2026 9:00 AM local
Clock = function() return base + math.floor(Mock.clock - t0) end
local function L(t) return os.date("%Y%m%dT%H%M%S", t) end
local function Z(t) return os.date("!%Y%m%dT%H%M%SZ", t) end
local function Ev(lines) return "BEGIN:VEVENT\r\n" .. table.concat(lines, "\r\n") .. "\r\nEND:VEVENT\r\n" end
local ics = "BEGIN:VCALENDAR\r\nVERSION:2.0\r\n" ..
  Ev({"UID:one", "DTSTART;TZID=Eastern Standard Time:" .. L(T(2026, 12, 7, 10, 0)), "SUMMARY:One-off"}) ..
  Ev({"UID:utc", "DTSTART:" .. Z(T(2026, 12, 7, 11, 0))}) ..
  Ev({"UID:allday", "DTSTART;VALUE=DATE:20261207"}) ..
  Ev({"UID:cx", "DTSTART:" .. L(T(2026, 12, 7, 12, 0)), "STATUS:CANCELLED"}) ..
  Ev({"UID:free", "DTSTART:" .. L(T(2026, 12, 7, 13, 0)), "TRANSP:TRANSPARENT"}) ..
  Ev({"UID:free2", "DTSTART:" .. L(T(2026, 12, 7, 13, 30)), "X-MICROSOFT-CDO-BUSYSTATUS:FREE"}) ..
  -- weekly Mon/Tue 2 PM since October, with Tue 12/8 removed
  Ev({"UID:wk", "DTSTART:" .. L(T(2026, 10, 5, 14, 0)), "RRULE:FREQ=WEEKLY;BYDAY=MO,TU",
    "EXDATE:" .. L(T(2026, 12, 8, 14, 0))}) ..
  -- daily 3 PM since 2025, today's moved to 4 PM by an override
  Ev({"UID:dy", "DTSTART:" .. L(T(2025, 1, 1, 15, 0)), "RRULE:FREQ=DAILY"}) ..
  Ev({"UID:dy", "RECURRENCE-ID:" .. L(T(2026, 12, 7, 15, 0)), "DTSTART:" .. L(T(2026, 12, 7, 16, 0))}) ..
  -- monthly 2nd Tuesday 8 AM (12/8/2026 is the 2nd Tuesday); folded line
  Ev({"UID:mo", "DTSTART:" .. L(T(2026, 1, 13, 8, 0)), "RRULE:FREQ=MONTHLY;BY\r\n DAY=2TU"}) ..
  -- a series that already ended
  Ev({"UID:old", "DTSTART:" .. L(T(2026, 1, 1, 17, 0)), "RRULE:FREQ=DAILY;COUNT=5"}) ..
  "END:VCALENDAR\r\n"
local got
ParseIcs(ics, function(l, e) got = l or e end)
Mock.Advance(0.01)
Assert(type(got) == "table", "iCal parsed: " .. tostring(got))
local starts = {}
for _, e in ipairs(got) do starts[#starts + 1] = e.start end
table.sort(starts)
local want = {T(2026, 12, 7, 10, 0), T(2026, 12, 7, 11, 0), T(2026, 12, 7, 14, 0), T(2026, 12, 7, 16, 0),
  T(2026, 12, 8, 8, 0)}
AssertEq(#starts, #want, "iCal: right number of meetings in the next 24 h")
for i, w in ipairs(want) do
  AssertEq(starts[i], w, "iCal meeting " .. i .. " " .. os.date("%m/%d %H:%M", w))
end
got = nil
ParseIcs("<html>login</html>", function(l, e) got = e end)
Assert(got and got:find("did not return a calendar"), "not a calendar")

-- a big calendar is split over events (execution limit)
local big = {"BEGIN:VCALENDAR\r\n"}
for i = 1, 120 do big[#big + 1] = Ev({"UID:b" .. i, "DTSTART:" .. L(T(2026, 12, 7, 18, 0) + i * 60)}) end
big[#big + 1] = "END:VCALENDAR\r\n"
got = nil
ParseIcs(table.concat(big), function(l) got = l end)
AssertEq(got, nil, "big calendar not done in one event")
Mock.Advance(0.01)
AssertEq(got and #got, 120, "big calendar finished over several events")

--*** page set up ***
AssertEq(#Controls.CalService.Choices, 2, "two calendar services")
AssertEq(Controls.CalService.String, "Microsoft 365", "Microsoft 365 by default")
AssertEq(Controls.CalSecretState.String, "No secret set", "no secret yet")
AssertEq(Controls.RoomNext[1].String, "Alerts off", "room off by default")

-- make message 1 (the alert) and 2 (a normal message)
Mock.Press(Controls.MsgText, "Your meeting starts in fifteen minutes.")
Mock.Press(Controls.Make)
Reply(200, MakeWav(2))
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[2])
Mock.Press(Controls.MsgText, "The building closes soon.")
Mock.Press(Controls.Make)
Reply(200, MakeWav(2))
Mock.Advance(3)
Player.playing.Boolean = false
Mock.Advance(1)
AssertEq(#Controls.RoomMsg[1].Choices, 3, "room message choices: (none) + 2 made")
Assert(Controls.RoomTest[1].IsDisabled, "TEST off until a message is picked")

-- secret: write-only
Mock.Press(Controls.CalSecret, "  s3cr3t-VALUE  ")
AssertEq(Controls.CalSecret.String, "", "secret not left on screen")
AssertEq(CalSecret, "s3cr3t-VALUE", "secret kept")
Assert(Controls.CalSecretState.String:find("Secret set"), "secret state")
Assert(Files["media/Audio/Announcements/settings.json"]:find("s3cr3t%-VALUE"), "secret in settings.json on the Core")

Mock.Press(Controls.CalTenant, "contoso.onmicrosoft.com")
Mock.Press(Controls.CalClient, "11111111-2222-3333-4444-555555555555")
for k, hid in ipairs({"HID1", "HID2", ""}) do
  Mock.Press(Controls.RoomName[k], "Room " .. string.char(64 + k))
  Mock.Press(Controls.RoomCal[k], "room" .. k .. "@contoso.com")
  Mock.Press(Controls.RoomHid[k], hid)
  Mock.Press(Controls.RoomMsg[k], Controls.RoomMsg[k].Choices[2])
end
Assert(not Controls.RoomTest[1].IsDisabled, "TEST on with a message")
Mock.http = nil
for k = 1, 3 do Mock.Press(Controls.RoomOn[k], true) end

-- clock: Mon 12/7/2026 9:00 AM local. Meetings: room 1 at 9:30 (alert 9:15), room 2 at 9:30 (in a call),
-- room 3 at 9:30 (no HID)
base, t0 = T(2026, 12, 7, 9, 0), Mock.clock
local m930 = T(2026, 12, 7, 9, 30)
local function Graph(evs) return '{"value":[' .. table.concat(evs, ",") .. ']}' end

Mock.http = nil
Mock.Advance(1)   -- tick: calendars due
local req = Mock.http
Assert(req and req.Url:find("login.microsoftonline.com/contoso.onmicrosoft.com/oauth2/v2.0/token", 1, true),
  "token request first")
Assert(req.Data:find("grant_type=client_credentials", 1, true) and req.Data:find("client_secret=s3cr3t", 1, true),
  "client credentials form")
Reply(200, '{"access_token":"TOKEN-abc","expires_in":3599}')
req = Mock.http
Assert(req and req.Url:find("graph.microsoft.com/v1.0/users/room1%40contoso.com/calendarView?", 1, true),
  "room 1 calendar: " .. tostring(req and req.Url))
AssertEq(req.Headers.Authorization, "Bearer TOKEN-abc", "bearer token")
Assert(req.Headers.Prefer:find("UTC"), "times asked in UTC")
Reply(401, '{"error":{"message":"expired"}}')   -- token went stale: one fresh login
req = Mock.http
Assert(req and req.Url:find("oauth2", 1, true), "fresh login after 401")
Reply(200, '{"access_token":"TOKEN-new","expires_in":3599}')
AssertEq(Mock.http.Headers.Authorization, "Bearer TOKEN-new", "retry with new token")
Reply(200, Graph({GJ("r1", m930)}))
req = Mock.http
Assert(req and req.Url:find("room2%40contoso.com", 1, true), "room 2 next, token reused")
Reply(200, Graph({GJ("r2", m930)}))
Assert(Mock.http and Mock.http.Url:find("room3%40contoso.com", 1, true), "room 3 next")
Reply(200, Graph({GJ("r3", m930)}))
AssertEq(Mock.http, nil, "all rooms checked")
Assert(Controls.RoomNext[1].String:find("^Next meeting Mon 12/7 9:30 AM   Alert at 9:15 AM$"), "next shown: " ..
  Controls.RoomNext[1].String)

-- 9:14:58: nothing yet (automatic re-checks every 5 min are covered at the end)
CalPoll = 1e9
local p0 = Played
Mock.Advance(m930 - 15 * 60 - 2 - Clock())
AssertEq(Played, p0, "no alert before the lead time")
HID2["spk.led.off.hook"].Boolean = true   -- room 2 is in a call
Mock.Advance(3)   -- 9:15:01
-- room 1 alerts (routed to Room 1 Out only); rooms 2 and 3 queue behind it
Mock.Advance(1.5)
AssertEq(Played, p0 + 1, "room 1 alert played")
Assert(Route["input.1.output.2.mute"].Boolean == false, "Room 1 Out open")
Assert(Route["input.1.output.1.mute"].Boolean and Route["input.1.output.3.mute"].Boolean and
  Route["input.1.output.4.mute"].Boolean, "main path and other rooms muted")
Assert(not Controls.Announcing.Boolean, "per-room alert: no Announcing, no duck")
AssertEq(#SchedQueue, 2, "rooms 2 and 3 wait")
Player.playing.Boolean = false
Mock.Advance(6)
Assert(Said("^Room 2 %(Room B%): in meeting, skipping meeting alert$"), "room 2 skipped in a call")
Assert(Said("^Room 3 %(Room C%): for meeting alerts, the HID component is required$"), "room 3 needs HID")
AssertEq(#SchedQueue, 0, "queue drained past the skips")
AssertEq(Played, p0 + 1, "no alert for rooms 2 and 3")
Assert(Controls.RoomNext[3].String:find("Alert skipped: no HID$"), "room 3 Next line says the alert was skipped: " .. Controls.RoomNext[3].String)
AssertEq(Controls.RoomNext[3].Color, "#FFB040", "room 3 Next line amber")
AssertEq(Controls.RoomNext[1].Color, "#46C878", "room 1 Next line green")
AssertEq(Controls.RoomCall[3].String, "No HID set: no alerts", "room 3 call line")
AssertEq(Controls.RoomCall[2].String, "In a call: alert skipped", "room 2 call line")
Assert(Controls.RoomCallLed[2].Boolean and not Controls.RoomCallLed[1].Boolean, "call LEDs")
HID2["spk.led.off.hook"].Boolean = false
Mock.Advance(1)
AssertEq(Controls.RoomCall[2].String, "Not in a call", "call line follows the HID each second")
Assert(not Controls.RoomCallLed[2].Boolean, "LED off after the call")
HID2["spk.led.off.hook"].Boolean = true
Mock.Advance(1)
Mock.Press(Controls.RoomHid[1], "")
AssertEq(Controls.RoomCall[1].String, "No HID set: no alerts", "HID deleted: call line at once")
Mock.Press(Controls.RoomHid[1], "HID1")
AssertEq(Controls.RoomCall[1].String, "Not in a call", "HID back")
Assert(not Controls.CalTenant.IsDisabled, "M365 boxes on")

-- one alert per meeting, even after a re-check returns the same meeting
Mock.Press(Controls.CalCheck)
for k = 1, 3 do
  if Mock.http then Reply(200, Graph({GJ("r" .. k, m930)})) end
end
Mock.Advance(30)
AssertEq(Played, p0 + 1, "no second alert for the same meeting")
Assert(Controls.RoomNext[1].String:find("Alert played$"), "alerted shown: " .. Controls.RoomNext[1].String)

-- a normal message plays through the main path with ducking again
Mock.Press(Controls.PlayButton[2], true)
Mock.Press(Controls.PlayButton[2], false)
Mock.Advance(1.5)
Assert(Route["input.1.output.1.mute"].Boolean == false and Route["input.1.output.2.mute"].Boolean, "back to main path")
Assert(Controls.Announcing.Boolean, "normal message announces")
-- (a normal message still plays while room 2 is in a call)
Player.playing.Boolean = false
Mock.Advance(2)

--*** late booking: 5 min away = alert now; 1 min away = none ***
local nowL = Clock()
Mock.Press(Controls.CalCheck)
Reply(200, Graph({GJ("late", nowL + 300), GJ("tooLate", nowL + 60)}))
Reply(200, Graph({}))
Reply(200, Graph({}))
local p1 = Played
Mock.Advance(1.5)
AssertEq(Played, p1 + 1, "late booking alerts at once (5 min left)")
Player.playing.Boolean = false
Mock.Advance(3)
AssertEq(Played, p1 + 1, "under 2 min left: no alert")

--*** never: an all-day / Free meeting found inside the lead time ***
nowL = Clock()
Mock.Press(Controls.CalCheck)
Reply(200, Graph({GJ("ad", nowL + 600, ',"isAllDay":true'), GJ("fr", nowL + 600, ',"showAs":"free"')}))
Reply(200, Graph({}))
Reply(200, Graph({}))
Mock.Advance(3)
AssertEq(Played, p1 + 1, "all-day and Free never alert")

--*** TEST button: plays now, HID gate still applies ***
local p2 = Played
Mock.Press(Controls.RoomTest[2])
Assert(Controls.Status.String:find("in meeting, skipping"), "TEST honours the call")
HID2["spk.led.off.hook"].Boolean = false
Mock.Press(Controls.RoomTest[2])
Mock.Advance(0.5)
AssertEq(Played, p2 + 1, "TEST plays when not in a call")
Assert(Route["input.1.output.3.mute"].Boolean == false, "TEST goes to Room 2 Out")
Player.playing.Boolean = false
Mock.Advance(2)
Mock.Press(Controls.RoomHid[1], "NoHook")
Mock.Press(Controls.RoomTest[1])
Assert(Controls.Status.String:find("has no spk.led.off.hook"), "wrong component named")
Mock.strict = true
Mock.Press(Controls.RoomHid[1], "Nope")
AssertEq(Controls.RoomCall[1].String, "HID not found: no alerts", "call line: HID not found")
Mock.Press(Controls.RoomTest[1])
Mock.strict = false
Assert(Controls.Status.String:find("HID component is required %('Nope' not found%)"), "missing component: " ..
  Controls.Status.String)
Mock.Press(Controls.RoomHid[1], "HID1")

--*** errors ***
Mock.Press(Controls.RoomCal[2], "not a mailbox")
Mock.Press(Controls.CalCheck)
for _ = 1, 3 do if Mock.http then Reply(200, Graph({})) end end
Assert(Controls.RoomNext[2].String:find("paste the room's iCal link"), "bad mailbox explained: " .. Controls.RoomNext[2].String)
Mock.Press(Controls.RoomCal[2], "room2@contoso.com")
CalToken = nil
Mock.Press(Controls.CalCheck)
Reply(400, '{"error":"invalid_client","error_description":"AADSTS7000215: Invalid client secret s3cr3t-VALUE provided."}')
Assert(Controls.Status.String:find("login failed") and not Controls.Status.String:find("s3cr3t"),
  "login error shown, secret masked: " .. Controls.Status.String)
for _ = 1, 3 do if Mock.http then Reply(400, '{"error":"invalid_client"}') end end
Assert(Controls.RoomNext[1].String:find("^Calendar:"), "room shows the calendar error")

--*** the secret stays out of logs, controls and meetings.json ***
for _, l in ipairs(Logs) do
  Assert(not l:find("s3cr3t", 1, true) and not l:find("TOKEN", 1, true), "no secret in log: " .. l)
end
local mj = Files["media/Audio/Announcements/meetings.json"]
Assert(mj and not mj:find("s3cr3t", 1, true), "meetings.json has no secret")
Assert(mj:find("room1@contoso.com", 1, true), "meetings.json has the rooms")

--*** restart: meetings.json comes back ***
Controls.RoomCal[1].String = ""
Controls.RoomOn[3].Boolean = false
Controls.CalTenant.String = ""
LoadPlugin()
Mock.Advance(0.01)
CalPoll = 1e9
AssertEq(Controls.RoomCal[1].String, "room1@contoso.com", "room calendar after restart")
Assert(Controls.RoomOn[3].Boolean, "room on after restart")
AssertEq(Controls.CalTenant.String, "contoso.onmicrosoft.com", "tenant after restart")
AssertEq(CalSecret, "s3cr3t-VALUE", "secret after restart")
Assert(Mock.http and Mock.http.Url:find("oauth2", 1, true), "start-up checks the calendars")
while Mock.http do Reply(503, "") end
Assert(not CalBusy, "check finished after errors")

--*** iCal service end to end ***
Mock.Press(Controls.CalService, "iCal link")
Assert(Controls.CalTenant.IsDisabled and Controls.CalSecret.IsDisabled, "M365 boxes greyed with iCal")
Mock.Press(Controls.RoomCal[1], "webcal://outlook.office365.com/owa/calendar/abc/reachcalendar.ics")
Controls.RoomOn[2].Boolean = false
Controls.RoomOn[3].Boolean = false
Mock.http = nil
Mock.Press(Controls.CalCheck)
Assert(Mock.http and Mock.http.Url == "https://outlook.office365.com/owa/calendar/abc/reachcalendar.ics", "webcal -> https")
local nowI = Clock()
Reply(200, "BEGIN:VCALENDAR\r\n" .. Ev({"UID:i1", "DTSTART:" .. Z(nowI + 600)}) .. "END:VCALENDAR\r\n")
Mock.Advance(0.001)   -- the parse finishes in its next event
AssertEq(Controls.Status.String, "Calendars checked: 1 meeting in the next 24 h", "Check now reports when done")
local p3 = Played
Mock.Advance(1.5)
AssertEq(Played, p3 + 1, "iCal meeting alerts")
Player.playing.Boolean = false
Mock.Advance(6)   -- finished before the reload below

--*** announce all: the alert goes out like any message, ducked ***
Properties["Room Announce"] = {Value = All}
LoadPlugin()
Mock.Advance(0.01)
CalPoll = 1e9
AssertEq(RoomRoute, false, "announce all: no per-room routing")
Mock.Press(Controls.RoomTest[1])
-- (checked at once: timers left running by the earlier loads of this test would muddle later polls)
Assert(Controls.Announcing.Boolean, "announce all: Announcing on (ducks): " .. Controls.Status.String)
Assert(Controls.Status.String:find("Playing meeting alert for Room 1"), "announce all: plays")
Player.playing.Boolean = false
Mock.Advance(2)

--*** one room: single (uncounted) controls ***
Properties["Meeting Rooms"] = {Value = 1}
Properties["Room Announce"] = {Value = PerRoom}
Route = Mock.DefineComponent("Route", RouteNames(1))
LoadPlugin()
Mock.Advance(0.01)
AssertEq(RoomsN, 1, "one room")
CalPoll = 1e9
Mock.Press(Controls.RoomHid, "HID1")
Mock.Press(Controls.RoomMsg, Controls.RoomMsg.Choices[2])
HID1["spk.led.off.hook"].Boolean = true
Mock.Press(Controls.RoomTest)
Assert(Controls.Status.String:find("Room 1.*in meeting, skipping meeting alert"), "one room: HID gate")
HID1["spk.led.off.hook"].Boolean = false
local p4 = Played
Mock.Press(Controls.RoomTest)
Mock.Advance(0.5)
AssertEq(Played, p4 + 1, "one room: TEST plays")
Assert(Route["input.1.output.2.mute"].Boolean == false and Route["input.1.output.1.mute"].Boolean, "one room: Room 1 Out")
Player.playing.Boolean = false
Mock.Advance(2)

--*** no rooms: nothing of this runs ***
Properties["Meeting Rooms"] = {Value = 0}
Mock.http = nil
LoadPlugin()
Mock.Advance(2)
AssertEq(RoomsN, 0, "rooms off")
AssertEq(Mock.http, nil, "no calendar requests with rooms off")

Done()
