-- CC-BY-4.0. Interpolated character model trained on the project's Chinese text.
-- A ReverseDb maps each observed one-, two-, or three-character context to its count.
local M = {}
local index, total
local counts, used = {}, 0

local function count(text)
  local value = counts[text]
  if value ~= nil then return value end
  value = tonumber(index:lookup(text)) or 0
  if used >= 640 then counts, used = {}, 0 end
  counts[text], used = value, used + 1
  return value
end

-- Complete and competing spellings often share character transitions.
-- The read-only model assigns the same value to the same explicit context.
local transitions, transition_count = {}, 0
local function transition(a, b, ch)
  local context = a and a .. b
  local pair = b .. ch
  local key = context and context .. ch or pair
  local value = transitions[key]
  if value ~= nil then return value end
  local p = (count(ch) + 0.1) / total
  p = (count(pair) + 8 * p) / (count(b) + 8)
  if context then p = (count(key) + 8 * p) / (count(context) + 8) end
  value = math.log(p)
  if transition_count >= 512 then transitions, transition_count = {}, 0 end
  transitions[key], transition_count = value, transition_count + 1
  return value
end

local function accumulate(a, b, text)
  local sum = 0
  for _, codepoint in utf8.codes(text) do
    local ch = utf8.char(codepoint)
    sum = sum + transition(a, b, ch)
    a, b = b, ch
  end
  return sum
end

function M.ready()
  if not index then
    index = ReverseDb("build/tiger_char_context.reverse.bin")
    local scaled = tonumber(index:lookup("total"))
    total = scaled and scaled / 10
  end
  return total ~= nil
end

function M.observed(text)
  return count(text) > 0
end
M.count = count

function M.fragment(left, tail)
  local i = utf8.offset(left, -1)
  local a = i > 1 and left:sub(1,i-1) or nil
  return accumulate(a,left:sub(i),tail)
end

local function score(text)
  return accumulate(nil,"^",text .. "$")
end

function M.promote(primary, other)
  if not M.ready() then return false end
  local main, second = primary:to_phrase(), other:to_phrase()
  if not main or not second then return false end
  local language = score(other.text) - score(primary.text)
  local native = second.weight - main.weight
  local length = utf8.len(other.text) - utf8.len(primary.text)
  return 1 * language + 0.15 * native + -3 * length > 3
end

return M
