-- CC-BY-4.0. Try an existing one-key entry at either edge of a short segment.
local native = require("hertz.sentence_alternative")
local regular = require("hertz.local_reading")

-- The read-only translator shares the primary table and prism. Its complete
-- reading must align to regular spellings in the common-character lexicon.
local function edge_reading(env, split, marked, raw)
  if not env.daily_sentence then
    env.daily_sentence = Component.Translator(env.engine, "", "script_translator@daily_sentence")
  end
  local cand = native.first_complete(env.daily_sentence, split, marked)
  local cost = cand and regular.spelling_cost(cand.text, raw)
  if cost then return cand.text, cost end
  cand = native.common(env, split, marked)
  if cand then return cand.text, regular.spelling_cost(cand.text, raw) end
end

return function(env, raw)
  local out = {}
  for _, cut in ipairs({1,#raw-1}) do
    local edge = cut == 1 and raw:sub(1,1) or raw:sub(-1)
    if regular.spellings(edge)[1] then
      local split = Segment(0,#raw+1)
      split.tags = Set({"dynamic_entry","common_entry"})
      local marked = raw:sub(1,cut) .. "_" .. raw:sub(cut+1)
      local text, cost = edge_reading(env, split, marked, raw)
      if cost then out[text] = cost end
    end
  end
  return out
end
