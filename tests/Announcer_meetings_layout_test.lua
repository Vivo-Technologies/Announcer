-- Offline test: nothing on the Meetings page overlaps (1, 3 and 10 rooms)
-- (run: py <KIT>/tools/run_test.py tests/Announcer_meetings_layout_test.lua)
dofile("helpers.lua")
Properties = {["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 5},
  ["Max Message Length"] = {Value = 200}, ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false}}
Player = Mock.DefineComponent("Player", {"root"})
Mock.LoadScript("../Announcer.qplug")
for _, rooms in ipairs({1, 3, 10}) do
  local props = {["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 5}, ["Ducker"] = {Value = "None"},
    ["Ducker Channels"] = {Value = 4}, ["Meeting Rooms"] = {Value = rooms}, ["Room Announce"] = {Value = RoomPerRoom},
    page_index = {Value = 4}}
  local layout, graphics = GetControlLayout(props)
  local items = {}
  for n, c in pairs(layout) do items[#items + 1] = {n = n, x = c.Position[1], y = c.Position[2], w = c.Size[1], h = c.Size[2]} end
  for _, g in ipairs(graphics) do
    if g.Type == "Label" then items[#items + 1] = {n = "label:" .. g.Text, x = g.Position[1], y = g.Position[2], w = math.min(g.Size[1], #g.Text * 5 * (g.FontSize or 11) / 10 * (g.IsBold and 1.35 or 1)), h = g.Size[2] * 0.75} end
  end
  for i = 1, #items do for j = i + 1, #items do
    local a, b = items[i], items[j]
    local ov = a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
    Assert(not ov, rooms .. " rooms: overlap " .. a.n .. " / " .. b.n)
  end end
end
Done()
