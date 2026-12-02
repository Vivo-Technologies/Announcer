-- Tiny hand-made Natural Voice v2 ("phones") library for the offline tests.
-- Every phone is 0.1 s of a constant sample value = its unit id * 100, so a rendered WAV shows which units were
-- used, in order. Phone symbols are ASCII; "\u{2C8}" is the primary stress mark.
-- MakeTinyLib(dir, codec) writes the audio (codec "pcm16" -> tiny_voice.wav, "vqa1" -> tiny_voice.vqa, encoded by
-- VqaEncode below, a Lua copy of unitvoice/vqa/vqa_enc.c) and tiny_dict.txt to dir, and returns index table j and
-- the units, di, wo strings. The audio file path is j.audio.file (relative to dir).

TinySR = 24000
TinyRecordings = {
  -- {word, phones} per word; "_" = pause (p: 1 comma, 2 stop)
  {{"_", 2}, {"the", "Da"}, {"lobby", "lAbi", 1}, {"will", "wIl"}, {"close", "kloz", 3}, {"_", 2}},
  {{"_", 2}, {"the", "Da"}, {"pool", "pul", 2}, {"will", "wIl"}, {"open", "opEn", 1}, {"_", 2}},
  {{"_", 2}, {"lobby", "lAbi", 1}, {"_", 2}},
  {{"_", 2}, {"hello", "hElo", 3}, {"_", 2}},
}
TinyDict = {
  the = "Da", lobby = "\u{2C8}lAbi", will = "wIl", close = "kl\u{2C8}oz", pool = "p\u{2C8}ul", open = "\u{2C8}opEn",
  hello = "hEl\u{2C8}o", pole = "p\u{2C8}ol", lock = "l\u{2C8}Ak", ["#z"] = "z\u{2C8}i", ["#q"] = "k\u{2C8}u",
}

function MakeTinyLib(dir, codec)
  local phones, pid = {"_"}, {_ = 0}
  local vocab, vid = {}, {}
  local recs, pcm = {}, {}
  local pos = 0
  local wo = {}
  for _, rec in ipairs(TinyRecordings) do
    local list = {}
    for _, w in ipairs(rec) do
      if w[1] == "_" then
        list[#list + 1] = {ph = "_", p = w[2], wid = 0, wpos = 0, st = 0}
      else
        if not vid[w[1]] then
          vocab[#vocab + 1] = w[1]
          vid[w[1]] = #vocab
        end
        local k = 0
        for c in w[2]:gmatch(".") do
          k = k + 1
          list[#list + 1] = {ph = c, p = 0, wid = vid[w[1]], wpos = k - 1, st = (k == w[3]) and 2 or 0}
        end
      end
    end
    for k, x in ipairs(list) do
      if not pid[x.ph] then
        phones[#phones + 1] = x.ph
        pid[x.ph] = #phones - 1
      end
      local id = #recs + 1
      pcm[#pcm + 1] = string.rep(string.pack("<i2", id * 100), TinySR // 10)
      local fl = x.st | (x.p << 2) | (k == #list and 16 or 0)
      recs[id] = string.pack("<I4I2I2BBI2BBBbbbbbbbb", pos, TinySR // 10, TinySR // 20, pid[x.ph], fl, x.wid, x.wpos,
        x.ph == "_" and 0 or 20, 80, 0, 0, 0, 0, 0, 0, 0, 0)
      if x.wid > 0 and x.wpos == 0 then
        wo[x.wid] = wo[x.wid] or {}
        table.insert(wo[x.wid], id)
      end
      pos = pos + TinySR // 10
    end
  end
  -- diphones
  local diList, diKeys = {}, {}
  for id = 1, #recs - 1 do
    local _, _, _, ph, fl = string.unpack("<I4I2I2BB", recs[id])
    if fl & 16 == 0 then
      local ph2 = select(4, string.unpack("<I4I2I2B", recs[id + 1]))
      local key = ph .. " " .. ph2
      if not diList[key] then
        diList[key] = {}
        diKeys[#diKeys + 1] = key
      end
      table.insert(diList[key], id)
    end
  end
  table.sort(diKeys)
  local di, diIx, n = {}, {}, 0
  for _, key in ipairs(diKeys) do
    diIx[key] = {n, #diList[key]}
    for _, id in ipairs(diList[key]) do
      di[#di + 1] = string.pack("<I4", id)
    end
    n = n + #diList[key]
  end
  local woS, woIx = {}, {}
  n = 0
  for w = 1, #vocab do
    local l = wo[w] or {}
    woIx[w] = {n, #l}
    for _, id in ipairs(l) do
      woS[#woS + 1] = string.pack("<I4", id)
    end
    n = n + #l
  end
  local data = table.concat(pcm)
  local file = codec == "vqa1" and "tiny_voice.vqa" or "tiny_voice.wav"
  local fh = io.open(dir .. "/" .. file, "wb")
  if codec == "vqa1" then
    local x = {}
    for k = 1, #data // 2 do
      x[k] = string.unpack("<i2", data, 2 * k - 1)
    end
    fh:write(VqaEncode(x, TinySR))
  else
    fh:write(WavHeader(#data, TinySR) .. data)
  end
  fh:close()
  local lines = {}
  for w, p in pairs(TinyDict) do
    lines[#lines + 1] = w .. "\t" .. p .. "\n"
  end
  table.sort(lines, ByteLess)
  fh = io.open(dir .. "/tiny_dict.txt", "wb")
  fh:write(table.concat(lines))
  fh:close()
  local j = {v = 4, type = "phones", rate = TinySR, label = "Heart (US, female)", phones = phones, vocab = vocab,
    di = diIx, wo = woIx, stress = {"\u{2C8}", "\u{2CC}"}, rec = 23, units = #recs,
    audio = {codec = codec or "pcm16", file = file, samples = pos}}
  return j, table.concat(recs), table.concat(di), table.concat(woS)
end

function RemoveTinyLib(dir)
  os.remove(dir .. "/tiny_voice.wav")
  os.remove(dir .. "/tiny_voice.vqa")
  os.remove(dir .. "/tiny_dict.txt")
end

-- unit ids heard in a rendered wav, in order: runs of at least 40 samples within 4 of a multiple of 100
-- (the codec is lossy, and splices / crossfades blend values at the edges)
function UnitsIn(wav)
  local seen, last, cur, run = {}, nil, nil, 0
  for k = 45, #wav - 1, 2 do
    local v = string.unpack("<i2", wav, k)
    local id = (v + 50) // 100
    if id > 0 and math.abs(v - id * 100) <= 4 then
      if id == cur then run = run + 1 else cur, run = id, 1 end
      if run == 40 and id ~= last then
        seen[#seen + 1] = id
        last = id
      end
    else
      cur, run = nil, 0
    end
  end
  return table.concat(seen, ",")
end

-- Lua copy of unitvoice/vqa/vqa_enc.c (tests only; slow but exact): samples {int} -> VQA1 file bytes
function VqaEncode(x, rate)
  local SLICE, SLICES = 15, 34
  local FRAME, FB = SLICE * SLICES, 16 + 8 * SLICES
  local DQ = VqaDQ
  local h, w = {0, 0, 0, 0}, {0, 0, -(1 << 13), 1 << 14}
  local out = {}
  local function Nearest(s, res)
    local a, j = math.abs(res), 0
    while j < 7 and math.abs(a - DQ[s][2 * j + 3]) <= math.abs(a - DQ[s][2 * j + 1]) do j = j + 1 end
    return 2 * j + (res < 0 and 1 or 0)
  end
  for f0 = 0, #x - 1, FRAME do
    local fr = {string.pack(">i2i2i2i2i2i2i2i2", h[1], h[2], h[3], h[4], w[1], w[2], w[3], w[4])}
    for sl = 0, SLICES - 1 do
      local best, bestS, bestQ, bestH, bestW = math.huge, 1, nil, nil, nil
      for s = 1, 16 do
        local th, tw = {h[1], h[2], h[3], h[4]}, {w[1], w[2], w[3], w[4]}
        local err, q = 0, {}
        for k = 1, SLICE do
          local idx = f0 + sl * SLICE + k
          local v = x[idx] or 0
          local p = (tw[1] * th[1] + tw[2] * th[2] + tw[3] * th[3] + tw[4] * th[4]) // 8192
          local qi = Nearest(s, v - p)
          local d = DQ[s][qi + 1]
          local r = math.max(-32768, math.min(32767, p + d))
          if x[idx] then err = err + (v - r) * (v - r) end
          q[k] = qi
          local delta = d // 16
          for i = 1, 4 do tw[i] = tw[i] + (th[i] < 0 and -delta or delta) end
          th = {th[2], th[3], th[4], r}
          if err > best then break end
        end
        local wp = ((tw[1] * tw[1] + tw[2] * tw[2] + tw[3] * tw[3] + tw[4] * tw[4]) >> 18) - 0x8ff
        if wp > 0 then err = err + wp * wp end
        if #q == SLICE and err < best then best, bestS, bestQ, bestH, bestW = err, s, q, th, tw end
      end
      h, w = bestH, bestW
      local word = (bestS - 1) << 60
      for k = 1, SLICE do word = word | (bestQ[k] << (60 - 4 * k)) end
      fr[#fr + 1] = string.pack(">i8", word)
    end
    out[#out + 1] = table.concat(fr)
  end
  return string.pack("<c4I4I8I2I2I4", "VQA1", rate, #x, FRAME, FB, 0) .. table.concat(out)
end

-- run exactly one due timer callback (the plugin chains CallAfter(f, 0), which Mock.Advance would run all at once)
function MockStepOne()
  -- timer fields differ between qsys-kit versions: running/due/once/period (Mac) or _running/_due/_once/_period (PC)
  local function F(t, k)
    local v = rawget(t, k)
    if v == nil then v = rawget(t, "_" .. k) end
    return v
  end
  local function S(t, k, v)
    if rawget(t, "_" .. k) ~= nil then rawset(t, "_" .. k, v) else rawset(t, k, v) end
  end
  local nextT
  for j = #Mock.timers, 1, -1 do
    local t = Mock.timers[j]
    if not F(t, "running") then
      table.remove(Mock.timers, j)
    elseif not nextT or F(t, "due") <= F(nextT, "due") then
      nextT = t
    end
  end
  if not nextT then
    return false
  end
  Mock.clock = math.max(Mock.clock, F(nextT, "due"))
  local once = F(nextT, "once")
  if once then
    S(nextT, "running", false)
    once()
  else
    S(nextT, "due", F(nextT, "due") + math.max(F(nextT, "period") or 0, 0.001))
    if nextT.EventHandler then
      nextT.EventHandler(nextT)
    end
  end
  return true
end
