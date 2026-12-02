"""Train the on-Core prosody model (ProsodyNet) to copy Kokoro's durations, pitch and energy.
Input: Kokoro phoneme tokens. Output per token: duration (frames of 600 samples), pitch at 4 points
(semitones above 50 Hz), voicing at 4 points, energy. Small enough to run in Q-SYS Lua."""
import argparse, math, pickle, random, time
import numpy as np, torch, torch.nn as nn, torch.nn.functional as F

NP = 4  # pitch points per token


def targets(item):
    ids = item["ids"]; n = len(ids)
    dur = item["dur"].astype(np.int64)          # bos, tokens..., eos
    durf = item["durf"][1:n + 1]
    f0 = item["f0"]; en = item["n"]
    cum = np.concatenate([[0], np.cumsum(dur)]) * 2   # F0 frames are half a duration frame
    pts = np.zeros((n, NP), np.float32); vo = np.zeros((n, NP), np.float32); e = np.zeros(n, np.float32)
    for j in range(n):
        a, b = cum[j + 1], cum[j + 2]
        for k in range(NP):
            x = min(len(f0) - 1, int(a + (k + 0.5) / NP * (b - a)))
            hz = float(f0[x])
            if hz > 60:
                pts[j, k] = 12 * math.log2(hz / 50); vo[j, k] = 1
        e[j] = float(np.mean(en[a:max(a + 1, b)]))
    return np.array(ids, np.int64), durf.astype(np.float32), pts, vo, e


class ProsodyNet(nn.Module):
    def __init__(self, vocab=180, emb=48, ch=96, layers=(1, 2, 4, 8, 1), gru=48):
        super().__init__()
        self.emb = nn.Embedding(vocab, emb)
        self.inp = nn.Conv1d(emb + 1, ch, 5, padding=2)
        self.convs = nn.ModuleList(nn.Conv1d(ch, ch, 3, padding=d, dilation=d) for d in layers)
        self.gru = nn.GRU(ch, gru, batch_first=True, bidirectional=True)
        self.out = nn.Linear(2 * gru, 1 + NP + NP + 1)

    def forward(self, ids, nlen):
        x = self.emb(ids)                                       # B T E
        g = torch.log(nlen.float())[:, None, None].expand(-1, x.shape[1], 1)
        x = torch.cat([x, g], -1).transpose(1, 2)               # B E+1 T
        x = F.relu(self.inp(x))
        for c in self.convs:
            x = x + F.relu(c(x))
        x, _ = self.gru(x.transpose(1, 2))
        return self.out(x)                                      # B T 10

    def macs_per_token(self):
        m = self.inp.in_channels * self.inp.out_channels * 5
        m += sum(c.in_channels * c.out_channels * 3 for c in self.convs)
        h = self.gru.hidden_size; i = self.gru.input_size
        m += 2 * 3 * (i + h) * h
        m += self.out.in_features * self.out.out_features
        return m


def batchify(items, dev):
    T = max(len(x[0]) for x in items); B = len(items)
    ids = torch.zeros(B, T, dtype=torch.long); mask = torch.zeros(B, T)
    du = torch.zeros(B, T); pt = torch.zeros(B, T, NP); vo = torch.zeros(B, T, NP); en = torch.zeros(B, T)
    nl = torch.zeros(B)
    for b, (i, d, p, v, e, n) in enumerate(items):
        L = len(i)
        ids[b, :L] = torch.tensor(i); mask[b, :L] = 1; du[b, :L] = torch.tensor(d)
        pt[b, :L] = torch.tensor(p); vo[b, :L] = torch.tensor(v); en[b, :L] = torch.tensor(e); nl[b] = n
    return [t.to(dev) for t in (ids, mask, du, pt, vo, en, nl)]


def losses(model, bt):
    ids, mask, du, pt, vo, en, nl = bt
    y = model(ids, nl)
    ld = (torch.abs(y[..., 0] - torch.log(du + 0.5)) * mask).sum() / mask.sum()
    vm = vo * mask[..., None]
    lp = (torch.abs(y[..., 1:1 + NP] - pt) * vm).sum() / vm.sum()
    lv = (F.binary_cross_entropy_with_logits(y[..., 1 + NP:1 + 2 * NP], vo, reduction="none") * mask[..., None]).sum() / (mask.sum() * NP)
    le = (torch.abs(y[..., -1] - en) * mask).sum() / mask.sum()
    return ld, lp, lv, le, y


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--data", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--ch", type=int, default=96)
    ap.add_argument("--gru", type=int, default=48)
    ap.add_argument("--emb", type=int, default=48)
    ap.add_argument("--layers", default="1,2,4,8,1")
    ap.add_argument("--steps", type=int, default=20000)
    ap.add_argument("--bs", type=int, default=64)
    ap.add_argument("--device", default="mps")
    a = ap.parse_args()
    data = pickle.load(open(a.data, "rb"))
    random.seed(0)
    items = [targets(x) + (len(x["ps"]),) for x in data]
    random.shuffle(items)
    nval = min(2000, len(items) // 20)
    val, tr = items[:nval], items[nval:]
    print("train %d  val %d" % (len(tr), len(val)), flush=True)
    model = ProsodyNet(emb=a.emb, ch=a.ch, gru=a.gru, layers=tuple(int(x) for x in a.layers.split(","))).to(a.device)
    print("params %d, MACs per token %d" % (sum(p.numel() for p in model.parameters()), model.macs_per_token()), flush=True)
    opt = torch.optim.AdamW(model.parameters(), 2e-3, weight_decay=1e-4)
    sched = torch.optim.lr_scheduler.OneCycleLR(opt, 2e-3, total_steps=a.steps, pct_start=0.05)
    tr.sort(key=lambda x: len(x[0]))
    buckets = [tr[i:i + a.bs] for i in range(0, len(tr), a.bs)]
    t0 = time.time()
    for step in range(1, a.steps + 1):
        model.train()
        ld, lp, lv, le, _ = losses(model, batchify(random.choice(buckets), a.device))
        loss = ld + 0.3 * lp + 0.3 * lv + 0.3 * le
        opt.zero_grad(); loss.backward(); nn.utils.clip_grad_norm_(model.parameters(), 1.0); opt.step(); sched.step()
        if step % 1000 == 0 or step == a.steps:
            ev = evaluate(model, val, a.device)
            print("step %d  %.0fs  train d %.3f p %.2f | val dur MAE %.2f fr (%.1f%%)  F0 MAE %.2f st  voicing acc %.3f  total-len err %.1f%%"
                  % (step, time.time() - t0, ld.item(), lp.item(), *ev), flush=True)
    torch.save({"args": vars(a), "state": model.state_dict()}, a.out)


@torch.no_grad()
def evaluate(model, val, dev):
    model.eval()
    dm, dr, pm, va, tl = [], [], [], [], []
    for i in range(0, len(val), 64):
        bt = batchify(val[i:i + 64], dev)
        ids, mask, du, pt, vo, en, nl = bt
        y = model(ids, nl)
        pd = torch.exp(y[..., 0]) - 0.5
        m = mask.bool()
        dm.append(torch.abs(pd - du)[m].mean().item()); dr.append((torch.abs(pd - du)[m].sum() / du[m].sum()).item())
        v = (vo > 0.5) & m[..., None]
        pm.append(torch.abs(y[..., 1:1 + NP] - pt)[v].mean().item())
        va.append(((y[..., 1 + NP:1 + 2 * NP] > 0).float() == vo)[m].float().mean().item())
        tl.append((torch.abs((pd * mask).sum(1) - (du * mask).sum(1)) / (du * mask).sum(1)).mean().item())
    return np.mean(dm), 100 * np.mean(dr), np.mean(pm), np.mean(va), 100 * np.mean(tl)


if __name__ == "__main__":
    main()
