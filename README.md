# Vivo~Announcer 0.8.0.0

> Working on this project? Read [HANDOFF.md](HANDOFF.md) first.

A Q-SYS plugin for text-to-speech announcements that runs **entirely on the Core**: no internet, no server, no paid service. You type a message, pick a voice and press **Announce**. The Core builds the speech from a natural voice stored in its own media, saves it in `media/Audio/Announce/` and plays it on an Audio Player.

## How it sounds natural

Natural Voice v2 is phone-level unit selection over a corpus read by the Kokoro neural voice.

- **Known words and phrases play as recorded.** The library stores every sound (phoneme) Kokoro spoke, and sounds that were spoken next to each other join for free. Whole words and sentences that the corpus has therefore come out in one piece.
- **Any other word is built sound by sound**, from its pronunciation. This includes names the corpus never had. Pronunciations come from a dictionary of about 150,000 words made with Kokoro's own pronouncer, plus rules for endings (`-s`, `-ed`, `-ing`...) and compound words (`lockdown` = `lock` + `down`).
- **Joins land in the middle of a sound**, where speech is steady, and are lined up with the voice's pitch cycle before the crossfade.
- **About 30 hours of speech fit in 1.45 GB.** The recordings are stored compressed (VQA1: 4-bit adaptive prediction at 24 kHz, 3.5:1, about 35 dB signal-to-noise) and decoded to 16-bit on the Core. The space holds announcement sentences plus about 12,000 everyday words, each recorded twice inside short sentences so they keep natural rhythm and pitch.
- **One melody for the whole message (0.8).** A small neural network runs on the Core. It is distilled from Kokoro (`neural/`) and stored as `prosody.lua` in the library folder. It predicts how long each sound lasts and where the pitch goes, the way Kokoro would say the message. The search picks recordings that fit that melody, and PSOLA gently moves each piece's pitch onto it. Pieces from different sentences then sound like one sentence. In tests against Kokoro reading live, the pitch error drops from 2.7 to 1.75 semitones. It adds about 0.6 s of work per message on a Core.
- **Numbers, times and symbols** are read as words: `10:30am`, `3rd`, `1,250`, `50%`, `&`.
- Status names any word that had to be **sounded out** from parts or **spelled out**. Fix those on the Setup page.

## Setup page

| Control | What it does | Default |
|---|---|---|
| Comma pause ms | Silence at a comma | 200 |
| Sentence pause ms | Silence at `.` `!` `?` `;` `:` | 380 |
| Join smoothing ms | Crossfade length at each join (0 = hard cut) | 7 |
| Melody correction | How far PSOLA moves each piece's pitch onto the predicted melody (0 = recordings untouched, but still chosen to fit the melody) | 80 % |
| Pronunciations | One per line: `word = sounds like words`, for example `Ruiz = roo ease` or `Xochitl = so cheat`. Experts can give phonemes between slashes. | empty |
| Rescan Libraries / Clear Cache | Reload voices / delete cached messages | |

**Rate** (Announce page) changes the speed of the speech and of the pauses.

## Properties

| Property | Choices | Default |
|---|---|---|
| Audio Player | Built-in (embedded 1-track player wired to the **Audio Output** pin), Named Component | Built-in |
| Max Message Length | 50 to 2000 characters | 500 |
| Cached Messages | 2 to 200 | 50 |
| Debug Print | Yes / No | No |

Every message is cached by voice, rate, text and Setup values, so a repeated message plays at once.

## Put the voice on the Core

1. Core media space is limited, so first delete any older library folder (`WordLib/kokoro_heart_v2`, `WordLib/kokoro_heart`) in Core Manager.
2. Download every file of the latest `voice-kokoro_heart_v3-*` release of this repo, for example with `gh release download voice-kokoro_heart_v3-2026-12-01 --repo pcmims14/vivo-announcer`.
3. In Core Manager, go to **Files > Audio** and create the folder `WordLib/kokoro_heart_v3`. Upload all six files into it: `voice.vqa`, `units.bin`, `di.bin`, `wo.bin`, `dict.txt` and `index.json`. (`SHA256SUMS.txt` is only for checking the download.)
4. Also upload `prosody.lua` (from the same release) into that folder. It is the neural prosody model. Without it the voice still works, but sounds like 0.7.
5. Press **Rescan Libraries** (Setup page) or redeploy, then press **Clear Cache**.

Each folder under `WordLib` becomes one Voice. 0.6 libraries (`kokoro_heart_v2`, uncompressed `voice.wav`) still work; libraries from 0.5 and earlier (word-based) are skipped.

## Build a voice

Use `unitvoice/build_phonevoice.py`, or `unitvoice/run_mac.sh` on a Mac (about 2 hours on an M2). It needs Python 3.12 with Kokoro, and a C compiler for the VQA encoder (`unitvoice/vqa/`). To add site-specific sentences, put them one per line in a text file and pass it with `--extra my_sentences.txt`. Real announcements for the client give the largest gain, because whole matching sentences then play exactly as Kokoro spoke them.

## Files

- `Announcer.qplug`: the plugin.
- `unitvoice/`: the voice library builder (`build_phonevoice.py`, `corpus.py`, `run_mac.sh`) and the VQA1 codec (`vqa/vqa_enc.c` encoder, `vqa/vqa.py` reference decoder).
- `neural/`: the prosody network (Kokoro teacher data `gen_prosody.py`, `train_prosody.py`, `export_prosody.py` writes `prosody.lua`, `eval_*`/`render_eval.sh` score the plugin against Kokoro).
- `tools/core_speedtest.lua`: measures a Core's Lua speed.
- `tests/`: offline tests (`fixtures/vqa_sample.vqa` checks the plugin's decoder bit for bit against the reference). Run them with `py <qsys-kit>/tools/run_test.py tests/Announcer_test.lua tests/Announcer_named_test.lua tests/Announcer_natural_test.lua`.
- `samples/`: listening samples.
