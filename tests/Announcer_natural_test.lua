-- Offline runtime test for Announcer.qplug, Natural Voice (unit selection) engine
-- Part 1: a hand-made library (exact expectations): targets, candidates, Viterbi prefers contiguous stretches,
--         pauses, crossfade, WAV, chunked ticks, Stop.
-- Part 2 (when NV_ROOT is set): a real library from unitvoice\build_unitvoice.py; writes samples to NV_OUT.

TMP = TMP or "."
Properties = {
  ["Voice Engine"] = {Value = "Natural Voice (On Core)"}, ["Audio Player"] = {Value = "Built-in"},
  ["Max Message Length"] = {Value = 500}, ["Cached Messages"] = {Value = 10}, ["Debug Print"] = {Value = false},
}
dir = {get = function() return {} end, create = function() end}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played = 0
Player.play.EventHandler = function() Played = Played + 1; Player.playing.Boolean = true end
Controls.Rate.Value = 100
Mock.LoadScript("../Announcer.qplug")
AssertEq(StatusCode, 3, "no voice library yet")

--*** hand-made library ***
-- sentence 1: "the lobby will close"  (units 1-4, contiguous)
-- sentence 2: "the pool will open."   (units 5-8)
-- sentence 3: "lobby" alone           (unit 9, punct stop)
-- each unit = 0.1 s of a constant value = its id * 100, so the output shows which units were used
local SR = 24000
local vocab = {"the", "lobby", "will", "close", "pool", "open"}
local unitsSpec = {
  {"the", 1, 0, 1, 0, 2}, {"lobby", 1, 0, 0, 1, 3}, {"will", 1, 0, 0, 2, 4}, {"close", 1, 2, 0, 3, 0},
  {"the", 2, 0, 1, 0, 5}, {"pool", 2, 0, 0, 1, 3}, {"will", 2, 0, 0, 5, 6}, {"open", 2, 2, 0, 3, 0},
  {"lobby", 3, 2, 1, 0, 0},
}
local U = {s = {}, n = {}, sid = {}, p = {}, ini = {}, prv = {}, nxt = {}, f0s = {}, f0e = {}, es = {}, ee = {}, fb = {}}
local words = {}
local pcm = {}
local off = 44
for id, x in ipairs(unitsSpec) do
  local b = string.rep(string.pack("<i2", id * 100), 2400)  -- 0.1 s per unit
  pcm[#pcm + 1] = b
  U.s[id] = off; U.n[id] = #b; U.sid[id] = x[2]; U.p[id] = x[3]; U.ini[id] = x[4]; U.prv[id] = x[5]; U.nxt[id] = x[6]
  U.f0s[id] = 200; U.f0e[id] = 200; U.es[id] = -20; U.ee[id] = -20; U.fb[id] = 0
  off = off + #b
  words[x[1]] = words[x[1]] or {}
  table.insert(words[x[1]], id)
end
local data = table.concat(pcm)
local fh = io.open(TMP .. "/nv_test_voice.wav", "wb")
fh:write(WavHeader(#data, SR) .. data)
fh:close()
lib = NvMakeLib(TMP, {type = "units", rate = SR, vocab = vocab, words = words, u = U, label = "Test"})
lib.path = TMP .. "/nv_test_voice.wav"

-- targets
local t, sp = NvTargets(lib, Tokenize("The lobby will close. Zq"))
AssertEq(#t, 4, "4 words (no letter units in this library, so Zq cannot be spelled)")
AssertEq(t[4].p, 2, "stop after close")
AssertEq(t[1].ini, 1, "first word is phrase-initial")
AssertEq(t[2].prv, "the", "prev word")
AssertEq(t[2].nxt, "will", "next word")
AssertEq(t[4].nxt, nil, "no next across a stop")
Assert(#sp == 1 and sp[1] == "zq", "spelled word reported")

-- run a whole build synchronously by advancing the mock clock
local function Build(text, rate)
  local result, errOrSpelled
  ReqId = ReqId + 1
  NvBuildAsync(lib, text, rate or 100, ReqId, function(w, e) result = w; errOrSpelled = e end)
  for _ = 1, 200 do
    if result or errOrSpelled then break end
    Mock.Advance(0.01)
  end
  return result, errOrSpelled
end
local function UnitsIn(wav)
  local seen = {}
  local last
  for k = 45, #wav - 1, 2 do
    local v = string.unpack("<i2", wav, k)
    if v ~= 0 and v % 100 == 0 and v ~= last then
      seen[#seen + 1] = v // 100
      last = v
    end
  end
  return table.concat(seen, ",")
end

-- the exact sentence exists -> one contiguous stretch 1,2,3,4 (no crossfade, values untouched)
local wav = Build("The lobby will close.")
Assert(wav ~= nil, "built")
AssertEq(UnitsIn(wav), "1,2,3,4", "whole recorded sentence used as one stretch")

-- "the pool will close": two recorded stretches with exactly one join (5,6 + 3,4 or 5,6,7 + 4)
local function Joins(text)
  local tt = NvTargets(lib, Tokenize(text))
  local job = {t = tt, cols = {}}
  for i = 1, #tt do NvStep(lib, job, i) end
  local path = NvBestPath(job)
  local j = 0
  for i = 2, #path do
    if not (path[i] == path[i - 1] + 1 and lib.u.sid[path[i]] == lib.u.sid[path[i - 1]]) then j = j + 1 end
  end
  return j, table.concat(path, ",")
end
local nj, pth = Joins("The pool will close.")
AssertEq(nj, 1, "one join only (path " .. pth .. ")")
wav = Build("The pool will close.")
local used = UnitsIn(wav)
Assert(used == "5,6,3,4" or used == "5,6,7,4", "audio follows the path (" .. used .. ")")

-- a lone word before a stop prefers the unit recorded before a stop
wav = Build("Lobby.")
AssertEq(UnitsIn(wav), "9", "sentence-final unit for a final word")

-- WAV header + crossfade keeps length sane
local _, riff, _, _, _, fmt, ch, sr, _, _, bits, _, dlen = string.unpack("<c4I4c4c4I4I2I2I4I4I2I2c4I4", wav)
Assert(fmt == 1 and ch == 1 and sr == SR and bits == 16 and dlen == #wav - 44, "valid WAV")
local xa = string.rep(string.pack("<i2", 1000), 50)
local xb = string.rep(string.pack("<i2", 3000), 50)
local x = NvCrossfade(xa, xb, 10)
AssertEq(#x, #xa + #xb - 20, "crossfade overlaps n samples")
local mid = string.unpack("<i2", x, 2 * 45 + 1)
Assert(mid > 1000 and mid < 3000, "crossfade blends (" .. mid .. ")")

-- comma in the message but not in the recording -> silence inserted between stretches
wav = Build("The lobby, will close.")
local silentRun = 0
local maxRun = 0
for k = 45 + 2 * math.floor(0.12 * SR), #wav - 2 * math.floor(0.3 * SR), 2 do
  if string.unpack("<i2", wav, k) == 0 then silentRun = silentRun + 1 else silentRun = 0 end
  if silentRun > maxRun then maxRun = silentRun end
end
Assert(maxRun >= math.floor(0.15 * SR), "comma pause inserted (" .. maxRun .. " samples)")

-- unknown word in the middle is spelled with letter units if present, else error-free skip
local w2, sp2 = Build("The lobby will open.")
Assert(w2 ~= nil, "mixed sentence builds")

-- Stop during a build: no callback
ReqId = ReqId + 1
local called = false
NvBuildAsync(lib, "The lobby will close. The pool will open. The lobby will open.", 100, ReqId, function() called = true end)
ReqId = ReqId + 1  -- as Stop does
Mock.Advance(1)
Assert(not called, "cancelled build never finishes")

-- cost of the heaviest tick (bounded by NvStepsPerTick)
local maxTick = 0
do
  local done = false
  ReqId = ReqId + 1
  local id = ReqId
  local n0 = 0
  debug.sethook(function() n0 = n0 + 1 end, "", 1)
  NvBuildAsync(lib, "The lobby will close. The pool will open. The pool will close.", 100, id, function() done = true end)
  debug.sethook()
  maxTick = n0
  for _ = 1, 50 do
    if done then break end
    local n = 0
    debug.sethook(function() n = n + 1 end, "", 1)
    Mock.Advance(0.002)
    debug.sethook()
    if n > maxTick then maxTick = n end
  end
  Assert(done, "chunked build finished")
end
Mock.realprint("Natural Voice: heaviest timer event (tiny library) = " .. maxTick .. " Lua instructions")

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
  Mock.realprint(string.format("Index load: %.2f s (mock JSON is pure Lua; C on the Core)", os.clock() - t0))
  AssertEq(StatusCode, 0, "real library found")
  local L = UnitLibs[NV_NAME]
  local heaviest = 0
  for k, msg in ipairs(NV_MESSAGES) do
    local res, sp
    ReqId = ReqId + 1
    local id = ReqId
    local n = 0
    debug.sethook(function() n = n + 1 end, "", 1)
    NvBuildAsync(L, msg, 100, id, function(w, e) res = w; sp = e end)
    debug.sethook()
    heaviest = math.max(heaviest, n)
    for _ = 1, 400 do
      if res or sp then break end
      n = 0
      debug.sethook(function() n = n + 1 end, "", 1)
      Mock.Advance(0.002)
      debug.sethook()
      heaviest = math.max(heaviest, n)
    end
    Assert(res ~= nil, "built: " .. msg)
    if res then
      local f = io.open(NV_OUT .. "/natural_" .. k .. ".wav", "wb")
      f:write(res)
      f:close()
      Mock.realprint(string.format("natural_%d.wav  %.1f s  spelled: %s  | %s", k, (#res - 44) / 2 / L.rate,
        type(sp) == "table" and table.concat(sp, ",") or "", msg))
    end
  end
  Mock.realprint("Natural Voice: heaviest timer event (real library) = " .. heaviest .. " Lua instructions")
  Assert(heaviest < 150000, "every timer event stays well under the watchdog")
end
