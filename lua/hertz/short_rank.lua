-- CC-BY-4.0. Select the space reading and release subsequent choices in order.
local M={}
local language=require("hertz.context_rank")
local gate=require("hertz.phrase_fallback")
local confirmed_context=require("hertz.confirmed_context")
local lex=require("hertz.local_reading")
local weights={0.06735758265997067,0.19983811987367434,-0.22554860266881546,0.4210046164736449,-0.12239782318643486,0.133666932995841,-0.7327408897823053,0.19195458353178246,-0.2102402224991363,-0.23438930536310426,0.34135961162585393,0.2256022710488028,0.6266678643653618,0.44787572834305034,-0.5204174892094982}
local assembled={sentence=true,tiger_contextual=true,tiger_daily=true,tiger_sentence_alt=true,
  tiger_local_reading=true,tiger_double_reading=true,tiger_word_alt=true,tiger_full_fallback=true}
M.assembled=assembled

local function history(ctx,start)
  local text
  if start>0 then
    local choice=confirmed_context.previous(ctx,start)
    text=choice and choice.text
  else text=ctx.commit_history:latest_text() end
  if not text or text=="" then return "^","" end
  local last=utf8.offset(text,-1)
  local cp=utf8.codepoint(text,last)
  if cp<0x3400 or cp>0x9fff then return "^","" end
  local prev=utf8.offset(text,-2)
  local c=prev and utf8.codepoint(text,prev)
  return text:sub(c and c>=0x3400 and c<=0x9fff and prev or last),text:sub(last)
end

local cache,size={},0
local function score(cand,raw,rank,context,left)
  local text=cand.text
  local key=raw.."/"..context.."/"..text.."/"..cand.type.."/"..rank
  local stored=cache[key]
  if stored~=nil then return stored end
  local n=utf8.len(text)
  if not n or n<2 or n>14 then return end
  local prev,lowest,sum,seen=nil,math.huge,0,0
  for _,cp in utf8.codes(text) do
    if cp<0x3400 or cp>0x9fff then return end
    local c=utf8.char(cp)
    if prev then
      local strength=math.log(1+language.count(prev..c))
      lowest=math.min(lowest,strength)
      sum=sum+strength
      if strength>0 then seen=seen+1 end
    end
    prev=c
  end
  local p=language.fragment(context,text.."$")
  local path=lex.alignment(text,raw)
  local fluency=math.max(-10,math.min(10,gate.score(text,#raw,left)))
  local features={p,p/(n+1),n,#raw/n,lowest,sum/(n-1),seen/(n-1),
    math.log(1+language.count(text)),path and path[1].cost or 5,path and #path-1 or n+1,
    fluency,rank==1 and 1 or 0,1/rank,cand.type=="sentence" and 1 or 0,cand.type=="tiger_daily" and 1 or 0}
  local result=0
  for i,v in ipairs(features) do result=result+weights[i]*v end
  if size>=128 then cache,size={},0 end
  cache[key],size=result,size+1
  return result
end

-- Use the same independent evidence as the menu. For longer texts, a
-- missing four-gram is increasingly common even on a correct path. Halve
-- the influence of this feature per character beyond a short (6 Han) phrase.
local function rank_score(c,raw,rank,context,left,start)
  local value=score(c,raw,rank,context,left)
  -- Five keys are also a frequent word boundary. Only a four-character
  -- observation is strong enough to rerank those very short spellings.
  if not value or start>0 or #c.text<9 or (#raw==5 and #c.text<12) then return value end
  local confidence=gate.join_strength(c.text,"",#raw) or 0
  local decay=#c.text>18 and 0.5^(#c.text//3-6) or 1
  return value+2.4*confidence*decay
end

-- Five possible readings for space. Allow one intervening partial spelling
-- without expanding the decoder's search or materializing the entire menu.
function M.output(ctx,seg,editing)
  local start,stop=seg.start,seg._end
  local raw=ctx.input:sub(start+1,stop)
  local left
  local function passes_score(c)
    if c._end~=stop or not assembled[c.type] then return true end
    if left==nil then left=gate.left(ctx,start) end
    return gate.accepts(c.text,#raw,left)
  end
  if not editing and ((#raw<3 and start==0) or not raw:match("^[a-z_']+$")) then return yield,nil,passes_score end
  local function alternative(c)
    if c._end==stop and assembled[c.type] and #c.text>=6 then
      if start>0 and left==nil then left=gate.left(ctx,start) end
      local strength=gate.join_strength(c.text,start>0 and left or "",#raw)
      -- Leave the native rare-character reading available in full-set mode.
      if strength==0 or (not strength and (c.type~="sentence" or ctx:get_option("extended_char"))) then return end
    end
    yield(c)
  end
  if editing then return alternative,nil,passes_score end
  local first=true
  local queue,eligible,partial
  local function finish()
    if not queue then return end
    local choices=queue
    queue=nil
    local best,left=1,nil
    if eligible and language.ready() then
      local context
      context,left=history(ctx,start)
      local top=rank_score(choices[1],raw,1,context,left,start)
      if top then
        for i=2,#choices do
          local c=choices[i]
          if c._end==stop and (assembled[c.type] or c.type=="phrase") then
            local v=rank_score(c,raw,i,context,left,start)
            if v and v>top then best,top=i,v end
          end
        end
      end
    end
    yield(choices[best])
    if best~=1 and gate.accepts(choices[1].text,#raw,left) then alternative(choices[1]) end
    for i=2,#choices do if i~=best then alternative(choices[i]) end end
  end
  local function emit(c)
    if first then
      first=false
      if #raw>=5 and #raw<=14 and c._end==stop and assembled[c.type] and not raw:find("[_']") then
        queue={c}
      else yield(c) end
    elseif queue then
      queue[#queue+1]=c
      if c._end==stop and (assembled[c.type] or c.type=="phrase") then
        eligible=true
      elseif c._end<stop then partial=true end
      if #queue>=5 and (not partial or #queue==6 or not eligible) then finish() end
    else alternative(c) end
  end
  return emit,finish,passes_score
end
return M
