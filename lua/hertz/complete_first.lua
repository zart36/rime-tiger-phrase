-- CC-BY-4.0. Space consumes the entire remaining spelling, even for a weak reading.
local M = {}
local repairs = require("hertz.short_repair_order")
local english_completion = require("hertz.english_mix").is_completion
local ranking = require("hertz.short_rank")

function M.tags_match(seg, env)
  if not seg:has_tag("abc") or seg._end-seg.start<2 then return false end
  local ctx=env.engine.context
  -- Home translates the entire next segment at its *start*. End can reuse
  -- that same menu. The translated span, not the caret, determines its role.
  if ctx:get_option("ascii_mode") then return false end
  env.seg=seg
  return true
end

-- Used only after the normal candidates and native suffix translator fail to
-- cover the spelling. Every lowercase letter also has a regular one-key word.
local function spell_tail(raw)
  local spellings=require("hertz.local_reading").spellings
  raw=raw:lower()
  local out,pos={},1
  while pos<=#raw do
    local c=raw:sub(pos,pos)
    if c=="_" or c=="'" then
      pos=pos+1
    else
      local word,length
      for n=math.min(4,#raw-pos+1),1,-1 do
        word=spellings(raw:sub(pos,pos+n-1))[1]
        if word then length=n; break end
      end
      if not word then return end
      out[#out+1],pos=word,pos+length
    end
  end
  return table.concat(out)
end

-- Let the normal decoder fill the space action. An implicit English
-- completion stays directly selectable after two regular choices, if present.
local function after_two(emit, extra)
  local count = 0
  local function flush()
    if extra then emit(extra); extra = nil end
  end
  return function(cand)
    emit(cand)
    count = count + 1
    if count == 2 then flush() end
  end, flush
end

local function complete(next_item,stream,first,env,emit,passes_score)
  local seg=env.seg
  local stop,start=seg._end,seg.start
  local finish
  if first and english_completion(first) then
    emit, finish = after_two(emit, first)
    first = next_item(stream)
  end
  local full_texts
  local function visible(cand)
    if cand._end~=stop then return true end
    local text=cand.text
    if full_texts[text] then return false end
    if not passes_score(cand) then return false end
    full_texts[text]=true
    return true
  end
  if first and first._end==stop then
    full_texts={[first.text]=true}
    emit(first)
    for cand in next_item,stream do
      if visible(cand) then emit(cand) end
    end
    if finish then finish() end
    return
  end
  local raw=env.engine.context.input:sub(start+1,stop)
  local queued,full={},nil
  if first then
    queued[1]=first
    -- Prefer an already ranked complete candidate. A large partial-word menu
    -- need not be materialized merely to assemble its first complete reading.
    while #queued<math.max(5,env.engine.schema.page_size) do
      local cand=next_item(stream)
      if not cand then break end
      if english_completion(cand) then
        emit, finish = after_two(emit, cand)
      elseif cand._end==seg._end then
        full=cand; break
      else
        queued[#queued+1]=cand
      end
    end
  end
  if not full and raw:match("^[A-Za-z_']+$") then
    if first and raw:match("^[a-z]+$") then
      full=require("hertz.sentence_alternative").after_prefix(env,seg,raw,first,nil)
    end
    if not full then
      local prefix=first and first.text or ""
      local used=first and first._end-seg.start or 0
      -- Explicit English candidates cover their complete spelling. An
      -- incomplete raw prefix must not invent mixed text while filling a gap.
      if prefix:find("[A-Za-z]") then prefix,used="",0 end
      local tail=spell_tail(raw:sub(used+1))
      if tail then
        local text=prefix..tail
        if text~="" then
          full=Candidate("tiger_full_fallback",seg.start,seg._end,text,"")
          full.preedit=raw
        end
      end
    end
  end
  full_texts={}
  if full then full_texts[full.text]=true; emit(full) end
  for _,cand in ipairs(queued) do emit(cand) end
  for cand in next_item,stream do
    if visible(cand) then emit(cand) end
  end
  if finish then finish() end
end

function M.func(input,env)
  local ctx=env.engine.context
  local editing=env.seg._end<#ctx.input
  local output,finish,passes_score=ranking.output(ctx,env.seg,editing)
  if editing then
    local first=true
    for cand in input:iter() do
      if first then yield(cand); first=false
      elseif passes_score(cand) then output(cand) end
    end
    return
  end
  local take, stream, first, emit, release = repairs.regular_input(input, env.seg, ctx, output)
  complete(take, stream, first, env, emit, passes_score)
  if release then release() end
  if finish then finish() end
end

return M
