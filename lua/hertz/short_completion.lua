-- CC-BY-4.0. Rank regular Tiger spellings for a vacant full-phrase choice.
local lex = require("hertz.local_reading")
local search = require("hertz.short_paths")
local M = {}

local function tail(s)
  local i=utf8.offset(s,-2)
  return i and s:sub(i) or s
end

local function common(a,b)
  local first,last=0,0
  -- Regular-code words contain CJK characters; compare complete codepoints.
  local x,y={},{}
  for _,ch in utf8.codes(a) do x[#x+1]=ch end
  for _,ch in utf8.codes(b) do y[#y+1]=ch end
  local n=math.min(#x,#y)
  while first<n and x[first+1]==y[first+1] do first=first+1 end
  while last<n-first and x[#x-last]==y[#y-last] do last=last+1 end
  return first+last
end

local empty = {}
local function decode(env,raw,head,history,score_pair,count,step,quantized)
  local config = require("tiger.short_rank")
  local w=config.weights
  local base=score_pair(history.."/"..head)
  local n=utf8.len(head)
  if base[1] >= config.gate*(n+1) then return empty end
  local original=lex.alignment(head,raw)
  if not original then return empty end
  local function extra(text)
    if w[8]==0 then return 0 end
    local ctx,score=tail(history),0
    for _,cp in utf8.codes(text.."$") do
      local ch=utf8.char(cp)
      local seq=ctx..ch
      ctx=tail(seq)
      score=score+quantized(seq)
    end
    return score/128
  end
  local function score(word,lm,edges,shared)
    return w[1]*lm[1]+w[2]*lm[2]+w[3]*utf8.len(word)+w[4]*edges[1].cost+
           w[5]*(#edges-1)+w[6]*math.log(1+count(word))+w[7]*shared+w[8]*extra(word)
  end
  local threshold=score(head,base,original,n)-config.margin
  if not env.completion_search then env.completion_search={} end
  local paths=search(env.completion_search,raw,history,step,config.width)
  local words = {}
  for word in paths:gmatch("[^|]+") do
    if word ~= head then words[#words+1]=word end
  end
  if #words==0 then return empty end
  local function evaluate(word)
    local edges=lex.alignment(word,raw)
    if not edges then return false end
    local value=score(word,score_pair(history.."/"..word),edges,common(word,head))
    return value>=threshold and value or false
  end
  return {words=words, scores={}, evaluate=evaluate}
end

-- Ranking uses only the code, the original reading and the explicit history.
-- Menu placement is decided afterwards against the words actually displayed.
function M.best(env,raw,head,history,visible,score_pair,count,step,quantized)
  local key=raw.."/"..head.."/"..history
  -- Menu redraws and backspacing commonly revisit the current or preceding spelling.
  local state
  if env.completion_key==key then
    state=env.completion_value
  elseif env.previous_completion_key==key then
    state=env.previous_completion_value
  else
    state=decode(env,raw,head,history,score_pair,count,step,quantized)
    env.previous_completion_key,env.previous_completion_value=env.completion_key,env.completion_value
    env.completion_key,env.completion_value=key,state
  end
  if state==empty then return end
  local best,top
  for i,word in ipairs(state.words) do
    if not visible[word] then
      local value=state.scores[i]
      if value==nil then value=state.evaluate(word); state.scores[i]=value end
      if value and (not top or value>top or (value==top and word<best)) then best,top=word,value end
    end
  end
  return best
end
return M
