-- CC-BY-4.0. Continue a confirmed Tiger spelling without discarding its suffix.
local english=require("hertz.english_mix")
local genuine=require("hertz.candidate_origin")
local repairs=require("hertz.short_repair_order")
local M={}
local confirmed_prefixes
local empty_closes = 0

function M.init(env)
  env.page_size = env.engine.schema.page_size
  -- Hold the current native menu across edits so its candidate stream can be reused.
  env.menu_connection = env.engine.context.update_notifier:connect(function(ctx)
    local composition = ctx.composition
    local menu
    if not composition:empty() then
      local segment = composition:back()
      if segment.status == "kGuess" then menu = segment.menu end
    end
    env.active_menu = menu
  end)
end

function M.fini(env)
  if env.menu_connection then env.menu_connection:disconnect() end
  env.menu_connection, env.active_menu = nil, nil
  -- Sessions closed without typing do not otherwise drive Lua collection.
  if env.had_menu then
    empty_closes = 0
  else
    empty_closes = empty_closes + 1
    if empty_closes == 64 then
      empty_closes = 0
      collectgarbage("collect")
    end
  end
end

function M.tags_match(seg,env)
  env.start=seg:has_tag("abc") and seg.start
  env.stop=seg._end
  return true
end

-- Native word lengths are key counts. A dictionary word can cover several
-- Han characters with one short code, so display length cannot give this cut.
local function sentence_cuts(head,surface,start,stop)
  local sentence=genuine(head):to_sentence()
  if not sentence then return end
  local entries,lengths=sentence.entrys,sentence.word_lengths
  local cuts={}
  local bytes,finish=0,start
  for i,entry in ipairs(entries) do
    local word=entry.text
    local length=lengths[i]
    if not length or length<1 or surface:sub(bytes+1,bytes+#word)~=word then return end
    bytes,finish=bytes+#word,finish+length
    cuts[i]={bytes,finish}
  end
  if bytes==#surface and finish==stop then return cuts end
end

local function aligned_prefix(surface,cand,cuts,raw)
  local text=cand.text
  local bytes,finish
  for _,cut in ipairs(cuts) do
    if cut[1]>#text then break end
    bytes,finish=cut[1],cut[2]
  end
  if not bytes or (bytes==#text and finish==cand._end) then return end
  -- Another legal spelling may leave exactly the same readable suffix.
  local lex=require("hertz.local_reading")
  if lex.alignment(surface:sub(#text+1),raw:sub(cand._end+1)) then return end
  local prefix=Candidate("tiger_prefix",cand.start,finish,surface:sub(1,bytes),"")
  prefix.preedit=raw:sub(cand.start+1,finish)
  return prefix
end

local function selected_context(ctx,start)
  local selected = require("hertz.confirmed_context").previous(ctx,start)
  if not selected then return end
  local text = selected.text
  local index = utf8.offset(text,-1)
  if index then return text:sub(index) end
end

-- Supply regular spelling boundaries the translators did not offer.
function M.missing(keys,start,spans,emit)
  local lex=require("hertz.local_reading")
  local limit=math.min(4,#keys-(start==0 and 1 or 0))
  for n=limit,1,-1 do
    local code=keys:sub(1,n)
    local entries=lex.spellings(code)
    for i=1,#entries,2 do
      local text=entries[i]
      if not (spans[text] and spans[text][start+n]) then
        local cand=Candidate("tiger_prefix",start,start+n,text,"")
        cand.preedit=code
        emit(cand)
      end
    end
  end
end

-- Offer one attested word or phrase with an exact, already typed boundary.
-- The full first reading already covers a common prefix with the same text.
local function with_common_prefix(emit,keys,start)
  if not confirmed_prefixes then confirmed_prefixes=require("tiger.confirm_prefixes") end
  local bucket=confirmed_prefixes[keys:sub(1,2)]
  if not bucket then return emit end
  local text,finish
  for n=math.min(#keys-1,6),2,-1 do
    local _,at=bucket:find("|"..keys:sub(3,n).."=",1,true)
    if at then
      text=bucket:sub(at+1,bucket:find("|",at+1,true)-1)
      finish=start+n
      break
    end
  end
  if not text then return emit end
  local count,inserted=0,false
  return function(cand)
    if text then
      if count==0 and (cand.text:find("[%z\1-\127]")
          or (cand.start==start and cand._end==start+#keys and cand.text==text)) then
        text=nil
      elseif cand.text==text and cand._end==finish and cand.start==start then
        if inserted then return end
        text=nil
      elseif count==3 then
        local prefix=Candidate("tiger_prefix",start,finish,text,"")
        prefix.preedit=keys:sub(1,finish-start)
        emit(prefix)
        inserted=true
      end
      count=count+1
    end
    emit(cand)
  end
end

local function progressive(input,env,ctx,raw,start,emit)
  if not start or env.stop~=#raw or (start==0 and #raw<5)
      or not raw:match("^[a-z]+$") then
    for cand in input:iter() do emit(cand) end
    return
  end
  local keys=raw:sub(start+1)
  local stop=#raw
  if env.page_size>=4 and stop<=14 and #keys>=5 then
    emit=with_common_prefix(emit,keys,start)
  end
  local rank=start>0 and stop>=5 and stop<=14 and #keys>=2
  local spans,later={},{}
  local shown=0
  local head,surface,cuts,replacement,displaced
  for cand in input:iter() do
    local finish=cand._end
    local text=cand.text
    if shown==0 and cand.start==start and finish==stop and not text:find("[%z\1-\127]") then
      head,surface=cand,text
    elseif head and shown<2*env.page_size and cand.start==start and finish<stop and #text>=6
        and #text<#surface and surface:sub(1,#text)==text then
      if cuts==nil then cuts=sentence_cuts(head,surface,start,stop) or false end
      local aligned=cuts and aligned_prefix(surface,cand,cuts,raw)
      if aligned and not (spans[aligned.text] and spans[aligned.text][aligned._end]) then
        replacement,displaced=aligned,cand
        cand,finish,text=aligned,aligned._end,aligned.text
        head=nil
      end
    elseif displaced and text==replacement.text and finish==replacement._end then
      cand,finish,text=displaced,displaced._end,displaced.text
      displaced=nil
    end
    local locations=spans[text]
    if not locations or not locations[finish] then
      if finish-start<=4 or rank or cand==replacement then
        locations=locations or {}
        locations[finish]=true
        spans[text]=locations
      end
      shown=shown+1
      if rank and shown>2 then later[#later+1]=cand else emit(cand) end
    end
  end
  if displaced then
    local locations=spans[displaced.text] or {}
    if not locations[displaced._end] then
      locations[displaced._end]=true
      spans[displaced.text]=locations
      if rank then later[#later+1]=displaced else emit(displaced) end
    end
  end
  M.missing(keys,start,spans,function(cand)
    if rank then later[#later+1]=cand else emit(cand) end
  end)
  if not rank then return end
  local left=selected_context(env.engine.context,start)
  local model=require("hertz.context_rank")
  local best, highest, initial
  if left and model.ready() then
    for i,cand in ipairs(later) do
      if cand._end<stop then
        local text=cand.text
        local cut=utf8.offset(text,3)
        local fragment=cut and text:sub(1,cut-1) or text
        local evidence=model.count(left..fragment)
        if i==1 then initial=evidence end
        if evidence>=3 and (not highest or evidence>highest) then
          best,highest=cand,evidence
        end
      end
    end
  end
  if best and highest>=4*math.max(1,initial or 0) then emit(best) else best=nil end
  for _,cand in ipairs(later) do
    if cand~=best then emit(cand) end
  end
end

function M.func(input,env)
  local ctx=env.engine.context
  local raw=ctx.input or ""
  local start=env.start
  local emit=ctx:get_option("tiger_completion_hint") and yield or english.without_completion_hint
  env.had_menu=true
  local ordered, release = repairs.visible_output(emit, env.stop, start, raw, ctx)
  progressive(input,env,ctx,raw,start,ordered)
  if release then release() end
end

return M
