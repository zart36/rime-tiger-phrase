-- CC-BY-4.0. Full character codes and other accepted spellings.
local codes = require("hertz.packed_lookup")
return setmetatable({_legal=codes.legal}, {
  __index = function(_, code) return codes.full(code) end
})
