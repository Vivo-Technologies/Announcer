# Vivo~Announcer 1.8.1.0

> Working on this project? Read [HANDOFF.md](HANDOFF.md) first. Decisions are in [docs/adr](docs/adr), and terms in [GLOSSARY.md](GLOSSARY.md).

A Q-SYS plugin that holds a bank of up to **50 announcements**. You type each message once and press **MAKE**. The Core sends the text to a neural voice service on the internet, saves the returned WAV on the Core in `media/Audio/Announcements/`, and plays it once so you can hear it. After that the message is an ordinary WAV and plays with no internet.

On top of the bank:
- An optional **chime** plays before each message.
- An **Announcing** pin turns on while a message plays, for ducking music.
- An optional built-in **ducker**: wire your music through the block and it ducks itself while a message plays.
- **Hold-to-loop** buttons repeat a message until stopped.
- Up to **10 schedules** play messages automatically.
- **Announce now** speaks a one-off message.
- Optional **meeting alerts** for up to 10 rooms: a banked message plays a set time before each meeting on the room's calendar (Microsoft 365 or an iCal link), but never while the room is on a call.

Voice services. Both have a free monthly allowance; check each provider's current terms:

| Service | Free allowance | What you need |
|---|---|---|
| **Azure Speech** (default) | Free F0 tier: 500,000 characters a month of neural voices | An Azure account, then create a Speech resource on the Free F0 tier. You get a **key** and a **region** (e.g. `eastus`). |
| **Google Cloud Text-to-Speech** | A monthly free allowance per voice type | A Google Cloud project with billing turned on and the Text-to-Speech API enabled, plus an API key. |

Fifty messages of 200 words come to about 60,000 characters, well inside either allowance. Re-making messages uses more of it, but only when you press MAKE or ANNOUNCE.

## Upgrading

**From 1.6**
- Nothing changes until you set the new **Meeting Rooms** property above 0.

**From 1.4**
- The Ducker **Message** knob is gone, and Level has moved from the Messages page to Setup > Volume > **Message**, the one message volume. If you had turned Message down, turn Level down by the same amount, and re-wire anything that was on the Message Level pin.
- The chime has its own **Chime Level** (Setup page). On first start, a Core that ran 1.4 or older sets Chime Level to match Level, so the chime sounds as before.

**From 1.3**
- Nothing changes until you set the new **Ducker** property. With it on None the block works exactly as before.


**From 1.2**
- **API key.** The key is now write-only (see [The API key](#the-api-key)). On first start, 1.3 moves a key found in the design's API Key box into `settings.json` on the Core. **Then open the design offline in Designer, clear the API Key box, and save**, so the design file no longer holds the key. Clearing the box while the Core runs doesn't change the design file.
- **Schedule page.** The page is wider (680 px) and has 10 schedules. Your existing 5 schedules carry over.
- **Chime.** New messages have the chime on, using the **2-tone** chime by default. Older messages also get the chime. Pick **None** on the Setup page to turn it off everywhere, or turn **CHIME** off per message.

**From 1.0**
- The Play page buttons were renamed from `PlayMsg` to `PlayButton` and are now momentary. **Re-link any UCI buttons and re-wire any control pins** that used the old Play buttons.
- To hold-to-loop from a UCI, set that UCI button's style to **Momentary**. A Trigger-style UCI button sends only a single pulse, so it can play once or stop a loop, but it can't start one.

## Pages

**Messages**
- The list on the left shows every slot, with tags `(not made)` and `(edited)` where they apply.
- Pick a slot, then give it an optional **Button name**, type the **Message**, and pick a **Voice** and a **Speed**.
- **CHIME** turns the chime on or off for this message.
- **Style (Azure voices)** sets the tone of voice, for example cheerful, calm, serious, newscast, whispering or shouting. **Strength %** makes the style weaker (down to 10%) or stronger (up to 200%). The list shows the styles the picked voice supports. Voices with styles show a count in the voice list, for example `Aria (en-US, Female, 14 styles)`.
  - Press **Load Voices** on Setup to get each voice's styles. The built-in list already knows the styles of its voices. Ava, Emma, Brian, Natasha and William have none; Jenny, Guy, Aria and Davis have the most.
  - Google voices have no styles, so the box reads `(Azure voices only)`.
  - Changing the style or strength marks the message `(edited)`. Press MAKE to remake it.
- **MAKE** creates the clip and plays it once without the chime. It skips that preview if a scheduled message or a loop is playing, so it never cuts one off.
- **PLAY** plays the slot's clip again.
- **STOP** stops playback and clears any waiting makes and schedules.
- **DELETE** removes the slot's clip and text. Press it twice within 4 seconds.

**Play**
- One button per made message, labelled with its name. These are what you put on a UCI.
- **Press** a button to play its message once.
- **Hold** it for the **Hold to loop** time (Setup, default 2 s) to loop the message. While you hold, the button turns amber and counts down ('Loop in 2', 'Loop in 1'); let go before that and it plays once. The chime plays once at the start of a loop; the repeats are the message alone, about 1.5 s apart. While it loops, the button blinks red and reads **Press to Stop**. Press it again, press **Stop**, or press another message's button to end the loop. A loop also stops by itself after the **Loop time limit**.
- The buttons have control pins. They are momentary: a pulse plays once, and holding the pin high for the hold time loops.
- **Announce now**:
  - Type a one-off message, pick a voice, and press **ANNOUNCE**. The Core makes the clip (internet needed) and plays it with the chime.
  - **REPLAY** plays it again with no internet. Pressing ANNOUNCE again on the same words also reuses the clip.
  - Only the latest one-off is kept. It's never saved into the bank, and it survives a reboot.
- Lights: **Playing**, **Busy** (making), **Looping**, **Announcing**.

**Schedule**
- Up to **10 schedules**. Each plays one made message at a time of day.
- **Core time** at the top shows the Core's own clock. Schedules follow it, so check that it's right (Core Manager sets the time zone).
- **Skip dates**: no schedule plays on these days, for example `12/25, 1/1, 11/26/2026`. A date with no year applies every year.
- For each schedule: turn it **ON**, pick the **Message**, type the **Time** (`5pm`, `5:30 PM` and `17:30` all work), pick a **Repeat**, and pick **Play 1x / 2x / 3x**. The chime plays only before the first play.

| Repeat | Plays | Uses |
|---|---|---|
| Every day | every day | |
| Weekdays (Mon-Fri) | Monday to Friday | |
| Weekends (Sat-Sun) | Saturday and Sunday | |
| Weekly on days | the days you light up, every week | day buttons M T W T F S S |
| Every other week on days | the days you light up, every second week | day buttons, plus a start date in the Dates box (the week it falls in is an "on" week; it fills in today if blank) |
| On dates | each listed date | Dates box, e.g. `12/24/2026, 12/31` (no year means every year) |

- **TEST** plays that schedule's message now, the same way it will play on schedule. It doesn't count as the scheduled play.
- The right-hand box shows the next play, or what's missing (no days picked, a bad time, a message that isn't made).
- If two schedules fall in the same minute, the second waits for the first to finish (up to 5 minutes, then it is skipped).
- A scheduled message stops a looping or manually played message. **Stop** cancels any schedules waiting their turn.
- A play missed by more than 90 seconds (the Core was off, or its clock was changed) is skipped, not played late. Status says so. A play missed while the Core was off is not reported.
- Schedules and skip dates are saved in `schedules.json` on the Core and come back after a reboot. Those saved run-time edits take priority over values saved in the design.

**Setup**
- **Voice service** and **Azure region** (letters and digits only, e.g. `eastus`).
- **API key**: type or paste it and press Enter (see [The API key](#the-api-key)). **Clear Key** removes it.
- **Load Voices** fetches the service's full voice list (filtered by the Voice Languages property) and checks the key. The list is kept in `voices.json` on the Core, so it comes back after a restart; press it again only to pick up new voices or after changing Voice Languages.
- **Make Changed** makes every message that is new or edited, for example after you switch voice service.
- **Hold to loop**: how many seconds (1 to 6) a Play page button must be held before its message loops.
- **Loop time limit**: after how many minutes (0 to 120, default 30) a loop stops by itself. 0 means never.
- **Chime** choices:
  - **None**.
  - A built-in **2-tone**, **3-tone** or **4-tone** chime. The Core makes it a few seconds after you pick it, with no internet.
  - Your own chime. Upload a WAV whose name starts with `chime` (e.g. `chime_school.wav`) to `Audio/Announcements` in Core Manager. It then appears in the list as `Own: chime_school.wav` within 10 minutes.
- **Volume**:
  - **Message** (Level): how loud messages come out.
  - **Chime** (Chime Level): how loud the chime comes out, set apart from the message (default 0 dB).
- **Ducker** (only when the Ducker property is not None):
  - **Duck by** (Duck Level): how far the program audio drops while a message plays (default -20 dB).
  - **Bypass**: stops the ducking. Program audio still passes through.
- **Audio Player Code Name** appears only for the Named Component player.

## Meeting alerts

Set **Meeting Rooms** (1 to 10). A **Meetings** page appears before Setup.

**Where the alert plays** (the **Room Announce** property):
- **Announce per room (no duck)**: each room gets its own **Room N Out** pin. Wire it to that room's speakers or mixer. The alert plays only there, with no Announcing and no duck. Every other message still plays through the usual output. This needs the Built-in player.
- **Announce all (with duck)**: the alert plays like any other message, out of the usual output, with Announcing and the ducker. Use this for a small office with one meeting room.

**Calendar service** (one choice for all rooms):
- **Microsoft 365**: one app login for all rooms. In Microsoft Entra, register an app and give it the **Calendars.Read** *application* permission with admin consent. To limit it to the room mailboxes, add an Exchange application access policy or RBAC for Applications scope. Then enter the **Tenant ID**, **Client ID** and **Client secret**. Each room's calendar is its **room mailbox** address, e.g. `conf-a@contoso.com`.
- **iCal link**: each room's calendar is its iCal address. In Outlook on the web, use Settings > Calendar > Shared calendars > Publish a calendar, and copy the ICS link. In Google Calendar, use the room calendar's **Secret address in iCal format**. `webcal://` links work too.

**Per room** (each field has its caption above it): ON, a name, the calendar, the room's **HID Code Name** (the conferencing HID component, Script Access on), the **Message** to play, and **TEST**.
- **Call (HID off hook)**: a red LED and a line that follow the HID every second: *Not in a call*, *In a call: alert skipped*, *No HID set: no alerts*, *HID not found: no alerts*. The LED is also an output pin.
- The bold line along the bottom of the card shows the next meeting and its alert time. It is green when the alert will play, and amber with the reason when it won't (no HID, no message picked, a calendar error).
- With **iCal link** chosen, the Microsoft 365 boxes are greyed out. **Check now** ends with *Calendars checked: N meetings in the next 24 h*.

**Rules:**
- The alert plays **Minutes Before** each meeting (1 to 60, one setting for all rooms; default 15).
- **Never during a call.** Before every alert, TEST included, the plugin reads the room's HID `spk.led.off.hook`. If it is on, the alert is skipped and Status says *Room N (name): in meeting, skipping meeting alert*. Other messages still play.
- **The HID is required.** With no HID Code Name, or one that can't be found, no alert plays and Status says *for meeting alerts, the HID component is required*.
- A meeting booked inside the lead time still gets one alert at once, if at least 2 minutes remain (less with a lead time of 1 or 2 minutes).
- An alert waits for any message already playing, then plays. An alert for a room turned off meanwhile is dropped. Alerted meetings are remembered over a restart.
- All-day, cancelled and Free (or "transparent") meetings never alert.
- Each meeting alerts once. If a schedule or another alert is playing, the alert waits its turn, like schedules do.
- Calendars are checked every 5 minutes, one room at a time, looking 24 hours ahead. **Check now** checks at once. If a check fails, the room keeps its last good list and shows the error.
- iCal repeats are understood for daily, weekly (by day), monthly (by date or "2nd Tuesday") and yearly meetings, with removed and moved meetings. Each meeting's own time zone is honoured. Outlook keeps the organizer's zone on repeating meetings, so a 9:30 Mountain meeting shows as 11:30 on an Eastern Core. Zones come from the calendar file, or a built-in US table. Set the Core's time zone to the site's, because alert times are shown in Core time. With Debug Print on, Check now lists every meeting read in the next 24 h and why any was skipped.

**iCal links are private**: a published Outlook or Google link holds an email address and a token, and anyone with it can read the calendar. After you press Enter, the box shows only the site, e.g. `outlook.office365.com/... (link hidden)`. The link is kept in `meetings.json` on the Core and masked in the log and Status. To change it, paste a new link; to remove it, clear the box. A link typed offline is moved out of the box at start-up (save the design afterwards so the design file drops it). Room mailbox addresses stay visible.

**The client secret** follows the API key rules: it is write-only, saved only in `settings.json` on the Core, and never shown or logged. **Clear** removes it. Type it with Designer connected to the Core; a secret typed offline is moved into `settings.json` at start-up, but stays in the design file until you clear the box offline and save.

## Ducker

Set the **Ducker** property to Mono, Stereo or Multi-channel (3 to 16 channels, from **Ducker Channels**). The block then grows **Program In** and **Program Out** pins:
- Wire the audio that goes to the speakers into **Program In**, and **Program Out** straight to the amp. You don't need a separate mixer.
- The message is mixed into every Program output.
- While **Announcing** is on, the program drops to the **Duck by** level over 0.4 s, which fits inside the 0.5 s lead before the chime. It comes back over 1 s after the 0.5 s tail.
- The **Audio Output** pin goes away: the message comes out of **Program Out** with the music. Turning the ducker on in an existing design drops any wire on Audio Output, and if **Announcing** already drives an outside ducker, remove that or the music ducks twice.
- If a mixer control can't be found, Status shows a fault saying so, because the program audio may not pass.
- With a **Named** player, the message plays from that player elsewhere. The ducker still ducks the program here, but the message is not mixed into the Program outputs.
- The Lua script sets up the routing when it starts. If the script stops (a fault, or the plugin is disabled), the mixer stays where it was.

## Pins

| Pin | Direction | Use |
|---|---|---|
| Audio Output | out | the message on its own (built-in player, no ducker) |
| Program In / Program Out (L/R or 1..N) | in / out | ducker pass-through (Ducker property) |
| Play Message 1..N | in (momentary) | pulse: play once; hold: loop |
| Stop | in | stop everything |
| Announce, Replay | in | Announce now / replay the last one-off |
| Schedule N On | in/out | turn schedule N on or off from logic |
| Level, Chime Level | in/out | message volume, chime volume |
| Duck Level, Bypass | in/out | ducker settings (Ducker property) |
| Room N Out | out | meeting alerts for room N (Room Announce: per room) |
| Room N On | in/out | turn room N's meeting alerts on or off |
| Room N Next | out | room N's next meeting as text |
| Room N In Call | out | room N's HID shows a call |
| Check Now | in | check the calendars at once |
| Announcing | out | true from 0.5 s before the chime until 0.5 s after the message; wire to a ducker |
| Playing, Busy, Looping | out | status lights |
| Schedule N Next | out | the schedule's next play as text |
| Clock | out | the Core's time as text |
| Storage, Status | out | storage line and status |

## The API key

Q-SYS plugins have no masked or password text box, so the key is **write-only**:
- When you type it and press Enter, the box clears at once and the key is saved in `settings.json` on the Core. Key State then shows only its last 4 characters.
- The key is never shown again, never printed in the log, and never written into a control.
- The Google key is sent in a request header, not in the web address.

**Type the key with Designer connected to the Core, not offline.** A key typed offline is saved inside the design file.

Anyone who can download files from the Core's media drive (Core Manager) can read `settings.json`:
- Turn on Core Manager **Access Control**.
- Restrict the key at the provider. On Google, limit it to the Text-to-Speech API and the site's public IP, and set a budget alert. On Azure, use a separate Free F0 Speech resource per site.

Emulate may have no writable media drive (seen with Designer 10.x on 2026-12-03): nothing is saved, Status says so, and keys, voices and the Meetings page last only until Emulate stops. Making messages, Load Voices and calendar checks still work. Test saving on a Core.

A new Core, or a wiped media drive, needs the key typed again.

## Properties

| Property | Choices | Default |
|---|---|---|
| Audio Player | Built-in (embedded 1-track player wired to the **Audio Output** pin), Named Component | Built-in |
| Message Slots | 2 to 50. Lowering it hides the higher slots; their messages are kept. | 50 |
| Max Message Length | 50 to 3000 characters | 1500 (about 200 words) |
| Voice Languages | Language codes for Load Voices, e.g. `en,es` | `en,es` |
| Ducker | None, Mono, Stereo, Multi-channel | None |
| Ducker Channels | 3 to 16 (Multi-channel only) | 4 |
| Meeting Rooms | 0 (off) to 10 | 0 |
| Room Announce | Announce per room (no duck), Announce all (with duck); shown when Meeting Rooms is above 0 | Announce per room |
| Debug Print | Yes / No | No |

## Core requirements and files

- While you MAKE or ANNOUNCE, the Core needs a **gateway, DNS and internet access**, because it calls the service over HTTPS. Meeting alerts need it all the time, to read the calendars.
- Playback, schedules and chimes need none of that.
- Clips are 48 kHz 16-bit mono WAV, about 1 MB per 10 seconds of speech.
- Files in `media/Audio/Announcements/`:

| File | Holds |
|---|---|
| `MsgNN_<hash>.wav` | the messages |
| `messages.json` | the bank: text, voice, speed, chime, length, file name |
| `schedules.json` | schedules and skip dates |
| `settings.json` | voice service, region, chime, the API key, the Microsoft 365 client secret, and the last one-off |
| `meetings.json` | the Meetings page: service, tenant and client IDs, lead time, rooms and their calendars (private iCal links included; no client secret) |
| `voices.json` | each service's Load Voices list |
| `Chime_Ntone_v1.wav` | built-in chimes |
| `OneOff_<hash>.wav` | the last Announce now clip |

- Each `.json` file has a `.bak` copy. The plugin writes the copy first and checks it, so a reboot or a full drive mid-save can't wipe the bank.
- If both copies of `messages.json` are damaged, Status shows a fault and the plugin refuses to save over them. Copy them off the Core before deleting.
- Message WAVs that no slot uses are removed at start-up.

## Repo files

- `Announcer.qplug`: the plugin.
- `tests/`: offline tests. Run them with `py <qsys-kit>/tools/run_test.py tests/Announcer_test.lua tests/Announcer_named_test.lua tests/Announcer_schedule_test.lua tests/Announcer_v13_test.lua tests/Announcer_ducker_test.lua tests/Announcer_ducker_named_test.lua tests/Announcer_layout_test.lua tests/Announcer_levels_test.lua tests/Announcer_hold_core_test.lua tests/Announcer_meetings_test.lua tests/Announcer_meetings_review_test.lua tests/Announcer_folder_test.lua tests/Announcer_meetings_layout_test.lua tests/Announcer_style_test.lua`.
- `docs/adr/`: decisions (write-only key; one output with chime and Announce now; built-in ducker).
- `unitvoice/`, `neural/`, `samples/`, `tools/core_speedtest.lua`: the superseded on-Core voice (0.4 to 0.8), kept for history. 0.8.0.0 is the last version with it (git tag `v0.8.0.0`).
