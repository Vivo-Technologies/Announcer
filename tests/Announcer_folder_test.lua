-- Offline test: a fresh Core / Emulate with no media/Audio folder (1.7.0.0 Core log: "Cannot save the chime:
-- invalid path"). dir.create makes one level only, and a missing folder lists as nil or {}.
-- (run: py <KIT>/tools/run_test.py tests/Announcer_folder_test.lua)

dofile("helpers.lua")
Properties = {["Audio Player"] = {Value = "Built-in"}, ["Message Slots"] = {Value = 5},
  ["Max Message Length"] = {Value = 200}, ["Voice Languages"] = {Value = "en"}, ["Debug Print"] = {Value = false}}
Player = Mock.DefineComponent("Player", {"root", "directory", "filename", "play", "stop", "playing", "status", "gain"})

for _, missingAs in ipairs({"nil", "empty"}) do
  -- a media drive with only "media"; folders must be made parent first
  local folders = {media = true}
  dir = {
    get = function(p)
      if not folders[p] then
        return missingAs == "nil" and nil or {}
      end
      local out = {}
      for f, _ in pairs(folders) do
        local parent, name = f:match("^(.*)/([^/]+)$")
        if parent == p then out[#out + 1] = {name = name, type = "directory", size = 0} end
      end
      return out
    end,
    create = function(p)
      local parent = p:match("^(.*)/[^/]+$")
      if not folders[parent] then error("invalid path") end
      folders[p] = true
    end,
  }
  local helperOpen = io.open
  io.open = function(path, mode)
    if path:find("^media/") and (mode or "r"):find("w") and not folders[path:match("^(.*)/[^/]+$")] then
      return nil, "invalid path"
    end
    return helperOpen(path, mode)
  end
  for k in pairs(Files) do Files[k] = nil end

  Controls.ChimeStyle.String = "2-tone"
  Mock.LoadScript("../Announcer.qplug")
  Mock.Advance(5)   -- the chime is made over several events
  io.open = helperOpen
  Assert(folders["media/Audio"] and folders["media/Audio/Announcements"], missingAs .. ": folders made level by level")
  Assert(Files["media/Audio/Announcements/Chime_2tone_v1.wav"], missingAs .. ": chime saved")
  Assert(not Controls.Status.String:find("Cannot save"), missingAs .. ": no save error: " .. Controls.Status.String)
end
Done()
