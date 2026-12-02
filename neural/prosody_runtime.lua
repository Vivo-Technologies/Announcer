-- ProsodyNet runtime for Q-SYS Lua 5.3 (goes into Announcer.qplug; kept here so it can be tested alone).
-- Loading and running are both split into small pieces so that no timer event comes near the Core's
-- "Max execution limits exceeded" stop (between 77k and 140k Lua instructions per event, 2026-12-02).
PrBudget = 40000   -- estimated Lua instructions per PrStep call

-- loader: one chunk of prosody.lua compiled per PrLoadStep call
function PrLoadBegin(src)
  local chunks, pos = {}, 1
  while true do
    local a, b = src:find("\n--@@\n", pos, true)
    chunks[#chunks + 1] = src:sub(pos, (a or (#src + 1)) - 1)
    if not a then
      break
    end
    pos = b + 1
  end
  return {chunks = chunks, i = 1, k = {}}
end

-- true when the model is ready (st.model), nil + error, or false when more calls are needed
function PrLoadStep(st)
  local f, err = load(st.chunks[st.i], "=prosody" .. st.i, "t", {table = table})
  if not f then
    return nil, "prosody.lua chunk " .. st.i .. ": " .. tostring(err)
  end
  local ok, v = pcall(f)
  if not ok then
    return nil, "prosody.lua chunk " .. st.i .. ": " .. tostring(v)
  end
  if st.i == 1 then
    st.model = v
  else
    st.k[st.model.kernels[st.i - 1]] = v
  end
  st.chunks[st.i] = nil
  st.i = st.i + 1
  if st.i > #st.model.kernels + 1 then
    st.model.k = st.k
    st.chunks = nil
    return true
  end
  return false
end

local function Copy(b)
  local y = {}
  for i = 1, #b do
    y[i] = b[i]
  end
  return y
end

local function Sig(x)
  if x < -30 then
    return 0
  end
  return 1 / (1 + math.exp(-x))
end

local function Tanh(x)
  if x > 15 then
    return 1
  elseif x < -15 then
    return -1
  end
  local e = math.exp(2 * x)
  return (e - 1) / (e + 1)
end

-- ids: Kokoro token ids (no bos/eos); nlen: number of phoneme characters (Kokoro picks its style by it)
function PrRunBegin(m, ids, nlen)
  local M, n = m.meta, #ids
  local g = math.log(nlen)
  local x0 = {}
  for t = 1, n do
    local v = Copy(m.emb[ids[t]] or m.emb[0])
    v[#v + 1] = g
    x0[t] = v
  end
  return {m = m, n = n, x = x0, stage = 0, t = 1, tap = 0, ops = 0}
end

-- stages: 0 input conv, 1..L dilated convs, L+1 GRU input products, L+2 forward GRU, L+3 backward GRU, L+4 output
-- returns true when job.out[t] = {logdur, pitch x np, voicing logits x np, energy} is ready, else false
function PrStep(job)
  local m, M, n = job.m, job.m.meta, job.n
  local K, L, ch, H = m.k, #M.dil, M.ch, M.gru
  local spent = 0
  while true do
    local s, t = job.stage, job.t
    -- estimated cost of the next piece of work; stop before it would pass the budget
    local est
    if s <= L then
      est = 2 * (s == 0 and M.emb + 1 or ch) * ch + 12 * ch
    elseif s == L + 1 then
      est = 2 * ch * 3 * H + 8 * H
    elseif s <= L + 3 then
      est = 6 * H * H + 40 * H
    else
      est = 4 * H * M.nout + 8 * H
    end
    if spent > 0 and spent + est > PrBudget then
      return false
    end
    if s == 0 or s <= L then
      -- convolution: output t, one tap per pass through this loop
      local taps = s == 0 and 5 or 3
      local d = s == 0 and 1 or M.dil[s]
      local name = s == 0 and "inp" or ("c" .. (s - 1) .. "_")
      if job.tap == 0 then
        job.acc = Copy(s == 0 and m["inp.bias"] or m["convs." .. (s - 1) .. ".bias"])
        job.y = job.y or {}
      end
      local src = t + (job.tap - (taps - 1) // 2) * d
      if src >= 1 and src <= n then
        K[name .. job.tap](job.x[src], job.acc)
        spent = spent + 2 * #job.x[src] * ch + 3 * ch
      end
      job.tap = job.tap + 1
      if job.tap == taps then
        local a, out = job.acc, {}
        if s == 0 then
          for i = 1, ch do
            out[i] = a[i] > 0 and a[i] or 0
          end
        else
          local x = job.x[t]
          for i = 1, ch do
            out[i] = x[i] + (a[i] > 0 and a[i] or 0)
          end
        end
        job.y[t] = out
        spent = spent + 8 * ch
        job.tap = 0
        job.t = t + 1
        if job.t > n then
          job.x, job.y = job.y, nil
          job.stage, job.t = s + 1, 1
        end
      end
    elseif s == L + 1 then
      job.gf = job.gf or {}
      job.gb = job.gb or {}
      if not job.gf[t] then
        local a = Copy(m["gru.bias_ih_l0"])
        K.ihf(job.x[t], a)
        job.gf[t] = a
      else
        local b = Copy(m["gru.bias_ih_l0_reverse"])
        K.ihb(job.x[t], b)
        job.gb[t] = b
        job.t = t + 1
      end
      spent = spent + est
      if job.t > n then
        job.stage, job.t = s + 1, 1
        job.h = {}
        for i = 1, H do
          job.h[i] = 0
        end
        job.hf, job.hb = {}, {}
      end
    elseif s == L + 2 or s == L + 3 then
      local fwd = s == L + 2
      local tt = fwd and t or (n + 1 - t)
      local gi = fwd and job.gf[tt] or job.gb[tt]
      local gh = Copy(fwd and m["gru.bias_hh_l0"] or m["gru.bias_hh_l0_reverse"])
      local h = job.h
      if fwd then K.hhf(h, gh) else K.hhb(h, gh) end
      local nh = {}
      for i = 1, H do
        local r = Sig(gi[i] + gh[i])
        local z = Sig(gi[H + i] + gh[H + i])
        local c = Tanh(gi[2 * H + i] + r * gh[2 * H + i])
        nh[i] = (1 - z) * c + z * h[i]
      end
      job.h = nh
      if fwd then job.hf[tt] = nh else job.hb[tt] = nh end
      spent = spent + 2 * H * 3 * H + 40 * H
      job.t = t + 1
      if job.t > n then
        job.stage, job.t = s + 1, 1
        if fwd then
          job.gf = nil
          local z = {}
          for i = 1, H do
            z[i] = 0
          end
          job.h = z
        else
          job.gb = nil
          job.out = {}
        end
      end
    elseif s == L + 4 then
      local x = Copy(job.hf[t])
      local hb = job.hb[t]
      for i = 1, H do
        x[H + i] = hb[i]
      end
      local o = Copy(m["out.bias"])
      K.out(x, o)
      job.out[t] = o
      spent = spent + 2 * 2 * H * M.nout + 6 * H
      job.t = t + 1
      if job.t > n then
        job.stage = s + 1
        job.x, job.hf, job.hb = nil, nil, nil
        return true
      end
    else
      return true
    end
  end
  return false
end
