-- CC-BY-4.0. Expand a ranked spelling, then render it in the selected script.
local M = {}
local english_completion = require("hertz.english_mix").is_completion

function M.tags_match(seg, env)
  local ctx = env.engine.context
  env.emoji_stop = ctx:get_option("emoji") and seg.start == 0 and seg:has_tag("abc")
      and seg._end == #ctx.input and seg._end
  env.traditional = ctx:get_option("traditionalization")
  if not (env.emoji_stop or env.traditional) then return false end
  env.segment = seg
  return true
end

local function converter(env, namespace)
  local filter = env[namespace]
  if not filter then
    filter = assert(Component.Filter(env.engine, "", "simplifier@" .. namespace))
    env[namespace] = filter
  end
  if filter:applies_to_segment(env.segment) then return filter end
end

-- Feed contiguous runs of whole words to the native converter. A partial
-- candidate passes through unchanged, even if the next candidate is whole.
local function covers_input(cand, stop)
  if cand.start ~= 0 or cand._end ~= stop then return false end
  -- The English helper gives exact words and completions the same input span.
  return not english_completion(cand)
end

local function standalone_emoji(input, filter, cands, stop)
  local advance, stream = input:iter()
  local current = advance(stream)
  local function whole_words()
    repeat
      yield(current)
      current = advance(stream)
    until not current or not covers_input(current, stop)
  end
  while current do
    if covers_input(current, stop) then
      local converted = filter:apply(Translation(whole_words), cands)
      for cand in converted:iter() do
        if cand.type == "simplified" then
          -- Keep the association tip. A symbol has no Tiger full code of its own.
          cand = ShadowCandidate(cand, "tiger_emoji", cand.text, cand.comment, false)
        end
        yield(cand)
      end
    else
      yield(current)
      current = advance(stream)
    end
  end
end

-- OpenCC replaces the source comment on a converted candidate. Carry the
-- suggestion or correction with it, preserving the actual span and preedit.
local function annotated(cand)
  if cand.type ~= "simplified" then return cand end
  local source = cand:get_genuine()
  local note = source.comment
  if note == "" then return cand end
  local tip = cand.comment
  if tip ~= "" and not note:find(tip, 1, true) then note = note .. " " .. tip end
  return ShadowCandidate(cand, cand.type, cand.text, note, false)
end

-- Only rearrange variants of the same candidate. The joint conversion must
-- be unique and reproduce every character the user already selected.
local function after_prefix(input, filter, cands, source_prefix, displayed)
  for source in input:iter() do
    local stream = filter:apply(Translation(function() yield(source) end), cands)
    local next_item, state = stream:iter()
    local first = next_item(state)
    local second = next_item(state)
    if not second then
      if first then yield(first) end
    else
      local variants = {first, second}
      for more in next_item, state do variants[#variants+1] = more end
      local combined = Candidate("phrase",source.start,source._end,source_prefix..source.text,"")
      local joined = filter:apply(Translation(function() yield(combined) end), cands)
      local read, cursor = joined:iter()
      local whole = read(cursor)
      local best = 1
      if whole and whole.text:sub(1,#displayed)==displayed and not read(cursor) then
        local suffix = whole.text:sub(#displayed+1)
        for i, cand in ipairs(variants) do if cand.text==suffix then best=i; break end end
      end
      yield(variants[best])
      for i, cand in ipairs(variants) do if i~=best then yield(cand) end end
    end
  end
end

function M.func(input, env, cands)
  local emoji = env.emoji_stop and converter(env, "emoji")
  if emoji then input = Translation(standalone_emoji, input, emoji, cands, env.emoji_stop) end
  local s2t = env.traditional and converter(env, "s2t")
  if s2t then
    local prefix, displayed
    if env.segment.start>0 then
      prefix, displayed = require("hertz.confirmed_context").prefix(env.engine.context,env.segment.start,true)
    end
    if prefix then input = Translation(after_prefix,input,s2t,cands,prefix,displayed)
    else input = s2t:apply(input,cands) end
  end
  for cand in input:iter() do yield(s2t and annotated(cand) or cand) end
end

return M
