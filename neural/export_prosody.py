"""Export a trained ProsodyNet to prosody.lua for the Core.

prosody.lua is a series of Lua chunks separated by lines '--@@'. The plugin compiles one chunk per timer event.
Chunk 1 returns the model description (sizes, vocabulary, embedding, biases). Every other chunk returns one
kernel: function(x, y) that adds W * x into y. Kernels are straight-line code with the weights written in as
numbers, rounded to at most ~120 shared values per kernel. That keeps every number in Lua's constant operand
range, so each multiply-add costs exactly 2 Lua instructions (measured on the Core: 79 ns, 12.6 M MAC/s)."""
import argparse, json, sys, os
import numpy as np, torch
sys.path.insert(0, os.path.dirname(__file__))
from train_prosody import ProsodyNet, NP


def kmeans1d(w, k, iters=25):
    w = w.ravel().astype(np.float64)
    if len(np.unique(w)) <= k:
        return np.unique(w)
    c = np.quantile(w, (np.arange(k) + 0.5) / k)
    for _ in range(iters):
        idx = np.abs(w[:, None] - c[None]).argmin(1)
        for j in range(k):
            m = idx == j
            if m.any():
                c[j] = w[m].mean()
    return np.unique(c)


def quantize(W, nout):
    lv = kmeans1d(W, max(16, min(120, 240 - nout)))
    return lv[np.abs(W[..., None] - lv).argmin(-1)]


def fmt(v):
    s = "%.6g" % v
    return s if s != "-0" else "0"


def kernel_src(W):
    """W: out x in. y[i] = y[i] + sum_k x_k * W[i,k] (zero weights skipped)"""
    nout, nin = W.shape
    names = ",".join("x%d" % (k + 1) for k in range(nin))
    lines = ["return function(x, y)", "local %s = table.unpack(x, 1, %d)" % (names, nin)]
    for i in range(nout):
        terms = ["x%d*%s" % (k + 1, fmt(W[i, k])) for k in range(nin) if W[i, k] != 0]
        lines.append("y[%d] = y[%d] + %s" % (i + 1, i + 1, "+".join(terms) if terms else "0"))
    lines.append("end")
    return "\n".join(lines)


def lua_list(a):
    return "{" + ",".join(fmt(v) for v in np.asarray(a).ravel()) + "}"


def export(model, vocab, path):
    sd = {k: v.detach().cpu().numpy().astype(np.float64) for k, v in model.state_dict().items()}
    kernels = []   # (name, W)
    meta = {"np": NP, "emb": model.emb.embedding_dim, "ch": model.inp.out_channels,
            "gru": model.gru.hidden_size, "nout": model.out.out_features,
            "dil": [c.dilation[0] for c in model.convs]}
    qsd = {}
    def addk(name, W):
        Wq = quantize(W, W.shape[0]); kernels.append((name, Wq)); return Wq
    # input conv: weight ch x (emb+1) x 5 -> one kernel per tap
    w = sd["inp.weight"]; qsd["inp.weight"] = np.stack([addk("inp%d" % t, w[:, :, t]) for t in range(5)], -1)
    for l in range(len(model.convs)):
        w = sd["convs.%d.weight" % l]
        qsd["convs.%d.weight" % l] = np.stack([addk("c%d_%d" % (l, t), w[:, :, t]) for t in range(3)], -1)
    for d, suf in (("f", ""), ("b", "_reverse")):
        qsd["gru.weight_ih_l0" + suf] = addk("ih" + d, sd["gru.weight_ih_l0" + suf])
        qsd["gru.weight_hh_l0" + suf] = addk("hh" + d, sd["gru.weight_hh_l0" + suf])
    qsd["out.weight"] = addk("out", sd["out.weight"])
    # embedding values stay full precision (a table lookup, no maths)
    vocab_codes = {str(ord(s)): int(i) for s, i in vocab.items() if len(s) == 1}
    m = ["return {", "meta = %s," % json.dumps(meta).replace('"', "").replace(":", "=").replace("[", "{").replace("]", "}"),
         "vocab = {%s}," % ",".join("[%s]=%d" % (k, v) for k, v in sorted(vocab_codes.items(), key=lambda x: int(x[0]))),
         "kernels = {%s}," % ",".join('"%s"' % n for n, _ in kernels),
         "emb = {"]
    E = sd["emb.weight"]
    for i in range(E.shape[0]):
        m.append("[%d]=%s," % (i, lua_list(E[i])))
    m.append("},")
    for b in ["inp.bias"] + ["convs.%d.bias" % l for l in range(len(model.convs))] + \
             ["gru.bias_ih_l0", "gru.bias_hh_l0", "gru.bias_ih_l0_reverse", "gru.bias_hh_l0_reverse", "out.bias"]:
        m.append('["%s"] = %s,' % (b, lua_list(sd[b])))
    m.append("}")
    chunks = ["\n".join(m)] + [kernel_src(W) for _, W in kernels]
    src = "\n--@@\n".join(chunks) + "\n"
    with open(path, "w") as f:
        f.write(src)
    # the quantised model, for checking accuracy in PyTorch
    for k, v in qsd.items():
        sd[k] = v
    return {k: torch.tensor(v, dtype=torch.float32) for k, v in sd.items()}, len(src)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", required=True)
    ap.add_argument("--out", required=True)
    a = ap.parse_args()
    ck = torch.load(a.ckpt, map_location="cpu")
    ar = ck["args"]
    model = ProsodyNet(emb=ar["emb"], ch=ar["ch"], gru=ar["gru"], layers=tuple(int(x) for x in ar["layers"].split(",")))
    model.load_state_dict(ck["state"])
    from kokoro import KModel
    import json as js
    from huggingface_hub import hf_hub_download
    cfg = js.load(open(hf_hub_download("hexgrad/Kokoro-82M", "config.json")))
    qsd, n = export(model, cfg["vocab"], a.out)
    torch.save({"args": ar, "state": qsd}, a.out + ".quant.pt")
    print("wrote %s (%d bytes)" % (a.out, n))


if __name__ == "__main__":
    main()
