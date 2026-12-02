# Hand-off: Vivo~Announcer

## 1.0.0.0 (2026-12-02): message bank made by an internet neural voice. On-Core TTS is finished.

**Decision (Pierce, 2026-12-02, after the Windows pivot notes kept further down):**
- His words: "this tts local to core thing is pointless. it all sounds so bad".
- What he asked for instead: "lets do something free over the internet with a plugin that lets you type up to 50 messages and it will make them on a neural engine and put the audio file on your core with options to select and delete messages to free up space".
- This replaces the Windows session's "Clip Maker on the Mac/PC" plan. No PC tool is needed: **the Core itself** calls the voice service.

**What 1.0 does** (`Announcer.qplug`, same plugin Id, so it upgrades the old one in place):
- Up to 50 slots, set by the `Message Slots` property (2 to 50). Each slot holds a name, text, voice, speed and the WAV file.
- **MAKE**: the Core POSTs the text to the voice service, saves the WAV, and plays it once.
  - **Azure Speech** (default): `https://<region>.tts.speech.microsoft.com/cognitiveservices/v1` with SSML, output `riff-48khz-16bit-mono-pcm`, raw WAV in the reply.
  - **Google Cloud TTS**: `text:synthesize?key=` with LINEAR16 at 48 kHz. The reply is JSON with base64 audio, decoded with `Crypto.Base64Decode`.
- **Where things are saved:**
  - Files go to `media/Audio/Announcements/MsgNN_<hash>.wav`. Every make gets a new name and the old file is deleted.
  - The bank is in `messages.json` and the run-time Setup values are in `settings.json`, both in the same folder.
- **Playback:** the proven 0.5 player path. `root` = `Audio/`, `filename` = `Announcements/<file>`, with Built-in or Named player.
- **Pages:**
  - Messages: ListBox, editor, MAKE / PLAY / STOP / DELETE.
  - Play: one button per slot, legend = name, disabled until made, input pins.
  - Setup: service, key, region, Load Voices (also checks the key), Make Changed.
- **Delete** needs two presses within 4 s.
- **Stop** clears waiting makes, but a request already sent still lands.
- **Errors** say what to fix:
  - 401: check the key.
  - 403: key not allowed for this service or region.
  - 429: free allowance used up.
  - No reply: the Core needs gateway, DNS and internet.

**Proven offline only:**
- `tests/Announcer_test.lua`: 300 checks.
- `tests/Announcer_named_test.lua`: 9 checks.
- QSC's evaluator passes at default, max, Named player, and 2 slots. (On the Mac, run `lua evaluateDesignTime.lua` from the kit's vendor folder with Homebrew Lua; qcheck's lua53.exe can't run there.)

**On Pierce's home Core (2026-12-02, Windows session): 1.0.0.0 WORKS.**
- Setup used: an Azure Speech resource on the Free F0 tier, region `eastus`, made under Pierce's own Azure subscription.
- The first Load Voices failed with "Could not resolve host: eastus.tts.speech.microsoft.com". The Core sat on the Netgear's Q-SYS AV-profile VLAN, which had no route or DNS to the internet.
- Pierce fixed it by giving the Core internet access (suggested: LAN B on a normal internet-connected network with DHCP/DNS, LAN A staying on the AV VLAN). He then reported "that works".
- **Site note for the README / commissioning:** the AV VLAN usually has no internet. Make messages with LAN B patched to an internet port (or the AV VLAN routed), and unplug it afterwards; playback needs no internet.
- The original list below was written before the Core test. Pierce's "that works" was not checked item by item, so confirm with him before marking any one of them done.

**Not yet proven on a Core (written before the test above):**
1. `HttpClient.Upload` returns Azure's **binary** WAV intact. If the saved files are broken or the status says "Reply was not a WAV file", switch the Service to Google, whose reply is base64 text.
2. `io.open(..., "wb")` of a 1-8 MB string into `media/Audio/Announcements/` works, along with `dir.create` of that folder.
3. Runtime `Legend` / `IsDisabled` on the Play buttons, and the `ListBox` style, render on a UCI.
4. Both services' real voice ids. The built-in lists are in `BuiltInVoices`, and Load Voices replaces them with the service's own list.

**Not done (only if Pierce asks):**
- Chime before a message.
- Repeat count and gap.
- Scheduling.
- Slot templates such as "The [Pool] closes at [9:30]".

**Core media space:** the old voice libraries (`media/Audio/WordLib/kokoro_heart*`, 1.4 GB each) and the old cache `media/Audio/Announce/` can be deleted in Core Manager.

---

The Windows session's pivot notes, superseded by 1.0 above, are kept for the record:

- Pierce said "change the plug in to a 'type this message in and generate a professional audio clip that saves to the core' mode".
- The plan was a Kokoro Clip Maker on the Mac or office PC (trim, -16 LUFS, 48 kHz WAV, `clips.json`, upload by hand or through the Core Management API), plus a clip-player plugin.
- That clip maker is still an option if internet services become unacceptable at some sites.

---

(Below: the superseded on-Core TTS work, kept for history.) State as of 2026-12-02 (0.8.0.0), written by the Claude session on Pierce's Mac. The Windows PC session tests on Pierce's home Core.

## What this is

**Vivo~Announcer** is a Q-SYS plugin (`Announcer.qplug`, **0.8.0.0**). Someone types a message on a touch panel, presses **Announce**, and the Core speaks it through an Audio Player.

Hard requirements from Pierce:
- Runs **on the Q-SYS Core itself**: **no internet**, **no server or PC at the client site**.
- **Free**: no paid TTS services.
- **One voice** is enough. Announcements are short: **200 words or fewer**, usually 10-40.
- The voice library must fit in **about 1.5 GB** of Core media storage.
- It has to sound **natural**. Word-joining versions were rejected as "so fake"; 0.5 was "a lot better but could use some serious refinement", "a bit choppy on words with no real good way to adjust it".
- **Natural Voice (on Core) is the only engine.** Cloud/Piper engines were removed in 0.5 (still in git history).

## How it works: Natural Voice v2 = phone-level unit selection

### Offline (Mac): `unitvoice/build_phonevoice.py`
- **Kokoro** (`af_heart`, 24 kHz) reads the corpus (`unitvoice/corpus.py`):
  - ~8,000 announcement sentences from ~115 templates with fillers (times, places, events, names, food, sports, holidays, transit, emergencies) plus ~100 free-standing everyday sentences;
  - ~24,000 **carrier sentences**: ~12,000 common English words (wordfreq order), each recorded twice inside short sentences picked by part of speech (spaCy tag), so every word has natural in-sentence rhythm and pitch. Offensive words are blocked (`BLOCKED_SHA1`, stored as hashes).
  - Both kinds are interleaved so the size cap keeps a balanced mix.
- Kokoro reports every phoneme's duration (`pred_dur`, 600 samples per frame), so each recording is cut into **phonemes** for free. Each phoneme is a 23-byte record in `units.bin`: sample position, length, middle, phone id, stress, pause type, end-of-recording flag, word id + position, pitch (semitones), level, 8 mel-cepstral coefficients.
- `di.bin`: unit ids grouped by **diphone** (phone pair inside one recording). `wo.bin`: first unit of every corpus occurrence of each word. `dict.txt`: ~146k pronunciations (corpus words as Kokoro said them most often, then the 150k most common words through Kokoro's G2P, plus letter names), sorted bytewise.
- **Audio codec VQA1** (`unitvoice/vqa/`): QOA-style adaptive prediction with 4-bit residuals, 510 samples per 288-byte frame (state in each frame header, so decoding can start at any frame). **3.54:1, ~35 dB SNR** on this voice at 24 kHz, decoded to 16-bit. (3-bit residuals reached 4.3:1 but only 29 dB, with hiss in sibilants; pre-emphasis made it worse.) The builder streams PCM into the C encoder (`vqa_enc.c`, built with `cc` on first use) while Kokoro speaks. `--codec pcm` writes an uncompressed `voice.wav` instead.
- Output folder (all six files go to the Core): `voice.vqa`, `units.bin`, `di.bin`, `wo.bin`, `dict.txt`, `index.json` (v4, `"type":"phones"`, `"audio":{"codec":"vqa1","file":"voice.vqa"}`).

### On the Core (Lua in the plugin)
1. **Words** (`NvAddToken`): `Tokenize` turns numbers/times/symbols into words. Each word's pronunciation: site **Pronunciations** box, then `dict.txt` (binary search on disk with `seek`, never loaded), then ending rules (`-s -es -ed -ing -er -ly ...`), then compound split (`lockdown` = `lock` + `down`), else spelled with letter names. Status reports "sounded out" / "spelled out" words.
2. **Search** (`NvCandidates`, `NvStep`): Viterbi over diphones. Candidates: continuations of the previous column (keeps natural stretches), the same word's corpus occurrences, a spread of the diphone list. **Target cost**: stress, same word + position, neighbouring phones, phrase-final match. **Join cost**: 0 if the two diphones are adjacent in a recording, else mel-cepstral distance + pitch (0.25 per semitone) + level at the meeting phone.
3. **Render** (`NvRenderStep`): contiguous diphones play as one stretch (middle of first phone to middle of last); stretches break at pauses, where silence of the set length goes in. VQA1 frames are decoded in Lua (`VqaDecodeFrame`, bit-exact with the reference). Joins are **mid-phoneme**, aligned to the pitch cycle by normalised correlation (`NvSplice`), then crossfaded (Join smoothing ms).
4. The WAV goes to `media/Audio/Announce/A_<hash>.wav` (cache key: voice, rate, text, Setup values) and plays. One line is printed per build: `Speech built in X s (N timer events, Y s of audio)`.
- **Work limit**: every timer event stays well under ~85k Lua instructions (the Core watchdog failed at ~255k in another plugin). Measured on the full library: words <= 14k, search step <= 43k (`NvStepsPerTick = 1`), render <= ~40k (`NvFramesPerTick = 2`, one VQA frame = 19k).

## 0.8: a neural prosody model on the Core (2026-12-02)

**Why:** 0.7 joins 3-5 times a second, and every piece keeps the pitch and pace of the sentence it was recorded in. The message is a patchwork of melodies; that is the "choppy" sound. The seams themselves measured as smooth as Kokoro.

**Why not a neural voice on the Core:** the Core does about 12.6 M multiply-adds/s in Lua, roughly 500 per output sample in real time. Neural vocoders need about 10^5 per sample, so audio generation stays with the recordings. A small network that plans timing and pitch per phoneme costs about 10^5 per phoneme, which fits.

**How 0.8 works:**
1. `neural/gen_prosody.py` runs only Kokoro's text and prosody part (no audio decoder) over 75,150 texts. These are corpus sentences, two-sentence messages, questions and exclamations. It records Kokoro's duration per token and pitch (F0) curve.
2. `neural/train_prosody.py` trains **ProsodyNet**. Input: Kokoro's phoneme tokens plus log length. Layers: an input conv, 5 dilated residual convs and a bidirectional GRU. Output per token: duration, pitch at 4 points, voicing at 4 points, energy. The small model has ch 64, GRU 32, ~95k parameters and 1.36 MB of Lua. On held-out texts, durations are within 6.7% and pitch within 0.80 semitones of Kokoro. The medium model (ch 96) reached 0.71 semitones, but in the full test it was no better and took 70% longer.
3. `neural/export_prosody.py` writes `prosody.lua`. It is generated straight-line Lua with the weights as literals, rounded to at most ~120 shared values per kernel. That keeps every constant in Lua's RK operand range, so each multiply-add is exactly 2 VM instructions. The plugin compiles it one chunk per timer event. Its output matches PyTorch to within 1e-4.
4. On the Core, `NvKAppend` rebuilds Kokoro's exact phoneme string from the dictionary pronunciations, including punctuation and "the" said "thee" before vowels. The plugin now also says it that way. ProsodyNet runs in `PrStep` pieces (~40k instructions each), and `NvApplyProsody` gives every target sound a predicted length and pitch.
5. The target cost adds `NvWDur` x |ln(recorded/predicted length)| and `NvWF0` x |recorded - predicted pitch|.
6. PSOLA (`NvPs*`, source in `neural/psola.lua`) runs per stretch:
   - Pitch marks are tracked from the waveform. Voicing comes from the sound class, because units.bin's pitch byte calls 26% of vowels unvoiced.
   - Each mark moves `Melody correction` % of the way to the predicted pitch (smoothed, at most 4 semitones).
   - Time-scaling gives Rate a real speed control. Pulling sound lengths toward the prediction measured no gain, so `NvTsAmt` = 0.
7. Timer events now use `CallAfter(f, 0)`. That costs 0.03 ms on the Core; 0.001 cost 1.07 ms.

**Results:** 30 messages (`neural/eval_messages.txt`), plugin Lua against Kokoro reading live (`neural/eval_prosody.py`):

| | F0 error (semitones) | melody shape | spectral |
|---|---|---|---|
| 0.7 | 2.72 | 2.62 | 44.0 |
| 0.8, Melody correction 0 (selection only) | 1.95 | 1.85 | 42.7 |
| **0.8, Melody correction 80 (default)** | **1.75** | **1.69** | 44.6 |
| 0.8 with Kokoro's own prosody (ceiling) | 1.12 | 1.10 | 42.7 |

- **Unknown, and needs ears:** the spectral distance rises with PSOLA. That may be faint processing artifacts, or the metric reacting to pitch. This is why Melody correction is a knob. Listening pairs: `samples/v08_*` (kokoro, was07, melody0, melody80).
- **Core estimate (25 M instructions/s):** about 1.1 s per one- or two-sentence message (0.7: ~0.5 s). The heaviest timer event is 45k instructions.

**Not yet proven on a Core:** compiling `prosody.lua` (1.4 MB, one chunk per event), the build time, and how PSOLA sounds.

## Setup page controls
Comma pause ms (200), Sentence pause ms (380), Join smoothing ms (7), Melody correction % (80), Pronunciations (`Ruiz = roo ease`, one per line; phonemes between slashes for experts), Rescan Libraries, Clear Cache. Rate (Announce page) changes the speed of speech and pauses (PSOLA).

## Status

**0.7.0.0 offline (Mac, 2026-12-01), library `kokoro_heart_v3`** (release `voice-kokoro_heart_v3-2026-12-01`):
- Built in 2 h 2 min on an M2 (mps, 2 processes): 32,000 sentences = **28.1 h of speech** (0.6: 8.4 h), 1,087,021 phones, **13,026 words recorded in context** (0.6: 1,010), 145,901 pronunciations, 0 failed. Six files, **1.40 GB** (`voice.vqa` 1370 MB, `units.bin` 25 MB, `di.bin` 4.2 MB, `dict.txt` 3.1 MB, `wo.bin` 1.1 MB, `index.json` 0.3 MB).
- Tests: 62 + 10 + 116 pass; the full library 128/128 (18 messages build, only "Xochitl" spelled). Heaviest timer callback on the full library: 43.9k instructions (search step); words 14k, render 39k, first call 25k. A message takes 130-260 timer events.
- VQA1 decoder in Lua is bit-exact with the reference decoder (`tests/fixtures/vqa_sample.vqa`); one frame = 19k instructions.
- Distance from Kokoro reading live (spectral DTW, lower = closer; this metric also penalises codec noise, so 0.6 is put through the same codec for a fair comparison):
  - 8 **everyday messages outside both corpora** (`unitvoice/out/ab4`): 0.6 = 23.9, **0.7 = 20.7**, better on all 8. Samples: `samples/v07_everyday_*.wav` vs `samples/kokoro_everyday_*.wav`.
  - 10 announcement-style messages (`out/ab3`): 0.5 = 31.9, 0.6 = 18.8, 0.7 = 18.7 - equal, because the 0.6 corpus already covered them.
- Tried and dropped: scoring a word's recordings by neighbouring words before the search (no measurable gain, search step up to 55k).

**Proven on Pierce's home Core:** 0.5.0.0 (word-based engine) works: 24 kHz playback, `io.open` + `seek` on a 1 GB WAV, `rapidjson` on a 3 MB index, 54k units in memory. Embedded Audio Player output pin is `Player Track 1`.

**Not yet proven on a Core (0.6/0.7):** loading `units.bin` (~25 MB string) into Lua memory; `dict.txt` binary search speed; Lua decode speed of VQA1; how long a build takes in real time (number of timer events x the Core's timer granularity - the printed "Speech built in" line answers this).

## Core speed test results (home Core, 2026-12-02, `tools/core_speedtest.lua` 1.0)

Pierce ran 1.0 on his home Core ("Save to Core & Run"). Raw lines:

```
ST env Lua 5.3 load=true sethook=true clock=true pack=true mem=174kB
ST timer CallAfter(0): 0.027 ms per event (200 events)
ST timer CallAfter(0.001): 1.067 ms per event (200 events)
ST compile: 263726 bytes of Lua in 66.0 ms (generation 44.7 ms)
ST kernel event = 76829 Lua instructions (2.00 per MAC)
ST kernel x2: 3.043 ms busy per event, 79.2 ns per MAC, 12.6 M MAC/s busy, 12.4 M MAC/s through timers (duty 98%)
ST table matvec: 64912 instr per event, 2.291 ms busy per event, 179.0 ns per MAC
Max execution limits exceeded
```

**What they show:**
- **Lua speed:** about **25 M Lua instructions/s** (77k in 3.04 ms). Generated straight-line code reaches **12.6 M MAC/s**. A plain table matvec is 2.3x slower.
- **Timer overhead:** `CallAfter(0)` costs about 0.03 ms, so chained events keep 98% duty. `load()` works, and compiles 264 KB of generated Lua in 66 ms.
- **Execution limit:** step 5 ran 20,000 `math.sin` calls (about 140k instructions, about 5-6 ms) in one event, and the Core killed the script with **"Max execution limits exceeded"**.
  - The limit therefore sits between **77k** (ran fine, repeatedly) and **about 140k** instructions per event.
  - It's still unknown whether the limit counts instructions or time. Keep every event at 80k or below.
  - 1.1 chunks the maths step (2,000 calls per event) and the memory fill (5,000 per event); the heaviest event offline is now 77k. The math and memory results still need a 1.1 run on the Core.
- **Neural vocoder: not viable.** 12.6 M MAC/s is about **500 MAC per output sample** at 24 kHz in real time.
  - Even LPCNet-class vocoders need about 10^5 MAC per sample, so the Core would run about 200x slower than real time: minutes for a 5 s announcement. Kokoro is far beyond that.
- **Small prosody network: viable.** A small model that predicts pitch and duration per phoneme costs about 10^5 MAC per phoneme, so a 50-phoneme message is about 0.4 s.
  - That could drive the PSOLA step (plan step 2) with a learned pitch contour instead of a rule.

## Next steps after 0.8
1. **Pierce on the Core:**
   - Install 0.8 and upload `prosody.lua` (from the v3 release) into `WordLib/kokoro_heart_v3`. Rescan, then Clear Cache.
   - Report the "Speech built in" lines, and whether Melody correction 80 or 0 sounds better.
   - Send the worst messages.
2. If PSOLA sounds rough, improve the pitch marks. A rebuilt library could store real pitch marks and a reliable pitch (pyin) per unit. The join cost also uses the unreliable pitch byte.
3. The gap to the ceiling (1.75 vs 1.12) is the model. A bigger model did not help, so the likely gain is in more varied teacher text, or Pierce's real announcements.
4. The refinement plan below is still valid: step 0 is done (`neural/render_eval.sh` + `eval_prosody.py`), and step 2 (PSOLA) is done.

## The refinement plan (agreed with Pierce, 2026-12-02)

**Where it stands:** 0.7.0.0 with `kokoro_heart_v3` is uploaded and running on Pierce's home Core. Pierce: "it is a lot better but still pretty choppy". He asked how to get to the "this sounds actually good" range, and whether the system can build a sentence, judge how natural it sounds and keep processing until it sounds good.

**What Pierce was told:**
- Join smoothing is only the crossfade at a seam.
- The remaining choppiness is pitch, level and timing jumps between pieces, which a crossfade cannot fix.
- Arbitrary text on a Core tops out around unit-selection quality ("Siri 2016"). Neural quality for any sentence needs a live neural model, which can't run on a Core.
- Predictable announcements can reach near-Kokoro quality.

**Still open from the Core test:** the "Speech built in X s" lines, and the 2-3 worst-sounding messages from Pierce. Ask for them if they aren't in the conversation yet. They tell whether the main fault is pitch jumps, timing, or clipped or smeared sounds.

Do these in order. Measure each step with the scores from step 0 and a listening sample, and publish a library or plugin only when it beats the last one.

### 0. Measurement loop (do first, offline on the Mac)
This builds the "build, judge, adjust, repeat" loop Pierce asked for. It runs offline; the Core only gets the result.
- **Test set:** ~300 messages. Mix them as follows:
  - Pierce's real announcements (from step 1)
  - announcement-style template messages
  - everyday sentences outside the corpus
  - names
- **Run the plugin's exact Lua** for each message (the `NV_ROOT` test path), so the scores match the Core bit for bit.
- **Score every output two ways:**
  - **Distance from Kokoro live:** the existing spectral DTW measure.
  - **Predicted naturalness (MOS):** an open speech-quality model, for example UTMOS (`SpeechMOS` / `utmos22_strong`). Check its licence before relying on it.
  - **Also log:** join count, pitch jump at each join (semitones), and level jump at each join (dB).
- **Auto-tune:** search the cost weights to maximise mean MOS without making the DTW distance worse. Weights to tune: join-cost terms (mel-cepstral, pitch per semitone, level), target-cost terms (stress, same word, neighbour phones, phrase-final), candidate counts (`NvK`, `NvGather`) and the crossfade length. Use a grid or random search, then refine.
- **Keep the per-event instruction limit:** recheck the heaviest timer event; it must stay well under 85k.
- **Deliver:** a short table, old weights against new, with mean MOS, DTW and the 10 worst messages; and listening pairs in `samples/`.

### 1. Pierce's real announcements in the corpus (largest gain)
- Ask Pierce for 50-200 announcements his clients actually make, plus the slot values: room and area names, event names, times, staff names, vehicles.
- Expand the templates with the slot values, recording each slot value inside its real sentence. Then rebuild with `--extra` (or as corpus templates).
- Whole matching sentences then play almost untouched, near Kokoro quality. Public-address and train-station systems work this way.
- **Size budget:** the library must stay at about 1.45 GB. Make room by trimming the rarest carrier words, not the announcement sentences.

### 2. Pitch and timing smoothing across joins (PSOLA)
- **Pitch marks:** at build time, store pitch marks (glottal epochs) per unit or per frame region, or compute them cheaply on the Core from the decoded audio.
- **Prosody target:** at render time, build a smooth pitch contour across each phrase. Use a simple declination line through the selected units' own pitch, and pull the pitch at each join toward the average of both sides.
- **TD-PSOLA:** move each stretch's pitch toward the target near the joins, and leave the middles of natural stretches untouched.
- **Speed:** the same machinery gives a real speech-rate control. Rate now only scales the pauses.
- **Instruction budget:** PSOLA in Lua is per-sample work. Plan the budget per timer event, and test the cost on the full library before shipping.
- Score with the loop from step 0. Expect the biggest gain on sentences outside the corpus.

### 3. Smaller items
- **Letter-to-sound:** learned rules for names that aren't in `dict.txt`, so fewer names are sounded out badly.
- **Speed:** if builds feel slow on the Core (see the "Speech built in" lines), cut search work (`NvK`, `NvGather`), or decode more frames per event if the instruction budget allows.

## Files

| Path | What |
|---|---|
| `Announcer.qplug` | The plugin |
| `unitvoice/build_phonevoice.py` | Library builder (Kokoro, phone index, dictionary, VQA1) |
| `unitvoice/corpus.py` | Templates, free-standing sentences, carrier sentences, blocklist |
| `unitvoice/vqa/` | `vqa_enc.c` encoder, `vqa.py` reference decoder |
| `unitvoice/run_mac.sh` | Sets up `.venv`, speed-tests CPU vs Apple GPU, builds in the background |
| `neural/` | Prosody model: `gen_prosody.py` (Kokoro teacher data), `train_prosody.py`, `export_prosody.py` (writes `prosody.lua`), `prosody_runtime.lua` + `psola.lua` (sources of the plugin's code), `oracle.py`, `make_refs.py`, `render_eval.sh` + `eval_prosody.py` (score the plugin against Kokoro), `make_test_fixture.py` |
| `tools/core_speedtest.lua` | Core Lua speed test |
| `tests/` | Offline tests; `nv_tinylib.lua` makes a tiny library (PCM or VQA1, with a Lua copy of the encoder); `fixtures/vqa_sample.vqa`, `fixtures/prosody_tiny*.lua` (tiny network + PyTorch output) |
| `samples/` | Listening samples |

**Tests:** `py <qsys-kit>/tools/run_test.py tests/Announcer_test.lua tests/Announcer_named_test.lua tests/Announcer_natural_test.lua`. Set `NV_ROOT`/`NV_NAME`/`NV_OUT`/`NV_MESSAGES` before `Announcer_natural_test.lua` to also test a real library. The qsys-kit is `Vivo-Technologies/vivo-qsys-agent-kit` (on the Mac at `~/Claude/vivo-qsys-agent-kit`, with a `py` shim; QSC's design-time evaluator needs `lua53.exe`, so run full `qcheck` on Windows).

**Libraries are never committed** (`unitvoice/out/` is ignored). Publish each as a `voice-<name>-<date>` GitHub release with `SHA256SUMS.txt`.

## Q-SYS rules that matter here
- Q-SYS Lua is 5.3, sandboxed. File access only under `media/` and `design/`.
- No `local` Timers, sockets or Component handles at the top level; they get garbage-collected.
- Keep every event well under ~85k Lua instructions; measure with a `debug.sethook` count per timer callback.
- Source is ASCII only (phoneme symbols are written as `utf8.char(...)`).
- Plugins install to both `%OneDriveCommercial%\QSC\Q-Sys Designer\Plugins\Announcer\` and `OneDrive - Vivo Technologies\Documents\QSC\Q-Sys Designer\Plugins\Announcer\` (Documents is redirected into OneDrive; Designer shows a stale copy if one is missed).

## History
- 0.4-0.5: word-level unit selection; 0.5 proven on the Core. Release `voice-kokoro_heart-2026-12-01` (1 GB WAV).
- 0.6: phone-level engine, dictionary, Setup controls. Release `voice-kokoro_heart_v2-2026-12-01` (1.45 GB WAV, 8.4 h of speech). Distance from Kokoro-live on 8 messages: 0.5 = 28.1, 0.6 = 15.1 (lower is better).
- 0.7: VQA1 compression (3.5x the speech in the same space), carrier sentences for ~12k everyday words, fewer timer events per stretch, build timing line.
- 0.8: neural prosody model (ProsodyNet in Lua, distilled from Kokoro), prosody-guided selection, PSOLA melody correction, real Rate control, CallAfter(0). `prosody.lua` added to release `voice-kokoro_heart_v3-2026-12-01`.
