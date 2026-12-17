-- CC-BY-4.0. Immutable Tiger codes. The first three letters locate a block.
-- The original full spelling, including case, determines the returned value.
local directory_size = 4 * (27 * 27 * 27 + 1)
local tables = {}

local function load_table(id)
  local path = package.searchpath("tiger.code_entries", (package.path:gsub("%?%.lua", "?.bin")))
  local file = path and io.open(path, "rb")
  local data
  if file then
    if file:read(4) == "TCD1" then
      file:seek("set", 4 + 8*id)
      local row = file:read(8)
      if row and #row == 8 then
        local start, size = string.unpack("<I4I4", row)
        local length = file:seek("end")
        if start >= 36 and size >= directory_size and start + size <= length then
          file:seek("set", start)
          data = file:read(size)
          if not data or #data ~= size then data = nil end
        end
      end
    end
    file:close()
  end
  if not data then log.error("Tiger: could not read bundled code table "..id) end
  tables[id] = data or false
  return data
end

local function reader(id)
  return function(code)
    local bucket = 0
    for i = 1, 3 do
      local letter = code:byte(i)
      if letter then
        letter = (letter | 32) - 96
        if letter < 1 or letter > 26 then return end
      end
      bucket = 27*bucket + (letter or 0)
    end
    local data = tables[id]
    if data == nil then data = load_table(id) end
    if not data then return end
    local first, last = string.unpack("<I4I4", data, 4*bucket+1)
    if first == last then return end
    local group = data:sub(directory_size+first+1, directory_size+last)
    local _, stop = group:find("\n"..code.."\t", 1, true)
    if stop then return group:sub(stop+1, group:find("\n", stop+1, true)-1) end
  end
end

return {full=reader(0), legal=reader(1), word=reader(2), fixed=reader(3)}
