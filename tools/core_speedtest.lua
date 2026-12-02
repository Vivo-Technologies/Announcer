-- Vivo~Announcer Core speed test 1.1
-- Measures how much Lua maths the Core can do, to size the neural voice.
-- How to run: add a Control Script component to an empty design, paste this
-- whole file into it, Save to Core & Run (NOT Emulate), open the script's
-- Debug Output and wait about 30 s for the line "SPEEDTEST DONE".
-- Copy every line that starts with "ST" back to Claude.
-- Every timer event stays under about 80k Lua instructions, like the plugin.
-- Set RAMP = true only on a Core you can reboot: it then runs heavier and
-- heavier single events (100k ... 3.2M instructions) to find the real limit,
-- printing before each one so the last line shows where it stopped.

RAMP = false

ST = {}
function Out(fmt, ...) print("ST " .. string.format(fmt, ...)) end
function Now() return Timer.Now() end

-- 0. Environment ------------------------------------------------------------
Out("env %s load=%s sethook=%s clock=%s pack=%s mem=%.0fkB",
  _VERSION, tostring(load ~= nil), tostring(debug ~= nil and debug.sethook ~= nil),
  tostring(os.clock ~= nil), tostring(string.pack ~= nil), collectgarbage("count"))

-- instruction counter, if the sandbox allows debug.sethook
function Count(f, ...)
  if not (debug and debug.sethook) then return -1 end
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1)
  f(...)
  debug.sethook()
  return n
end

-- Steps run one after the other, each step in its own timer events.
Steps = {}
function NextStep()
  local s = table.remove(Steps, 1)
  if s then Timer.CallAfter(s, 0.05) end
end

-- 1. Timer granularity ------------------------------------------------------
function TestTimer(delay, label, after)
  local n, t0 = 0, Now()
  local function tick()
    n = n + 1
    if n < 200 then Timer.CallAfter(tick, delay)
    else
      Out("timer %s: %.3f ms per event (200 events)", label, (Now() - t0) * 1000 / 200)
      after()
    end
  end
  Timer.CallAfter(tick, delay)
end
table.insert(Steps, function() TestTimer(0, "CallAfter(0)", NextStep) end)
table.insert(Steps, function() TestTimer(0.001, "CallAfter(0.001)", NextStep) end)

-- 2. Build the neural-style kernel: y = W x, W shared from 64 values -------
-- (the form the generated network code will take: 2 Lua instructions per MAC)
NIN, NOUT = 128, 150
Lvl = {}
for i = 0, 63 do Lvl[i + 1] = string.format("%.6f", -1 + 2 * i / 63) end
Src = {}
Seed = 12345
function Rand() Seed = (Seed * 1103515245 + 12345) % 2147483648; return Seed end
function GenRows(i0, i1)
  for i = i0, i1 do
    local t = {}
    for k = 1, NIN do t[k] = "x" .. k .. "*" .. Lvl[Rand() % 64 + 1] end
    Src[#Src + 1] = "y[" .. i .. "]=" .. table.concat(t, "+")
  end
end
Kernel = nil
table.insert(Steps, function()
  local row, t0, tgen = 1, Now(), 0
  local function gen()
    local a = Now()
    GenRows(row, math.min(row + 9, NOUT)); row = row + 10
    tgen = tgen + (Now() - a)
    if row <= NOUT then Timer.CallAfter(gen, 0) return end
    local names = {}
    for k = 1, NIN do names[k] = "x" .. k end
    local code = "return function(x,y) local " .. table.concat(names, ",") ..
      "=table.unpack(x,1," .. NIN .. ")\n" .. table.concat(Src, "\n") .. "\nend"
    local c0 = Now()
    if not load then Out("load() missing: generated code impossible"); NextStep(); return end
    local f, err = load(code)
    if not f then Out("load failed: %s", tostring(err)); NextStep(); return end
    Kernel = f()
    Out("compile: %d bytes of Lua in %.1f ms (generation %.1f ms)", #code, (Now() - c0) * 1000, tgen * 1000)
    NextStep()
  end
  Timer.CallAfter(gen, 0)
end)

X, Y = {}, {}
for k = 1, NIN do X[k] = (k % 7) / 7 - 0.4 end
MACS = NIN * NOUT

-- 3. Kernel speed: 2 kernels per event (~77k instructions) ----------------
function TestKernel(perEvent, events, label, after)
  local n, busy, t0 = 0, 0, Now()
  local c0 = os.clock and os.clock() or 0
  local function ev()
    local a = Now()
    for r = 1, perEvent do Kernel(X, Y) end
    busy = busy + (Now() - a)
    n = n + 1
    if n < events then Timer.CallAfter(ev, 0) return end
    local wall = Now() - t0
    local macs = MACS * perEvent * events
    Out("%s: %.3f ms busy per event, %.1f ns per MAC, %.1f M MAC/s busy, %.1f M MAC/s through timers (duty %.0f%%)",
      label, busy * 1000 / events, busy * 1e9 / macs, macs / busy / 1e6, macs / wall / 1e6, 100 * busy / wall)
    after()
  end
  Timer.CallAfter(ev, 0)
end
table.insert(Steps, function()
  if not Kernel then NextStep() return end
  local c = Count(function() Kernel(X, Y) Kernel(X, Y) end)
  Out("kernel event = %d Lua instructions (%.2f per MAC)", c, c / (2 * MACS))
  TestKernel(2, 200, "kernel x2", NextStep)
end)

-- 4. Plain table matvec for comparison -------------------------------------
Wt = {}
for i = 1, 100 do local r = {}; for k = 1, NIN do r[k] = (Rand() % 64) / 32 - 1 end; Wt[i] = r end
function MatVec(W, x, y, m, n)
  for i = 1, m do local r, s = W[i], 0.0
    for k = 1, n do s = s + r[k] * x[k] end
    y[i] = s end
end
table.insert(Steps, function()
  local c = Count(MatVec, Wt, X, Y, 100, NIN)
  local n, busy, t0 = 0, 0, Now()
  local function ev()
    local a = Now()
    MatVec(Wt, X, Y, 100, NIN)
    busy = busy + (Now() - a); n = n + 1
    if n < 200 then Timer.CallAfter(ev, 0) return end
    Out("table matvec: %d instr per event, %.3f ms busy per event, %.1f ns per MAC",
      c, busy * 1000 / 200, busy * 1e9 / (200 * 100 * NIN))
    NextStep()
  end
  Timer.CallAfter(ev, 0)
end)

-- 5. Maths library + memory -------------------------------------------------
-- 2,000 calls per event (~14k instructions). 1.0 ran 20,000 sin calls (~140k instructions) in one event,
-- and the Core stopped the script with "Max execution limits exceeded" (2026-12-02).
table.insert(Steps, function()
  local s, n, tsin, texp = 0, 0, 0, 0
  local function ev()
    local a = Now()
    for i = 1, 2000 do s = s + math.sin(i * 0.001) end
    tsin = tsin + (Now() - a)
    a = Now()
    for i = 1, 2000 do s = s + math.exp(-i * 0.0001) end
    texp = texp + (Now() - a)
    n = n + 1
    if n < 10 then Timer.CallAfter(ev, 0) return end
    Out("math: sin %.0f ns, exp %.0f ns", tsin * 1e9 / 20000, texp * 1e9 / 20000)
    NextStep()
  end
  Timer.CallAfter(ev, 0)
end)
table.insert(Steps, function()
  local big = {}
  local m0 = collectgarbage("count")
  local i = 0
  local function fill()
    for k = 1, 5000 do i = i + 1; big[i] = i * 0.5 end  -- ~6 instructions each: 20,000 was ~120k per event
    if i < 2000000 then Timer.CallAfter(fill, 0) return end
    Out("memory: 2M numbers = %.1f MB of Lua heap (total heap %.1f MB)",
      (collectgarbage("count") - m0) / 1024, collectgarbage("count") / 1024)
    big = nil; collectgarbage()
    NextStep()
  end
  Timer.CallAfter(fill, 0)
end)

-- 6. Optional ramp: one heavy event at a time --------------------------------
if RAMP then
  local sizes = {1, 2, 4, 8, 16, 32, 64}   -- kernel calls per event (~38k instr each)
  for _, k in ipairs(sizes) do
    table.insert(Steps, function()
      Out("ramp: starting one event of %d kernels (~%dk instructions)...", k, k * 38)
      local a = Now()
      for r = 1, k do Kernel(X, Y) end
      Out("ramp: %d kernels survived, %.2f ms", k, (Now() - a) * 1000)
      NextStep()
    end)
  end
end

table.insert(Steps, function() Out("SPEEDTEST DONE") end)
Out("speed test started")
NextStep()
