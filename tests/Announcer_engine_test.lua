-- Offline test: the Core has a Natural Voice library, but the Voice Engine property is still Word Library
-- (a design saved with an older plugin version). Status must say to change the property, not "no library".

TMP = TMP or "."
Properties = {
  ["Voice Engine"] = {Value = "Word Library (On Core)"}, ["Audio Player"] = {Value = "Built-in"},
  ["Max Message Length"] = {Value = 500}, ["Cached Messages"] = {Value = 10}, ["Debug Print"] = {Value = false},
}
dir = {get = function() return {} end, create = function() end}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Controls.Rate.Value = 100
Mock.LoadScript("../Announcer.qplug")
AssertEq(StatusCode, 3, "nothing on the Core yet")
Assert(Controls.Status.String:find("upload words.wav", 1, true) ~= nil, "empty Core: upload hint")

-- put a (tiny) units library on the "Core"
os.execute('mkdir "' .. TMP .. '/eng_lib/kokoro_heart" 2>nul')
os.execute('mkdir -p "' .. TMP .. '/eng_lib/kokoro_heart" 2>/dev/null')
local fh = io.open(TMP .. "/eng_lib/kokoro_heart/index.json", "wb")
fh:write('{"type":"units","rate":24000,"label":"Heart (US, female)","vocab":["hi"],"words":{"hi":[1]},' ..
  '"u":{"s":[44],"n":[4800],"sid":[1],"p":[2],"ini":[1],"prv":[0],"nxt":[0],' ..
  '"f0s":[200],"f0e":[200],"es":[-20],"ee":[-20],"fb":[0]}}')
fh:close()
WordLibDir = TMP .. "/eng_lib"
dir.get = function() return {{name = "kokoro_heart", type = "directory"}} end
LoadLibraries()
AssertEq(StatusCode, 3, "wrong engine is a fault")
local s = Controls.Status.String
Assert(s:find("Natural Voice (On Core)", 1, true) ~= nil, "status names the engine to pick: " .. s)
Assert(s:find("No voice library", 1, true) == nil, "status no longer claims the library is missing")

Controls.Message.String = "hello"
Mock.Press(Controls.Announce)
Assert(Controls.Status.String:find("Voice Engine property", 1, true) ~= nil, "Announce repeats the hint: " ..
  Controls.Status.String)
