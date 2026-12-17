-- CC-BY-4.0. Absolute evidence for one Chinese reading of the current spelling.
-- Both caches hold scalars only. A score never depends on a competing candidate.
local M = {}
local confirmed = require("hertz.confirmed_context")
local bound
local model = require("tiger.phrase_evidence")
local grams, used = {}, 0
local cache, size = {}, 0
local threshold = 0
-- Productive two-character fragments can lack an observed pair (a pronoun
-- with a verb, a preposition with its object, or a word with a particle).
local starters="我你您他她它谁这那每从由向到对把被给让用往跟与"
local particles="了着过的地得啊呀吗呢吧嘛啦呗哇哦么们"

-- The low bit denotes a complete dictionary expression. Remaining bits store
-- quantized occurrence strength over Chinese words and text from the two models.
local function evidence(text)
  local value = grams[text]
  if value~=nil then return value end
  value=model.word(text)
  if used>=384 then grams,used={},0 end
  grams[text],used=value,used+1
  return value
end

local function score(text, keys, left)
  local n=utf8.len(text)
  if not n or n==0 then return -math.huge end
  if n==1 then return 10 end
  local whole=evidence(text)
  if whole%2==1 then return 10 end
  if not bound then bound=require("tiger.bound_chars") end
  local prev,prev2,prev3,prev4
  if left~="" then prev=bound(left) or left end
  local pairs,words,triples,power,missing,run,longest=0,0,0,0,0,0,0
  local prior_pair,prior_triple,previous_word,weak_middle,bound_gap
  local opening_gap,double_gap
  local covered,cover_two,cover_three=true,false,false
  for _,cp in utf8.codes(text) do
    local ch=utf8.char(cp)
    ch=bound(ch) or ch
    local next_covered=false
    if prev then
      local pair=prev..ch
      local val=evidence(pair)
      local triple=prev2 and evidence(prev2..pair) or 0
      local lexical=val%2==1
      if not prior_pair then opening_gap=val==0 elseif val==0 and prior_pair==0 then double_gap=true end
      next_covered=(lexical and cover_two) or (triple%2==1 and cover_three)
      if val>0 then pairs=pairs+1 else missing=missing+1 end
      if lexical then words=words+1 end
      power=power+math.min(6,(val//2)*0.173286795)
      if prev2 then
        if triple>0 then triples,run=triples+1,0 else run=run+1; longest=math.max(longest,run) end
      end
      -- A weak seam surrounded by unattested triples cannot borrow confidence
      -- from familiar words at the ends of a long candidate.
      if prev3 and prior_triple==0 and triple==0 and prior_pair<=12
          and prior_pair%2==0 and not previous_word and not lexical
          and (not prev4 or evidence(prev4..prev3..prev2)%2==0) then weak_middle=true end
      if prev2 and triple==0 then
        local following=val<=4 and bound(">"..prev2..prev)
        local preceding=prior_pair and prior_pair<=4 and bound("<"..pair)
        if following and following~=ch or preceding and preceding~=prev2 then bound_gap=true end
      end
      previous_word,prior_pair,prior_triple=prior_pair and prior_pair%2==1,val,triple
    end
    cover_three,cover_two,covered=cover_two,covered,next_covered
    prev4,prev3,prev2,prev=prev3,prev2,prev,ch
  end
  local edges=n-1+(left~="" and 1 or 0)
  if n==2 and left=="" then
    if pairs>0 then return 2 end
    return (starters:find(prev2,1,true) or particles:find(prev,1,true)) and 0.5*keys-2.5 or -2
  end
  local context=math.max(1,edges-1)
  local value=1.45*pairs/edges+1.4*words/edges+2.8*triples/context+0.32*power/edges
      +1.15*math.min(3,keys/n)+2.3*math.max(0,math.min(1,keys/n-1.75))-0.57*longest-0.30*missing-2.8
  if covered then value=value+1.0 end
  if n>=4 and triples==0 and opening_gap and keys<2*n then value=value-1.5 end
  if n>=4 and double_gap and keys<2.4*n then value=value-2 end
  if weak_middle then value=value-5 end
  if bound_gap then value=value-5 end
  return value
end

function M.score(text, keys, left)
  local id = keys.."/"..left.."/"..text
  local result = cache[id]
  if result==nil then
    result = score(text,keys,left)
    if size>=128 then cache,size={},0 end
    cache[id],size=result,size+1
  end
  return result
end

function M.accepts(text, keys, left)
  return M.score(text, keys, left) >= threshold
end

function M.left(ctx, start)
  local text
  if start>0 then
    local chosen=confirmed.previous(ctx,start)
    text=chosen and chosen.text
  else
    text=ctx.commit_history:latest_text()
  end
  if not text or text=="" then return "" end
  local last=utf8.offset(text,-1)
  local cp=utf8.codepoint(text,last)
  return cp>=0x3400 and cp<=0x9fff and text:sub(last) or ""
end

-- A five-character phrase has two overlapping four-grams. For a well
-- specified spelling of two dictionary words (2+3 or 3+2), allow one
-- observed four-gram plus independent three-character boundary evidence.
local function two_words(text, keys)
  if #text~=15 or keys<9 then return false end
  for cut=6,9,3 do
    if evidence(text:sub(1,cut))%2==1 and evidence(text:sub(cut+1))%2==1
        and evidence(text:sub(cut-2,cut+3))>0 then return true end
  end
  return false
end

-- Zero means insufficient clause evidence for an alternative. Positive
-- evidence also informs first-choice ranking. A confirmed prefix supplies
-- the left boundary, so suffixes only need an attested ending.
local function strength(text, left, keys)
  if #text<6 or evidence(text)%2==1 then return 1 end
  if not bound then bound=require("tiger.bound_chars") end
  local n=(#text+#left)//3
  local a,b,c,backoff,observed
  if left~="" then c=utf8.codepoint(bound(left) or left) end
  for pos,cp in utf8.codes(text) do
    if cp<0x3400 or cp>0x9fff then return nil end
    local normal=bound(utf8.char(cp))
    local d=normal and utf8.codepoint(normal) or cp
    if a then
      local edges=(left=="" and pos==10 and 1 or 0) | (pos+2==#text and 2 or 0)
      local flags=model.clause(a,b,c,d)
      if edges~=0 then
        if flags&4~=0 then observed=true end
        if flags&edges~=edges then
          if left~="" or not two_words(text,keys) then return 0 end
          local shorter=edges==1 and model.clause(a,b,c) or model.clause(b,c,d)
          if shorter&edges~=edges then return 0 end
          backoff=true
        end
      elseif flags&4==0 and evidence(utf8.char(a,b,c,d))%2==0 then return 0 end
    end
    a,b,c=b,c,d
  end
  if n<4 then
    local flags=a and model.clause(a,b,c) or model.clause(b,c)
    local edges=left=="" and 3 or 2
    if flags&edges~=edges then return 0 end
    return n==3 and evidence(text)==0 and 0.5 or 1
  end
  if backoff then return observed and 0.5 or 0 end
  return 1
end

-- Reuse the same decision when the runner-up is subsequently displayed.
local joins, count = {}, 0
function M.join_strength(text, left, keys)
  local key=keys.."/"..left.."/"..text
  local value=joins[key]
  if value==nil then
    value=strength(text,left,keys)
    if value==nil then return end
    if count>=128 then joins,count={},0 end
    joins[key],count=value,count+1
  end
  return value
end
return M
