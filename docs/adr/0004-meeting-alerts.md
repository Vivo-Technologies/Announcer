# 0004 Meeting alerts from room calendars

Date: 2026-12-03. Status: accepted.

## Context
Rooms with a Teams or Zoom system want a heads-up a set time before a booked meeting ("meeting in 15 minutes"),
so people chatting in the room know it's needed, without interrupting a meeting already running in the room.

## Decision
- **Properties:** `Meeting Rooms` 0-10 (0 = off, the default, so older designs are unchanged) and `Room Announce`:
  - "Announce per room (no duck)": each room gets a `Room N Out` pin. Its alert plays only there; the main
    output, the main Announcing pin and the built-in ducker are untouched. Built-in player only.
  - "Announce all (with duck)": the alert plays like any other message, through the main output with ducking.
- **Calendar Service** (one choice for all rooms):
  - Microsoft 365 through Graph. One app registration (tenant ID, client ID, client secret) for every room, and
    each room sets its room mailbox. The client secret is write-only like the voice API key.
  - iCal link. It covers Google Calendar's secret iCal address, published Outlook calendars and others. Google
    service-account logins are not possible: the Core's Lua has no RSA signing.
- Per room: name, calendar (mailbox or iCal link), HID Code Name, a message from the bank. One shared lead time
  (Minutes Before, default 15).
- **HID gate:** the alert never plays while the room's HID control `spk.led.off.hook` is true. Status then says
  "in meeting, skipping meeting alert". A blank or missing HID means no alert, and Status says "For meeting alerts,
  the HID component is required". Other messages are not affected.
- Late bookings: alert once when found inside the lead time if at least 2 minutes remain; otherwise skip.
- Never alert: all-day events, cancelled meetings, entries shown as Free.

## Consequences
- The Core needs internet to read calendars (every 5 minutes); the last list is kept through short outages.
- iCal recurring series are expanded by the plugin for common rules only (daily, weekly with days, monthly by day).
  iCal times with a time zone are read as the Core's own zone.
- Not tested against Microsoft 365, Google or a Core yet.
