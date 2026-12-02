"""Compare rendered messages with Kokoro reading them live.
Per message: pitch error in semitones along a DTW alignment (raw, and with each message's mean pitch removed,
which measures the shape of the melody), length ratio, and spectral distance. Lower is better except len ~1."""
import sys, glob, os, numpy as np, librosa, soundfile as sf, warnings
warnings.filterwarnings("ignore")
HOP = 240


def load(p):
    y, sr = sf.read(p, dtype="float32")
    y, _ = librosa.effects.trim(y, top_db=35)
    return y, sr


def analyse(p):
    y, sr = load(p)
    f0, vf, _ = librosa.pyin(y, fmin=100, fmax=500, sr=sr, frame_length=1024, hop_length=HOP)
    mf = librosa.feature.mfcc(y=y, sr=sr, n_mfcc=20, n_fft=1024, hop_length=HOP)[1:]
    n = min(len(f0), mf.shape[1])
    return 12 * np.log2(np.where(vf[:n], f0[:n], np.nan) / 50), mf[:, :n], len(y) / sr


def compare(ref, cand):
    fr, mr, lr = analyse(ref)
    fc, mc, lc = analyse(cand)
    D, wp = librosa.sequence.dtw(X=mr, Y=mc, metric="euclidean")
    a, b = fr[wp[:, 0]], fc[wp[:, 1]]
    ok = ~np.isnan(a) & ~np.isnan(b)
    d = a[ok] - b[ok]
    # rhythm: how unevenly the candidate's local tempo follows Kokoro's (std of log slope over 250 ms windows)
    w = wp[::-1]
    sl = []
    for i in range(0, len(w) - 25, 12):
        dr, dc = w[i + 25, 0] - w[i, 0], w[i + 25, 1] - w[i, 1]
        if dr > 0 and dc > 0:
            sl.append(np.log(dc / dr))
    return (np.sqrt(np.mean(d ** 2)), np.sqrt(np.mean((d - d.mean()) ** 2)), lc / lr, D[-1, -1] / len(wp),
            np.std(sl))


if __name__ == "__main__":
    refdir, sets = sys.argv[1], sys.argv[2:]
    n = len(glob.glob(os.path.join(refdir, "kokoro_*.wav")))
    print("%-14s %8s %8s %6s %6s %6s" % ("set", "F0 rmse", "shape", "len", "spec", "tempo"))
    for s in sets:
        R = np.array([compare(os.path.join(refdir, "kokoro_%d.wav" % k), os.path.join(s, "natural_%d.wav" % k))
                      for k in range(1, n + 1)])
        print("%-14s %8.2f %8.2f %6.2f %6.1f %6.3f" % (os.path.basename(s.rstrip("/")), *R.mean(0)), flush=True)
        np.savetxt(os.path.join(s, "scores.txt"), R, fmt="%.3f")
