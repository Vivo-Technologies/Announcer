-- Shared stand-ins for the Announcer tests: in-memory media/ (io.open / os.remove / dir), Crypto base64,
-- HttpClient.EncodeString, a WAV builder and a helper that answers the last HTTP request.

Files = {}
local realOpen, realRemove = io.open, os.remove
io.open = function(path, mode)
  if not path:find("^media/") then
    return realOpen(path, mode)
  end
  if (mode or "r"):find("w") then
    local parts = {}
    -- like real Lua: write returns the handle (nil + error when the drive is full), close returns true
    return {write = function(self, d)
        if MediaFull then return nil, "No space left on device" end
        parts[#parts + 1] = d
        return self
      end,
      close = function() if not MediaFull then Files[path] = table.concat(parts) end; return true end}
  end
  if Files[path] == nil then
    return nil, path .. ": No such file or directory"
  end
  return {read = function() return Files[path] end, close = function() end}
end
os.remove = function(path)
  if path:find("^media/") then
    Files[path] = nil
    return true
  end
  return realRemove(path)
end
dir = {get = function() return {} end, create = function() end}

HttpClient.EncodeString = function(s)
  return (s:gsub("[^%w%-_%.~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local B = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
function B64(s)
  return ((s:gsub(".", function(x)
    local r, b = "", x:byte()
    for i = 8, 1, -1 do r = r .. (b % 2 ^ i - b % 2 ^ (i - 1) > 0 and "1" or "0") end
    return r
  end) .. "0000"):gsub("%d%d%d?%d?%d?%d?", function(x)
    if #x < 6 then return "" end
    local c = 0
    for i = 1, 6 do c = c + (x:sub(i, i) == "1" and 2 ^ (6 - i) or 0) end
    return B:sub(c + 1, c + 1)
  end) .. ({"", "==", "="})[#s % 3 + 1])
end
Crypto = {Base64Decode = function(s)
  s = s:gsub("[^" .. B .. "=]", "")
  return (s:gsub(".", function(x)
    if x == "=" then return "" end
    local r, f = "", (B:find(x, 1, true) - 1)
    for i = 6, 1, -1 do r = r .. (f % 2 ^ i - f % 2 ^ (i - 1) > 0 and "1" or "0") end
    return r
  end):gsub("%d%d%d?%d?%d?%d?%d?%d?", function(x)
    if #x ~= 8 then return "" end
    local c = 0
    for i = 1, 8 do c = c + (x:sub(i, i) == "1" and 2 ^ (8 - i) or 0) end
    return string.char(c)
  end))
end}

-- 48 kHz 16-bit mono WAV of `secs` seconds (silence); odd = extra LIST chunk and data size 0 (streamed)
function MakeWav(secs, odd)
  local n = math.floor(secs * 96000)
  local fmt = "fmt " .. string.pack("<I4I2I2I4I4I2I2", 16, 1, 1, 48000, 96000, 2, 16)
  local list = odd and ("LIST" .. string.pack("<I4", 4) .. "INFO") or ""
  local data = "data" .. string.pack("<I4", odd and 0 or n) .. string.rep("\0", n)
  return "RIFF" .. string.pack("<I4", 4 + #fmt + #list + #data) .. "WAVE" .. fmt .. list .. data
end

-- answer the last HttpClient request
function Reply(code, data, err)
  local t = Mock.http
  assert(t, "no HTTP request to answer")
  Mock.http = nil
  t.EventHandler(t, code, data, err)
end

function Done()
end

-- The 1.0-1.2 tests run without the 1.3 chime and ducking lead (Announcer_v13_test.lua covers those)
function LoadPlugin()
  Controls.ChimeStyle.String = "None"
  Mock.LoadScript("../Announcer.qplug")
  DuckLead = 0
end
