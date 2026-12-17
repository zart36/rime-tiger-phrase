-- CC-BY-4.0. Route the same alphabetic segment recognized by the native matcher.
local fixed = require("tiger.fixed_codes")
local fixed_tag = Set({"fixed_entry"})
local short_tag = Set({"short_entry"})
local dynamic_tag = Set({"dynamic_entry"})

local function route(segs)
  if segs:empty() then return true end
  local seg = segs:back()
  if seg:has_tag("abc") and seg.start == segs:get_confirmed_position()
      and seg._end == #segs.input then
    local short = seg._end - seg.start <= 4 and segs.input:sub(seg.start + 1)
    local tag = dynamic_tag
    if short and fixed(short) then
      tag = fixed_tag
    elseif short and short:match("^[A-Za-z]+$") then
      tag = short_tag
    end
    seg.tags = seg.tags + tag
  end
  return true
end

return route
