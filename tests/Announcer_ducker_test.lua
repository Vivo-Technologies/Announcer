-- Offline test for the Announcer 1.4 ducker pass-through
-- (run: py <KIT>/tools/run_test.py tests/Announcer_ducker_test.lua)
-- Covers: pins, embedded mixer and wiring for None / Mono / Stereo / Multi-channel and the named player, the
-- Setup page layout, straight-through routing at start, ducking that follows Announcing (attack/release ramps),
-- Duck Level and Bypass.

dofile("helpers.lua")

local function P(player, ducker, chans)
  return {["Audio Player"] = {Value = player}, ["Message Slots"] = {Value = 5}, ["Ducker"] = {Value = ducker},
    ["Ducker Channels"] = {Value = chans or 4}, ["Max Message Length"] = {Value = 200},
    ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false}}
end

--*** run time (stereo, built-in) ***
Properties = P("Built-in", "Stereo")
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played = 0
Player.play.EventHandler = function() Played = Played + 1; Player.playing.Boolean = true end
Player.stop.EventHandler = function() Player.playing.Boolean = false end
local names = {}
for i = 1, 3 do
  for o = 1, 2 do
    names[#names + 1] = "input." .. i .. ".output." .. o .. ".mute"
    names[#names + 1] = "input." .. i .. ".output." .. o .. ".gain"
  end
  names[#names + 1] = "input." .. i .. ".gain"
  names[#names + 1] = "input." .. i .. ".mute"
end
for o = 1, 2 do
  names[#names + 1] = "output." .. o .. ".gain"
  names[#names + 1] = "output." .. o .. ".mute"
end
Duck = Mock.DefineComponent("Duck", names)
for _, n in ipairs(names) do   -- a fresh mixer: everything muted and turned down
  Duck[n].Value = n:find("mute") and 1 or -100
end
Controls.Rate.Value = 100
Controls.APIKey.String = "K"
Controls.Region.String = "eastus"
Controls.ChimeStyle.String = "None"
Controls.DuckLevel.Value = -20
Controls.DuckBypass.Boolean = false
Mock.LoadScript("../Announcer.qplug")
Mock.Advance(0.01)   -- routing runs in its own event just after start-up

--*** design time ***
local function PinNames(props)
  local t = {}
  for _, p in ipairs(GetPins(props)) do
    t[p.Name] = p.Direction
  end
  return t
end
local function Find(list, name)
  for _, c in ipairs(list) do
    if c.Name == name then
      return c
    end
  end
end

local none = P("Built-in", "None")
AssertEq(#GetPins(none), 1, "no ducker: only Audio Output")
AssertEq(#GetComponents(none), 1, "no ducker: only the player")
AssertEq(Find(GetControls(none), "DuckLevel"), nil, "no ducker controls without a ducker")

local mono = PinNames(P("Built-in", "Mono"))
AssertEq(mono["Program In"], "input", "mono in pin")
AssertEq(mono["Program Out"], "output", "mono out pin")
local st = P("Built-in", "Stereo")
local sp = PinNames(st)
AssertEq(sp["Program In L"], "input", "stereo L in")
AssertEq(sp["Program Out R"], "output", "stereo R out")
AssertEq(sp["Audio Output"], nil, "no message-only output with a ducker")
local mx = Find(GetComponents(st), "Duck")
AssertEq(mx.Type, "mixer", "ducker is an embedded mixer")
AssertEq(mx.Properties.n_inputs, 3, "stereo: 2 program + message inputs")
AssertEq(mx.Properties.n_outputs, 2, "stereo: 2 outputs")
local wires = {}
for _, w in ipairs(GetWiring(st)) do
  wires[w[1]] = table.concat(w, "|", 2)
end
AssertEq(wires["Player Track 1"], "Duck Input 3", "player feeds the mixer only")
AssertEq(wires["Program In L"], "Duck Input 1", "L in -> mixer 1")
AssertEq(wires["Duck Output 2"], "Program Out R", "mixer 2 -> R out")

local multi = P("Built-in", "Multi-channel", 8)
AssertEq(#GetPins(multi), 16, "8 ch: 8 in, 8 out")
AssertEq(PinNames(multi)["Program In 8"], "input", "multi pin names numbered")
local named = P("Named Component", "Stereo")
AssertEq(#GetPins(named), 4, "named player: program pins only")
mx = Find(GetComponents(named), "Duck")
AssertEq(mx.Properties.n_inputs, 2, "named player: no message input")
AssertEq(#GetWiring(named), 4, "named player: program wiring only")
AssertEq(Find(GetControls(st), "DuckMsgLevel"), nil, "no separate ducker Message Level (Level is the message volume)")
Assert(Find(GetControls(none), "ChimeLevel") ~= nil, "Chime Level always there")
Assert(Find(GetControls(named), "DuckLevel") ~= nil, "named player still has Duck Level")

local rp = P("Built-in", "Stereo")
rp["Ducker Channels"].IsHidden = false
RectifyProperties(rp)
AssertEq(rp["Ducker Channels"].IsHidden, true, "channel count hidden unless Multi-channel")
rp["Ducker"].Value = "Multi-channel"
RectifyProperties(rp)
AssertEq(rp["Ducker Channels"].IsHidden, false, "channel count shown for Multi-channel")

-- Setup page: every ducker control placed inside the page, page taller
for _, player in ipairs({"Built-in", "Named Component"}) do
  local pr = P(player, "Multi-channel", 16)
  pr["page_index"] = {Value = 4}
  local layout = GetControlLayout(pr)
  local h = (player == "Named Component" and 496 or 466) + 44 + 66
  for name, c in pairs(layout) do
    Assert(c.Size[1] >= 0 and c.Size[2] >= 0, player .. ": non-negative size " .. name)
    Assert(c.Position[2] + c.Size[2] <= h, player .. ": inside the page " .. name)
    Assert(c.Position[1] + c.Size[1] <= 560, player .. ": inside the width " .. name)
  end
  Assert(layout["DuckLevel"] ~= nil, player .. ": Duck Level on Setup")
  Assert(layout["DuckBypass"] ~= nil, player .. ": Bypass on Setup")
  AssertEq(layout["DuckBypass"].ButtonStyle, "Toggle", player .. ": Bypass latches")
  AssertEq(layout["DuckBypass"].Legend, "Bypass", player .. ": Bypass legend")
  Assert(layout["Level"] ~= nil and layout["ChimeLevel"] ~= nil, player .. ": Message and Chime volume on Setup")
end


AssertEq(Duck["input.1.output.1.mute"].Boolean, false, "L passes to L")
AssertEq(Duck["input.2.output.2.mute"].Boolean, false, "R passes to R")
AssertEq(Duck["input.1.output.2.mute"].Boolean, true, "L does not reach R")
AssertEq(Duck["input.2.output.1.mute"].Boolean, true, "R does not reach L")
AssertEq(Duck["input.3.output.1.mute"].Boolean, false, "message reaches L")
AssertEq(Duck["input.3.output.2.mute"].Boolean, false, "message reaches R")
AssertEq(Duck["input.1.output.1.gain"].Value, 0, "crosspoint at 0 dB")
AssertEq(Duck["output.2.gain"].Value, 0, "output at 0 dB")
AssertEq(Duck["output.1.mute"].Boolean, false, "output unmuted")
AssertEq(Duck["input.1.gain"].Value, 0, "program at 0 dB when idle")
AssertEq(Duck["input.3.gain"].Value, 0, "message input at 0 dB (volume is the player Level)")

-- make message 1 and play it: the program ducks while Announcing, then comes back
Controls.MessageList.String = Controls.MessageList.Choices[1]
Mock.Fire(Controls.MessageList)
Mock.Press(Controls.MsgText, "Hello")
Controls.Voice.String = "en-US-JennyNeural"
Mock.Press(Controls.Make)
Reply(200, MakeWav(2))
for _ = 1, 20 do Mock.Advance(0.1) end   -- the preview starts
Player.playing.Boolean = false           -- and ends
for _ = 1, 20 do Mock.Advance(0.1) end
AssertEq(Controls.Announcing.Boolean, false, "idle after the preview")
AssertEq(Duck["input.1.gain"].Value, 0, "program back after the preview")

Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[1], false)
AssertEq(Controls.Announcing.Boolean, true, "Announcing on at once")
AssertEq(Duck["input.1.gain"].Value, -20, "L ducked to Duck Level")
AssertEq(Duck["input.2.gain"].Value, -20, "R ducked to Duck Level")
AssertEq(Duck["input.1.gain"].RampTime, DuckAttack, "ducks with the attack ramp")
AssertEq(Duck["input.3.gain"].Value, 0, "message untouched by ducking")

Mock.Press(Controls.DuckLevel, -30)
AssertEq(Duck["input.1.gain"].Value, -30, "Duck Level change applies while announcing")
Mock.Press(Controls.DuckBypass, true)
AssertEq(Duck["input.1.gain"].Value, 0, "Bypass restores the program")
Mock.Press(Controls.DuckBypass, false)
AssertEq(Duck["input.1.gain"].Value, -30, "Bypass off ducks again")

for _ = 1, 20 do Mock.Advance(0.1) end
Player.playing.Boolean = false           -- the clip ends
for _ = 1, 20 do Mock.Advance(0.1) end   -- and the tail
AssertEq(Controls.Announcing.Boolean, false, "Announcing off after the tail")
AssertEq(Duck["input.1.gain"].Value, 0, "program restored")
AssertEq(Duck["input.1.gain"].RampTime, DuckRelease, "restores with the release ramp")

-- Stop mid-message restores the program at once
Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[1], false)
AssertEq(Duck["input.2.gain"].Value, -30, "ducked again")
Mock.Press(Controls.Stop)
AssertEq(Controls.Announcing.Boolean, false, "Stop ends Announcing")
AssertEq(Duck["input.2.gain"].Value, 0, "Stop restores the program")

--*** cost: 16-channel start-up stays well inside the per-event execution limit ***
local function Cost(f)
  local n = 0
  debug.sethook(function() n = n + 1 end, "", 1)
  f()
  debug.sethook()
  return n
end
DuckChans, DuckMsgIn, DuckCache, DuckMissing = 16, 17, {}, {}
local big = {}
for i = 1, 17 do
  for o = 1, 16 do
    big[#big + 1] = "input." .. i .. ".output." .. o .. ".mute"
    big[#big + 1] = "input." .. i .. ".output." .. o .. ".gain"
  end
  big[#big + 1] = "input." .. i .. ".gain"
  big[#big + 1] = "input." .. i .. ".mute"
end
for o = 1, 16 do
  big[#big + 1] = "output." .. o .. ".gain"
  big[#big + 1] = "output." .. o .. ".mute"
end
Duck = Mock.DefineComponent("Duck", big)
local first = Cost(RouteDucker)
Assert(first < 45000, "16 ch first routing under 45k instructions (got " .. first .. ")")
AssertEq(Duck["input.17.output.16.mute"].Boolean, false, "16 ch: message reaches output 16")
AssertEq(Duck["input.3.output.4.mute"].Boolean, true, "16 ch: 3 does not reach 4")
Assert(Cost(function() SetAnnouncing(true) end) < 3000, "16 ch duck is cheap")
AssertEq(Duck["input.16.gain"].Value, -30, "16 ch: channel 16 ducked")
SetAnnouncing(false)

--*** a missing mixer control is a fault, not a silent green status ***
DuckChans, DuckMsgIn, DuckCache, DuckMissing = 2, 3, {}, {}
Duck = Mock.DefineComponent("Duck", {"input.1.gain"})
local realCtl = PlayerCtl   -- the mock's Controls table invents any name, so look only in the Duck block
PlayerCtl = function(p, n) if p.name == "Duck" then return rawget(Duck, n) end return realCtl(p, n) end
RouteDucker()
PlayerCtl = realCtl
Assert(Controls.Status.String:find("Ducker control Duck%.") ~= nil, "missing control shown in Status")
AssertEq(StatusCode, 2, "missing control is a fault")
SetStatus(0, "Ready")
AssertEq(StatusCode, 2, "the ducker fault stays after an OK status")
Assert(Controls.Status.String:find("Ducker control"), "the fault text stays")
DuckMissing = {}
