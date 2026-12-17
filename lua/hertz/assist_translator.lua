-- CC-BY-4.0. Both assistance sources precede native candidates with equal quality.
local character = require("hertz.blind_char")
local english = require("hertz.english_mix")

local function translate(input, segment, env)
  local length = #input
  if length < 3 or not segment:has_tag("abc") or not input:match("^[a-zA-Z]+$") then return end
  if length <= 5 then character.translate(input, segment, env) end
  english.translate(input, segment, env)
end

return {init = character.init, func = translate}
