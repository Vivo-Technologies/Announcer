# Announcer glossary

Plugin-specific words. General Q-SYS/Vivo terms live in the qsys-kit `reference/GLOSSARY.md`.

| Term | Means | Control / file / global |
|---|---|---|
| message bank | the up-to-50 saved announcements, one WAV each | `messages.json`, `MsgNN_<hash>.wav`, `Bank` |
| slot | one position in the bank (1..Message Slots) | `MessageList`, `PlayButton[i]` |
| hidden slots | saved slots above a lowered Message Slots property; kept, not shown | `BankExtra` |
| locked bank | both copies of messages.json are damaged; nothing is saved over them | `BankLocked` |
| MAKE | send a slot's text to the voice service and save the returned WAV | `Make` |
| hold-to-loop | holding a Play button for the Hold to loop time loops that message until pressed again | `PlayButton[i]` (momentary), `LoopHold` |
| loop time limit | minutes after which a loop stops by itself (0 = never) | `LoopLimit` |
| schedule | a rule that plays one message at a time of day (every day, weekdays, weekends, weekly/every other week on days, on dates), 1-3 times | `SchedOn/SchedMsg/SchedTime/SchedRepeat/SchedDay/SchedDate/SchedPlays/SchedTest/SchedNext[k]`, `schedules.json` |
| skip dates | shared holiday list: no schedule plays on these days | `SkipDates`, `SkipList`/`SkipSet` |
| waiting schedule | a schedule that came due while another scheduled message played; dropped after 5 min | `SchedQueue`, `QueueMaxAge` |
| TEST | plays a schedule's message now, the way it will play on schedule; not counted as its play | `SchedTest[k]` |
| chime | attention tone before a message: built-in 2/3/4-tone made on the Core, or an uploaded `chime*.wav` | `ChimeStyle`, `MsgChime`, `Chime_Ntone_v1.wav` |
| Announcing | output pin, true from 0.5 s before the chime until 0.5 s after the message; wire to a ducker | `Announcing`, `DuckLead`, `DuckTail` |
| announce now | type a one-off message and play it at once; one reusable clip, never a bank slot | `OneOffText`, `OneOffVoice`, `Announce`, `Replay`, `OneOff_<hash>.wav` |
| key state | read-only line: "No key set", "Key set", or "Key set (ends ...1234)" for keys of 12+ characters; the key itself is never shown | `KeyState`, `ClearKey`, `ApiKey` |
| Core time | the Core's own clock, which schedules follow | `Clock` (output pin) |
| ducker | optional pass-through: Program In -> embedded mixer -> Program Out, message mixed in, program ducked while Announcing | `Ducker` property, `Duck` mixer, `DuckLevel`, `DuckBypass`, `DuckAttack`, `DuckRelease` |
| program audio | the music or other audio wired through the ducker to the speakers | `Program In` / `Program Out` pins |
| message / chime volume | player gain while the message plays (Level) and while the chime plays (Chime Level); program audio has no level of its own | `Level`, `ChimeLevel`, `ClipLevel()` |
| meeting alert | a banked message played a set time (Minutes Before) before a room's next calendar meeting, once per meeting | `Meeting Rooms` property, `Room*` controls, `CalLead` |
| meeting room | one calendar + HID pair (1-10 per block) whose meetings get alerts | `RoomOn/RoomName/RoomCal/RoomHid/RoomMsg/RoomTest/RoomNext[k]` |
| room announce | where a meeting alert plays: per room (its `Room N Out` pin, no duck) or all (main output with duck) | `Room Announce` property |
| HID gate | no meeting alert while the room's HID `spk.led.off.hook` is true (a call is on); a missing HID also blocks it | `RoomHid[k]` |
| calendar service | Microsoft 365 (Graph, one app login for all rooms) or iCal link | `CalService`, `CalTenant`, `CalClient`, `CalSecret` |
