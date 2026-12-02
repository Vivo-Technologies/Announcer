"""Kokoro's own timing and pitch for given texts, aligned to the plugin's token strings, written as a Lua table.
Used to measure the best the prosody model could do (neural/eval: 'oracle' runs)."""
import sys, os, json, difflib, math
sys.path.insert(0, os.path.dirname(__file__))
os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")
import numpy as np, torch
from train_prosody import targets


def teacher(model, g2p, pack, text):
    items = []
    for r in g2p(text):
        ps = r.phonemes
        ids = [model.vocab[p] for p in ps if p in model.vocab]
        x = torch.LongTensor([[0, *ids, 0]])
        ref_s = pack[len(ps) - 1]
        with torch.no_grad():
            L = torch.full((1,), x.shape[1], dtype=torch.long)
            mask = torch.zeros_like(x, dtype=torch.bool)
            d_en = model.bert_encoder(model.bert(x, attention_mask=(~mask).int())).transpose(-1, -2)
            s = ref_s[:, 128:]
            d = model.predictor.text_encoder(d_en, s, L, mask)
            h, _ = model.predictor.lstm(d)
            dur = torch.sigmoid(model.predictor.duration_proj(h)).sum(-1)
            pd = torch.round(dur).clamp(min=1).long().squeeze(0)
            idx = torch.repeat_interleave(torch.arange(x.shape[1]), pd)
            aln = torch.zeros((x.shape[1], idx.shape[0])); aln[idx, torch.arange(idx.shape[0])] = 1
            F0, N = model.predictor.F0Ntrain(d.transpose(-1, -2) @ aln[None], s)
        items.append({"ps": ps, "ids": ids, "dur": pd.numpy(), "durf": dur.squeeze(0).numpy(),
                      "f0": F0.squeeze(0).numpy(), "n": N.squeeze(0).numpy()})
    return items


def main():
    msgs = [l.strip() for l in open(sys.argv[1]) if l.strip()]
    kts = [l.split() for l in open(sys.argv[2]).read().strip().split("\n")][-len(msgs):]
    from kokoro import KPipeline, KModel
    g2p = KPipeline(lang_code="a", model=False)
    model = KModel().eval()
    pack = g2p.load_voice("af_heart")
    out = ["return {"]
    for m, kt in zip(msgs, kts):
        rows, toks = [], []
        for it in teacher(model, g2p, pack, m):
            ids, durf, pts, vo, e = targets(it)
            for j in range(len(ids)):
                rows.append([math.log(durf[j] + 0.5), *pts[j], *((vo[j] * 20 - 10).tolist()), e[j]])
                toks.append(int(ids[j]))
            # Kokoro chunks: a space between them
            rows.append([math.log(0.5 + 1), 0, 0, 0, 0, -10, -10, -10, -10, 0]); toks.append(16)
        rows.pop(); toks.pop()
        mine = [int(x) for x in kt]
        sm = difflib.SequenceMatcher(a=toks, b=mine, autojunk=False)
        aligned = [None] * len(mine)
        for a0, b0, n in sm.get_matching_blocks():
            for k in range(n):
                aligned[b0 + k] = rows[a0 + k]
        for k in range(len(mine)):
            if aligned[k] is None:
                aligned[k] = aligned[k - 1] if k > 0 and aligned[k - 1] else [0.0, 0, 0, 0, 0, -10, -10, -10, -10, 0]
        out.append('["%s"] = {%s},' % (" ".join(kt), ",".join("{" + ",".join("%.5g" % v for v in r) + "}" for r in aligned)))
    out.append("}")
    open(sys.argv[3], "w").write("\n".join(out))
    print("oracle for", len(msgs), "messages")


if __name__ == "__main__":
    main()
