-- Offline test for the Announcer 1.8 Azure speaking styles
-- (run: py <KIT>/tools/run_test.py tests/Announcer_style_test.lua)
-- Covers: express-as SSML (namespace, style, styledegree, with and without speed), style name checks,
-- StyleList parsing and labels, voices.json keeping styles, the Style box per voice (built-in, loaded,
-- no styles, Google), per-message style + strength saved, "edited" when they change, old banks not "edited",
-- and the make request carrying the style.

dofile("helpers.lua")
Properties = {
  ["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 3}, ["Max Message Length"] = {Value = 200},
  ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false},
}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Player.play.EventHandler = function() Player.playing.Boolean = true end
Controls.Rate.Value = 100
Controls.MsgDegree.Value = 100
Controls.APIKey.String = "K"
Controls.Region.String = "eastus"
local A = "media/Audio/Announcements/"
local cfg = {service = "Azure Speech", key = "K", region = "eastus"}

-- a bank made by 1.7 (no style fields) must not show as edited
Files[A .. "messages.json"] = '{"version":1,"slots":[{"name":"","text":"Old one","voice":"en-US-JennyNeural",'
  .. '"rate":100,"chime":true,"file":"Msg01_0000abcd.wav","secs":1,"bytes":10,"date":"2026-01-01 10:00",'
  .. '"made":{"text":"Old one","voice":"en-US-JennyNeural","rate":100,"service":"Azure Speech"}}]}'
Files[A .. "Msg01_0000abcd.wav"] = MakeWav(1)

LoadPlugin()

--*** SSML ***
local r = BuildRequest(cfg, "Hi", "en-US-JennyNeural", 100)
Assert(not r.Data:find("express-as", 1, true) and not r.Data:find("mstts", 1, true), "no style: plain SSML as before")
r = BuildRequest(cfg, "Hi", "en-US-JennyNeural", 100, "", 150)
Assert(not r.Data:find("mstts", 1, true), "empty style: plain SSML")
r = BuildRequest(cfg, "Hi & bye", "en-US-JennyNeural", 100, "cheerful", 100)
AssertEq(r.Data, "<speak version='1.0' xmlns:mstts='https://www.w3.org/2001/mstts' xml:lang='en-US'>"
  .. "<voice name='en-US-JennyNeural'><mstts:express-as style='cheerful'>Hi &amp; bye</mstts:express-as>"
  .. "</voice></speak>", "style wraps the text, namespace declared, no degree at 100%")
r = BuildRequest(cfg, "Hi", "en-US-JennyNeural", 120, "sad", 150)
AssertEq(r.Data, "<speak version='1.0' xmlns:mstts='https://www.w3.org/2001/mstts' xml:lang='en-US'>"
  .. "<voice name='en-US-JennyNeural'><mstts:express-as style='sad' styledegree='1.50'>"
  .. "<prosody rate='+20%'>Hi</prosody></mstts:express-as></voice></speak>", "style outside the speed, degree 1.50")
r = BuildRequest(cfg, "Hi", "en-US-JennyNeural", 100, "sad", 5)
Assert(r.Data:find("styledegree='0.10'", 1, true), "degree held at 10% minimum")
r = BuildRequest(cfg, "Hi", "en-US-JennyNeural", 100, "sad", 900)
Assert(r.Data:find("styledegree='2.00'", 1, true), "degree held at 200% maximum")
local bad, why = BuildRequest(cfg, "Hi", "en-US-JennyNeural", 100, "sad'/><x", 100)
AssertEq(bad, nil, "a style with quotes is refused")
Assert(why:find("not a valid style"), "says why")
Assert(ValidStyle("narration-professional") and ValidStyle("customerservice"), "real style names pass")
Assert(not ValidStyle("") and not ValidStyle("a b") and not ValidStyle(5), "junk fails")
local g = BuildRequest({service = "Google Cloud TTS", key = "K"}, "Hi", "en-US-Neural2-F", 100, "cheerful", 150)
Assert(g and not g.Data:find("cheerful"), "Google ignores the style")

--*** voice list parsing ***
local list = ParseVoices("Azure Speech", '[{"ShortName":"en-US-AriaNeural","LocalName":"Aria","Locale":"en-US",'
  .. '"Gender":"Female","StyleList":["angry","cheerful","bad style!","sad"]},'
  .. '{"ShortName":"en-US-AnaNeural","LocalName":"Ana","Locale":"en-US","Gender":"Female"}]', {en = true})
AssertEq(list[1][1], "Aria (en-US, Female, 3 styles)", "label shows how many styles")
AssertEq(#list[1][3], 3, "bad style names dropped")
AssertEq(list[1][3][2], "cheerful", "styles kept in order")
AssertEq(list[2][1], "Ana (en-US, Female)", "no styles: label as before")
AssertEq(#list[2][3], 0, "no styles: empty list (known)")

--*** old bank is not edited ***
AssertEq(Bank[1].style, "", "old message: no style")
AssertEq(Bank[1].degree, 100, "old message: 100%")
AssertEq(SlotState(Bank[1]), "made", "a 1.7 message still reads as made")

--*** Style box with the built-in list ***
Sel = 1
ShowEditor()
AssertEq(Controls.MsgStyle.IsDisabled, false, "Jenny has styles: box on")
AssertEq(Controls.MsgStyle.String, "(none)", "no style picked")
AssertEq(Controls.MsgStyle.Choices[1], "(none)", "(none) first")
Assert(#Controls.MsgStyle.Choices > 10, "Jenny's styles listed")
AssertEq(Controls.MsgDegree.IsDisabled, true, "strength off with no style")
Mock.Press(Controls.MsgStyle, "cheerful")
AssertEq(Bank[1].style, "cheerful", "style saved to the message")
AssertEq(Controls.MsgDegree.IsDisabled, false, "strength on once a style is picked")
AssertEq(SlotState(Bank[1]), "changed", "new style: edited, needs MAKE")
Mock.Press(Controls.MsgDegree, 160)
AssertEq(Bank[1].degree, 160, "strength saved")
Assert(Files[A .. "messages.json"]:find('"style":"cheerful"', 1, true), "style in messages.json")
Assert(Files[A .. "messages.json"]:find('"degree":160', 1, true), "strength in messages.json")

-- make sends it, and the made copy remembers it
Mock.Press(Controls.Make)
Assert(Mock.http and Mock.http.Data:find("<mstts:express-as style='cheerful' styledegree='1.60'>", 1, true),
  "make sends the style")
Reply(200, MakeWav(1))
AssertEq(SlotState(Bank[1]), "made", "made with the style")
AssertEq(Bank[1].made.style, "cheerful", "made remembers the style")
Mock.Press(Controls.MsgDegree, 120)
AssertEq(SlotState(Bank[1]), "changed", "new strength: edited")
Mock.Press(Controls.MsgDegree, 160)
AssertEq(SlotState(Bank[1]), "made", "back to the made strength")

-- restart keeps the style
LoadPlugin()
AssertEq(Bank[1].style, "cheerful", "style survives a restart")
AssertEq(Bank[1].degree, 160, "strength survives a restart")
AssertEq(SlotState(Bank[1]), "made", "still made after restart")

-- a voice without the style drops it; (none) clears it
Sel = 1
ShowEditor()
AssertEq(Controls.MsgStyle.String, "cheerful", "editor shows the saved style")
Mock.Press(Controls.Voice, "Sonia (UK, female, 2 styles)")
AssertEq(Bank[1].voice, "en-GB-SoniaNeural", "voice changed")
AssertEq(Bank[1].style, "cheerful", "Sonia has cheerful too: kept")
AssertEq(#Controls.MsgStyle.Choices, 3, "(none) + Sonia's two styles")
Mock.Press(Controls.Voice, "Brian (US, male)")
AssertEq(Bank[1].style, "", "Brian has no styles: dropped")
AssertEq(Controls.MsgStyle.String, "(no styles for this voice)", "says Brian has none")
Mock.Press(Controls.Voice, "Jenny (US, female, 14 styles)")
Mock.Press(Controls.MsgStyle, "cheerful")
-- a voice list saved without style data (1.7 voices.json) keeps what was there
local keep = Voices
SetVoices({{"Old Jenny", "en-US-JennyNeural"}})
Controls.Voice.String = "Old Jenny"
Mock.Press(Controls.MsgText, "Old one")
AssertEq(Bank[1].style, "cheerful", "no style data: style kept")
AssertEq(Controls.MsgStyle.IsDisabled, true, "no style data: box off")
AssertEq(Controls.MsgStyle.String, "cheerful", "box shows the kept style")
SetVoices(keep)
ShowEditor()
Mock.Press(Controls.MsgStyle, "(none)")
AssertEq(Bank[1].style, "", "(none) clears the style")
AssertEq(Controls.MsgDegree.IsDisabled, true, "strength off again")
Sel = 2
ShowEditor()
AssertEq(Controls.MsgStyle.String, "(no styles for this voice)", "default Ava has no styles")
AssertEq(#StylesOf("en-US-AriaNeural"), 16, "built-in Aria knows her styles")

--*** loaded list: known styles, known none, saved to voices.json ***
Mock.Press(Controls.LoadVoices)
Reply(200, '[{"ShortName":"en-US-AriaNeural","LocalName":"Aria","Locale":"en-US","Gender":"Female",'
  .. '"StyleList":["angry","cheerful"]},{"ShortName":"en-US-AnaNeural","LocalName":"Ana","Locale":"en-US",'
  .. '"Gender":"Female"},{"ShortName":"en-US-AvaMultilingualNeural","LocalName":"Ava","Locale":"en-US",'
  .. '"Gender":"Female"}]')
AssertEq(#Controls.Voice.Choices, 3, "voices loaded")
Sel = 3
Bank[3].text = "Fire"
ShowEditor()
Mock.Press(Controls.Voice, "Aria (en-US, Female, 2 styles)")
AssertEq(Bank[3].voice, "en-US-AriaNeural", "Aria picked")
AssertEq(#Controls.MsgStyle.Choices, 3, "(none) + Aria's two styles")
Mock.Press(Controls.MsgStyle, "angry")
AssertEq(Bank[3].style, "angry", "Aria style saved")
Mock.Press(Controls.Voice, "Ana (en-US, Female)")
AssertEq(Bank[3].style, "", "Ana has no styles: style dropped")
AssertEq(Controls.MsgStyle.String, "(no styles for this voice)", "says the voice has none")
AssertEq(Controls.MsgStyle.IsDisabled, true, "box off for Ana")
SavedVoices = nil
SelectService()
AssertEq(#StylesOf("en-US-AriaNeural"), 2, "styles read back from voices.json")
AssertEq(#StylesOf("en-US-AnaNeural"), 0, "known-none read back as known")

--*** Google ***
Mock.Press(Controls.Service, "Google Cloud TTS")
Sel = 3
ShowEditor()
AssertEq(Controls.MsgStyle.String, "(Azure voices only)", "Google: Azure only")
AssertEq(Controls.MsgStyle.IsDisabled, true, "Google: box off")

Done()
