# Vivo~Announcer 0.5.0.0

> Working on this project? Read [HANDOFF.md](HANDOFF.md) first.

A Q-SYS plugin for text-to-speech announcements that runs **entirely on the Core**: no internet, no server, no paid service. You type a message, pick a voice and press **Announce**. The Core builds the speech from a natural voice stored in its own media, saves it in `media/Audio/Announce/` and plays it on an Audio Player.

## How it sounds natural

The plugin uses hybrid unit selection over a corpus read by the Kokoro neural voice. For each word, the Core picks the recording that fits its spot and joins best, so most of an announcement plays as long natural stretches.

- **Numbers, times and symbols** are read as words: `10:30am`, `3rd`, `1,250`, `50%`, `&`.
- **Words not in the library** are spelled out letter by letter, and Status names them.
- **Rate** scales the pauses.

## Properties

| Property | Choices | Default |
|---|---|---|
| Audio Player | Built-in (embedded 1-track player wired to the **Audio Output** pin), Named Component | Built-in |
| Max Message Length | 50 to 2000 characters | 500 |
| Cached Messages | 2 to 200 | 50 |
| Debug Print | Yes / No | No |

Every message is cached by voice, rate and text, so a repeated message plays at once.

## Put the voice on the Core

1. Download `voice.wav` and `index.json` from the latest `voice-*` release of this repo, for example with `gh release download voice-kokoro_heart-2026-12-01 --repo pcmims14/vivo-announcer`.
2. In Core Manager, go to **Files > Audio** and create the folder `WordLib/kokoro_heart`. Upload both files into it.
3. Press **Rescan Libraries** (Setup page) or redeploy, then press **Clear Cache**.

Each folder under `WordLib` becomes one Voice.

## Build a voice

Use `unitvoice/build_unitvoice.py`, or `unitvoice/run_mac.sh` on a Mac. See HANDOFF.md for details. To add site-specific sentences, put them one per line in a text file and pass it with `--extra my_sentences.txt`.

## Files

- `Announcer.qplug`: the plugin.
- `unitvoice/`: the voice library builder.
- `tests/`: offline tests. Run them with `py <qsys-kit>\tools\run_test.py tests\Announcer_test.lua tests\Announcer_named_test.lua tests\Announcer_natural_test.lua`.
- `samples/`:
  - `full_N.wav` is the full library as built by the Core's code.
  - `natural_N.wav` is the prototype.
  - `kokoro_reference_N.wav` is Kokoro reading live.
