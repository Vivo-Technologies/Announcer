-- TD-PSOLA pitch correction for one stretch of recorded speech (goes into Announcer.qplug; kept here for tests).
-- Moves the pitch of a stretch toward the melody the prosody model predicts, so pieces from different sentences
-- meet at the same pitch. Work is split by a sample budget, so no timer event grows large.
NvPsAmt = NvPsAmt or 0.8    -- share of the gap to the predicted pitch that is closed
NvPsMax = NvPsMax or 4      -- most semitones a stretch is moved
NvPsBudget = NvPsBudget or 2500  -- samples scanned for pitch marks per call
NvPsOla = NvPsOla or 2000  -- samples of overlap-add per call (about 20 Lua instructions each)
NvHann = {}
for i = 0, 256 do
  NvHann[i] = 0.5 + 0.5 * math.cos(math.pi * i / 256)  -- half of a Hann window, 1 at the grain centre
end

-- x: samples (numbers, 1..n); rate; phones: {{c = centre sample, v = voiced sound, f0 = recorded pitch byte
-- (0 = not measured), tgt = predicted semitones above 50 Hz or nil, a = time stretch (1 = as recorded)}, ...}
function NvPsBegin(x, n, rate, phones)
  local ps = {x = x, n = n, rate = rate, ph = phones, phase = "marks", M = {}, V = {}, t = 1, q = 1}
  local any = false
  -- sound boundaries half way between centres, in the recording (sb) and in the output (ob)
  local sb, ob = {1}, {1}
  for q, p in ipairs(phones) do
    sb[q + 1] = q < #phones and (p.c + phones[q + 1].c) / 2 or n + 1
    local a = p.a or 1
    ob[q + 1] = ob[q] + (sb[q + 1] - sb[q]) * a
    if math.abs(a - 1) > 0.03 or (p.v and p.tgt and (p.f0 == 0 or math.abs(p.tgt - (p.f0 - 1)) > 0.3)) then
      any = true
    end
  end
  ps.sb, ps.ob, ps.nout = sb, ob, math.max(1, math.floor(ob[#phones + 1]) - 1)
  if not any then
    ps.phase = "done"
    ps.y, ps.nout = x, n
  end
  return ps
end

-- output sample position -> recording position (piecewise linear by sound)
local function PsSrc(ps, t)
  local sb, ob = ps.sb, ps.ob
  local q = ps.mq or 1
  while q < #ob - 1 and t >= ob[q + 1] do
    q = q + 1
  end
  ps.mq = q
  local w = ob[q + 1] - ob[q]
  return sb[q] + (w > 0 and (t - ob[q]) * (sb[q + 1] - sb[q]) / w or 0)
end

local function PsOut(ps, s)  -- recording position -> output position (used once, for the first grain)
  local sb, ob = ps.sb, ps.ob
  for q = 1, #sb - 1 do
    if s < sb[q + 1] then
      return ob[q] + (s - sb[q]) * (ob[q + 1] - ob[q]) / math.max(1, sb[q + 1] - sb[q])
    end
  end
  return ob[#ob]
end

-- phone covering sample t (boundaries half way between centres)
local function PsPhone(ps, t)
  local ph, q = ps.ph, ps.q
  while q < #ph and t > (ph[q].c + ph[q + 1].c) / 2 do
    q = q + 1
  end
  ps.q = q
  return ph[q]
end

function NvPsStep(ps)
  local x, n = ps.x, ps.n
  if ps.phase == "marks" then
    -- pitch marks: voiced = the largest sample about one period after the last mark (the period is tracked from
    -- the marks themselves; the recorded or predicted pitch only starts it); unvoiced = every 5 ms
    local M, V = ps.M, ps.V
    local stop = math.min(n, ps.t + NvPsBudget)
    local t = ps.t
    while t <= stop do
      local p = PsPhone(ps, t)
      local last = M[#M]
      local st = p.v and (p.f0 > 0 and p.f0 - 1 or p.tgt)
      if st then
        local P0 = ps.rate / (50 * 2 ^ (st / 12))
        local a, b
        if last and V[#V] then
          local nm = #M
          if nm >= 2 and V[nm - 1] then
            local pl = M[nm] - M[nm - 1]
            if pl > 0.6 * P0 and pl < 1.6 * P0 then
              P0 = pl  -- follow the measured period
            end
          end
          a, b = last + math.floor(0.8 * P0), last + math.floor(1.2 * P0)
        else
          a, b = t, t + math.floor(P0)
        end
        if b > n then
          break
        end
        local best, bi = -math.huge, a
        for i = a, b do
          local v = x[i]
          if v > best then
            best, bi = v, i
          end
        end
        M[#M + 1], V[#V + 1] = bi, true
        t = bi + 1
      else
        local m = (last or 0) + math.floor(0.005 * ps.rate)
        if m > n then
          break
        end
        M[#M + 1], V[#V + 1] = m, false
        t = m + 1
      end
    end
    ps.t = t
    if t > stop and t <= n then
      return false
    end
    ps.phase = "shift"
    return false
  elseif ps.phase == "shift" then
    -- per mark: local period, and the pitch change toward the target melody (raw, smoothed in the next phase)
    local M, V = ps.M, ps.V
    local nm = #M
    if ps.j == nil then
      ps.j, ps.P, ps.raw, ps.B = 1, {}, {}, {}
      ps.q = 1
    end
    local P, raw = ps.P, ps.raw
    local stop = math.min(nm, ps.j + 199)
    for j = ps.j, stop do
      local pj
      if V[j] and j > 1 and V[j - 1] then
        pj = M[j] - M[j - 1]
        if j < nm and V[j + 1] then
          pj = (M[j + 1] - M[j - 1]) / 2
        end
      elseif V[j] and j < nm and V[j + 1] then
        pj = M[j + 1] - M[j]
      else
        pj = math.floor(0.005 * ps.rate)
      end
      P[j] = pj
      local sh = 0
      if V[j] then
        local p = PsPhone(ps, M[j])
        if p.tgt then
          sh = p.tgt - 12 * math.log(ps.rate / pj / 50, 2)
          sh = sh > NvPsMax and NvPsMax or (sh < -NvPsMax and -NvPsMax or sh)
        end
      end
      raw[j] = sh
    end
    ps.j = stop + 1
    if ps.j > nm then
      ps.phase, ps.j = "smooth", 1
    end
    return false
  elseif ps.phase == "smooth" then
    local V, raw, B = ps.V, ps.raw, ps.B
    local nm = #ps.M
    local stop = math.min(nm, ps.j + 299)
    for j = ps.j, stop do
      if V[j] then
        local s, c = 0, 0
        for k = math.max(1, j - 3), math.min(nm, j + 3) do
          if V[k] then
            s, c = s + raw[k], c + 1
          end
        end
        B[j] = 2 ^ (NvPsAmt * s / c / 12)
      else
        B[j] = 1
      end
    end
    ps.j = stop + 1
    if ps.j > nm then
      ps.raw = nil
      ps.y = {}
      ps.to = math.max(1, math.floor(PsOut(ps, ps.M[1] or 1) + 0.5))
      ps.j = 1
      ps.first = true
      ps.phase = "ola"
    end
    return false
  elseif ps.phase == "ola" then
    -- overlap-add: grains of two periods around source marks, placed at the new spacing; the source mark for
    -- each output position comes through the time map, so sounds also take their new lengths
    local M, P, B, y, H = ps.M, ps.P, ps.B, ps.y, NvHann
    local nm, nout = #M, ps.nout
    if nm == 0 then
      ps.y, ps.nout = x, n
      ps.phase = "done"
      return true
    end
    local done = 0
    while done < NvPsOla do
      local to, j = ps.to, ps.j
      local ts = PsSrc(ps, to)
      while j < nm and math.abs(M[j + 1] - ts) < math.abs(M[j] - ts) do
        j = j + 1
      end
      ps.j = j
      local pj = P[j]
      local half = math.floor(pj)
      local g = 1 / B[j]
      local m = M[j]
      local sc = 256 / pj
      local lastGrain = to + pj / B[j] > nout
      local lo = math.max(-half, 1 - to, 1 - m)
      local hi = math.min(half, nout - to, n - m)
      if ps.first then
        local k = (m + lo - 1) / math.max(1, to + lo - 1)
        for i = 1, to - 1 + lo do
          y[i] = x[math.floor((i - 1) * k) + 1]  -- before the first grain: as recorded
        end
        for d = lo, -1 do
          y[to + d] = x[m + d]
        end
        ps.first = false
      else
        for d = lo, -1 do
          local i = to + d
          y[i] = (y[i] or 0) + x[m + d] * H[(-d * sc) // 1] * g
        end
      end
      if lastGrain then
        for d = 0, hi do
          local i = to + d
          y[i] = (y[i] or 0) + x[m + d]
        end
        for i = to + hi + 1, nout do  -- after the last grain: as recorded, through the time map
          y[i] = x[math.min(n, math.floor(PsSrc(ps, i) + 0.5))] or 0
        end
        ps.phase = "done"
        return true
      end
      for d = 0, hi do
        local i = to + d
        y[i] = (y[i] or 0) + x[m + d] * H[(d * sc) // 1] * g
      end
      done = done + hi - lo + 1
      ps.to = math.floor(to + pj / B[j] + 0.5)
    end
    return false
  end
  return true
end
