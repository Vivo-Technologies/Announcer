"""Vivo VQA1 voice codec helpers (see vqa_enc.c for the format).

    from vqa import encode_file, decode_range
    encode_file("voice.raw", "voice.vqa", 24000)    # builds vqa_enc with cc on first use
    pcm = decode_range("voice.vqa", 1000, 5000)     # int16 numpy array of samples [1000, 5000)

decode_range is a plain-Python reference decoder (the same arithmetic as the plugin's Lua), for tests and
quality checks only.   Version 0.1.0.0  Vivo Technologies
"""
import os
import struct
import subprocess

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SF = [1, 7, 21, 45, 84, 138, 211, 304, 421, 562, 731, 928, 1157, 1419, 1715, 2048]
MUL = [0.25, -0.25, 0.85, -0.85, 1.6, -1.6, 2.5, -2.5, 3.5, -3.5, 4.7, -4.7, 6.2, -6.2, 8, -8]
DQ = [[(-1 if m < 0 else 1) * int(np.floor(s * abs(m) + 0.5)) for m in MUL] for s in SF]
HEADER = 24


def encoder_path():
    exe = os.path.join(HERE, "vqa_enc")
    src = os.path.join(HERE, "vqa_enc.c")
    if not os.path.exists(exe) or os.path.getmtime(exe) < os.path.getmtime(src):
        subprocess.check_call(["cc", "-O2", "-o", exe, src, "-lm"])
    return exe


def encode_file(raw_path, out_path, rate):
    with open(raw_path, "rb") as fi, open(out_path, "wb") as fo:
        subprocess.check_call([encoder_path(), str(rate)], stdin=fi, stdout=fo)


def header(path):
    with open(path, "rb") as f:
        h = f.read(HEADER)
    magic, rate, n, fs, fb = struct.unpack("<4sIQHH", h[:20])
    assert magic == b"VQA1", "not a VQA1 file"
    return rate, n, fs, fb


def decode_range(path, s, e):
    rate, n, fs, fb = header(path)
    f0, f1 = s // fs, (e - 1) // fs
    out = []
    with open(path, "rb") as f:
        f.seek(HEADER + f0 * fb)
        data = f.read((f1 - f0 + 1) * fb)
    for fr in range(f1 - f0 + 1):
        b = data[fr * fb:(fr + 1) * fb]
        v = struct.unpack(">8h", b[:16])
        h, w = list(v[:4]), list(v[4:])
        for sl in range((fb - 16) // 8):
            word = struct.unpack(">Q", b[16 + 8 * sl:24 + 8 * sl])[0]
            dq = DQ[word >> 60]
            for k in range(15):
                d = dq[(word >> (56 - 4 * k)) & 15]
                p = (w[0] * h[0] + w[1] * h[1] + w[2] * h[2] + w[3] * h[3]) >> 13
                r = max(-32768, min(32767, p + d))
                delta = d >> 4
                for i in range(4):
                    w[i] += -delta if h[i] < 0 else delta
                h = [h[1], h[2], h[3], r]
                out.append(r)
    a = np.array(out, dtype=np.int16)
    return a[s - f0 * fs:e - f0 * fs]
