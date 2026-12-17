-- CC-BY-4.0. One independent English word or completion for the whole spelling.
local english_note = "〔英文〕"

local function lookup(input, segment, env, lower)
  if not env.english then
    env.english = Component.Translator(env.engine, "", "table_translator@english_mix")
  end
  local translation = env.english:query(input, segment)
  if not translation then return end
  local completion, tail
  local inspected = 0
  for cand in translation:iter() do
    inspected = inspected + 1
    local word = cand.text:gsub("%s", ""):lower()
    if word == lower then return cand.text, english_note end
    if #input >= 5 and not completion and word:sub(1, #input) == lower then
      completion = cand.text
      tail = cand.comment:match("^~(.+)$")
    end
    if inspected >= 16 then break end
  end
  if completion then
    return completion, tail and ("~" .. tail:gsub("_", " ")) or "〔英文补全〕"
  end
end

local function translate(input, segment, env)
  if not env.engine.context:get_option("english_mix") then return end
  local lower = input:lower()
  local text, comment = lookup(input, segment, env, lower)
  if not text and input ~= lower then
    text, comment = lookup(lower, segment, env, lower)
  end
  if not text then return end
  local cand = Candidate("english_mix", segment.start, segment._end, text, comment)
  cand.preedit = input
  cand.quality = math.huge
  yield(cand)
end

-- 可供独立调用的翻译器入口。
local function func(input, segment, env)
  if #input >= 3 and segment:has_tag("abc") and input:match("^[a-zA-Z]+$") then
    translate(input, segment, env)
  end
end

local function is_completion(cand)
  return cand.type == "english_mix" and cand.text:gsub("%s", ""):lower() ~= cand.preedit:lower()
end

local function without_completion_hint(cand)
  if (cand.type == "completion" or cand.type == "english_mix") and cand.comment:sub(1, 1) == "~" then
    -- An empty ShadowCandidate comment inherits the source note. Both English
    -- translators provide a writable underlying candidate.
    cand:get_genuine().comment = ""
  end
  yield(cand)
end

return { func = func, translate = translate, is_completion = is_completion,
         without_completion_hint = without_completion_hint }
