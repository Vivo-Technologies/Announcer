"""Build a Natural Voice library (hybrid unit selection) for the Vivo Announcer plugin.

Kokoro reads an announcement-style corpus (corpus.py). Every word is cut out at the quietest point near its
timed boundary and labelled with its context (sentence, neighbours, punctuation after it, phrase start) and its
edge pitch / loudness. On the Core, a Viterbi search picks, for each word of a message, the recording that fits
best AND joins best; words that were spoken next to each other join for free, so long natural stretches win.
A fallback set of common words recorded mid-list covers words the corpus does not have.

Output (upload both to the Core: Audio/WordLib/<name>/):
    voice.wav    16-bit mono PCM, every sentence back to back (44-byte header)
    index.json   {"v":3, "type":"units", "rate":24000, "vocab":[...], "words":{word:[unit ids]},
                  "u":{"s","n","sid","p","ini","prv","nxt","f0s","f0e","es","ee","fb"}}  (columns, 1-based ids)

    python build_unitvoice.py --name kokoro_heart --label "Heart (US, female)" --voice af_heart
                              --sentences 3500 --fallback 5000 --out out [--extra my_sentences.txt]

Needs: kokoro (Python 3.10-3.12), torch, numpy, wordfreq. Runs on Windows, Linux or macOS (--device mps uses the
Apple GPU; see run_mac.sh).   Version 0.1.1.0  Vivo Technologies
"""
import argparse
import json
import os
import re
import struct
import sys
import time

import numpy as np

__version__ = "0.1.1.0"
RATE = 24000
LETTER_NAMES = {
    "a": "ay", "b": "bee", "c": "see", "d": "dee", "e": "ee", "f": "eff", "g": "gee", "h": "aitch", "i": "eye",
    "j": "jay", "k": "kay", "l": "ell", "m": "em", "n": "en", "o": "oh", "p": "pee", "q": "cue", "r": "are",
    "s": "ess", "t": "tee", "u": "you", "v": "vee", "w": "double you", "x": "ex", "y": "why", "z": "zee",
}

# ---------------------------------------------------------------- worker side (Kokoro)
_PIPE = None
_VOICE = None


def _init(voice, threads, device="cpu"):
    global _PIPE, _VOICE
    import warnings
    warnings.filterwarnings("ignore")
    if device == "mps":
        os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")  # ops Metal lacks run on the CPU
    import torch
    torch.set_num_threads(threads)
    from kokoro import KPipeline
    _PIPE = KPipeline(lang_code="a", device=device)
    _VOICE = voice


def speak(text):
    """-> float32 audio at 24 kHz, [(word, punct_after, start_s, end_s)]; None if timings are missing"""
    audio = []
    words = []
    offset = 0.0
    for r in _PIPE(text, voice=_VOICE):
        a = r.audio.numpy() if hasattr(r.audio, "numpy") else np.asarray(r.audio, dtype=np.float32)
        prev_ws = " "
        for t in r.tokens:
            st = getattr(t, "start_ts", None)
            en = getattr(t, "end_ts", None)
            txt = (t.text or "").lower()
            if re.fullmatch(r"[a-z']+", txt):
                if st is None or en is None:
                    return None
                if words and prev_ws == "" and (txt.startswith("'") or words[-1][1] == ""):
                    w, p, s0, _ = words[-1]  # contraction pieces ("do" + "n't") -> one word
                    words[-1] = (w + txt, p, s0, offset + en)
                else:
                    words.append((txt, "", offset + st, offset + en))
            elif words and re.search(r"[.!?;:]", txt):
                words[-1] = (words[-1][0], ".", words[-1][2], words[-1][3])
            elif words and "," in txt and words[-1][1] == "":
                words[-1] = (words[-1][0], ",", words[-1][2], words[-1][3])
            prev_ws = t.whitespace
        offset += len(a) / RATE
        audio.append(a)
    if not audio or not words:
        return None
    return np.concatenate(audio).astype(np.float32), words


def _sentence_job(job):
    sid, text = job
    try:
        res = speak(text)
    except Exception as e:  # one bad sentence must not stop the build
        return sid, None, str(e)
    return sid, res, None


def _fallback_job(job):
    """a list of words read as 'Okay, w1, w2, ..., okay.' -> each word cut out by its timing"""
    keys, texts = job
    try:
        res = speak("Okay, " + ", ".join(texts) + ", okay.")
    except Exception as e:
        return keys, None, str(e)
    if res is None:
        return keys, None, "no timings"
    audio, words = res
    spoken = words[1:-1]
    # multi-word texts ("double you") -> join spans until counts line up
    spans = []
    i = 0
    for t in texts:
        n = len(t.split())
        if i + n > len(spoken):
            return keys, None, "count mismatch"
        spans.append((spoken[i][2], spoken[i + n - 1][3]))
        i += n
    if i != len(spoken):
        return keys, None, "count mismatch"
    return keys, (audio, spans), None


# ---------------------------------------------------------------- analysis (main process)
def frame_energy(a, rate=RATE, win=0.005):
    n = max(1, int(rate * win))
    m = len(a) // n
    e = np.sqrt(np.mean(a[:m * n].reshape(m, n) ** 2, axis=1) + 1e-12)
    return e, n


def quiet_point(a, t, rate=RATE, search=0.025):
    """sample index of the quietest 5 ms frame within +-search of time t"""
    e, n = frame_energy(a)
    c = int(t * rate / n)
    r = max(1, int(search * rate / n))
    lo = max(0, c - r)
    hi = min(len(e), c + r + 1)
    if hi <= lo:
        return min(len(a), int(t * rate))
    k = lo + int(np.argmin(e[lo:hi]))
    return k * n + n // 2


def pitch(seg, rate=RATE):
    """rough f0 in Hz by autocorrelation (0 = unvoiced / too quiet)"""
    if len(seg) < int(0.02 * rate):
        return 0
    seg = seg - np.mean(seg)
    if np.sqrt(np.mean(seg ** 2)) < 0.01:
        return 0
    ac = np.correlate(seg, seg, mode="full")[len(seg) - 1:]
    lo = int(rate / 400)
    hi = min(len(ac) - 1, int(rate / 70))
    if hi <= lo:
        return 0
    k = lo + int(np.argmax(ac[lo:hi]))
    if ac[k] < 0.3 * ac[0]:
        return 0
    return int(round(rate / k))


def edge_features(a, s, e, rate=RATE):
    w = int(0.04 * rate)
    head = a[s:min(e, s + w)]
    tail = a[max(s, e - w):e]

    def db(x):
        return int(round(20 * np.log10(np.sqrt(np.mean(x ** 2)) + 1e-6))) if len(x) else -90

    return pitch(head), pitch(tail), db(head), db(tail)


def level(a, rms_dbfs=-20.0, peak_dbfs=-2.0):
    rms = float(np.sqrt(np.mean(a ** 2))) or 1e-6
    g = 10 ** (rms_dbfs / 20) / rms
    pk = float(np.abs(a).max()) * g
    cap = 10 ** (peak_dbfs / 20)
    if pk > cap:
        g *= cap / pk
    return a * g


def to_pcm(a):
    return np.clip(np.round(a * 32767), -32768, 32767).astype("<i2").tobytes()


def wav_header(n_bytes, rate=RATE):
    return struct.pack("<4sI4s4sIHHIIHH4sI", b"RIFF", 36 + n_bytes, b"WAVE", b"fmt ", 16, 1, 1, rate, rate * 2, 2, 16,
                       b"data", n_bytes)


# ---------------------------------------------------------------- main
def main(argv=None):
    ap = argparse.ArgumentParser(description="Build a Vivo Announcer Natural Voice (unit selection) library")
    ap.add_argument("--name", required=True)
    ap.add_argument("--label", default=None)
    ap.add_argument("--voice", default="af_heart")
    ap.add_argument("--sentences", type=int, default=3500)
    ap.add_argument("--fallback", type=int, default=5000, help="common words recorded mid-list for coverage")
    ap.add_argument("--extra", default=None, help="file of extra sentences (one per line) to always include")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--out", default="out")
    ap.add_argument("--jobs", type=int, default=4)
    ap.add_argument("--device", default="cpu", choices=["cpu", "mps", "cuda"],
                    help="mps = Apple GPU (use --jobs 1-2), cuda = NVIDIA GPU")
    ap.add_argument("--max-mb", type=float, default=1450, help="stop adding audio past this size")
    a = ap.parse_args(argv)

    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from corpus import build_corpus
    sentences = build_corpus(a.sentences, seed=a.seed, extra_path=a.extra)
    vocab_set = set(w for s in sentences for w in re.findall(r"[a-z']+", s.lower()))
    fb_words = []
    if a.fallback > 0:
        from wordfreq import top_n_list
        for w in top_n_list("en", a.fallback * 3):
            if len(fb_words) >= a.fallback:
                break
            if re.fullmatch(r"[a-z]+('[a-z]+)?", w) and w not in vocab_set and len(w) > 1:
                fb_words.append(w)
    folder = os.path.join(a.out, a.name)
    os.makedirs(folder, exist_ok=True)
    print("Natural Voice %s: %d sentences, %d fallback words, voice %s, %d processes on %s"
          % (__version__, len(sentences), len(fb_words), a.voice, a.jobs, a.device))
    sys.stdout.flush()

    vocab = []
    vid = {}

    def V(w):
        if w not in vid:
            vocab.append(w)
            vid[w] = len(vocab)
        return vid[w]

    cols = {k: [] for k in ("s", "n", "sid", "p", "ini", "prv", "nxt", "f0s", "f0e", "es", "ee", "fb")}
    words_ix = {}
    data_path = os.path.join(folder, "voice.wav")
    f = open(data_path, "wb")
    f.write(wav_header(0))
    offset = 44
    max_bytes = a.max_mb * 1e6
    t0 = time.time()
    failed = 0

    def add_unit(word, s_byte, n_byte, sid, punct, initial, prv, nxt, feats, fb):
        uid = len(cols["s"]) + 1
        for k, v in zip(("s", "n", "sid", "p", "ini", "prv", "nxt", "f0s", "f0e", "es", "ee", "fb"),
                        (s_byte, n_byte, sid, punct, initial, prv, nxt, feats[0], feats[1], feats[2], feats[3], fb)):
            cols[k].append(int(v))
        words_ix.setdefault(word, []).append(uid)

    import multiprocessing as mp
    threads = max(1, (os.cpu_count() or 4) // a.jobs)
    with mp.Pool(a.jobs, initializer=_init, initargs=(a.voice, threads, a.device)) as pool:
        # 1. corpus sentences
        done = 0
        for sid, res, err in pool.imap(_sentence_job, list(enumerate(sentences, 1)), chunksize=2):
            done += 1
            if res is None:
                failed += 1
                continue
            audio, words = res
            if offset > max_bytes:
                break
            audio = level(audio)
            cuts = []
            for i, (w, p, st, en) in enumerate(words):
                s = quiet_point(audio, st) if i == 0 or words[i - 1][1] else (cuts[-1][1] if cuts else quiet_point(audio, st))
                if i + 1 < len(words) and not p:
                    e = quiet_point(audio, (en + words[i + 1][2]) / 2)
                else:
                    e = min(len(audio), int((en + 0.03) * RATE))  # before a pause: keep the release
                if i == 0 or words[i - 1][1]:
                    s = max(0, min(s, int((st - 0.01) * RATE)))
                if e <= s:
                    e = min(len(audio), s + int(0.05 * RATE))
                cuts.append((s, e))
            pcm = to_pcm(audio)
            f.write(pcm)
            for i, ((w, p, st, en), (s, e)) in enumerate(zip(words, cuts)):
                prv = V(words[i - 1][0]) if i > 0 and not words[i - 1][1] else 0
                nxt = V(words[i + 1][0]) if i + 1 < len(words) and not p else 0
                initial = 1 if i == 0 or words[i - 1][1] else 0
                punct = 2 if p == "." else (1 if p == "," else 0)
                add_unit(w, offset + 2 * s, 2 * (e - s), sid, punct, initial, prv, nxt, edge_features(audio, s, e), 0)
            V(words[-1][0])
            offset += len(pcm)
            if done % 100 == 0:
                el = time.time() - t0
                print("  sentences %d / %d, %.0f MB, %.0f s, ~%.0f s left" % (done, len(sentences), offset / 1e6, el,
                                                                              el / done * (len(sentences) - done)))
                sys.stdout.flush()

        # 2. fallback words (+ letters for spelling), each its own "sentence" so they never chain
        jobs = []
        items = [(w, w) for w in fb_words] + [("#" + k, v) for k, v in LETTER_NAMES.items()]
        for i in range(0, len(items), 12):
            part = items[i:i + 12]
            jobs.append(([k for k, _ in part], [t for _, t in part]))
        sid = len(sentences) + 1
        done = 0
        for keys, res, err in pool.imap(_fallback_job, jobs, chunksize=2):
            done += 1
            if res is None or offset > max_bytes:
                failed += len(keys)
                continue
            audio, spans = res
            audio = level(audio)
            for k, (st, en) in zip(keys, spans):
                s = max(0, int((st - 0.015) * RATE))
                e = min(len(audio), int((en + 0.03) * RATE))
                seg = audio[s:e].copy()
                fade = int(0.004 * RATE)
                if len(seg) > 2 * fade:
                    seg[:fade] *= np.linspace(0, 1, fade)
                    seg[-fade:] *= np.linspace(1, 0, fade)
                pcm = to_pcm(seg)
                f.write(pcm)
                add_unit(k, offset, len(pcm), sid, 0, 1, 0, 0, edge_features(seg, 0, len(seg)), 1)
                offset += len(pcm)
                sid += 1
            if done % 50 == 0:
                print("  fallback batches %d / %d, %.0f MB" % (done, len(jobs), offset / 1e6))
                sys.stdout.flush()

    n_data = offset - 44
    f.seek(0)
    f.write(wav_header(n_data))
    f.close()
    # neighbour indexes: "prev word" -> units of word that followed prev; "word next" -> units of word before next
    pw = {}
    wn = {}
    unit_word = {}
    for w, ids in words_ix.items():
        for u in ids:
            unit_word[u] = w
    for u in range(1, len(cols["s"]) + 1):
        w = unit_word[u]
        if cols["prv"][u - 1]:
            lst = pw.setdefault(vocab[cols["prv"][u - 1] - 1] + " " + w, [])
            if len(lst) < 24:
                lst.append(u)
        if cols["nxt"][u - 1]:
            lst = wn.setdefault(w + " " + vocab[cols["nxt"][u - 1] - 1], [])
            if len(lst) < 24:
                lst.append(u)
    meta = {"v": 3, "type": "units", "pw": pw, "wn": wn, "rate": RATE, "bits": 16, "channels": 1, "label": a.label or a.voice,
            "voice": "kokoro " + a.voice, "built": time.strftime("%Y-%m-%d"), "generator": __version__,
            "vocab": vocab, "words": words_ix, "u": cols}
    with open(os.path.join(folder, "index.json"), "w", encoding="utf-8") as jf:
        json.dump(meta, jf, separators=(",", ":"))
    print("Done: %d units (%d words), %d failed, voice.wav %.1f MB, index.json %.1f MB, %.0f s -> %s"
          % (len(cols["s"]), len(words_ix), failed, offset / 1e6,
             os.path.getsize(os.path.join(folder, "index.json")) / 1e6, time.time() - t0, folder))


if __name__ == "__main__":
    main()
