-- CC-BY-4.0. The common repertoire is shared by the filter and sentence lookup.
local M = {}
local other_ranges = {
  {0x3400, 0x4dbf}, {0x20000, 0x2a6df}, {0x2a700, 0x2ee5d},
  {0x30000, 0x323af}, {0x31c0, 0x31ef}, {0x2e80, 0x2eff},
  {0x2f00, 0x2fdf}, {0xf900, 0xfadf}, {0x2f800, 0x2fa1f},
  {0x2ff0, 0x2fff}, {0x3100, 0x312f}, {0x31a0, 0x31bf},
  {0xe000, 0xf8ff}, {0xf0000, 0xffffd}, {0x100000, 0x10fffd},
}

local function restricted(code)
  if code >= 0x4e00 and code <= 0x9fff then return true end
  for _, range in ipairs(other_ranges) do
    if code >= range[1] and code <= range[2] then return true end
  end
  return false
end

-- A signed code point per slot keeps the cache bounded through long sessions.
function M.common(env, text)
  local cache = env.allowed
  if not cache then cache = {}; env.allowed = cache end
  for _, code in utf8.codes(text) do
    if code >= 0x2e80 then
      local slot = code % 4096 + 1
      local saved = cache[slot]
      if saved == -code then return false end
      if saved ~= code then
        local allowed = true
        if restricted(code) then
          if not env.coredb then env.coredb = ReverseDb("build/charset.reverse.bin") end
          allowed = env.coredb:lookup(utf8.char(code)) ~= ""
        end
        cache[slot] = allowed and code or -code
        if not allowed then return false end
      end
    end
  end
  return true
end

function M.iter(input, env)
  local next_item, stream = input:iter()
  if env.hide_faces then
    -- Chinese words on vv/Vv remain selectable after a prefix or before a tail.
    local faces = require("tiger.kaomoji")
    local native = next_item
    next_item = function()
      for cand in native, stream do
        if not faces[cand.text] then return cand end
      end
    end
  end
  local ctx = env.engine.context
  local common_only = ctx:get_option("extended_char")
  if common_only then
    return function()
      while true do
        local cand = next_item(stream)
        if not cand or M.common(env, cand.text) then return cand end
      end
    end
  end
  local segment = env.segment
  if not (segment and segment:has_tag("dynamic_entry")
      and segment._end - segment.start >= 5
      and ctx.input:sub(segment.start + 1, segment._end):match("^[a-z]+$")) then
    return next_item, stream
  end
  -- In full repertoire mode retain the rare spellings for deliberate selection.
  -- Ordinary continuous input gets the same primary stream as common mode.
  local deferred, index
  return function()
    if not index then
      for cand in next_item, stream do
        if M.common(env, cand.text) then return cand end
        deferred = deferred or {}
        deferred[#deferred + 1] = cand
      end
      index = 0
    end
    if deferred then
      index = index + 1
      return deferred[index]
    end
  end
end

return M
