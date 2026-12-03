-- Offline runtime test for Announcer.qplug 1.0 (message bank, Built-in player)
-- (run: py <KIT>/tools/run_test.py tests/Announcer_test.lua)
-- Covers: design time (controls, layouts per page), pure helpers, Azure and Google requests, editing a slot,
-- Make -> save WAV -> play, remake replaces the file, service errors, Play page buttons, Make Changed queue,
-- Delete (two presses, timeout), Stop clears the queue, persistence across a restart, Load Voices.

dofile("helpers.lua")
Properties = {
  ["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 5}, ["Max Message Length"] = {Value = 60},
  ["Voice Languages"] = {Value = "en,es"}, ["Debug Print"] = {Value = false},
}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Played, Stopped = 0, 0
Player.play.EventHandler = function() Played = Played + 1; Player.playing.Boolean = true end
Player.stop.EventHandler = function() Stopped = Stopped + 1; Player.playing.Boolean = false end
Controls.Rate.Value = 100  -- Designer DefaultValues (the mock starts at 0)

LoadPlugin()

--*** design time ***
local function Props(player, slots, page)
  return {["Audio Player"] = {Value = player}, ["Message Slots"] = {Value = slots}, ["page_index"] = {Value = page}}
end
local names, plays = {}, 0
for _, c in ipairs(GetControls(Props("Built-in", 50))) do
  names[c.Name] = c
end
AssertEq(names.PlayButton.Count, 50, "one Play button per slot")
AssertEq(names.PlayerName, nil, "no player name control for the built-in player")
Assert(names.APIKey and names.Region and names.Service, "service controls")
local laidOut = {}
for page = 1, #PageNames do
  for _, player in ipairs({"Built-in", "Named Component"}) do
    local layout = GetControlLayout(Props(player, 50, page))
    for k in pairs(layout) do
      local base = k:match("^(.-) %d+$") or k
      Assert(names[base] or (base == "PlayerName" and player == "Named Component"), "layout name declared: " .. k)
      laidOut[base] = true
      if base == "PlayButton" then plays = plays + 1 end
    end
  end
end
for n in pairs(names) do
  Assert(laidOut[n], "control laid out somewhere: " .. n)
end
AssertEq(plays, 100, "50 Play buttons on the Play page (both player modes)")
AssertEq(GetControlLayout(Props("Built-in", 50, 2))["PlayButton 1"].ButtonStyle, "Momentary",
  "Play page buttons are momentary in the layout (Trigger there sends only a pulse)")
AssertEq(#GetPages(Props("Built-in", 50)), 4, "four pages")
-- every control and graphic has a non-negative size inside its page (Designer: "Width and Height must be
-- non-negative" when one does not), at the smallest and largest slot counts, both player modes
for page = 1, #PageNames do
  for _, player in ipairs({"Built-in", "Named Component"}) do
    for _, slots in ipairs({2, 50}) do
      local layout, graphics = GetControlLayout(Props(player, slots, page))
      local items = {}
      for k, v in pairs(layout) do items[#items + 1] = {k, v} end
      for i, g in ipairs(graphics) do items[#items + 1] = {"graphic " .. i .. " " .. tostring(g.Text or g.Type), g} end
      local bw, bh = graphics[1].Size[1], graphics[1].Size[2]
      for _, it in ipairs(items) do
        local name, v = it[1], it[2]
        local where = PageNames[page] .. "/" .. player .. "/" .. slots .. ": " .. name
        Assert(v.Size and v.Size[1] >= 0 and v.Size[2] >= 0, "non-negative size: " .. where)
        Assert(v.Position and v.Position[1] >= 0 and v.Position[2] >= 0, "on the page: " .. where)
        Assert(v.Position[1] + v.Size[1] <= bw and v.Position[2] + v.Size[2] <= bh, "inside the page: " .. where)
      end
    end
  end
end

--*** start-up ***
AssertEq(StatusCode, 3, "no key -> status 3")
Assert(Controls.Status.String:find("API key"), "asks for the key")
AssertEq(Controls.Service.String, "Azure Speech", "Azure by default")
AssertEq(#Controls.Voice.Choices, 14, "built-in Azure voices")
AssertEq(#Controls.MessageList.Choices, 5, "one list entry per slot")
AssertEq(Controls.MessageList.Choices[1], "01  (empty)", "empty entry")
AssertEq(Controls.Voice.String, "Ava (US, female)", "default voice shown")
Assert(Controls.PlayButton[1].IsDisabled, "Play button disabled until made")

--*** pure ***
AssertEq(CleanText("  Pool\r\n closes\t now ", 100), "Pool closes now", "clean whitespace")
AssertEq(CleanText("abc\195\169def", 4), "abc", "cut never splits a UTF-8 char")
AssertEq(XmlEscape("A&B <c> 'd' \"e\""), "A&amp;B &lt;c&gt; &apos;d&apos; &quot;e&quot;", "xml escape")
AssertEq(LangOf("en-US-AvaMultilingualNeural"), "en-US", "lang of Azure id")
AssertEq(LangOf("es-US-Neural2-A"), "es-US", "lang of Google id")
AssertEq(ServiceOf("en-GB-RyanNeural"), "Azure Speech", "Azure id")
AssertEq(ServiceOf("en-US-Chirp3-HD-Aoede"), "Google Cloud TTS", "Google id")
AssertEq(WavSeconds(MakeWav(2)), 2.0, "wav length")
AssertEq(WavSeconds("nope"), nil, "not a wav")
AssertEq(WavSeconds(MakeWav(1, true)), 1.0, "wav with a LIST chunk and data size 0")
AssertEq(SlotOfEntry("07  Pool closing"), 7, "slot from list entry")
AssertEq(SlotState({text = ""}), "empty", "empty slot")
AssertEq(SlotState({text = "hi", rate = 100, voice = "v"}), "draft", "draft slot")
AssertEq(SlotState({text = "hi", rate = 100, voice = "v", file = "f", made = {text = "hi", rate = 100, voice = "v"}}),
  "made", "made slot")
AssertEq(SlotState({text = "hi!", rate = 100, voice = "v", file = "f", made = {text = "hi", rate = 100, voice = "v"}}),
  "changed", "edited slot")
AssertEq(SlotLabel({name = "", text = "The pool will close in fifteen minutes"}, 12), "The pool wil...", "label cut")

--*** requests ***
local r, e = BuildRequest({service = "Azure Speech", key = "", region = "eastus"}, "Hi", "en-US-GuyNeural", 100)
AssertEq(r, nil, "no Azure key -> no request")
Assert(e:find("Azure key"), "says what is missing")
r = BuildRequest({service = "Azure Speech", key = " K1 ", region = "westus2"}, "Fish & chips", "en-GB-RyanNeural", 100)
AssertEq(r.Url, "https://westus2.tts.speech.microsoft.com/cognitiveservices/v1", "Azure URL")
AssertEq(r.Headers["Ocp-Apim-Subscription-Key"], "K1", "key trimmed")
AssertEq(r.Headers["X-Microsoft-OutputFormat"], "riff-48khz-16bit-mono-pcm", "48 kHz WAV")
AssertEq(r.Data, "<speak version='1.0' xml:lang='en-GB'><voice name='en-GB-RyanNeural'>Fish &amp; chips</voice></speak>",
  "SSML, no prosody at 100%")
r = BuildRequest({service = "Azure Speech", key = "K1", region = "eastus"}, "Hi", "en-US-GuyNeural", 90)
Assert(r.Data:find("<prosody rate='%-10%%'>Hi</prosody>"), "speed 90% -> rate -10%")
r = BuildRequest({service = "Google Cloud TTS", key = "a b", region = ""}, "Hi", "en-US-Neural2-J", 100)
AssertEq(r.Url, "https://texttospeech.googleapis.com/v1/text:synthesize", "Google URL carries no key")
AssertEq(r.Headers["X-Goog-Api-Key"], "a b", "Google key sent in a header")
local nr, nerr = BuildRequest({service = "Azure Speech", key = "K1", region = "evil.example/x?"}, "Hi", "en-US-GuyNeural", 100)
Assert(nr == nil and nerr:find("region"), "region with a host/path is refused (key would go elsewhere)")
nr, nerr = BuildRequest({service = "Azure Speech", key = "K1", region = "eastus"}, "Hi", "x'><evil", 100)
Assert(nr == nil and nerr:find("voice"), "voice id that breaks the SSML is refused")
local body = rapidjson.decode(r.Data)
AssertEq(body.voice.name, "en-US-Neural2-J", "Google voice")
AssertEq(body.voice.languageCode, "en-US", "Google language")
AssertEq(body.audioConfig.audioEncoding, "LINEAR16", "Google WAV")
AssertEq(body.audioConfig.sampleRateHertz, 48000, "Google 48 kHz")
AssertEq(body.audioConfig.speakingRate, nil, "no speakingRate at 100%")
body = rapidjson.decode(BuildRequest({service = "Google Cloud TTS", key = "k"}, "Hi", "en-US-Neural2-J", 125).Data)
AssertEq(body.audioConfig.speakingRate, 1.25, "speakingRate 1.25")

--*** edit a slot ***
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[2])
AssertEq(Sel, 2, "list selects slot 2")
Assert(Controls.SlotInfo.String:find("Message 2 of 5: empty"), "slot info")
Mock.Press(Controls.MsgText, "  The pool closes\nin fifteen minutes. ")
AssertEq(Bank[2].text, "The pool closes in fifteen minutes.", "text cleaned into the slot")
AssertEq(Controls.MsgText.String, Bank[2].text, "editor shows the cleaned text")
AssertEq(Controls.MessageList.Choices[2], "02  The pool closes in fif...  (not made)", "list shows draft")
Mock.Press(Controls.MsgName, "Pool Closing")
AssertEq(Controls.MessageList.Choices[2], "02  Pool Closing  (not made)", "list uses the name")
Assert(Files["media/Audio/Announcements/messages.json"]:find("fifteen minutes"), "bank saved")
AssertEq(Bank[2].voice, "en-US-AvaMultilingualNeural", "default voice stored")

--*** make without a key ***
Mock.http = nil
Mock.Press(Controls.Make)
AssertEq(Mock.http, nil, "no request without a key")
AssertEq(StatusCode, 3, "status asks for setup")

Mock.Press(Controls.APIKey, "AZKEY")
AssertEq(Controls.APIKey.String, "", "key box cleared at once (write-only)")
AssertEq(Controls.KeyState.String, "Key set", "a short key shows none of itself")
Assert(not Controls.Status.String:find("AZKEY"), "key not in Status")
Mock.Press(Controls.Region, "EastUS ")
AssertEq(Controls.Region.String, "eastus", "region tidied to lower case")
Assert(Files["media/Audio/Announcements/settings.json"]:find("AZKEY"), "key saved on the Core for a reboot")
Mock.Press(Controls.Region, "east.us/x")
AssertEq(StatusCode, 2, "bad region refused")
Assert(not Files["media/Audio/Announcements/settings.json"]:find("east.us"), "bad region not saved")
Mock.Press(Controls.Region, "eastus")
AssertEq(Redact("HTTP 401 for key AZKEY and AZKEY"), "HTTP 401 for key *** and ***", "Redact masks every copy")
SetStatus(1, "echo AZKEY")
Assert(not Controls.Status.String:find("AZKEY"), "SetStatus masks the key")

--*** make ***
Mock.Press(Controls.Make)
Assert(Mock.http and Mock.http.Url:find("eastus.tts.speech.microsoft.com"), "Azure request sent")
AssertEq(Mock.http.Method, "POST", "POST")
Assert(Controls.Busy.Boolean, "busy while making")
AssertEq(StatusCode, 5, "status: making")
Reply(200, MakeWav(2))
local f1 = Bank[2].file
Assert(f1 and f1:match("^Msg02_%x+%.wav$"), "file name " .. tostring(f1))
AssertEq(#Files["media/Audio/Announcements/" .. f1], #MakeWav(2), "WAV saved on the Core")
AssertEq(Bank[2].secs, 2.0, "length stored")
AssertEq(Controls.MessageList.Choices[2], "02  Pool Closing", "list: made")
Assert(not Controls.Busy.Boolean, "not busy")
Mock.Advance(0.6)
AssertEq(Played, 1, "new message plays once")
AssertEq(Player.root.String, "Audio/", "player root")
AssertEq(Player.filename.String, "Announcements/" .. f1, "player file")
Assert(Controls.Status.String:find("Playing message 2"), "status playing")
AssertEq(Controls.PlayButton[2].Legend, "Pool Closing", "Play button named")
Assert(not Controls.PlayButton[2].IsDisabled, "Play button enabled")
Assert(Controls.Storage.String:find("1 of 5 made"), "storage line")
Player.playing.Boolean = false
Mock.Advance(1)
AssertEq(Controls.Status.String, "Ready, 1 of 5 messages made", "ready after playing")

--*** edit and remake replaces the file ***
Mock.Press(Controls.Rate, 110)
AssertEq(Controls.MessageList.Choices[2], "02  Pool Closing  (edited)", "speed change marks edited")
Assert(#Controls.SlotInfo.String * 5.5 <= 326, "slot info fits its line: " .. Controls.SlotInfo.String)
Mock.Press(Controls.Make)
Assert(Mock.http.Data:find("rate='%+10%%'"), "remake uses the new speed")
Reply(200, MakeWav(3))
local f2 = Bank[2].file
Assert(f2 ~= f1, "new file name")
AssertEq(Files["media/Audio/Announcements/" .. f1], nil, "old file deleted")
Assert(Files["media/Audio/Announcements/" .. f2], "new file saved")

--*** service errors ***
Mock.Press(Controls.MsgText, "Lobby closes at nine.")
Mock.Press(Controls.Make)
Reply(401, "")
AssertEq(StatusCode, 2, "401 -> fault")
Assert(Controls.Status.String:find("check the API key"), "401 hint: " .. Controls.Status.String)
AssertEq(Bank[2].file, f2, "failed make keeps the old clip")
Mock.Press(Controls.Make)
Reply(0, nil, "timeout")
Assert(Controls.Status.String:find("No reply"), "no reply: " .. Controls.Status.String)
Mock.Press(Controls.Make)
Reply(429, '{"error":{"message":"quota"}}')
Assert(Controls.Status.String:find("allowance") and Controls.Status.String:find("quota"), "429 hint")
Mock.Press(Controls.Make)
Reply(200, "<html>")
Assert(Controls.Status.String:find("not a WAV"), "bad body")
Assert(not Controls.Busy.Boolean, "not busy after errors")

--*** Play page ***
Mock.Advance(1)
Played = 0
Mock.Press(Controls.PlayButton[1], true)
Mock.Press(Controls.PlayButton[1], false)
AssertEq(StatusCode, 1, "empty slot will not play")
Mock.Press(Controls.PlayButton[2], true)
Mock.Advance(0.2)
AssertEq(Played, 0, "nothing plays while the button is still down")
Mock.Press(Controls.PlayButton[2], false)
Mock.Advance(0.5)
AssertEq(Played, 1, "short press plays the clip once")
Assert(LoopSlot == nil, "short press does not loop")
Player.playing.Boolean = false
Mock.Advance(LoopGap + 1)
AssertEq(Played, 1, "a short press is not repeated")
AssertEq(Controls.PlayButton[2].Legend, "Pool Closing", "legend unchanged after a single play")

--*** hold countdown: let go early -> plays once and the button goes back to normal ***
Controls.LoopHold.Value = 3
Mock.Press(Controls.PlayButton[2], true)
Mock.Advance(1.2)
AssertEq(Controls.PlayButton[2].Legend, "Loop in 2", "3 s hold, 1.2 s in: 2 to go")
Mock.Press(Controls.PlayButton[2], false)
AssertEq(Controls.PlayButton[2].Legend, "Pool Closing", "released early: legend back")
AssertEq(Controls.PlayButton[2].Color, PlayColor, "released early: colour back")
Mock.Advance(1)
Player.playing.Boolean = false
Mock.Advance(LoopGap + 1)
Assert(LoopSlot == nil, "released early: no loop")
Played = 1

--*** Hold to loop ***
Controls.LoopHold.Value = 2
Mock.Press(Controls.PlayButton[2], true)
AssertEq(Controls.PlayButton[2].Legend, "Loop in 2", "held: counts down from the hold time")
AssertEq(Controls.PlayButton[2].Color, HoldColor, "held: amber")
Mock.Advance(1.5)
AssertEq(Controls.PlayButton[2].Legend, "Loop in 1", "held: counting down")
AssertEq(Played, 1, "not looping before the hold time")
Mock.Advance(1)
AssertEq(LoopSlot, 2, "held past the hold time -> looping")
Mock.Press(Controls.PlayButton[2], false)
Mock.Advance(0.5)
AssertEq(Played, 2, "loop starts playing")
AssertEq(Controls.PlayButton[2].Legend, "Press to Stop", "looping legend")
Assert(Controls.Status.String:find("Looping message 2"), "looping status")
local c1 = Controls.PlayButton[2].Color
Mock.Advance(BlinkPeriod)
local c2 = Controls.PlayButton[2].Color
Assert(c1 ~= c2 and (c1 == LoopColor or c2 == LoopColor), "looping button blinks red")
Player.playing.Boolean = false   -- clip ends
Mock.Advance(0.3)
AssertEq(Played, 2, "gap between repeats")
Mock.Advance(LoopGap + LoadDelay + 0.3)
AssertEq(Played, 3, "clip repeats after the gap")
Player.playing.Boolean = false
Mock.Advance(LoopGap + LoadDelay + 0.6)
AssertEq(Played, 4, "and again")
Mock.Press(Controls.PlayButton[2], true)
Assert(LoopSlot == nil, "press while looping stops the loop")
Assert(not Controls.Playing.Boolean, "player stopped")
Mock.Press(Controls.PlayButton[2], false)
Mock.Advance(1)
AssertEq(Played, 4, "the stopping press does not play again")
AssertEq(Controls.PlayButton[2].Legend, "Pool Closing", "legend restored")
AssertEq(Controls.PlayButton[2].Color, PlayColor, "colour restored")
Assert(Controls.Status.String:find("Loop stopped"), "loop stopped status")
Player.playing.Boolean = false
Mock.Advance(LoopGap + 1)
AssertEq(Played, 4, "no repeat after stopping")

-- Stop also ends a loop; Hold to loop time follows the knob
Controls.LoopHold.Value = 1
Mock.Press(Controls.PlayButton[2], true)
Mock.Advance(0.8)
Assert(LoopSlot == nil, "not looping before 1 s")
Mock.Advance(0.3)
AssertEq(LoopSlot, 2, "shorter hold time")
Mock.Press(Controls.PlayButton[2], false)
Mock.Advance(0.5)
Mock.Press(Controls.Stop)
Assert(LoopSlot == nil, "Stop ends the loop")
AssertEq(Controls.PlayButton[2].Legend, "Pool Closing", "legend restored after Stop")
Player.playing.Boolean = false
local before = Played
Mock.Advance(LoopGap + 1)
AssertEq(Played, before, "no repeat after Stop")
Mock.Press(Controls.Stop)
Assert(not Controls.Playing.Boolean, "stopped")
Controls.LoopHold.Value = 2

-- a lone pulse (Trigger-style UCI button, logic) plays once, and stops a loop
before = Played
Mock.Press(Controls.PlayButton[2], false)
Mock.Advance(0.5)
AssertEq(Played, before + 1, "pulse plays once")
Assert(LoopSlot == nil, "pulse does not loop")
Mock.Press(Controls.PlayButton[2], true)
Mock.Advance(2.5)
AssertEq(LoopSlot, 2, "looping again")
Mock.Press(Controls.PlayButton[2], false)
Mock.Press(Controls.PlayButton[2], false)
Assert(LoopSlot == nil, "pulse stops the loop")
Controls.LoopHold.Value = 0
Mock.Press(Controls.PlayButton[2], true)
Mock.Advance(1.5)
Assert(LoopSlot == nil, "hold time 0 falls back to 2 s")
Mock.Advance(1)
AssertEq(LoopSlot, 2, "fallback hold time")
Mock.Press(Controls.PlayButton[2], false)
Mock.Press(Controls.Stop)
Controls.LoopHold.Value = 9   -- out of range (e.g. set from a pin): capped at 6 s
Mock.Press(Controls.PlayButton[2], true)
Mock.Advance(5.8)
Assert(LoopSlot == nil, "not looping before 6 s")
Mock.Advance(0.4)
AssertEq(LoopSlot, 2, "hold capped at 6 s")
Mock.Press(Controls.PlayButton[2], false)
Mock.Press(Controls.Stop)
Controls.LoopHold.Value = 2
local n0 = Played
Mock.Press(Controls.PlayButton[2], true)
Mock.Press(Controls.PlayButton[2], false)
Mock.Press(Controls.Stop)
Mock.Advance(1)
AssertEq(Played, n0, "Stop right after a press cancels the waiting play")

--*** Player that never shows "playing" (home Core): clip timed by its length ***
local realPlay = Player.play.EventHandler
Player.play.EventHandler = function() Played = Played + 1 end
Player.status.String = "OK: 48kHz, 16-bit, mono"
Player.playing.Boolean = false
Played = 0
Mock.Press(Controls.PlayButton[2], true)
Mock.Press(Controls.PlayButton[2], false)
Mock.Advance(0.7)
AssertEq(Played, 1, "blind: plays")
Assert(Controls.Playing.Boolean, "blind: Playing on while the clip runs")
Mock.Advance(Bank[2].secs + 0.5)
Assert(not Controls.Playing.Boolean, "blind: Playing off after the clip length")
Assert(not Controls.Status.String:find("did not start"), "blind: no false fault")
Controls.LoopHold.Value = 1
Mock.Press(Controls.PlayButton[2], true)
Mock.Advance(0.8)
Assert(LoopSlot == nil, "not looping before 1 s")
Mock.Advance(0.3)
Mock.Press(Controls.PlayButton[2], false)
Mock.Advance(0.5)
AssertEq(Played, 2, "blind loop: first play")
Mock.Advance(Bank[2].secs + 0.3 + LoopGap + LoadDelay + 0.5)
AssertEq(Played, 3, "blind loop: repeats after length + gap")
Mock.Press(Controls.PlayButton[2], true)
Mock.Press(Controls.PlayButton[2], false)
Assert(LoopSlot == nil, "blind loop: press stops")
Controls.LoopHold.Value = 2
Player.status.String = ""
Player.play.EventHandler = realPlay

--*** Make Changed queue ***
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[4])
Mock.Press(Controls.MsgText, "Fire drill at noon.")
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[5])
Mock.Press(Controls.MsgText, "Have a great day.")
Mock.Press(Controls.MakeChanged)
Assert(Mock.http.Data:find("Lobby closes"), "slot 2 (edited) first")
Reply(200, MakeWav(1))
Assert(Mock.http.Data:find("Fire drill"), "then slot 4")
Reply(200, MakeWav(1))
Assert(Mock.http.Data:find("great day"), "then slot 5")
Played = 0
Reply(200, MakeWav(1))
Mock.Advance(0.5)
AssertEq(Played, 1, "selected slot plays when the queue finishes")
AssertEq(Controls.MessageList.Choices[4], "04  Fire drill at noon.", "slot 4 made")
Mock.http = nil
Mock.Press(Controls.MakeChanged)
AssertEq(Mock.http, nil, "nothing left to make")
Assert(Controls.Status.String:find("up to date"), "says so")

--*** Stop clears the queue ***
Mock.Press(Controls.MsgText, "Have a great evening.")
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[4])
Mock.Press(Controls.MsgText, "Fire drill at one.")
Mock.Press(Controls.MakeChanged)
Mock.Press(Controls.Stop)
AssertEq(#MakeQueue, 0, "queue cleared")
Assert(Controls.Status.String:find("still being made"), "in-flight make reported")
Reply(200, MakeWav(1))
AssertEq(SlotState(Bank[4]), "made", "the make already sent still lands")
AssertEq(SlotState(Bank[5]), "changed", "slot 5 was not made after Stop")

--*** Delete ***
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[2])
local f3 = Bank[2].file
Mock.Press(Controls.Delete)
AssertEq(StatusCode, 1, "first press arms")
Assert(Files["media/Audio/Announcements/" .. f3], "not deleted yet")
Mock.Advance(5)
AssertEq(DeleteArmed, nil, "arm times out")
Mock.Press(Controls.Delete)
Mock.Press(Controls.Delete)
AssertEq(Files["media/Audio/Announcements/" .. f3], nil, "file deleted")
AssertEq(SlotState(Bank[2]), "empty", "slot empty")
AssertEq(Controls.MsgText.String, "", "editor cleared")
AssertEq(Controls.PlayButton[2].Legend, "2", "button reset")
Assert(Controls.PlayButton[2].IsDisabled, "button disabled")
Assert(Controls.Status.String:find("deleted"), "status deleted")

--*** restart keeps everything ***
local made4 = Bank[4].file
Controls.APIKey.String = ""
Controls.Region.String = ""
Controls.Service.String = ""
LoadPlugin()
AssertEq(Controls.APIKey.String, "", "key never written back to the box")
AssertEq(ApiKey, "AZKEY", "key restored from settings.json")
AssertEq(Controls.KeyState.String, "Key set", "key state after restart")
AssertEq(Controls.Region.String, "eastus", "region restored")
AssertEq(Bank[4].file, made4, "made clip restored")
AssertEq(Bank[4].text, "Fire drill at one.", "edited text restored")
AssertEq(Controls.MessageList.Choices[5], "05  Have a great evening.  (edited)", "states restored")
AssertEq(Controls.Status.String, "Ready, 2 of 5 messages made", "ready after restart")

--*** Load Voices (Azure) ***
Mock.Press(Controls.LoadVoices)
Assert(Mock.http.Url:find("voices/list"), "voice list request")
AssertEq(Mock.http.Headers["Ocp-Apim-Subscription-Key"], "AZKEY", "voice list uses the key")
Reply(200, '[{"ShortName":"en-US-AvaMultilingualNeural","LocalName":"Ava","Locale":"en-US","Gender":"Female"},'
  .. '{"ShortName":"fr-FR-DeniseNeural","LocalName":"Denise","Locale":"fr-FR","Gender":"Female"},'
  .. '{"ShortName":"es-MX-JorgeNeural","LocalName":"Jorge","Locale":"es-MX","Gender":"Male"}]')
AssertEq(#Controls.Voice.Choices, 2, "filtered to en and es")
local hd = ParseVoices("Azure Speech", '[{"ShortName":"en-US-Ava:DragonHDLatestNeural","LocalName":"Ava","Locale":"en-US",'
  .. '"Gender":"Female"},{"ShortName":"en-US-AvaMultilingualNeural","LocalName":"Ava","Locale":"en-US","Gender":"Female"}]',
  {en = true})
AssertEq(hd[1][1], "Ava Dragon HD (en-US, Female)", "Dragon HD voices labelled")
Assert(ValidVoice("en-US-Ava:DragonHDLatestNeural"), "Dragon HD voice names are valid")
Assert(not ValidVoice("en-US-Ava'/><x"), "quotes and brackets still rejected")
local hdReq = BuildRequest({service = "Azure Speech", key = "K", region = "eastus"}, "Hi", "en-US-Ava:DragonHDLatestNeural", 100)
Assert(hdReq and hdReq.Data:find("name='en-US-Ava:DragonHDLatestNeural'", 1, true), "Dragon HD voice sent in the SSML")
AssertEq(ServiceOf("en-US-Ava:DragonHDLatestNeural"), "Azure Speech", "Dragon HD is an Azure voice")
AssertEq(Controls.Voice.Choices[1], "Ava Multilingual (en-US, Female)", "voice label")
Assert(Controls.Status.String:find("2 voices"), "status voices")
Mock.Press(Controls.LoadVoices)
Reply(401, "")
Assert(Controls.Status.String:find("Load Voices failed") and Controls.Status.String:find("API key"), "bad key")
Assert(Files["media/Audio/Announcements/voices.json"] ~= nil, "loaded voice list saved on the Core")
SavedVoices = nil   -- a restart: the list is read back from voices.json
SelectService()
AssertEq(#Controls.Voice.Choices, 2, "loaded voice list survives a restart (failed reload kept it)")
AssertEq(Controls.Voice.Choices[2], "Jorge (es-MX, Male)", "saved voice labels")

--*** Google ***
Mock.Press(Controls.Service, "Google Cloud TTS")
AssertEq(Controls.Voice.Choices[1], "Aoede (US, female, Chirp 3 HD)", "Google voices")
Mock.Press(Controls.APIKey, "GKEY")
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[1])
Mock.Press(Controls.MsgText, "Welcome.")
Mock.Press(Controls.Make)
Assert(Mock.http.Url:find("texttospeech.googleapis.com") and not Mock.http.Url:find("GKEY"), "Google request, no key in URL")
AssertEq(Mock.http.Headers["X-Goog-Api-Key"], "GKEY", "Google key header")
AssertEq(rapidjson.decode(Mock.http.Data).voice.name, "en-US-Chirp3-HD-Aoede", "Google default voice")
Reply(200, '{"audioContent":"' .. B64(MakeWav(1)) .. '"}')
Assert(Bank[1].file and Files["media/Audio/Announcements/" .. Bank[1].file], "Google clip saved")
AssertEq(Bank[1].secs, 1.0, "Google clip length")
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[4])
Mock.Press(Controls.Make)
AssertEq(rapidjson.decode(Mock.http.Data).voice.name, "en-US-Chirp3-HD-Aoede", "Azure voice swapped for Google's")
Reply(200, '{"nothing":1}')
Assert(Controls.Status.String:find("no audio"), "Google reply without audio")
Mock.Press(Controls.LoadVoices)
Reply(200, '{"voices":[{"name":"en-US-Chirp3-HD-Kore","ssmlGender":"FEMALE"},{"name":"de-DE-Neural2-A"}]}')
AssertEq(#Controls.Voice.Choices, 1, "Google list filtered")
AssertEq(Controls.Voice.Choices[1], "Chirp3-HD-Kore (en-US, female)", "Google label")


--*** 1.3 safety ***
-- Clear Key
Mock.Press(Controls.ClearKey)
AssertEq(ApiKey, "", "Clear Key empties the key")
AssertEq(Controls.KeyState.String, "No key set", "key state cleared")
Assert(not Files["media/Audio/Announcements/settings.json"]:find("GKEY"), "cleared key gone from settings.json")
Mock.Press(Controls.APIKey, "GKEY")

-- a key saved in the design (typed in Designer / saved by 1.2) moves to settings.json and leaves the box
Files["media/Audio/Announcements/settings.json"] = nil
Files["media/Audio/Announcements/settings.json.bak"] = nil
Controls.APIKey.String = "DESIGNKEY"
LoadPlugin()
AssertEq(ApiKey, "DESIGNKEY", "design key used when the Core has none")
AssertEq(Controls.APIKey.String, "", "design key cleared from the box")
Assert(Files["media/Audio/Announcements/settings.json"]:find("DESIGNKEY"), "design key moved to settings.json")
-- ...but a newer key on the Core beats an old one still in the design
Mock.Press(Controls.APIKey, "NEWKEY")
Controls.APIKey.String = "OLDDESIGNKEY"
LoadPlugin()
AssertEq(ApiKey, "NEWKEY", "Core's key beats the design's old key")
AssertEq(Controls.APIKey.String, "", "box cleared")

-- a damaged messages.json is never saved over
local good = Files["media/Audio/Announcements/messages.json"]
Assert(Files["media/Audio/Announcements/messages.json.bak"] == good, "backup copy written")
Files["media/Audio/Announcements/messages.json"] = good:sub(1, 40)   -- truncated mid-write
LoadPlugin()
Assert(not BankLocked, "falls back to the .bak copy")
AssertEq(Bank[4].text, "Fire drill at one.", "messages recovered from the backup")
Files["media/Audio/Announcements/messages.json"] = good:sub(1, 40)
Files["media/Audio/Announcements/messages.json.bak"] = good:sub(1, 30)
LoadPlugin()
Assert(BankLocked, "both copies damaged -> locked")
AssertEq(StatusCode, 2, "fault shown")
Mock.Press(Controls.MessageList, Controls.MessageList.Choices[1])
Mock.Press(Controls.MsgText, "Overwrite attempt")
AssertEq(Files["media/Audio/Announcements/messages.json"], good:sub(1, 40), "damaged file left alone")
Files["media/Audio/Announcements/messages.json"] = good
Files["media/Audio/Announcements/messages.json.bak"] = good
LoadPlugin()
Assert(not BankLocked, "unlocked with a good file")

-- a full media drive is reported, and the last good file stays
MediaFull = true
Mock.Press(Controls.MsgText, "Edited while full")
MediaFull = false
AssertEq(StatusCode, 2, "save failure is a fault")
Assert(Controls.Status.String:find("messages.json"), "says which file")
AssertEq(Files["media/Audio/Announcements/messages.json"], good, "good file kept when the drive is full")

-- fewer Message Slots keeps the hidden ones
Properties["Message Slots"].Value = 3
LoadPlugin()
Mock.Press(Controls.MsgText, "Edited with 3 slots")
local saved = rapidjson.decode(Files["media/Audio/Announcements/messages.json"])
AssertEq(#saved.slots, 5, "slots 4-5 kept in messages.json")
AssertEq(saved.slots[4].text, "Fire drill at one.", "hidden slot 4 unchanged")
Properties["Message Slots"].Value = 5

-- orphan sweep at start-up
Files["media/Audio/Announcements/Msg09_deadbeef.wav"] = "x"
local realGet = dir.get
dir.get = function() return {{name = "Msg09_deadbeef.wav", type = "file"}, {name = Bank[4].file or "x", type = "file"},
  {name = "chime_mine.wav", type = "file"}} end
LoadPlugin()
AssertEq(Files["media/Audio/Announcements/Msg09_deadbeef.wav"], nil, "unused message file removed")
Assert(Files["media/Audio/Announcements/" .. Bank[4].file], "used message file kept")
dir.get = realGet

Done()
