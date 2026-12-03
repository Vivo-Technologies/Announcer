# Vivo~Announcer 1.2.1.0

> Working on this project? Read [HANDOFF.md](HANDOFF.md) first.

A Q-SYS plugin that holds a bank of up to **50 announcements**. You type each message once and press **MAKE**. The Core sends the text to a neural voice service on the internet, saves the returned WAV on the Core in `media/Audio/Announcements/`, and plays it once so you can hear it. After that the message is an ordinary WAV and plays with no internet. **DELETE** removes a message and frees its space.

Voice services. Both have a free monthly allowance; check each provider's current terms:

| Service | Free allowance | What you need |
|---|---|---|
| **Azure Speech** (default) | Free F0 tier: 500,000 characters a month of neural voices | An Azure account, then create a Speech resource on the Free F0 tier. You get a **key** and a **region** (e.g. `eastus`). |
| **Google Cloud Text-to-Speech** | A monthly free allowance per voice type | A Google Cloud project with billing turned on and the Text-to-Speech API enabled, plus an API key. |

Fifty messages of 200 words come to about 60,000 characters, well inside either allowance. Re-making messages uses more of it, but only when you press MAKE.

## Upgrading from 1.0

- The Play page buttons were renamed from `PlayMsg` to `PlayButton` and are now momentary. After upgrading, **re-link any UCI buttons and re-wire any control pins** that used the old Play buttons.
- To hold-to-loop from a UCI, set that UCI button's style to **Momentary**. A Trigger-style UCI button sends only a single pulse, so it can play once or stop a loop, but it can't start one.
- A new **Schedule** page sits between Play and Setup.


**Messages**
- The list on the left shows every slot, with tags `(not made)` and `(edited)` where they apply.
- Pick a slot, then give it an optional **Button name**, type the **Message**, and pick a **Voice** and a **Speed**.
- **MAKE** creates the clip and plays it once.
- **PLAY** plays the slot's clip again. **STOP** stops playback and clears any waiting makes.
- **DELETE** removes the slot's clip and text. Press it twice within 4 seconds.
- **Level** sets the player gain.
- The storage line shows how many messages are made and how many MB they use.

**Play**
- One button per made message, labelled with its name. These are what you put on a UCI.
- **Press** a button to play its message once.
- **Hold** it for the Setup page's **Hold to loop** time (default 2 s) to loop the message, with a 1 s gap between repeats. While it loops, the button blinks red and reads **Press to Stop**. Press it again, or press **Stop**, to end the loop. Pressing a different message's button also ends it.
- **Stop** stops playback.
- The buttons have control pins. They are momentary: a pulse plays once, and holding the pin high for the hold time loops.

**Schedule**
- Up to **5 schedules**. Each plays one made message at a time of day.
- **Core time** at the top shows the Core's own clock. Schedules follow it, so check that it's right (Core Manager sets the time zone).
- For each schedule: turn it **ON**, pick the **Message**, type the **Time** (`5pm`, `5:30 PM` and `17:30` all work), and pick a **Repeat**:

| Repeat | Plays | Uses |
|---|---|---|
| Every day | every day | |
| Weekdays (Mon-Fri) | Monday to Friday | |
| Weekends (Sat-Sun) | Saturday and Sunday | |
| Weekly on days | the days you light up, every week | day buttons M T W T F S S |
| Every other week on days | the days you light up, every second week | day buttons, plus a start date in the Dates box (the week it falls in is an "on" week; it fills in today if blank) |
| On dates | each listed date | Dates box, e.g. `12/24/2026, 12/31` (no year means every year) |

- The right-hand box shows the next play, or what's missing (no days picked, a bad time, a message that isn't made).
- If two schedules fall in the same minute, the second waits for the first to finish.
- A scheduled message stops a looping or manually played message. **Stop** cancels any schedules waiting their turn.
- A play missed by more than 90 seconds (the Core was off, or its clock was changed) is skipped, not played late.
- Schedules are saved in `media/Audio/Announcements/schedules.json` and come back after a reboot. Those saved run-time edits take priority over values saved in the design.

**Setup**
- **Voice service**, **API key**, and **Azure region**.
- **Load Voices** fetches the service's full voice list (filtered by the Voice Languages property) and checks the key.
- **Make Changed** makes every message that is new or edited, for example after you switch voice service.
- **Hold to loop**: how many seconds (1 to 6) a Play page button must be held before its message loops.
- **Audio Player Code Name** appears only for the Named Component player.

Setup values typed in Designer are saved with the design. Values changed at run time are also saved in `media/Audio/Announcements/settings.json` and come back after a reboot.

## Properties

| Property | Choices | Default |
|---|---|---|
| Audio Player | Built-in (embedded 1-track player wired to the **Audio Output** pin), Named Component | Built-in |
| Message Slots | 2 to 50 | 50 |
| Max Message Length | 50 to 3000 characters | 1500 (about 200 words) |
| Voice Languages | Language codes for Load Voices, e.g. `en,es` | `en,es` |
| Debug Print | Yes / No | No |

## Core requirements

- While you MAKE messages, the Core needs a **gateway, DNS and internet access**, because it calls the service over HTTPS.
- Playback needs none of that.
- Clips are 48 kHz 16-bit mono WAV, about 1 MB per 10 seconds of speech.
- Each slot's text, voice, speed, length and file name are kept in `media/Audio/Announcements/messages.json`; schedules in `schedules.json`.

## Files

- `Announcer.qplug`: the plugin.
- `tests/`: offline tests. Run them with `py <qsys-kit>/tools/run_test.py tests/Announcer_test.lua tests/Announcer_named_test.lua tests/Announcer_schedule_test.lua`.
- `unitvoice/`, `neural/`, `samples/`, `tools/core_speedtest.lua`: the superseded on-Core voice (0.4 to 0.8), kept for history. 0.8.0.0 is the last version with it (git tag `v0.8.0.0`).
