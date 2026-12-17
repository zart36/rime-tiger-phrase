-- CC-BY-4.0. Optional choices in the final menu for the currently typed code.
local repairs = require("hertz.word_typo")
local M = {}
local predictions

function M.init(env)
  local config = env.engine.schema.config
  env.page_size = config:get_int("menu/page_size") or 5
  env.word_typo = config:get_bool("word_typo/enable")
  env.predict = config:get_bool("prediction/enable")
end

local confirmed_text = require("hertz.confirmed_context").prefix

function M.tags_match(seg, env)
  local stop, start = seg._end, seg.start
  if stop < 6 or env.page_size < 2 or not seg:has_tag("abc") then return false end
  local length = stop - start
  local repair = start > 0 and env.word_typo and length >= 6 and length <= 9
  local predict = env.predict and stop <= 24
  if not (repair or predict) then return false end
  local ctx = env.engine.context
  local raw = ctx.input
  if stop ~= #raw then return false end
  local target
  if predict and ctx:get_option("tiger_prediction") then
    if not predictions then predictions = require("tiger.prediction_codes") end
    target = predictions[raw]
  end
  if not target and not repair then return false end
  if ctx:get_option("ascii_mode") or not raw:match("^[a-z]+$") then return false end
  if repair then repair = ctx:get_option("tiger_typo") end
  local prefix = start == 0 and "" or confirmed_text(ctx, start)
  if not prefix then return false end
  if target and #prefix > 0 then
    target = target:sub(1, #prefix) == prefix and target:sub(#prefix + 1) or nil
    if target == "" then target = nil end
  end
  if not target and not repair then return false end
  env.start, env.stop, env.keys = start, stop, raw:sub(start + 1)
  env.target, env.repair = target, repair
  return true
end

function M.func(input, env)
  local start, stop, keys = env.start, env.stop, env.keys
  local target, repair = env.target, env.repair
  local suggestion, emitted, count
  count = 0
  for cand in input:iter() do
    if count == 0 then
      if repair then suggestion = repairs.suffix(cand, env, start, stop, keys) end
      if not suggestion and target then
        suggestion = Candidate("tiger_prediction", start, stop, target, "〔预测〕")
        suggestion.preedit = keys
      end
    end
    if suggestion and ((cand.text == suggestion.text and cand.start == start and cand._end == stop)
        or cand.type == "english_mix") then
      suggestion = nil
    end
    -- The existing space and semicolon actions have priority. A suggestion
    -- takes slot two only when it is vacant, or slot three in a longer menu.
    if count == 2 and suggestion and env.page_size >= 3 then
      emitted = suggestion.text
      yield(suggestion)
      suggestion = nil
    end
    if not emitted or cand.text ~= emitted or cand.start ~= start or cand._end ~= stop then yield(cand) end
    count = count + 1
  end
  if suggestion and count > 0 and count < env.page_size then yield(suggestion) end
end

return M
