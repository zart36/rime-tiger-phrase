-- CC-BY-4.0. Merge bounded assistance into the primary Chinese candidate stream.
local sentence_alternative = require("hertz.sentence_alternative")
local charset = require("hertz.charset_filter")

local function tags_match(seg, env)
  local ctx = env.engine.context
  local start = seg.start
  local abc = seg:has_tag("abc")
  env.segment = abc and seg._end - start >= 3 and seg or nil
  env.hide_faces = false
  if abc and seg._end - start >= 2 then
    local raw = ctx.input
    env.hide_faces = #raw > 2 and raw:sub(start + 1, start + 2):lower() == "vv"
  end
  return env.segment ~= nil or env.hide_faces or ctx:get_option("extended_char")
end

local function init(env)
  if env.engine.schema.config:get_bool("word_typo/enable") then
    env.word_typo = require("hertz.word_typo").neighbors
  end
end

local function precedes(left, right)
  if left.start ~= right.start then return left.start < right.start end
  if left._end ~= right._end then return left._end > right._end end
  return left.quality > right.quality
end

local function filter(input, env)
  local next_item, stream = charset.iter(input, env)
  if not env.segment then
    for cand in next_item, stream do yield(cand) end
    return
  end
  local pending, next_index, ranked = nil, 1, false
  local word_suggestions
  local segment, raw = env.segment, nil
  if segment.start==0 then
    env.omitted_join=nil
    if env.marked_join then
      env.engine.context:set_property("tiger_omitted_join","")
      env.marked_join=nil
    end
  end
  local continuation = env.omitted_join and sentence_alternative.continuation(env,segment)
  if segment:has_tag("dynamic_entry") and segment._end - segment.start >= 6 then
    raw = env.engine.context.input:sub(segment.start + 1, segment._end):match("^[a-z]+$")
  end
  local local_source, local_raw, complete_texts
  local function offer_local()
    if not local_source then return end
    local search = require("hertz.local_reading")
    local history = env.engine.context.commit_history:latest_text()
    for _,text in ipairs(search.readings(local_source,local_raw,history,complete_texts)) do
      local cand = Candidate("tiger_local_reading",segment.start,segment._end,text,"")
      cand.preedit = local_raw
      yield(cand)
    end
    local_source=nil
  end
  local first_full, held
  local function offer_alternative(prefix)
    if not raw then return end
    local extra, split = sentence_alternative.after_prefix(env, segment, raw, prefix, first_full)
    raw = nil
    if split then
      if first_full.text:sub(1,#prefix.text)==prefix.text then
        env.omitted_join=split
        return true
      end
      held = {extra=extra, prefix=prefix, split=split}
    elseif extra then
      if complete_texts then complete_texts[extra.text]=true end
      yield(extra)
    end
  end
  local function rank(first)
    local english = false
    if pending then
      for _, item in ipairs(pending) do
        if item.cand.type == "english_mix" then english = true; break end
      end
    end
    if env.word_typo and segment.start == 0 and not english then
      word_suggestions = env.word_typo(first, env, 0, segment._end)
    end
    local repair_index = 0
    if pending then
      for _, item in ipairs(pending) do
        local cand = item.cand
        if cand.type == "english_mix" then
          cand.quality = first and math.min(98, first.quality - 0.01) or -20
        else
          local quality = -10
          if first and first._end == cand._end then
            quality = math.min(quality, first.quality - 0.01)
          end
          cand.quality = quality - repair_index * 0.001
          repair_index = repair_index + 1
        end
      end
      if #pending > 1 then
        table.sort(pending, function(a, b)
          if precedes(a.cand, b.cand) then return true end
          if precedes(b.cand, a.cand) then return false end
          return a.index < b.index
        end)
      end
    end
    ranked = true
  end
  for cand in next_item, stream do
    local restore_prefix, prefer_prefix
    if held then
      -- Omit the join only if the next actual word preserves a usable common opening.
      if cand.type=="phrase" and cand.start==0 and cand._end<held.prefix._end
          and first_full.text:sub(1,#cand.text)==cand.text
          and held.prefix.text:sub(1,#cand.text)==cand.text then
        env.omitted_join=held.split
        restore_prefix=held.prefix
      else
        yield(held.extra)
        yield(held.prefix)
      end
      held=nil
    end
    if continuation and cand.text==continuation.text then
      if cand._end<continuation._end then yield(continuation) end
      continuation=nil
    end
    if cand.type == "english_mix" or cand.type == "tiger_typo" then
      pending = pending or {}
      pending[#pending + 1] = {cand = cand, index = #pending + 1}
    else
      local first = not ranked
      if first then rank(cand) end
      while pending and pending[next_index] and precedes(pending[next_index].cand, cand) do
        yield(pending[next_index].cand)
        next_index = next_index + 1
      end
      if first and raw and cand._end < segment._end then
        local complete = sentence_alternative.common(env, segment, raw)
        if complete then yield(complete) end
      end
      if raw then
        if first and (cand._end < segment._end or cand.type == "sentence") and
            sentence_alternative.full_spelling(env, raw) then
          local full = sentence_alternative.conventional(env, segment, raw, cand.text)
          raw = nil
          if full then yield(full) end
        elseif cand._end < segment._end then
          prefer_prefix=offer_alternative(cand)
        elseif first_full and first_full.text ~= cand.text then
          raw = nil
        elseif not first_full then
          first_full = cand
        end
      end
      local alternate, promote
      if first and raw and cand.type == "sentence" and cand._end == segment._end then
        alternate, promote = sentence_alternative.contextual(env, segment, raw, cand)
      end
      if first and raw and #raw >= 28 and #raw <= 96 and cand.type == "sentence" and
         segment.start == 0 and segment._end == #env.engine.context.input and cand._end == segment._end then
        local_source = (promote and alternate.text) or cand.text
        local_raw = raw
        complete_texts = {[cand.text]=true, [local_source]=true}
        if alternate then complete_texts[alternate.text]=true end
      end
      if local_source and cand._end < segment._end then offer_local() end
      if complete_texts and cand._end == segment._end then complete_texts[cand.text]=true end
      if alternate and promote then yield(alternate) end
      if restore_prefix or prefer_prefix then
        local saved=env.omitted_join
        env.engine.context:set_property("tiger_omitted_join",saved.raw.."/"..saved.prefix..saved.suffix)
        env.marked_join=true
        yield(ShadowCandidate(cand,"tiger_join_prefix",cand.text,cand.comment))
      elseif not held then
        yield(cand)
      end
      if restore_prefix then yield(restore_prefix) end
      if alternate and not promote then yield(alternate) end
      if first and segment._end - segment.start == 4 and cand._end == segment._end and cand.type == "sentence" then
        local words = sentence_alternative.short_words(env,segment,cand.text)
        if words then yield(words) end
      end
      if first and cand.type == "sentence" and cand._end == segment._end then
        local contrast = sentence_alternative.shared_word(env, segment, cand.text)
        if contrast then
          if complete_texts then complete_texts[contrast.text]=true end
          yield(contrast)
        end
      end
      -- Preserve the native first choice even when it only covers a prefix.
      -- Word repairs follow it once; character/English ordering is unchanged.
      if word_suggestions then
        for _, suggestion in ipairs(word_suggestions) do yield(suggestion) end
        word_suggestions = nil
      end
    end
  end
  if held then yield(held.extra); yield(held.prefix) end
  if continuation then yield(continuation) end
  offer_local()
  if not ranked then rank(nil) end
  while pending and pending[next_index] do
    yield(pending[next_index].cand)
    next_index = next_index + 1
  end
end

return { init = init, func = filter, tags_match = tags_match }
