-- Tiny hand-made Natural Voice v2 ("phones") library for the offline tests.
-- Every phone is 0.1 s of a constant sample value = its unit id * 100, so a rendered WAV shows which units were
-- used, in order. Phone symbols are ASCII; "\u{2C8}" is the primary stress mark.
-- MakeTinyLib(dir) writes voice.wav and dict.txt to dir and returns index table j, units, di, wo strings.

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

function MakeTinyLib(dir)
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
  local fh = io.open(dir .. "/tiny_voice.wav", "wb")
  fh:write(WavHeader(#data, TinySR) .. data)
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
    di = diIx, wo = woIx, stress = {"\u{2C8}", "\u{2CC}"}, rec = 23, units = #recs}
  return j, table.concat(recs), table.concat(di), table.concat(woS)
end

function RemoveTinyLib(dir)
  os.remove(dir .. "/tiny_voice.wav")
  os.remove(dir .. "/tiny_dict.txt")
end

-- unit ids heard in a rendered wav, in order
function UnitsIn(wav)
  local seen, last = {}, nil
  for k = 45, #wav - 1, 2 do
    local v = string.unpack("<i2", wav, k)
    if v ~= 0 and v % 100 == 0 and v ~= last then
      seen[#seen + 1] = v // 100
      last = v
    end
  end
  return table.concat(seen, ",")
end
