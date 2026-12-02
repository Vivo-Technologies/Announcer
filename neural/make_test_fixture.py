"""tests/fixtures/prosody_tiny.lua (+ _expected.lua): a tiny random ProsodyNet and its PyTorch output,
so the offline Lua test can check the plugin's network code number for number."""
import os, sys, json
import numpy as np, torch
sys.path.insert(0, os.path.dirname(__file__))
from train_prosody import ProsodyNet
from export_prosody import export
from huggingface_hub import hf_hub_download
torch.manual_seed(3)
m = ProsodyNet(emb=4, ch=6, gru=3, layers=(1, 2)).eval()
with torch.no_grad():
    for p in m.parameters():
        p.mul_(3)
vocab = json.load(open(hf_hub_download("hexgrad/Kokoro-82M", "config.json")))["vocab"]
root = os.path.join(os.path.dirname(__file__), "..", "tests", "fixtures")
qsd, _ = export(m, vocab, os.path.join(root, "prosody_tiny.lua"))
m.load_state_dict(qsd)
ids = [50, 156, 43, 56, 16, 62, 51, 4]
with torch.no_grad():
    y = m(torch.tensor([ids]), torch.tensor([9]))[0].numpy()
with open(os.path.join(root, "prosody_tiny_expected.lua"), "w") as f:
    f.write("return {ids = {%s}, nlen = 9, out = {\n" % ",".join(map(str, ids)))
    for row in y:
        f.write("{%s},\n" % ",".join("%.9g" % v for v in row))
    f.write("}}\n")
print("ok")
