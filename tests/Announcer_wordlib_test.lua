-- Offline runtime test for Announcer.qplug, Word Library engine + Built-in player
-- Uses a REAL library made by wordlib\generate_wordlib.py: set WORDLIB_ROOT to the folder that holds <name>\
-- (default: ..\wordlib\out). Writes the joined announcement to OUT_DIR so it can be listened to.
-- Covers: numbers / ordinals / times / symbols to words, tokenizing and pauses, lookup fallbacks, spelling unknown
-- words, WAV header and length, Rate scaling the pauses, a full Announce, cache hit, missing library, cost.

WORDLIB_ROOT = WORDLIB_ROOT or "../wordlib/out"
LIB_NAME = LIB_NAME or "lessac300"
OUT_DIR = OUT_DIR or "../wordlib/out"

Properties = {
  ["Voice Engine"] = {Value = "Word Library (On Core)"}, ["Audio Player"] = {Value = "Built-in"},
  ["Max Message Length"] = {Value = 500}, ["Cached Messages"] = {Value = 10}, ["Debug Print"] = {Value = false},
}
dir = {get = function(p)
  if p == WORDLIB_ROOT then
    return {{name = LIB_NAME, type = "directory"}, {name = "readme.txt", type = "file"}}
  end
  return {}
end, create = function() end}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played = 0
Player.play.EventHandler = function() Played = Played + 1; Player.playing.Boolean = true end
Controls.Rate.Value = 100

Mock.LoadScript("../Announcer.qplug")
AssertEq(StatusCode, 3, "no library in media/ -> not present")
AssertEq(Controls.Voice.String, "", "no voices yet")

-- point the plugin at the real library and a real output folder
WordLibDir = WORDLIB_ROOT
CacheDir = OUT_DIR
LoadCache()
ClearCache()  -- start from an empty cache folder every run
Mock.Press(Controls.RefreshVoices)
AssertEq(StatusCode, 0, "library found")
AssertEq(#Controls.Voice.Choices, 1, "one library (files ignored)")
Assert(Libraries[LIB_NAME] ~= nil and Libraries[LIB_NAME].rate == 22050, "library loaded at 22050 Hz")

--*** numbers ***
AssertEq(NumberWords(0), "zero", "0")
AssertEq(NumberWords(13), "thirteen", "13")
AssertEq(NumberWords(45), "forty five", "45")
AssertEq(NumberWords(100), "one hundred", "100")
AssertEq(NumberWords(2026), "two thousand twenty six", "2026")
AssertEq(NumberWords(1000001), "one million one", "1000001")
AssertEq(OrdinalWords(1), "first", "1st")
AssertEq(OrdinalWords(3), "third", "3rd")
AssertEq(OrdinalWords(21), "twenty first", "21st")
AssertEq(OrdinalWords(40), "fortieth", "40th")
AssertEq(OrdinalWords(12), "twelfth", "12th")
AssertEq(TimeWords("10", "30"), "ten thirty", "10:30")
AssertEq(TimeWords("9", "05"), "nine oh five", "9:05")
AssertEq(TimeWords("3", "00"), "three o'clock", "3:00")

local function Flat(text)
  local t = {}
  for _, tok in ipairs(Tokenize(text)) do
    t[#t + 1] = tok[1] == "w" and tok[2] or ("<" .. tok[2] .. ">")
  end
  return table.concat(t, " ")
end
AssertEq(Flat("Room 10, 3rd floor at 10:30am & 2:05 PM."),
  "room ten <comma> third floor at ten thirty #a #m and two oh five #p #m", "times, ordinals, symbols")
AssertEq(Flat("Lobby closes at 5pm! Thanks, everyone."), "lobby closes at five #p #m <stop> thanks <comma> everyone",
  "am/pm, pauses, trailing pause dropped")
AssertEq(Flat("50% off ... , well-known it's 1,250 people; 3.75"),
  "fifty percent off <stop> well known it's one thousand two hundred fifty people <stop> three point seven five",
  "percent, repeated punctuation -> one pause, hyphen, thousands, decimal")
AssertEq(Flat("Don\226\128\153t run"), "don't run", "curly apostrophe")

--*** lookup fallbacks ***
local W = {["the"] = {1, 2}, ["room"] = {1, 2}, ["box"] = {1, 2}, ["dont"] = {1, 2}, ["#a"] = {1, 2}, ["#b"] = {1, 2}}
local k, sp = LookupWord(W, "rooms")
Assert(k[1] == "room" and not sp, "plural -> base")
k, sp = LookupWord(W, "boxes")
Assert(k[1] == "box" and not sp, "-es plural -> base")
k, sp = LookupWord(W, "room's")
Assert(k[1] == "room" and not sp, "possessive -> base")
k, sp = LookupWord(W, "don't")
Assert(k[1] == "dont" and not sp, "apostrophe dropped")
k, sp = LookupWord(W, "abba")
Assert(sp and #k == 4 and k[1] == "#a" and k[2] == "#b", "unknown -> spelled")

--*** build ***
local lib = Libraries[LIB_NAME]
local wav, spelled = BuildSpeech(lib, "Attention please. The meeting will start in ten minutes, thank you. Zorbex.", 100)
Assert(wav ~= nil, "built")
AssertEq(wav:sub(1, 4), "RIFF", "RIFF")
local _, riffLen, _, _, _, fmt, ch, sr, _, _, bits, _, dataLen = string.unpack("<c4I4c4c4I4I2I2I4I4I2I2c4I4", wav)
Assert(fmt == 1 and ch == 1 and sr == 22050 and bits == 16, "PCM mono 22050 16-bit header")
AssertEq(dataLen, #wav - 44, "data length")
AssertEq(riffLen, #wav - 8, "RIFF length")
Assert(#spelled == 1 and spelled[1] == "zorbex", "unknown word reported (" .. table.concat(spelled, ",") .. ")")
local secs = dataLen / 2 / sr
Assert(secs > 3 and secs < 12, "plausible length " .. string.format("%.1f s", secs))
local fast = BuildSpeech(lib, "Attention please. The meeting will start in ten minutes, thank you.", 200)
local slow = BuildSpeech(lib, "Attention please. The meeting will start in ten minutes, thank you.", 50)
Assert(#fast < #slow, "Rate shortens the pauses")
local bad = BuildSpeech({path = "nope/words.wav", rate = 22050, words = {}}, "hi", 100)
Assert(bad == nil, "missing words.wav -> error")

--*** full announce through the plugin ***
local msg = "Attention please. The meeting in conference room 3 will start at 10:30, thank you."
Mock.Press(Controls.Message, msg)
local n = 0
debug.sethook(function() n = n + 1 end, "", 1)
Mock.Press(Controls.Announce)
debug.sethook()
Mock.realprint("Lua instructions for a word-library announce: " .. n)
Assert(n < 100000, "announce stays well under the watchdog (" .. n .. ")")
local file = CacheFile(EngineWordLib, LIB_NAME, 100, msg)
Assert(FsExists(OUT_DIR .. "/" .. file), "joined WAV written")
AssertEq(Player.filename.String, "Announce/" .. file, "player filename")
Mock.Advance(1)
AssertEq(Played, 1, "played")
Player.playing.Boolean = false
Mock.Advance(0.5)
AssertEq(StatusCode, 0, "ready, nothing spelled")
-- copy for listening
local fh = io.open(OUT_DIR .. "/sample_announcement.wav", "wb")
fh:write(FsRead(OUT_DIR .. "/" .. file))
fh:close()

-- unknown word: plays, then Ready with a note
Mock.Press(Controls.Message, "Welcome Zorbex")
Mock.Press(Controls.Announce)
Mock.Advance(1)
Player.playing.Boolean = false
Mock.Advance(0.5)
AssertEq(StatusCode, 1, "spelled words -> note")
Assert(Controls.Status.String:find("zorbex", 1, true), "note names the word")

-- repeat = cache
Mock.Press(Controls.Message, msg)
Mock.Press(Controls.Announce)
Mock.Advance(0.5)
AssertEq(Played, 3, "cached replay")

--*** phrase planning: longest phrase wins, sentence-final variant before a stop ***
do
  local W = {["thank you"] = {1, 2}, ["thank you for your patience"] = {1, 2}, ["thank"] = {1, 2}, ["you"] = {1, 2},
    ["for"] = {1, 2}, ["room"] = {1, 2}, ["room$"] = {1, 2}, ["the"] = {1, 2}, ["please"] = {1, 2}, ["#i"] = {1, 2}, ["#s"] = {1, 2}}
  local function Keys(text)
    local out = {}
    for _, u in ipairs(PlanUnits(W, Tokenize(text))) do
      out[#out + 1] = u.pause and ("<" .. u.pause .. ">") or table.concat(u.keys, "+")
    end
    return table.concat(out, " | ")
  end
  AssertEq(Keys("Thank you for your patience."), "thank you for your patience", "longest phrase")
  AssertEq(Keys("Thank you, please."), "thank you | <comma> | please", "shorter phrase, then word")
  AssertEq(Keys("The room. The room is"), "the | room$ | <stop> | the | room | #i+#s", "final variant only before a stop")
  AssertEq(Keys("for the room"), "for | the | room$", "last word of the message is final")
end
