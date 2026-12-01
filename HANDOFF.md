# Hand-off: Vivo~Announcer (for the Claude session on the Mac)

Read this first. It is the state of the project as of 2026-12-01, written by the Claude session on Pierce's Windows PC.

## What this is

**Vivo~Announcer** is a Q-SYS plugin (`Announcer.qplug`, currently **0.6.0.0**). Someone types a message on a touch panel, presses **Announce**, and the Core speaks it through an Audio Player.

Hard requirements from Pierce (the user):
- It must run **on the Q-SYS Core itself**, with **no internet** and **no server or PC at the client site**.
- It must be **free**: no paid TTS services.
- **One voice** is enough. Announcements are short, **200 words or fewer**, usually 10-40.
- The voice library has to fit in **about 1.5 GB** of Core media storage. Pierce is fine with fewer words if needed.
- It has to sound natural. Earlier word-joining versions were rejected as "so fake".
- **Natural Voice is the only engine** (0.5.0.0, Pierce: "i only want the on core option"). The Piper, Azure, Google, Polly and Word Library engines, the Voice Engine property, the piper-server and the Word Library builder were removed. They are still in the git history before 0.5.0.0.

## How it works: "Natural Voice (On Core)" = hybrid unit selection

This is the same idea Siri used on phones in 2016-17, with a neural voice making the recordings.

### 1. Offline (this Mac)
- `unitvoice/build_unitvoice.py` has **Kokoro** (`af_heart` voice, 24 kHz) read an announcement-style corpus from `unitvoice/corpus.py`. The corpus is about 100 templates with fillers for times, places, events, names, numbers and emergencies.
- Every word is cut out at the quietest point near Kokoro's word timestamps. Each cut-out word (a "unit") is labelled with:
  - its sentence id
  - the previous and next word
  - the punctuation after it
  - whether it starts a phrase
  - the pitch and loudness at its edges
- About 5,000 common words are also recorded mid-list as a fallback, and the letters a-z are recorded for spelling.
- Output:
  - `voice.wav`: one 16-bit mono PCM file
  - `index.json`: v3, `"type":"units"`, with columns `u.s/n/sid/p/ini/prv/nxt/f0s/f0e/es/ee/fb`, plus `words`, `vocab`, and the neighbour indexes `pw` / `wn`

### 2. On the Core (Lua in the plugin)
- **Text clean-up:** `Tokenize` turns numbers, times, ordinals and symbols into words, then `NvTargets` builds the list of target words.
- **Candidates:** `NvCandidates` picks the 14 best units per word by **target cost** (punctuation, phrase start, neighbour words, fallback penalty).
- **Search:** a **Viterbi search** (`NvStep`) adds a **join cost**. The join cost is 0 when two units were spoken next to each other in the corpus; otherwise it is a pitch and loudness mismatch. This makes long natural stretches win.
- **Assembly:** `NvRenderStep` reads each continuous stretch with `io.open`/`seek` and crossfades joins over 8 ms. Where a message pause has no matching pause in the recording, it inserts silence.
- **Work limit:** everything is split across `Timer.CallAfter` steps (`NvStepsPerTick = 2`, `NvRunsPerTick = 6`). The heaviest step measured is about 47k Lua instructions. The Core watchdog failed at about 255k in another plugin, and about 85k is known to be safe.
- The result is saved to `media/Audio/Announce/A_<sha>.wav` (cached) and played on the Audio Player.

## Your job on the Mac

Build the full voice library:

```bash
brew install python@3.12        # Kokoro needs Python 3.10-3.12
cd unitvoice
bash run_mac.sh                 # sets up .venv, downloads Kokoro, speed-tests CPU vs Apple GPU (mps), builds in background
tail -f build.log               # progress; stop with: kill $(cat build.pid)
```

- **Defaults:** `--sentences 3500 --fallback 5000`, output `unitvoice/out/kokoro_heart/{voice.wav,index.json}`. `--max-mb 1450` stops adding audio past about 1.45 GB.
- **Expected time:** the PC managed about 3 MB of audio per minute on 4 CPU processes, so roughly 7-8 h for the full build. The Mac should be faster. `run_mac.sh` prints the measured speed test first.
- **Site sentences:** extra sentences go in a text file, one per line: `bash run_mac.sh --extra my_sentences.txt`.
- **Untested:** `run_mac.sh` and `--device mps` have **never been run on a Mac**. If mps fails, run with `--device cpu --jobs <P-cores/3>`.
- **Expected warnings:** `"unauthenticated requests to the HF Hub"` is harmless.

**After the build:** in Core Manager, go to **Files > Audio**, create the folder `WordLib/kokoro_heart`, and upload `voice.wav` and `index.json` there. In the plugin, press **Rescan Libraries** (Setup page) or redeploy, then **Clear Cache**.

**Do not commit** `unitvoice/out/`, `.venv/` or `build.log`. They are in `.gitignore`, and the voice file is about 1.4 GB.

## Mac build: done (2026-12-01)

The full library is built and published as a GitHub Release, not in the repo (`voice.wav` is too big for git):
**Release `voice-kokoro_heart-2026-12-01`** with `voice.wav`, `index.json` and `SHA256SUMS.txt`.

- Built on an M2 using `mps` (Apple GPU), 2 processes, in **26 min**. The speed test measured 25 s on mps against 27 s on CPU. `run_mac.sh` worked as written.
- Result: 54,360 units, 5,485 words, 0 failed. `voice.wav` is 1013 MB and `index.json` is 3.1 MB.
- Offline test of the plugin's Lua against this library (`Announcer_natural_test.lua` with `NV_ROOT` set): **28/28 passed**. The heaviest timer event was about 51k Lua instructions, and the pure-Lua mock loaded the index in 0.5 s.
- Six test messages. Words spelled out because the library lacks them: "dining", "Honda", "Civic". "Happy birthday to Sarah..." needed no spelling.

**Next (Windows / on a Core):**
1. Download the release assets with `gh release download voice-kokoro_heart-2026-12-01 --repo pcmims14/vivo-announcer`.
2. Upload them to the Core under `Audio/WordLib/kokoro_heart/`, press Rescan Libraries, then Clear Cache.
3. Prove the "Not yet proven" items below.

## Status

**On the home Core (2026-12-01): 0.5.0.0 WORKS.** `voice.wav` and `index.json` are in `Audio/WordLib/kokoro_heart`. The Core loads the index ("54360 units"), builds the speech and plays it, at 24 kHz.
- Pierce's verdict: "works a lot better but could use some serious refinement."
- The first try failed only because the design still had the old Voice Engine = Word Library property. 0.5.0.0 removes that property.

**Windows check of 0.5.0.0 against the real library:** three messages built (4-5 s each) with nothing spelled out, and the heaviest timer event was 47,880 instructions. Listen to `samples/full_1-3.wav`.

**Prototype (600 sentences plus 1,500 fallback words, 183 MB), tested offline with the plugin's real Lua:**
- In-domain messages had **0-5 audible joins** per 8-21 words. The fire drill message had 0 joins.
- Out-of-domain text ("Happy birthday to Sarah...") joins at almost every word, and spells out words it lacks. The full build should help with the larger fallback set and more names.

**Samples** are in `samples/`:
- `natural_N.wav` is what the Core builds.
- `kokoro_reference_N.wav` is Kokoro reading the same text live. That's the target.

**Proven on Pierce's home Core (older versions):**
- The plugin compiles and plays.
- The embedded Audio Player output pin is **`Player Track 1`**, confirmed from a saved design.
- `io.open` + `seek` reads of a 132 MB WAV in `media/Audio/WordLib/...` work.
- The 22.05 kHz Word Library played fine.

**Proven on the Core with 0.5.0.0:** the Natural Voice engine, 24 kHz playback, `rapidjson` decoding the 3.1 MB index, and memory with 54k units.

## Files

| Path | What |
|---|---|
| `Announcer.qplug` | The plugin. Natural Voice (On Core) only |
| `unitvoice/` | `corpus.py`, `build_unitvoice.py`, `run_mac.sh`: the Natural Voice builder |
| `tests/*.lua` | Offline tests. They run with the Vivo qsys-kit `tools/run_test.py` (Lua 5.3 mock of Q-SYS) |
| `samples/` | Listening samples |

**Tests:**
- Run with `py <qsys-kit>/tools/run_test.py tests/Announcer_test.lua tests/Announcer_named_test.lua tests/Announcer_natural_test.lua` (58 + 10 + 20 checks on 2026-12-01). `Announcer_natural_test.lua` uses `TMP` (a writable folder); set `NV_ROOT`/`NV_NAME`/`NV_OUT`/`NV_MESSAGES` to also test against a real built library.
- The Vivo qsys-kit (`qcheck.py`, `run_test.py`) is a separate repo, `Vivo-Technologies/vivo-qsys-agent-kit`, and may not be on the Mac. Without it, run the Python builder and leave Lua testing to the PC.

## Q-SYS rules that matter here

- Q-SYS Lua is 5.3, sandboxed. File access is only under `media/` and `design/`.
- No `local` Timers, sockets or Component handles at the top level; they get garbage-collected.
- Keep every event well under about 85k Lua instructions, and measure with a `debug.sethook` count.
- Source is ASCII only.
- Plugins install to both `%OneDriveCommercial%\QSC\Q-Sys Designer\Plugins\Announcer\` and `OneDrive - Vivo Technologies\Documents\QSC\Q-Sys Designer\Plugins\Announcer\` (Windows Designer; Documents is redirected into OneDrive, and Designer shows a stale copy there if it is missed).

## NEXT JOB: refine the voice quality (from 2026-12-01)

Pierce says it "works a lot better but could use some serious refinement". He hasn't said what sounds wrong yet. **Ask him first** which of these he hears, or have him send a message that sounds bad:
- choppy joins or clicks between words
- pitch jumps from one word to the next
- wrong pauses or rhythm (too fast, too slow, or pauses in odd places)
- words that sound clipped at the start or end
- spelled-out words
- the overall voice

Compare the Core's output (`samples/full_1-3.wav`) with Kokoro reading live (`samples/kokoro_reference_*.wav`). To see what the Core makes for any message without a Core, use the NV_ROOT test in `tests/Announcer_natural_test.lua` (needs the qsys-kit), or port the selection logic to Python.

Constraints that still apply:
- On-Core only.
- Library at most about 1.5 GB.
- Every Lua event well under 85k instructions; today's heaviest is about 48k.
- Builder changes mean a new library: publish it as a new `voice-*` release, never commit it to git.
- Plugin (Lua) changes: bump BuildVersion. Pierce tests on his home Core from the Windows PC.

## Ideas if quality still isn't enough

- Put Pierce's real announcements (or ones typical for each client type) into the corpus with `--extra`. That gives the largest gain.
- Raise the share of the budget spent on corpus sentences rather than fallback words.
- Smarter joins: cut at pitch-period-aligned points or zero crossings instead of quiet frames.

## 0.6.0.0 (2026-12-01, Mac): Natural Voice v2 = phone-level unit selection

- Engine rewritten: units are diphones cut from Kokoro's own per-phoneme durations; unknown words are built sound by sound from `dict.txt` (146k pronunciations from Kokoro's G2P, binary-searched on disk), ending rules and compound splits. Whole recorded words/phrases still play in one piece.
- Splices are mid-phoneme and pitch-cycle aligned. Setup page: Comma pause, Sentence pause, Join smoothing, Pronunciations (`Ruiz = roo ease`).
- Builder: `unitvoice/build_phonevoice.py` (old `build_unitvoice.py` removed; 0.5 libraries are skipped). Corpus 0.2 adds names, food, sports, holidays, transit and ~100 free-standing sentences. Library: 6 files, 1.46 GB, release `voice-kokoro_heart_v2-2026-12-01`.
- Offline: all tests pass (62 + 10 + 96); full library 108/108; heaviest timer callback 47.7k instructions (NvStepsPerTick = 1).
- Distance from Kokoro-live on 8 messages: 0.5 = 28.1, 0.6 = 15.1 (lower is better; some test messages now resemble corpus sentences). Messages with Xochitl/Nakamura/Hendersonville/Murfreesboro: 0.5 spelled 3 words each; 0.6 spelled only "xochitl".
- NOT yet proven on a Core. Next ideas: ADPCM 4:1 storage, PSOLA pitch smoothing + speed control, learned letter-to-sound rules.
