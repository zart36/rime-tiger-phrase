-- CC-BY-4.0. Bounded typo suggestions; valid full codes use native ranking.
local codes = require("tiger.blind_map")
local full_code_tails = require("hertz.full_code_tails")
local adjacent = require("hertz.key_neighbors")

local function init(env)
  assert(type(codes._legal) == "function", "matching legal/full-code map required")
end

local function characters(text, env)
  local result = {}
  local common_only = env.engine.context:get_option("extended_char")
  if common_only and text and text ~= "" and not env.common then
    env.common = ReverseDb("build/charset.reverse.bin")
  end
  for _, value in utf8.codes(text or "") do
    local char = utf8.char(value)
    if not common_only or env.common:lookup(char) ~= "" then
      result[#result + 1] = char
    end
  end
  return result
end

local function translate(input, segment, env)
  if not env.engine.context:get_option("tiger_typo") then return end
  local code = input:lower()
  local exact = codes[code]
  -- Suggestions never override an existing full-code character. Only bounded
  -- single-character repairs are searched; words/sentences keep their decoder.
  if exact and #characters(exact, env) > 0 then
    return
  end
  -- Match actual accepted spelling; preserve uppercase input distinctions.
  local ordinary = codes._legal(input)
  local alternatives = {}
  local continuations
  if #code == 3 then  -- A missing key before the end of the typed spelling.
    continuations = full_code_tails(code)
    for i = 0, #code - 1 do
      for letter in ("abcdefghijklmnopqrstuvwxyz"):gmatch(".") do
        local alternative = code:sub(1, i) .. letter .. code:sub(i + 1)
        -- Inserting next to a repeated letter can still produce a plain completion.
        if alternative:sub(1, #code) ~= code then alternatives[alternative] = true end
      end
    end
  elseif #code == 5 then  -- One extra key.
    for i = 1, #code do
      alternatives[code:sub(1, i - 1) .. code:sub(i + 1)] = true
    end
  else
    for i = 1, #code do  -- Adjacent same-row QWERTY key.
      for letter in (adjacent[code:sub(i, i)] or ""):gmatch(".") do
        alternatives[code:sub(1, i - 1) .. letter .. code:sub(i + 1)] = true
      end
    end
    for i = 1, #code - 1 do  -- Adjacent transposition.
      alternatives[code:sub(1, i - 1) .. code:sub(i + 1, i + 1) .. code:sub(i, i) .. code:sub(i + 2)] = true
    end
  end
  local ordered = {}
  for alternative in pairs(alternatives) do
    local text = codes[alternative]
    if text then
      ordered[#ordered + 1] = alternative
      alternatives[alternative] = text
    end
  end
  table.sort(ordered)
  local seen, count = {}, 0
  for _, alternative in ipairs(ordered) do
    for _, char in ipairs(characters(alternatives[alternative], env)) do
      if not seen[char] and not (ordinary and ordinary:find(char, 1, true))
          and not (continuations and continuations[char]) then
        local cand = Candidate("tiger_typo", segment.start, segment._end, char, "纠错→" .. alternative)
        cand.preedit = input
        cand.quality = math.huge
        yield(cand)
        seen[char] = true
        count = count + 1
        if count == 8 then return end
      end
    end
  end
end

-- 可供独立调用的翻译器入口。
local function func(input, segment, env)
  if #input >= 3 and #input <= 5 and segment:has_tag("abc") and input:match("^[a-zA-Z]+$") then
    translate(input, segment, env)
  end
end

return { init = init, func = func, translate = translate }
