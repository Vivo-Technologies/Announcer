"""Teacher data for the on-Core prosody model: Kokoro's own durations, pitch (F0) and energy for many texts.
Runs only Kokoro's text and prosody part (no audio decoder), so it is fast.
Output: a pickle of [{"ps": phonemes, "ids": token ids, "dur": frames per token (600 samples),
                       "f0": Hz per 300-sample frame, "n": energy per 300-sample frame}]"""
import argparse, os, pickle, random, sys, time
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "unitvoice"))
os.environ.setdefault("PYTORCH_ENABLE_MPS_FALLBACK", "1")
import torch


def texts(n_ann, seed):
    from corpus import build_corpus, lexical_sentences, GENERAL
    r = random.Random(seed)
    ann = build_corpus(n_ann, seed=seed)
    lex = lexical_sentences(12000, seed=seed)
    gen = list(GENERAL)
    base = ann + lex + gen
    out = list(base)
    # two-sentence messages, like real announcements
    for _ in range(len(base) // 2):
        out.append(r.choice(base) + " " + r.choice(base))
    # questions and exclamations, which the corpus lacks
    qs = ["Is %s?", "Are you ready for %s?", "Have you seen %s?", "Did everyone hear about %s?",
          "Can you believe %s?", "Would you like %s?", "Where is %s?", "Who is in charge of %s?"]
    nouns = [s.rstrip(".!").split(" ", 2)[-1] for s in lex[:6000]]
    for i in range(6000):
        out.append(r.choice(qs) % r.choice(nouns).lower())
    for s in r.sample(base, 3000):
        out.append(s.rstrip(".") + "!")
    r.shuffle(out)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True)
    ap.add_argument("--n-ann", type=int, default=20000)
    ap.add_argument("--seed", type=int, default=11)
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--device", default="cpu")
    a = ap.parse_args()
    from kokoro import KPipeline, KModel
    g2p = KPipeline(lang_code="a", model=False)
    model = KModel().to(a.device).eval()
    pack = g2p.load_voice("af_heart").to(a.device)
    T = texts(a.n_ann, a.seed)
    if a.limit:
        T = T[:a.limit]
    print("texts:", len(T), flush=True)
    data, t0 = [], time.time()
    for i, text in enumerate(T):
        for r in g2p(text):
            ps = r.phonemes
            ids = [model.vocab[p] for p in ps if p in model.vocab]
            if not ids or len(ids) + 2 > 510:
                continue
            x = torch.LongTensor([[0, *ids, 0]]).to(a.device)
            ref_s = pack[len(ps) - 1]
            with torch.no_grad():
                L = torch.full((1,), x.shape[1], dtype=torch.long, device=a.device)
                mask = torch.zeros_like(x, dtype=torch.bool)
                bert = model.bert(x, attention_mask=(~mask).int())
                d_en = model.bert_encoder(bert).transpose(-1, -2)
                s = ref_s[:, 128:]
                d = model.predictor.text_encoder(d_en, s, L, mask)
                h, _ = model.predictor.lstm(d)
                dur = torch.sigmoid(model.predictor.duration_proj(h)).sum(-1)
                pd = torch.round(dur).clamp(min=1).long().squeeze(0)
                idx = torch.repeat_interleave(torch.arange(x.shape[1], device=a.device), pd)
                aln = torch.zeros((x.shape[1], idx.shape[0]), device=a.device)
                aln[idx, torch.arange(idx.shape[0])] = 1
                en = d.transpose(-1, -2) @ aln[None]
                F0, N = model.predictor.F0Ntrain(en, s)
            data.append({"text": text, "ps": ps, "ids": ids, "dur": pd.cpu().numpy().astype("int16"),
                         "durf": dur.squeeze(0).cpu().numpy().astype("float32"),
                         "f0": F0.squeeze(0).cpu().numpy().astype("float32"),
                         "n": N.squeeze(0).cpu().numpy().astype("float32")})
        if i % 2000 == 0:
            print("%d / %d texts, %.0f s" % (i, len(T), time.time() - t0), flush=True)
    with open(a.out, "wb") as f:
        pickle.dump(data, f)
    print("done:", len(data), "chunks", flush=True)


if __name__ == "__main__":
    main()
