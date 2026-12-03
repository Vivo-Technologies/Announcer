-- Offline test: every page's text fits its box (Designer wraps a label that is too long and cuts off the
-- second line), nothing runs past the page or under the Status line, and nothing has a negative size.
-- Fit rule measured from Designer screenshots (1.4.2.0): an 81-character size-10 line fitted 412 px, an
-- 85-character one wrapped in 360 px; a bold size-14 "10" wrapped in 18 px. Allowed: 5.0 px per character at
-- size 10, scaled by size, x1.35 bold.
-- (run: py <KIT>/tools/run_test.py tests/Announcer_layout_test.lua)

dofile("helpers.lua")
Properties = {["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 5},
  ["Max Message Length"] = {Value = 200}, ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false}}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})
Mock.LoadScript("../Announcer.qplug")

local function TextWidth(text, size, bold)
  return #text * 5.0 * (size or 11) / 10 * (bold and 1.35 or 1)
end

for _, player in ipairs({"Built-in", "Named Component"}) do
  for _, ducker in ipairs({"None", "Stereo", "Multi-channel"}) do
    for _, slots in ipairs({2, 50}) do
     for _, rooms in ipairs({0, 1, 10}) do
      local base = {["Audio Player"] = {Value = player}, ["Message Slots"] = {Value = slots},
        ["Ducker"] = {Value = ducker}, ["Ducker Channels"] = {Value = 16}, ["Meeting Rooms"] = {Value = rooms},
        ["Room Announce"] = {Value = RoomPerRoom}}
      local pages = PagesFor(base)
      Assert(#pages == (rooms > 0 and 5 or 4) and (rooms == 0 or pages[4] == "Meetings"), "Meetings page only with rooms")
      for page = 1, #pages do
        local props = {page_index = {Value = page}}
        for k, v in pairs(base) do
          props[k] = v
        end
        local tag = pages[page] .. " (" .. player .. ", " .. ducker .. ", " .. slots .. ", rooms " .. rooms .. "): "
        local layout, graphics = GetControlLayout(props)
        local status = layout["Status"]
        local pw = graphics[1].Size[1]
        local ph = graphics[1].Size[2]
        for _, g in ipairs(graphics) do
          if g.Type == "Label" then
            local tw = TextWidth(g.Text, g.FontSize, g.IsBold)
            Assert(tw <= g.Size[1], tag .. "text fits: '" .. g.Text .. "' (" .. math.floor(tw) .. " > " .. g.Size[1] .. ")")
            Assert(g.Position[1] + g.Size[1] <= pw, tag .. "label inside the page: " .. g.Text)
            Assert(g.Position[2] + g.Size[2] <= status.Position[2], tag .. "label above Status: " .. g.Text)
          end
        end
        for name, c in pairs(layout) do
          if c.Style == "ComboBox" or c.Style == "ListBox" or name == "MsgText" or name == "Voice" or
            name:find("^SchedTime ") or name == "APIKey" or name == "OneOffText" or (name:find("^Room[NCH][aai][mld]") and not name:find("^RoomCall")) or
            name:find("^Cal[TCS][el][ni][ae]") then
            Assert(c.TextColor == nil and c.Color == nil, tag .. "input box uses the Designer theme colours: " .. name)
          end
          Assert(c.Size[1] >= 0 and c.Size[2] >= 0, tag .. "non-negative " .. name)
          Assert(c.Position[1] + c.Size[1] <= pw and c.Position[2] + c.Size[2] <= ph, tag .. "inside the page " .. name)
          if name ~= "Status" then
            Assert(c.Position[2] + c.Size[2] <= status.Position[2], tag .. "above Status " .. name)
          end
          if c.Legend and c.Style == "Button" then
            local lw = TextWidth(c.Legend, c.FontSize, c.IsBold)
            Assert(lw <= c.Size[1] - 4, tag .. "legend fits " .. name .. " '" .. c.Legend .. "'")
          end
        end
      end
     end
    end
  end
end
