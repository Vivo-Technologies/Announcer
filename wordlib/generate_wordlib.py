"""Build a Word Library for the Vivo~Announcer "Word Library (On Core)" engine.

Runs at the office (needs piper-tts + wordfreq + numpy). Each word is spoken on its own by Piper,
trimmed, levelled, and packed into ONE file the Core can read by byte offset:

    <out>/<name>/words.wav     a normal 16-bit mono WAV: 44-byte header, then every word back to back
    <out>/<name>/index.json    {"v":1, "rate":22050, "voice":..., "label":..., "words": {"the": [offset, bytes], ...}}

Upload both files to the Core: Core Manager > Files > Audio > WordLib > <name>/

    python generate_wordlib.py --model voices/en_US-lessac-medium.onnx --name lessac --words 8000 [--extra site_words.txt]

Words are recorded inside a comma list ("Okay, lobby, closes, okay.") and cut out at the pauses, so they carry
mid-sentence intonation instead of the falling "end of sentence" pitch of a word said on its own. The most common
words also get a sentence-final version (key "word$", said on its own) for the word before a full stop. Common
phrases ("thank you", "please proceed to the nearest exit") are recorded whole; the plugin uses the longest that fits.

Version 0.2.0.0  Vivo Technologies
"""
import argparse
import io
import json
import os
import re
import struct
import sys
import time
import wave

import numpy as np

__version__ = "0.2.0.0"

# letters are stored as "#a".."#z" (spoken letter names) for spelling unknown words
LETTER_NAMES = {
    "a": "ay", "b": "bee", "c": "see", "d": "dee", "e": "ee", "f": "eff", "g": "gee", "h": "aitch", "i": "eye",
    "j": "jay", "k": "kay", "l": "ell", "m": "em", "n": "en", "o": "oh", "p": "pee", "q": "cue", "r": "are",
    "s": "ess", "t": "tee", "u": "you", "v": "vee", "w": "double you", "x": "ex", "y": "why", "z": "zee",
}

# always included, whatever their frequency: numbers, ordinals, times and announcement vocabulary
MUST_HAVE = """
zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen
eighteen nineteen twenty thirty forty fifty sixty seventy eighty ninety hundred thousand million billion point
percent minus oh o'clock noon midnight
first second third fourth fifth sixth seventh eighth ninth tenth eleventh twelfth thirteenth fourteenth fifteenth
sixteenth seventeenth eighteenth nineteenth twentieth thirtieth fortieth fiftieth sixtieth seventieth eightieth
ninetieth hundredth thousandth
monday tuesday wednesday thursday friday saturday sunday today tomorrow tonight morning afternoon evening
january february march april may june july august september october november december
attention please thank you everyone ladies gentlemen welcome announcement reminder notice
lobby room rooms conference meeting meetings building floor floors level elevator elevators stairs stairway exit exits
entrance door doors hall hallway auditorium cafeteria kitchen restroom restrooms parking garage lot office offices
open opens opening close closes closing closed begin begins beginning start starts starting end ends ending
minute minutes hour hours second seconds shortly soon now immediately
evacuate evacuation emergency fire alarm drill shelter lockdown clear all safe safety weather storm tornado
proceed nearest assemble assembly area remain calm staff visitors guests students employees security
front desk reception main north south east west upstairs downstairs left right
"""


# recorded whole (keys are the words joined by single spaces); the plugin matches the longest phrase first
PHRASES = """
attention please
attention everyone
ladies and gentlemen
good morning
good afternoon
good evening
good morning everyone
good afternoon everyone
good evening everyone
thank you
thank you very much
thank you for your patience
thank you for your attention
thank you for your cooperation
thank you for visiting
thank you for coming
please note
please be advised
please proceed to
please proceed to the nearest exit
please make your way to
please make your way to the nearest exit
please remain calm
please stand by
please return to
please report to
please contact
please do not
please use the stairs
do not use the elevators
the nearest exit
the main entrance
the front desk
the conference room
the meeting room
the lobby
the building
this is a test
this is only a test
this is a drill
this is not a drill
at this time
at the moment
as soon as possible
in a few minutes
in five minutes
in ten minutes
in fifteen minutes
in thirty minutes
in one hour
will begin
will begin in
will begin shortly
will start
will start in
will start shortly
will be
will be closing
will be closed
will close
will close in
will close at
will open
will open in
will open at
is now open
is now closed
is now closing
is about to begin
are now open
has been
have been
there is
there are
we are
we will
you are
you will
your attention
for your safety
for your information
due to
in the
of the
to the
on the
at the
for the
from the
and the
is the
it is
the meeting
the meeting will begin
the meeting will start
the event
the session
the presentation
the program
the building will close
the building will close at
the building will close in
the lobby will close
the lobby will close in
will now begin
an emergency
a fire alarm
the fire alarm
all clear
evacuate the building
leave the building
shelter in place
until further notice
for further instructions
as a reminder
just a reminder
a reminder that
is located on
on the first floor
on the second floor
on the third floor
on the fourth floor
on the fifth floor
"""


def phrase_list(extra_path=None):
    out = []
    seen = set()
    lines = PHRASES.strip().splitlines()
    if extra_path:
        with open(extra_path, encoding="utf-8") as f:
            lines += f.read().splitlines()
    for line in lines:
        ph = " ".join(re.findall(r"[a-z']+", line.lower()))
        if " " in ph and ph not in seen:
            seen.add(ph)
            out.append(ph)
    return out


def word_list(n, extra_path=None):
    from wordfreq import top_n_list
    words = []
    seen = set()

    def add(w):
        w = w.strip().lower()
        if re.fullmatch(r"[a-z]+('[a-z]+)?", w) and w not in seen:
            seen.add(w)
            words.append(w)

    for w in MUST_HAVE.split():
        add(w)
    if extra_path:
        with open(extra_path, encoding="utf-8") as f:
            for line in f:
                for w in re.split(r"[\s,]+", line):
                    add(w)
    for w in top_n_list("en", n * 2):
        if len(words) >= n:
            break
        add(w)
    return words


def synth(voice, text):
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        if hasattr(voice, "synthesize_wav"):
            voice.synthesize_wav(text, w)
        else:
            voice.synthesize(text, w)
    buf.seek(0)
    with wave.open(buf, "rb") as r:
        rate = r.getframerate()
        a = np.frombuffer(r.readframes(r.getnframes()), dtype=np.int16)
    return a, rate


def chunk_audio(c):
    a = getattr(c, "audio_int16_array", None)
    if a is None:
        a = np.frombuffer(c.audio_int16_bytes, dtype=np.int16)
    return np.asarray(a, dtype=np.int16).reshape(-1)


def synth_batch(voice, texts):
    """many words in one call: "Attention. Please. Lobby." gives one chunk per word (about 4x faster).
    If the split does not match one-to-one (abbreviations etc.), fall back to one call per word."""
    if hasattr(voice, "synthesize_wav") and len(texts) > 1:
        try:
            chunks = list(voice.synthesize(". ".join(t[:1].upper() + t[1:] for t in texts) + "."))
            if len(chunks) == len(texts):
                rate = voice.config.sample_rate
                return [(chunk_audio(c), rate) for c in chunks]
        except Exception:  # any batching trouble -> slow path
            pass
    return [synth(voice, t) for t in texts]


# worker processes: each loads the voice once, then turns batches of (key, text) into finished clips
_VOICE = None
_OUT_RATE = None


_PACE = 1.0


def _init_worker(model, threads, out_rate=None, pace=1.0):
    """onnxruntime uses every core per run by default, so parallel workers would fight; give each a few"""
    global _VOICE, _OUT_RATE, _PACE
    _OUT_RATE = out_rate
    _PACE = pace
    import onnxruntime
    real = onnxruntime.InferenceSession

    def limited(path, sess_options=None, *args, **kw):
        so = sess_options or onnxruntime.SessionOptions()
        so.intra_op_num_threads = threads
        so.inter_op_num_threads = 1
        return real(path, so, *args, **kw)

    onnxruntime.InferenceSession = limited
    from piper import PiperVoice
    _VOICE = PiperVoice.load(model)


def _clips_for(part):
    """[(key, text, kind)] -> [(key, samples, rate)]. kind "w": word in a comma list (list halved on a bad split,
    then the word alone); "f": sentence-final word, said on its own; "p": phrase in a carrier"""
    words = [(k, t) for k, t, kind in part if kind == "w"]
    out = []
    todo = [words] if words else []
    while todo:
        group = todo.pop(0)
        res = synth_in_list(_VOICE, [t for _, t in group], _PACE)
        if res is not None:
            out += [(k, a, r) for (k, _), (a, r) in zip(group, res)]
        elif len(group) > 1:
            todo += [group[:len(group) // 2], group[len(group) // 2:]]
        else:
            a, r = synth_text(_VOICE, group[0][1] + ".", _PACE)
            out.append((group[0][0], a, r))
    finals = [(k, t) for k, t, kind in part if kind == "f"]
    if finals:
        for (k, _), (a, r) in zip(finals, synth_batch(_VOICE, [t for _, t in finals])):
            out.append((k, a, r))
    for k, t, kind in part:
        if kind == "p":
            res = synth_phrase(_VOICE, t, _PACE)
            if res is not None:
                out.append((k, res[0], res[1]))
    return out


def _work(part):
    out = []
    for key, samples, r in _clips_for(part):
        clip = trim(samples, r)
        if _OUT_RATE and _OUT_RATE != r and len(clip):
            n = int(round(len(clip) * _OUT_RATE / r))
            clip = np.interp(np.linspace(0, len(clip) - 1, n), np.arange(len(clip)), clip)
            r = _OUT_RATE
        out.append((key, r, level(clip).tobytes()))
    return out


def split_on_pauses(a, rate, min_sil=0.09, thr_ratio=0.02):
    """loud stretches separated by >= min_sil of quiet -> list of (start, end) sample indexes"""
    if len(a) == 0:
        return []
    env = np.abs(a.astype(np.int32)).astype(np.float64)
    win = max(1, int(rate * 0.01))
    env = np.convolve(env, np.ones(win) / win, mode="same")
    loud = env > max(env.max() * thr_ratio, 80)
    segs = []
    start = None
    quiet = 0
    need = int(min_sil * rate)
    for i, on in enumerate(loud):
        if on:
            if start is None:
                start = i
            quiet = 0
        elif start is not None:
            quiet += 1
            if quiet > need:
                segs.append((start, i - quiet))
                start = None
                quiet = 0
    if start is not None:
        segs.append((start, len(a)))
    return segs


def synth_text(voice, text, pace):
    """-> int16 array, rate (piper-tts 1.3+ with pace; older versions fall back to synth())"""
    if hasattr(voice, "synthesize_wav"):
        from piper import SynthesisConfig
        chunks = list(voice.synthesize(text, syn_config=SynthesisConfig(length_scale=pace)))
        return np.concatenate([chunk_audio(c) for c in chunks]), voice.config.sample_rate
    return synth(voice, text)


def cut(a, rate, s, e, pad_s=0.012, pad_e=0.03):
    return a[max(0, s - int(rate * pad_s)):min(len(a), e + int(rate * pad_e))]


def synth_in_list(voice, texts, pace):
    """'Okay, w1, w2, ..., okay.' -> one clip per text with list (continuing) intonation, or None if the
    pauses do not split one-to-one (the caller then retries smaller)"""
    a, rate = synth_text(voice, "Okay, " + ", ".join(texts) + ", okay.", pace)
    segs = split_on_pauses(a, rate)
    if len(segs) != len(texts) + 2:
        return None
    return [(cut(a, rate, s, e), rate) for s, e in segs[1:-1]]


def synth_phrase(voice, text, pace):
    """'Okay, <phrase>, okay.' -> the phrase (everything between the first and last loud stretch)"""
    a, rate = synth_text(voice, "Okay, " + text + ", okay.", pace)
    segs = split_on_pauses(a, rate)
    if len(segs) >= 3:
        return cut(a, rate, segs[1][0], segs[-2][1]), rate
    # Piper sometimes runs a comma together; then say the phrase alone with a trailing comma (continuing pitch)
    return synth_text(voice, text + ",", pace)


def trim(a, rate, lead_ms=8, tail_ms=25):
    """cut silence before / after the word (threshold relative to the word's own peak)"""
    if len(a) == 0:
        return a
    x = np.abs(a.astype(np.int32))
    thr = max(int(x.max() * 0.03), 120)
    idx = np.nonzero(x > thr)[0]
    if len(idx) == 0:
        return a[:0]
    s = max(0, idx[0] - rate * lead_ms // 1000)
    e = min(len(a), idx[-1] + rate * tail_ms // 1000)
    out = a[s:e].astype(np.float64)
    fade = min(len(out) // 4, rate * 4 // 1000)  # 4 ms fades so joins never click
    if fade > 0:
        ramp = np.linspace(0, 1, fade)
        out[:fade] *= ramp
        out[-fade:] *= ramp[::-1]
    return out


def level(x, rms_dbfs=-20.0, peak_dbfs=-3.0):
    """same loudness for every word: RMS to rms_dbfs, never above peak_dbfs"""
    if len(x) == 0:
        return x.astype(np.int16)
    rms = float(np.sqrt(np.mean(x * x))) or 1.0
    gain = 32767 * 10 ** (rms_dbfs / 20) / rms
    peak = float(np.abs(x).max()) * gain
    cap = 32767 * 10 ** (peak_dbfs / 20)
    if peak > cap:
        gain *= cap / peak
    return np.clip(np.round(x * gain), -32768, 32767).astype(np.int16)


def wav_header(n_bytes, rate):
    return struct.pack("<4sI4s4sIHHIIHH4sI", b"RIFF", 36 + n_bytes, b"WAVE", b"fmt ", 16, 1, 1, rate, rate * 2, 2, 16,
                       b"data", n_bytes)


def main(argv=None):
    ap = argparse.ArgumentParser(description="Build a Vivo Announcer word library")
    ap.add_argument("--model", required=True, help="Piper voice .onnx (its .onnx.json must sit beside it)")
    ap.add_argument("--name", required=True, help="library folder name on the Core, e.g. lessac")
    ap.add_argument("--label", default=None, help="name shown in the plugin's Voice list")
    ap.add_argument("--words", type=int, default=8000)
    ap.add_argument("--extra", default=None, help="text file of site words (names, rooms) to always include")
    ap.add_argument("--out", default="out")
    ap.add_argument("--rate", type=int, default=None, help="resample words to this rate (e.g. 48000); default = voice rate")
    ap.add_argument("--finals", type=int, default=2000,
                    help="how many of the most common words also get a sentence-final version")
    ap.add_argument("--pace", type=float, default=1.0, help="Piper length_scale: below 1 = faster, e.g. 0.9")
    ap.add_argument("--jobs", type=int, default=max(1, (os.cpu_count() or 2) // 2), help="worker processes")
    a = ap.parse_args(argv)

    words = word_list(a.words, a.extra)
    phrases = phrase_list(a.extra)
    items = ([(w, w, "w") for w in words] + [("#" + k, v, "w") for k, v in LETTER_NAMES.items()]
             + [(w + "$", w, "f") for w in words[:a.finals]] + [(ph, ph, "p") for ph in phrases])
    folder = os.path.join(a.out, a.name)
    os.makedirs(folder, exist_ok=True)
    batches = [items[i:i + 12] for i in range(0, len(items), 12)]
    print("Generating %d entries with %d processes..." % (len(items), a.jobs))
    sys.stdout.flush()

    import multiprocessing as mp
    index = {}
    chunks = []
    offset = 44
    rate = None
    done = 0
    t0 = time.time()
    with mp.Pool(a.jobs, initializer=_init_worker, initargs=(a.model, max(1, (os.cpu_count() or 2) // a.jobs), a.rate, a.pace)) as pool:
        for n, res in enumerate(pool.imap(_work, batches), 1):  # imap keeps the original order
            for key, r, b in res:
                rate = rate or r
                if not b:
                    print("  (silent, skipped) " + key)
                    continue
                index[key] = [offset, len(b)]
                chunks.append(b)
                offset += len(b)
            done += len(batches[n - 1])
            if n % 25 == 0:
                el = time.time() - t0
                print("  %d / %d, %.0f s, ~%.0f s left" % (done, len(items), el, el / done * (len(items) - done)))
                sys.stdout.flush()

    data = b"".join(chunks)
    with open(os.path.join(folder, "words.wav"), "wb") as f:
        f.write(wav_header(len(data), rate))
        f.write(data)
    label = a.label or os.path.basename(a.model).replace(".onnx", "")
    meta = {"v": 2, "pace": a.pace, "rate": rate, "bits": 16, "channels": 1, "voice": os.path.basename(a.model), "label": label,
            "built": time.strftime("%Y-%m-%d"), "generator": __version__, "words": index}
    with open(os.path.join(folder, "index.json"), "w", encoding="utf-8") as f:
        json.dump(meta, f, separators=(",", ":"), sort_keys=True)
    mb = (len(data) + 44) / 1e6
    print("Done: %d entries, %s Hz, words.wav %.1f MB, index.json %.1f KB -> %s"
          % (len(index), rate, mb, os.path.getsize(os.path.join(folder, "index.json")) / 1e3, folder))


if __name__ == "__main__":
    main()
