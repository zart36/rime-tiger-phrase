-- CC-BY-4.0. Single-character corrections compete with regular 3–5 key readings.
local language = require("hertz.context_rank")
local M = {}

local function weak(cand)
  return cand and cand.type == "tiger_typo" and language.ready() and language.count(cand.text) < 8
end

local function release(held, emit)
  if held then
    for _, cand in ipairs(held) do emit(cand) end
  end
end

-- Let the decoder compare a regular head with a full correction before
-- selecting the reading for space.
function M.regular_input(input, seg, ctx, emit)
  local take, stream = input:iter()
  local first = take(stream)
  local length = seg._end - seg.start
  if not first or length < 3 or length > 5 or not ctx:get_option("tiger_typo") then
    return take, stream, first, emit
  end
  local second = take(stream)
  local weak_first, weak_second = weak(first), weak(second)
  local function next_original()
    if second then
      local cand = second
      second = nil
      return cand
    end
    return take(stream)
  end
  if not weak_first and not weak_second then return next_original, nil, first, emit end

  local keep_first = not weak_first and first
  local keep_second = weak_first and second and second.type == "tiger_typo" and not weak_second and second
  local held, normal = {}, 0
  local function next_regular()
    while true do
      local cand = first
      if cand then first = nil else cand = next_original() end
      if not cand or cand == keep_first or cand.type ~= "tiger_typo" or normal >= 2 then
        return cand
      end
      if cand ~= keep_second then held[#held+1] = cand end
    end
  end
  local function flush()
    release(held, emit)
    held = {}
  end
  local function emit_regular(cand)
    if normal == 1 and cand._end < seg._end then
      for i, repair in ipairs(held) do
        if repair.text == cand.text then
          emit(repair)
          table.remove(held, i)
          break
        end
      end
    end
    emit(cand)
    normal = normal + 1
    if normal == 1 and keep_second then emit(keep_second) end
    if normal == 2 then flush() end
  end
  return next_regular, nil, next_regular(), emit_regular, flush
end

-- A three-key omission can match dozens of full codes. Preserve space and
-- small repair sets. For a crowded set, show a real prefix and one common
-- repair first, then keep every other suggestion after the normal readings.
local function omissions(emit)
  local pending, later, shown = nil, nil, 0
  local function ordered(cand)
    if shown > 0 and cand.type == "tiger_typo" then
      pending = pending or {}
      pending[#pending+1] = cand
      return
    end
    if pending and #pending >= 3 and not later and cand._end < cand.start + 3 then
      local best = 1
      if language.ready() then
        for i=2,#pending do
          if language.count(pending[i].text) > language.count(pending[best].text) then best=i end
        end
      end
      if shown == 1 then emit(cand) end
      emit(table.remove(pending, best))
      later, pending = pending, nil
      if shown > 1 then emit(cand) end
    else
      release(pending, emit)
      pending = nil
      emit(cand)
    end
    shown = shown + 1
  end
  return ordered, function()
    release(pending, emit)
    release(later, emit)
  end
end

-- On four- and five-key spellings, prefer a usable prefix to a weak repair.
function M.visible_output(emit, stop, start, raw, ctx)
  if not start or stop ~= #raw or stop - start < 3 or stop - start > 5
      or not ctx:get_option("tiger_typo") then return emit end
  if stop - start == 3 then return omissions(emit) end
  local head, held
  local function flush()
    release(held, emit)
    held = nil
  end
  local function ordered(cand)
    if head == nil then
      local text = cand.text
      local cp = cand._end == stop and #text >= 6 and utf8.codepoint(text)
      head = cp and cp >= 0x3400 and cp <= 0x9fff and text or false
    elseif head then
      if cand.type == "tiger_typo" then
        held = held or {}
        held[#held+1] = cand
        return
      end
      if cand._end < stop and head:sub(1, #cand.text) == cand.text then
        emit(cand)
        flush()
        head = false
        return
      end
    end
    emit(cand)
  end
  return ordered, flush
end

return M
