-- Four-key spellings that continue a three-key prefix. Keep only the last lookup.
local codes = require("tiger.blind_map")
local previous, endings

return function(prefix)
  if prefix == previous then return endings end
  local result = {}
  for byte = 97, 122 do
    local key = string.char(byte)
    local text = codes[prefix .. key]
    if text then
      for _, value in utf8.codes(text) do
        local char = utf8.char(value)
        result[char] = result[char] and (result[char] .. "/" .. key) or key
      end
    end
  end
  previous, endings = prefix, result
  return result
end
