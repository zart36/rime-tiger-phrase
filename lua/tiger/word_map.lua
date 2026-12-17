-- CC-BY-4.0. Word codes and weights for two-character corrections.
local word = require("hertz.packed_lookup").word
return setmetatable({}, {
  __index = function(_, code) return word(code) end
})
