-- CC-BY-4.0. Offer the last committed text after the normal first choice.
-- Commit, learning and bounded history remain owned by Rime.
local M = {}

function M.tags_match(seg, env)
  if seg.start ~= 0 or seg._end ~= 1 or not seg:has_tag("abc") then return false end
  local ctx = env.engine.context
  if ctx.input ~= "z" or ctx:get_option("ascii_mode")
      or not ctx:get_option("tiger_history_repeat") then return false end
  env.segment = seg
  return true
end

function M.func(input, env)
  if not env.history then
    env.history = Component.Translator(env.engine, "", "history_translator@input_history")
  end
  local translation = env.history:query("z", env.segment)
  local repeated
  if translation then
    for cand in translation:iter() do
      cand.comment = "〔重复〕"
      repeated = cand
      break
    end
  end
  for cand in input:iter() do
    yield(cand)
    if repeated then
      yield(repeated)
      repeated = nil
    end
  end
  if repeated then yield(repeated) end
end

function M.fini(env)
  env.history, env.segment = nil, nil
end

return M
