-- Offline runtime test for Announcer.qplug, Natural Voice v2 (phone-level unit selection) engine
-- Part 1: a hand-made library (tests/nv_tinylib.lua): dictionary search, endings, compounds, spelling, site
--         pronunciations, Viterbi prefers whole recorded stretches, assembling an unrecorded word, phrase-final
--         units, pauses, pitch-aligned splice, chunked ticks, Stop; the VQA1 decoder against a fixture made by
--         the C encoder, and the same builds from a compressed (VQA1) library.
-- Part 2 (when NV_ROOT is set): a real library from unitvoice/build_phonevoice.py; writes samples to NV_OUT.

TMP = TMP or "."
Properties = {
  ["Audio Player"] = {Value = "Built-in"}, ["Max Message Length"] = {Value = 500}, ["Cached Messages"] = {Value = 10},
  ["Debug Print"] = {Value = false},
}
dir = {get = function() return {} end, create = function() end}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Controls.Rate.Value = 100
Controls.CommaPause.Value = 200
Controls.SentencePause.Value = 380
Controls.Smoothing.Value = 7
Mock.LoadScript("../Announcer.qplug")
AssertEq(StatusCode, 3, "no voice library yet")
dofile("nv_tinylib.lua")

local j, units, di, wo = MakeTinyLib(TMP, "pcm16")
lib = NvMakeLib(TMP, j, units, di, wo)
AssertEq(lib.codec, "pcm16", "uncompressed library")
AssertEq(lib.path, TMP .. "/tiny_voice.wav", "audio file from index.json")
lib.dictPath = TMP .. "/tiny_dict.txt"
AssertEq(lib.n, 41, "41 recorded sounds")

--*** dictionary on disk ***
local d = DictOpen(lib.dictPath)
for w, p in pairs(TinyDict) do
  AssertEq(DictFind(d, w), p, "dict finds " .. w)
end
AssertEq(DictFind(d, "zebra"), nil, "missing word")
AssertEq(DictFind(d, "a"), nil, "before the first line")
AssertEq(DictFind(d, "zzz"), nil, "after the last line")
Assert(ByteLess("#z", "close") and ByteLess("lob", "lobby") and not ByteLess("pool", "pole"), "byte order")

--*** pronunciations: dictionary, endings, compounds, site list ***
local p, how = NvPronStr(d, "lobby", 0)
AssertEq(how, "dict", "dictionary word")
p, how = NvPronStr(d, "pools", 0)
AssertEq(p, "p\u{2C8}ulz", "plural adds z after a voiced sound")
AssertEq(how, "parts", "ending rule")
p = NvPronStr(d, "locks", 0)
AssertEq(p, "l\u{2C8}Aks", "plural adds s after a voiceless sound")
p = NvPronStr(d, "closed", 0)
AssertEq(p, "kl\u{2C8}ozd", "closed = close + d")
p, how = NvPronStr(d, "lobbypool", 0)
AssertEq(p, "\u{2C8}lAbi p\u{2C8}ul", "compound split")
AssertEq(how, "parts", "compound is a guess")
AssertEq(NvPronStr(d, "zq", 0), nil, "nothing fits")
Pron = {zq = "pool will"}
p, how = NvPronStr(d, "zq", 0)
AssertEq(p, "p\u{2C8}ul wIl", "site pronunciation by sounds-like words")
AssertEq(how, "override", "override wins")
Pron = {}
DictClose(d)

--*** settings and cache tag ***
ReadSettings()
AssertEq(SettingsTag(), "", "defaults leave the cache key alone")
Controls.CommaPause.Value = 300
Controls.Pronunciations.String = "Ruiz = roo ease\nXochitl=/soUtSil/"
ReadSettings()
AssertEq(NvSettings.comma, 0.3, "comma pause from the knob")
AssertEq(Pron.ruiz, "roo ease", "pronunciation line parsed")
AssertEq(Pron.xochitl, "/soUtSil/", "phoneme pronunciation parsed")
Assert(SettingsTag():find("comma300", 1, true) and SettingsTag():find("ruiz=roo ease", 1, true), "tag has changes")
Controls.CommaPause.Value = 200
Controls.Pronunciations.String = ""
ReadSettings()

--*** builds ***
local function Build(text, rate)
  local result, notes
  ReqId = ReqId + 1
  NvBuildAsync(lib, text, rate or 100, ReqId, function(w, e) result = w; notes = e end)
  for _ = 1, 3000 do
    if result or notes then break end
    Mock.Advance(0.002)
  end
  return result, notes
end
-- non-contiguous joins in the chosen path, ignoring pauses (where silence is inserted anyway)
local function Plan(text)
  local job = {lib = lib, t = {{ph = 0, st = 0, p = 2, wid = 0, wpos = 0}}, cols = {}, rc = {}, half = {},
    spelled = {}, guessed = {}, dict = DictOpen(lib.dictPath)}
  for _, tok in ipairs(Tokenize(text)) do NvAddToken(job, tok) end
  DictClose(job.dict)
  local T = job.t
  if T[#T].ph ~= 0 then T[#T + 1] = {ph = 0, st = 0, p = 2, wid = 0, wpos = 0} end
  for i = 1, #T - 1 do Assert(NvStep(job, i), "step " .. i) end
  local path = NvBestPath(job)
  local joins = 0
  for i = 2, #path do
    if path[i] ~= path[i - 1] + 1 and T[i].ph ~= 0 then joins = joins + 1 end
  end
  return joins, table.concat(path, ","), job
end

-- the exact sentence exists -> one natural stretch, every sound in order
local nj, pth = Plan("The lobby will close.")
AssertEq(nj, 0, "recorded sentence: no joins (" .. pth .. ")")
local wav, notes = Build("The lobby will close.")
Assert(wav ~= nil, "built")
AssertEq(UnitsIn(wav), "1,2,3,4,5,6,7,8,9,10,11,12,13,14,15", "whole recorded sentence played as recorded")
AssertEq(#notes.spelled + #notes.guessed, 0, "nothing spelled or guessed")

-- two recordings -> one join, placed mid-sound
nj, pth = Plan("The pool will close.")
AssertEq(nj, 1, "one join only (" .. pth .. ")")

-- a lone final word prefers the recording where it was said before a stop
local _, pth3 = Plan("Lobby.")
AssertEq(pth3, "30,31,32,33,34", "phrase-final 'lobby.' recording")

-- a word never recorded ("pole") is assembled from sounds; no spelling
nj, pth = Plan("The pole will open.")
Assert(nj >= 1, "pole is assembled (" .. pth .. ")")
wav, notes = Build("The pole will open.")
Assert(wav ~= nil and #notes.spelled == 0, "pole needs no spelling")

-- endings / compounds are reported as sounded out; unknown words as spelled
wav, notes = Build("Lobbypool pools.")
Assert(wav ~= nil, "guessed words build")
AssertEq(table.concat(notes.guessed, ","), "lobbypool,pools", "sounded out")
wav, notes = Build("The zq will close.")
Assert(wav ~= nil, "spelled word still builds")
AssertEq(table.concat(notes.spelled, ","), "zq", "spelled out")
Controls.Pronunciations.String = "zq = pool"
ReadSettings()
wav, notes = Build("The zq will close.")
AssertEq(#notes.spelled, 0, "site pronunciation removes the spelling")
Controls.Pronunciations.String = ""
ReadSettings()

-- WAV header
local _, _, _, _, _, fmt, ch, sr, _, _, bits, _, dlen = string.unpack("<c4I4c4c4I4I2I2I4I4I2I2c4I4", wav)
Assert(fmt == 1 and ch == 1 and sr == TinySR and bits == 16 and dlen == #wav - 44, "valid WAV")

-- comma in the message: silence of the set length
local function LongestSilence(w)
  local run, best = 0, 0
  for k = 45 + 2 * math.floor(0.12 * TinySR), #w - 2 * math.floor(0.3 * TinySR), 2 do
    if string.unpack("<i2", w, k) == 0 then run = run + 1 else run = 0 end
    if run > best then best = run end
  end
  return best
end
wav = Build("The lobby, will close.")
local s1 = LongestSilence(wav)
Assert(s1 >= math.floor(0.19 * TinySR) and s1 <= math.floor(0.21 * TinySR), "comma pause 200 ms (" .. s1 .. ")")
Controls.CommaPause.Value = 500
ReadSettings()
wav = Build("The lobby, will close.")
Assert(LongestSilence(wav) >= math.floor(0.49 * TinySR), "comma pause follows the knob")
Controls.CommaPause.Value = 200
ReadSettings()

-- pitch-aligned splice: a shifted copy of the same wave lines up by the shift
do
  local period = 120
  local function Wave(n, phase)
    local t = {}
    for k = 1, n do t[k] = math.floor(8000 * math.sin(2 * math.pi * (k + phase) / period)) end
    return string.pack("<" .. string.rep("i2", n), table.unpack(t))
  end
  local r = {parts = {Wave(600, 0)}, win = 168, maxlag = 144}
  local clip = Wave(800, 600 + 40)  -- continues the wave 40 samples ahead
  local rest = NvSplice(r, clip)
  local joined = r.parts[1] .. rest
  local worst = 0
  for k = 1, #joined // 2 - 1 do
    local a = string.unpack("<i2", joined, 2 * k - 1)
    local b = string.unpack("<i2", joined, 2 * k + 1)
    worst = math.max(worst, math.abs(b - a))
  end
  Assert(worst < 600, "spliced wave stays smooth (largest step " .. worst .. ")")
end

-- Stop during a build: no callback
ReqId = ReqId + 1
local called = false
NvBuildAsync(lib, "The lobby will close. The pool will open.", 100, ReqId, function() called = true end)
ReqId = ReqId + 1  -- as Stop does
Mock.Advance(1)
Assert(not called, "cancelled build never finishes")

-- heaviest timer event
local maxTick = 0
do
  local done = false
  ReqId = ReqId + 1
  local id = ReqId
  local n0 = 0
  debug.sethook(function() n0 = n0 + 1 end, "", 1)
  NvBuildAsync(lib, "The lobby will close. The pool will open. The pole, the zq, the lobbypool.", 100, id,
    function() done = true end)
  debug.sethook()
  maxTick = n0
  for _ = 1, 2000 do
    if done then break end
    local n = 0
    debug.sethook(function() n = n + 1 end, "", 1)
    Mock.Advance(0.001)  -- one timer callback
    debug.sethook()
    if n > maxTick then maxTick = n end
  end
  Assert(done, "chunked build finished")
end
Mock.realprint("Natural Voice: heaviest timer event (tiny library) = " .. maxTick .. " Lua instructions")

--*** VQA1 decoder: bit-exact against unitvoice/vqa (fixture encoded by vqa_enc.c, decoded by vqa.py) ***
do
  local fh = io.open("fixtures/vqa_sample.vqa", "rb")
  local v = VqaHeader(fh)
  Assert(v ~= nil, "fixture header")
  AssertEq(v.n, 1530, "fixture samples")
  AssertEq(v.fs, 510, "frame samples")
  AssertEq(v.fb, 288, "frame bytes")
  local b = FsReadRange(fh, 24, 3 * v.fb)
  fh:close()
  local y, buf = {}, {}
  for f = 0, 2 do
    local n = VqaDecodeFrame(b, 1 + f * v.fb, buf, v.slices)
    for k = 1, n do y[#y + 1] = buf[k] end
  end
  local sum, weighted = 0, 0
  for k = 1, 1530 do
    sum = sum + y[k]
    weighted = weighted + y[k] * ((k - 1) % 97 + 1)
  end
  AssertEq(table.concat({y[1], y[2], y[3], y[4], y[5]}, ","), "3368,5769,7972,9374,10279", "first samples")
  AssertEq(y[1001], 9700, "sample 1000")
  AssertEq(sum, 282480, "sum of samples matches the reference decoder")
  AssertEq(weighted, 30722944, "weighted sum matches the reference decoder")
  -- one frame costs well under the per-event budget
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1)
  VqaDecodeFrame(b, 1, buf, v.slices)
  debug.sethook()
  Assert(n * NvFramesPerTick < 45000, "frames per tick fit the budget (" .. n .. " per frame)")
  Mock.realprint("VQA1: one 510-sample frame = " .. n .. " Lua instructions")
end

-- the Lua test encoder and the plugin decoder agree, and quality holds on a voiced wave
do
  local x = {}
  for k = 1, 2000 do
    x[k] = math.floor(9000 * math.sin(k * 0.05) + 3000 * math.sin(k * 0.31) + 0.5)
  end
  local f = VqaEncode(x, 24000)
  local v = {fs = 510, fb = 288, slices = 34}
  local y, buf = {}, {}
  for fr = 0, 3 do
    local n = VqaDecodeFrame(f, 25 + fr * v.fb, buf, v.slices)
    for k = 1, n do y[#y + 1] = buf[k] end
  end
  local se, ne = 0, 0
  for k = 1, 2000 do
    se = se + x[k] * x[k]
    ne = ne + (x[k] - y[k]) ^ 2
  end
  local snr = 10 * math.log(se / ne, 10)
  Assert(snr > 30, string.format("round trip SNR %.1f dB", snr))
end

--*** the same builds from a compressed library ***
RemoveTinyLib(TMP)
j, units, di, wo = MakeTinyLib(TMP, "vqa1")
lib = NvMakeLib(TMP, j, units, di, wo)
AssertEq(lib.codec, "vqa1", "compressed library")
AssertEq(lib.path, TMP .. "/tiny_voice.vqa", "voice.vqa from index.json")
lib.dictPath = TMP .. "/tiny_dict.txt"
wav, notes = Build("The lobby will close.")
Assert(wav ~= nil, "built from VQA1: " .. tostring(notes))
AssertEq(UnitsIn(wav), "1,2,3,4,5,6,7,8,9,10,11,12,13,14,15", "VQA1: recorded sentence played as recorded")
wav = Build("The lobby, will close.")
s1 = LongestSilence(wav)
Assert(s1 >= math.floor(0.19 * TinySR) and s1 <= math.floor(0.21 * TinySR), "VQA1: comma pause (" .. s1 .. ")")
wav, notes = Build("The pole will open.")
Assert(wav ~= nil and #notes.spelled == 0, "VQA1: assembled word")
local _, _, _, _, _, _, _, sr2, _, _, bits2, _, dlen2 = string.unpack("<c4I4c4c4I4I2I2I4I4I2I2c4I4", wav)
Assert(sr2 == TinySR and bits2 == 16 and dlen2 == #wav - 44, "VQA1: output is 16-bit WAV at the library rate")
-- a truncated audio file is reported, not crashed on
do
  local fh = io.open(lib.path, "rb")
  local full = fh:read("a")
  fh:close()
  fh = io.open(lib.path, "wb")
  fh:write(full:sub(1, 24 + 288))
  fh:close()
  local w3, e3 = Build("The lobby will close.")
  Assert(w3 == nil and type(e3) == "string" and e3:find("Read failed", 1, true), "truncated file -> error (" ..
    tostring(e3) .. ")")
end
RemoveTinyLib(TMP)

--*** Part 2: a real library ***
if NV_ROOT then
  WordLibDir = NV_ROOT
  CacheDir = NV_OUT
  dir.get = function(p)
    if p == NV_ROOT then return {{name = NV_NAME, type = "directory"}} end
    return {}
  end
  local t0 = os.clock()
  Mock.Press(Controls.RefreshVoices)
  Mock.realprint(string.format("Library load: %.2f s (mock JSON is pure Lua; C on the Core)", os.clock() - t0))
  AssertEq(StatusCode, 0, "real library found")
  local L = PhoneLibs[NV_NAME]
  local heaviest = 0
  for k, msg in ipairs(NV_MESSAGES) do
    local res, nt
    ReqId = ReqId + 1
    local id = ReqId
    local n = 0
    local ticks = 0
    debug.sethook(function() n = n + 1 end, "", 1)
    NvBuildAsync(L, msg, 100, id, function(w, e) res = w; nt = e end)
    debug.sethook()
    heaviest = math.max(heaviest, n)
    for _ = 1, 20000 do
      if res or nt then break end
      n = 0
      debug.sethook(function() n = n + 1 end, "", 1)
      Mock.Advance(0.001)  -- one timer callback
      debug.sethook()
      ticks = ticks + 1
      heaviest = math.max(heaviest, n)
    end
    Assert(res ~= nil, "built: " .. msg .. (type(nt) == "string" and (" - " .. nt) or ""))
    if res then
      local f = io.open(NV_OUT .. "/natural_" .. k .. ".wav", "wb")
      f:write(res)
      f:close()
      Mock.realprint(string.format("natural_%d.wav  %.1f s  %d ticks  spelled: %s  sounded out: %s | %s", k,
        (#res - 44) / 2 / L.rate, ticks, table.concat(nt.spelled, ","), table.concat(nt.guessed, ","), msg))
    end
  end
  Mock.realprint("Natural Voice: heaviest timer event (real library) = " .. heaviest .. " Lua instructions")
  Assert(heaviest < 85000, "every timer event stays under the 85k watchdog margin")
end
