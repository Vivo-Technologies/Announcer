"""Kokoro reading each evaluation message live: the reference the Core output is compared with."""
import os, sys
os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")
import numpy as np, soundfile as sf
from kokoro import KPipeline
msgs = [l.strip() for l in open(sys.argv[1]) if l.strip()]
out = sys.argv[2]
os.makedirs(out, exist_ok=True)
pipe = KPipeline(lang_code="a")
for k, m in enumerate(msgs, 1):
    a = np.concatenate([np.asarray(r.audio) for r in pipe(m, voice="af_heart")])
    sf.write(os.path.join(out, "kokoro_%d.wav" % k), a, 24000)
print(len(msgs), "references")
