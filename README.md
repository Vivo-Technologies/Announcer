# Vivo~Announcer 1.0.0.0

> Working on this project? Read [HANDOFF.md](HANDOFF.md) first.

A Q-SYS plugin that holds a bank of up to **50 announcements**. You type each message once and press **MAKE**. The Core sends the text to a neural voice service on the internet, saves the returned WAV on the Core in `media/Audio/Announcements/`, and plays it once so you can hear it. After that the message is an ordinary WAV and plays with no internet. **DELETE** removes a message and frees its space.

Voice services. Both have a free monthly allowance; check each provider's current terms:

| Service | Free allowance | What you need |
|---|---|---|
| **Azure Speech** (default) | Free F0 tier: 500,000 characters a month of neural voices | An Azure account, then create a Speech resource on the Free F0 tier. You get a **key** and a **region** (e.g. `eastus`). |
| **Google Cloud Text-to-Speech** | A monthly free allowance per voice type | A Google Cloud project with billing turned on and the Text-to-Speech API enabled, plus an API key. |

Fifty messages of 200 words come to about 60,000 characters, well inside either allowance. Re-making messages uses more of it, but only when you press MAKE.

## Pages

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
- **Stop** stops playback.
- The buttons have control pins, so control logic can fire them.

**Setup**
- **Voice service**, **API key**, and **Azure region**.
- **Load Voices** fetches the service's full voice list (filtered by the Voice Languages property) and checks the key.
- **Make Changed** makes every message that is new or edited, for example after you switch voice service.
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
- Each slot's text, voice, speed, length and file name are kept in `media/Audio/Announcements/messages.json`.

## Files

- `Announcer.qplug`: the plugin.
- `tests/`: offline tests. Run them with `py <qsys-kit>/tools/run_test.py tests/Announcer_test.lua tests/Announcer_named_test.lua`.
- `unitvoice/`, `neural/`, `samples/`, `tools/core_speedtest.lua`: the superseded on-Core voice (0.4 to 0.8), kept for history. 0.8.0.0 is the last version with it (git tag `v0.8.0.0`).
