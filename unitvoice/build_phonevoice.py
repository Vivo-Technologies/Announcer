"""Build a Natural Voice v2 library (phone-level unit selection) for the Vivo Announcer plugin (0.6+).

Kokoro reads an announcement-style corpus (corpus.py). Kokoro reports the duration of every phoneme it speaks,
so each recording is cut into phonemes for free. On the Core, a message is turned into phonemes (pronunciation
dictionary made here with Kokoro's own G2P) and a Viterbi search picks DIPHONES - middle of one phoneme to the
middle of the next - that fit and join best. Diphones that sit next to each other in a recording join for free,
so whole words and phrases play in one piece when the corpus has them; any other word, including names the
corpus never had, is assembled sound by sound, and every join lands mid-phoneme where speech is steady.

Output (upload ALL of it to the Core: Audio/WordLib/<name>/):
    voice.vqa    the recordings, 24 kHz, compressed 3.5:1 (VQA1, 4-bit adaptive prediction, ~35 dB SNR; see
                 vqa/vqa_enc.c), decoded to 16-bit by the plugin. --codec pcm writes voice.wav (16-bit PCM) instead
    units.bin    one 23-byte record per phoneme (see REC below)
    di.bin       unit ids (uint32) grouped by diphone; index.json "di" -> [first, count]
    wo.bin       first unit id (uint32) of every corpus occurrence of each word; index.json "wo" -> [first, count]
    dict.txt     "word<TAB>phonemes" sorted bytewise, binary-searched on the Core (never loaded whole)
    index.json   {"v":4, "type":"phones", "rate", "phones":[symbols], "vocab":[words], "di", "wo", ...}

    python build_phonevoice.py --name kokoro_heart_v3 --label "Heart (US, female)" --out out
                               [--sentences 8000] [--carrier-words 12000] [--extra my_sentences.txt]
                               [--dict-words 150000]
                               [--codec vqa|pcm] [--max-mb 1450] [--device mps --jobs 2]

Needs: kokoro (Python 3.10-3.12), torch, numpy, wordfreq, soundfile, and a C compiler (cc) for the VQA encoder.
Version 0.2.0.0  Vivo Technologies
"""
import argparse
import json
import os
import re
import struct
import sys
import time

import numpy as np

__version__ = "0.2.0.0"
RATE = 24000
HOP = 600            # samples per Kokoro duration frame
STRESS = {"ˈ": 2, "ˌ": 1}   # primary / secondary stress marks
PUNCT = set(",.!?;:—…\"()")
# units.bin record: s(u32 sample) len(u16) mid(u16) ph(u8) fl(u8: stress 0-1, pause 2-3, last-in-chunk 4)
#                   wid(u16) wpos(u8) f0(u8 semitones above 50 Hz, 0 unvoiced) db(u8 dBFS+100) spec(8 x i8)
REC = struct.Struct("<IHHBBHBBB8b")
LETTER_NAMES = {
    "a": "ay", "b": "bee", "c": "see", "d": "dee", "e": "ee", "f": "eff", "g": "gee", "h": "aitch", "i": "eye",
    "j": "jay", "k": "kay", "l": "ell", "m": "em", "n": "en", "o": "oh", "p": "pee", "q": "cue", "r": "are",
    "s": "ess", "t": "tee", "u": "you", "v": "vee", "w": "double you", "x": "ex", "y": "why", "z": "zee",
}

# ---------------------------------------------------------------- worker side (Kokoro)
_PIPE = None
_VOICE = "af_heart"


def _init(voice, device):
    global _PIPE, _VOICE
    import warnings
    warnings.filterwarnings("ignore")
    os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")
    import torch
    torch.set_num_threads(max(1, (os.cpu_count() or 4) // 2))
    from kokoro import KPipeline
    _PIPE = KPipeline(lang_code="a", device=device)
    _VOICE = voice


def phones_from_tokens(phonemes, tokens, durs=None):
    """Kokoro tokens over its phoneme string -> [{ph, stress, word, wpos, dur, p}]. Stress marks and spaces
    give their time to the next phone; punctuation becomes a pause phone '_' (p 1 comma, 2 stop)."""
    out = []
    cur = 0
    pend_stress = 0
    pend_dur = 0

    def d(k):
        return int(durs[k + 1]) if durs is not None else 0  # +1: <bos>

    for t in tokens:
        ph = t.phonemes or ""
        if phonemes[cur:cur + len(ph)] != ph:
            return None
        word = (t.text or "").lower().replace("’", "'")
        is_word = bool(re.search(r"[a-z]", word)) and not all(c in PUNCT for c in ph)
        wp = 0
        for k, c in enumerate(ph):
            dk = d(cur + k)
            if c in STRESS:
                pend_stress = STRESS[c]
                pend_dur += dk
            elif c in PUNCT or not is_word:
                if c in " ":
                    pend_dur += dk
                    continue
                if out and out[-1]["ph"] == "_":
                    out[-1]["dur"] += dk + pend_dur
                    out[-1]["p"] = max(out[-1]["p"], 2 if c in ".!?;:" else 1)
                else:
                    out.append({"ph": "_", "stress": 0, "word": "", "wpos": 0, "dur": dk + pend_dur,
                                "p": 2 if c in ".!?;:" else 1})
                pend_dur = 0
            else:
                out.append({"ph": c, "stress": pend_stress, "word": word, "wpos": wp, "dur": dk + pend_dur, "p": 0})
                wp += 1
                pend_stress = 0
                pend_dur = 0
        cur += len(ph)
        if t.whitespace and phonemes[cur:cur + 1] == " ":
            pend_dur += d(cur)
            cur += 1
    if cur < len(phonemes.rstrip()):
        return None
    return out


def speak_job(text):
    """-> [(audio float32, phones with sample spans, {word: phonemes as spoken})] per Kokoro chunk, or None"""
    chunks = []
    try:
        for r in _PIPE(text, voice=_VOICE):
            if r.pred_dur is None:
                return None
            a = r.audio.numpy() if hasattr(r.audio, "numpy") else np.asarray(r.audio, np.float32)
            durs = r.pred_dur.tolist()
            ph = phones_from_tokens(r.phonemes, r.tokens, durs)
            if ph is None or not ph:
                return None
            s = durs[0] * HOP
            for p in ph:
                p["s"] = s
                s += p["dur"] * HOP
                p["e"] = s
            ph.insert(0, {"ph": "_", "stress": 0, "word": "", "wpos": 0, "dur": durs[0], "p": 2, "s": 0,
                          "e": durs[0] * HOP})
            if ph[-1]["ph"] != "_":
                ph.append({"ph": "_", "stress": 0, "word": "", "wpos": 0, "dur": 0, "p": 2, "s": ph[-1]["e"],
                           "e": len(a)})
            else:
                ph[-1]["e"] = len(a)
            prons = {}
            for t in r.tokens:  # first sighting per chunk; the main process counts across the corpus
                w = (t.text or "").lower().replace("’", "'")
                if re.fullmatch(r"[a-z]+('[a-z]+)?", w) and t.phonemes:
                    prons.setdefault(w, t.phonemes)
            chunks.append((a.astype(np.float32), ph, prons))
    except Exception:
        return None
    return chunks


def g2p_job(words):
    out = []
    for w in words:
        try:
            ps, _ = _PIPE.g2p(w)
            ps = ps.strip()
            if ps and not any(c in PUNCT for c in ps):
                out.append((w, ps))
        except Exception:
            pass
    return out


# ---------------------------------------------------------------- analysis (main process)
_MEL = None
_DCT = None


def spec_at(a, c, win=480):
    """8 mel-cepstral coefficients (c1..c8) around sample c, quantised for a byte each"""
    global _MEL, _DCT
    if _MEL is None:
        f = np.linspace(0, RATE / 2, 257)
        mel = 2595 * np.log10(1 + f / 700)
        e = np.linspace(mel[1], mel[-1], 22)
        _MEL = np.stack([np.clip(np.minimum((mel - e[i]) / (e[i + 1] - e[i]), (e[i + 2] - mel) / (e[i + 2] - e[i + 1])),
                                 0, None) for i in range(20)])
        _DCT = np.cos(np.pi / 20 * (np.arange(20)[None, :] + 0.5) * np.arange(1, 9)[:, None]) * np.sqrt(2 / 20)
    seg = a[max(0, c - win // 2):c + win // 2]
    if len(seg) < 64:
        return [0] * 8
    S = np.abs(np.fft.rfft(seg * np.hanning(len(seg)), 512)) ** 2
    cc = _DCT @ np.log(_MEL @ S + 1e-8)
    return [int(v) for v in np.clip(np.round(cc * 4), -127, 127)]


def f0_byte(a, c):
    seg = a[max(0, c - 360):c + 360]
    if len(seg) < 400 or np.sqrt(np.mean(seg ** 2)) < 0.01:
        return 0
    seg = seg - seg.mean()
    ac = np.correlate(seg, seg, "full")[len(seg) - 1:]
    lo, hi = RATE // 400, RATE // 70
    k = lo + int(np.argmax(ac[lo:hi]))
    if ac[k] <= 0.35 * ac[0]:
        return 0
    return int(np.clip(round(12 * np.log2(RATE / k / 50)) + 1, 1, 255))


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
    ap = argparse.ArgumentParser(description="Build a Vivo Announcer Natural Voice v2 (phone-level) library")
    ap.add_argument("--name", required=True)
    ap.add_argument("--label", default=None)
    ap.add_argument("--voice", default="af_heart")
    ap.add_argument("--sentences", type=int, default=8000, help="announcement sentences from corpus.py templates")
    ap.add_argument("--carrier-words", type=int, default=12000,
                    help="common words each recorded in two carrier sentences (0 = none)")
    ap.add_argument("--extra", default=None, help="file of extra sentences (one per line) to always include")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--dict-words", type=int, default=150000, help="most common words given a pronunciation")
    ap.add_argument("--out", default="out")
    ap.add_argument("--jobs", type=int, default=2)
    ap.add_argument("--device", default="cpu", choices=["cpu", "mps", "cuda"])
    ap.add_argument("--max-mb", type=float, default=1450, help="stop adding audio past this size (MB on the Core)")
    ap.add_argument("--codec", default="vqa", choices=["vqa", "pcm"], help="vqa = compressed 3.5:1, pcm = 16-bit WAV")
    a = ap.parse_args(argv)

    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from corpus import build_corpus, interleave, lexical_sentences
    sentences = build_corpus(a.sentences, seed=a.seed, extra_path=a.extra)
    if a.carrier_words > 0:
        known = set(w for x in sentences for w in re.findall(r"[a-z']+", x.lower()))
        sentences = interleave(sentences, lexical_sentences(a.carrier_words, seed=a.seed, skip=known))
    folder = os.path.join(a.out, a.name)
    os.makedirs(folder, exist_ok=True)
    print("Natural Voice v2 %s: %d sentences, %d dictionary words, voice %s, %d processes on %s"
          % (__version__, len(sentences), a.dict_words, a.voice, a.jobs, a.device), flush=True)

    phones = ["_"]
    pid = {"_": 0}
    vocab = []
    vid = {}
    prons = {}
    said = {}          # word -> {phonemes: times Kokoro said it that way}
    import array
    recs = bytearray()                 # packed REC records (units.bin)
    r_ph, r_fl, r_wid, r_wpos = (array.array("H") for _ in range(4))  # what the indexes below need
    if a.codec == "vqa":
        sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "vqa"))
        import subprocess
        from vqa import encoder_path
        audio_file = "voice.vqa"
        vqa_out = open(os.path.join(folder, audio_file), "wb")
        enc = subprocess.Popen([encoder_path(), str(RATE)], stdin=subprocess.PIPE, stdout=vqa_out)
        sink = enc.stdin                  # PCM streams into the encoder while Kokoro speaks
        max_samples = a.max_mb * 1e6 / 288 * 510
    else:
        audio_file = "voice.wav"
        sink = open(os.path.join(folder, audio_file), "wb")
        sink.write(wav_header(0))
        max_samples = a.max_mb * 1e6 / 2
    pos = 0            # samples written
    t0 = time.time()
    failed = 0

    import multiprocessing as mp
    with mp.Pool(a.jobs, initializer=_init, initargs=(a.voice, a.device)) as pool:
        for n, res in enumerate(pool.imap(speak_job, sentences, chunksize=2), 1):
            if not res:
                failed += 1
                continue
            if pos > max_samples:
                break
            for audio, ph, pr in res:
                for w, p in pr.items():
                    cnt = said.setdefault(w, {})
                    cnt[p] = cnt.get(p, 0) + 1
                audio = level(audio)
                for k, p in enumerate(ph):
                    if p["ph"] not in pid:
                        pid[p["ph"]] = len(phones)
                        phones.append(p["ph"])
                    w = p["word"]
                    if w and w not in vid:
                        vocab.append(w)
                        vid[w] = len(vocab)
                    s = int(min(p["s"], len(audio)))
                    e = int(min(max(p["e"], s + 1), len(audio)))
                    ln = min(e - s, 65535)
                    mid = ln // 2
                    c = s + mid
                    fl = p["stress"] | (p["p"] << 2) | (16 if k == len(ph) - 1 else 0)
                    seg = audio[s:s + ln]
                    db = int(np.clip(round(20 * np.log10(np.sqrt(np.mean(seg ** 2)) + 1e-6)) + 100, 0, 255)) \
                        if ln > 0 else 0
                    recs += REC.pack(pos + s, ln, mid, pid[p["ph"]], fl, vid.get(w, 0), min(p["wpos"], 255),
                                     f0_byte(audio, c), db, *spec_at(audio, c))
                    r_ph.append(pid[p["ph"]])
                    r_fl.append(fl)
                    r_wid.append(vid.get(w, 0))
                    r_wpos.append(min(p["wpos"], 255))
                sink.write(to_pcm(audio))
                pos += len(audio)
            if n % 100 == 0:
                el = time.time() - t0
                print("  sentences %d / %d, %.1f h of speech (%.0f%% of the size cap), %d phones, %.0f s"
                      % (n, len(sentences), pos / RATE / 3600, 100 * pos / max_samples, len(r_ph), el), flush=True)

        # pronunciation dictionary: corpus words as Kokoro said them most often, then the most common words,
        # then letter names for spelling
        for w, cnt in said.items():
            prons[w] = max(cnt.items(), key=lambda kv: kv[1])[0]
        from wordfreq import top_n_list
        want = [w for w in top_n_list("en", a.dict_words)
                if re.fullmatch(r"[a-z]+('[a-z]+)?", w) and w not in prons]
        batches = [want[i:i + 500] for i in range(0, len(want), 500)]
        print("  dictionary: %d corpus words, %d more to look up" % (len(prons), len(want)), flush=True)
        for k, part in enumerate(pool.imap_unordered(g2p_job, batches), 1):
            for w, p in part:
                prons.setdefault(w, p)
            if k % 40 == 0:
                print("  dictionary %d / %d batches" % (k, len(batches)), flush=True)
        letters = dict(pool.apply(g2p_job, (list(LETTER_NAMES.values()),)))
        for ch, nm in LETTER_NAMES.items():
            if letters.get(nm):
                prons["#" + ch] = letters[nm]

    if a.codec == "vqa":
        sink.close()
        if enc.wait() != 0:
            raise RuntimeError("vqa_enc failed")
        vqa_out.close()
    else:
        sink.seek(0)
        sink.write(wav_header(pos * 2))
        sink.close()

    with open(os.path.join(folder, "units.bin"), "wb") as f:
        f.write(recs)
    n_units = len(r_ph)
    # diphones: unit j whose next phone j+1 is in the same recording
    di = {}
    for j in range(n_units - 1):
        if not r_fl[j] & 16:
            di.setdefault("%d %d" % (r_ph[j], r_ph[j + 1]), []).append(j + 1)  # 1-based ids
    di_ix = {}
    with open(os.path.join(folder, "di.bin"), "wb") as f:
        n = 0
        for k in sorted(di):
            ids = di[k]
            f.write(struct.pack("<%dI" % len(ids), *ids))
            di_ix[k] = [n, len(ids)]
            n += len(ids)
    # word occurrences: first unit of every word token (wpos 0)
    wo = {}
    for j in range(n_units):
        if r_wid[j] and r_wpos[j] == 0:
            wo.setdefault(r_wid[j], []).append(j + 1)
    wo_ix = []
    with open(os.path.join(folder, "wo.bin"), "wb") as f:
        n = 0
        for w in range(1, len(vocab) + 1):
            ids = wo.get(w, [])
            f.write(struct.pack("<%dI" % len(ids), *ids))
            wo_ix.append([n, len(ids)])
            n += len(ids)
    # dict.txt, bytewise sorted so the Core can binary-search it
    lines = sorted(("%s\t%s\n" % (w, p)).encode("utf-8") for w, p in prons.items())
    with open(os.path.join(folder, "dict.txt"), "wb") as f:
        f.write(b"".join(lines))

    meta = {"v": 4, "type": "phones", "rate": RATE, "bits": 16, "channels": 1, "label": a.label or a.voice,
            "voice": "kokoro " + a.voice, "built": time.strftime("%Y-%m-%d"), "generator": "phonevoice " + __version__,
            "audio": {"codec": "vqa1" if a.codec == "vqa" else "pcm16", "file": audio_file, "samples": pos},
            "rec": REC.size, "units": n_units, "phones": phones, "vocab": vocab, "di": di_ix, "wo": wo_ix,
            "stress": list(STRESS)}
    with open(os.path.join(folder, "index.json"), "w", encoding="utf-8") as jf:
        json.dump(meta, jf, separators=(",", ":"), ensure_ascii=True)
    sz = {f: os.path.getsize(os.path.join(folder, f)) / 1e6 for f in os.listdir(folder)}
    print("Done: %.1f h of speech, %d phones (%d diphone types, %d words, %d pronunciations), %d failed, %s, %.0f s -> %s"
          % (pos / RATE / 3600, n_units, len(di), len(vocab), len(prons), failed,
             ", ".join("%s %.1f MB" % kv for kv in sorted(sz.items())), time.time() - t0, folder), flush=True)


if __name__ == "__main__":
    main()
