-- CC-BY-4.0. Substitute one short span at certified Tiger code boundaries.
local lex = require("tiger.local_codes")
local model = require("hertz.context_rank")
local M = {}
local EMPTY = {}

-- Cache keys include everything that determines the value. Empty lists are
-- cacheable too. The two generations bound memory during long sessions.
local function memo(limit)
  local recent, older, used = {}, {}, 0
  return function(key, compute, ...)
    local result = recent[key] or older[key]
    if result then return result end
    result = compute(...)
    if used >= limit then older, recent, used = recent, {}, 0 end
    recent[key], used = result, used+1
    return result
  end
end

-- A bucket is a packed, read-only string. Decode only the few spellings
-- touched by this input, keeping the Lua heap small for the native filters.
local spelling_cache=memo(64)
local function unpack_spelling(key)
  local bucket=lex[key:sub(1,2)]
  if not bucket then return EMPTY end
  local _,mark=bucket:find("|"..key:sub(3).."=",1,true)
  if not mark then return EMPTY end
  local stop=bucket:find("|",mark+1,true)
  local entries={}
  for alias,word in bucket:sub(mark+1,stop-1):gmatch("([01])([^01]+)") do
    entries[#entries+1]=word
    entries[#entries+1]=tonumber(alias)
  end
  return entries
end
local function spelling(key)
  return spelling_cache(key,unpack_spelling,key)
end

-- Find a complete spelling of the native text. Keep the least costly
-- alignment, including ordinary non-first character codes and word codes.
local function compute_alignment(text, raw)
  local cache = {}
  local function visit(i,j)
    if j > #raw then return i > #text and {cost=0} or false end
    local key = i*(#raw+1)+j
    if cache[key] ~= nil then return cache[key] end
    local best = false
    for last = math.min(j+3,#raw),j,-1 do
      local items = spelling(raw:sub(j,last))
      if items~=EMPTY then
        for n=1,#items,2 do
          local token,alias = items[n],items[n+1]
          if text:sub(i,i+#token-1)==token then
            local tail = visit(i+#token,last+1)
            if tail and (not best or alias+tail.cost < best.cost) then
              best = {i=i,j=j,alias=alias,cost=alias+tail.cost,tail=tail}
              if best.cost==0 then cache[key]=best; return best end
            end
          end
        end
      end
    end
    cache[key]=best
    return best
  end
  local node = visit(1,1)
  if not node then return end
  local edges = {}
  while node.tail do edges[#edges+1]=node; node=node.tail end
  edges[#edges+1]={i=#text+1,j=#raw+1}
  return edges
end

-- Three sixteen-path shortlists fit in one generation while editing a word.
local cached_alignment=memo(24)
local function lookup_alignment(text,raw)
  return compute_alignment(text,raw) or EMPTY
end
local function align(text,raw)
  local edges=cached_alignment(raw.."/"..text,lookup_alignment,text,raw)
  if edges~=EMPTY then return edges end
end
M.alignment = align
M.spellings = spelling
function M.spelling_cost(text,raw)
  local edges=align(text,raw)
  return edges and edges[1].cost
end

local choices_cache = memo(64)
local function choices(keys)
  local readings = {}
  local function extend(pos, prefix, cost, length)
    for last=pos,math.min(#keys,pos+3) do
      local items=spelling(keys:sub(pos,last))
      if items~=EMPTY then
        for n=1,#items,2 do
          local token=items[n]
          local size=length+utf8.len(token)
          if size<=3 then
            local word=prefix..token
            if length==0 or model.observed(word) then
              local weight=cost+items[n+1]
              if last==#keys then
                if not readings[word] or weight<readings[word] then readings[word]=weight end
              elseif size<3 then
                extend(last+1,word,weight,size)
              end
            end
          end
        end
      end
    end
  end
  extend(1,"",0,0)
  return next(readings) and readings or EMPTY
end

local window_cache = memo(64)
local function compare(keys, original, left, right, aliases)
  local result, base = {}, nil
  for word,cost in pairs(choices_cache(keys,choices,keys)) do
    if word~=original then
      base = base or model.fragment(left,original..right)
      local gain = model.fragment(left,word..right)-base+6*(aliases-cost)
      if gain > -3 then result[#result+1] = {word,gain} end
    end
  end
  return #result>0 and result or EMPTY
end

local function last_two(s)
  local i=utf8.offset(s,-2)
  return i and s:sub(i) or s
end

local function preceding(history)
  local text=last_two(history or "")
  local tail=""
  for _,c in utf8.codes(text) do
    if c>=0x3400 and c<=0x9fff then tail=tail..utf8.char(c) else tail="" end
  end
  return tail~="" and tail or "^"
end

-- Enumerate local rewrites at certified edges of the original spelling.
local function each_edit(text,raw,history,offer)
  local edges=align(text,raw)
  if not edges or not model.ready() then return end
  local front=preceding(history)
  for p=1,#edges-1 do
    local i,j=edges[p].i,edges[p].j
    local left=last_two(front..text:sub(1,i-1))
    local cost=0
    for q=p+1,math.min(#edges,p+3) do
      local k,l=edges[q].i,edges[q].j
      if l-j>7 then break end
      local original=text:sub(i,k-1)
      if utf8.len(original)>3 then break end
      cost=cost+edges[q-1].alias
      local suffix=text:sub(k).."$"
      local cut=utf8.offset(suffix,3)
      local right=cut and suffix:sub(1,cut-1) or suffix
      local keys=raw:sub(j,l-1)
      local cache_key=keys.."/"..original.."/"..left.."/"..right..cost
      for _,item in ipairs(window_cache(cache_key,compare,keys,original,left,right,cost)) do
        offer(i,k,item[1],item[2])
      end
    end
  end
end

function M.readings(text,raw,history,seen)
  local ranked,first,second={},nil,nil
  local function better(a,b)
    return not b or ranked[a]>ranked[b] or (ranked[a]==ranked[b] and a>b)
  end
  each_edit(text,raw,history,function(i,k,word,score)
    local t=text:sub(1,i-1)..word..text:sub(k)
    if not seen[t] and (not ranked[t] or score>ranked[t]) then
      ranked[t]=score
      if t~=first and better(t,first) then second,first=first,t
      elseif t~=first and t~=second and better(t,second) then second=t end
    end
  end)
  return {first,second}
end

-- Two independent changes are offered when the user browses deeper in a menu.
function M.double_readings(text,raw,history,seen)
  local by_text={}
  each_edit(text,raw,history,function(i,k,word,score)
    if score<0 then return end
    local t=text:sub(1,i-1)..word..text:sub(k)
    if not by_text[t] or by_text[t].score<score then
      by_text[t]={i=i,k=k,word=word,score=score,surface=t}
    end
  end)
  local spans={}
  for _,v in pairs(by_text) do spans[#spans+1]=v end
  table.sort(spans,function(a,b)
    if a.score~=b.score then return a.score>b.score end
    return a.surface>b.surface
  end)
  local combined={}
  for u=1,math.min(8,#spans)-1 do
    for v=u+1,math.min(8,#spans) do
      local a,b=spans[u],spans[v]
      if a.i>b.i then a,b=b,a end
      if a.k<=b.i and utf8.len(text:sub(a.k,b.i-1))>=2 then
        local t=text:sub(1,a.i-1)..a.word..text:sub(a.k,b.i-1)..b.word..text:sub(b.k)
        if not seen[t] then combined[t]=math.max(combined[t] or 0,a.score+b.score) end
      end
    end
  end
  local ranked={}
  for t in pairs(combined) do ranked[#ranked+1]=t end
  table.sort(ranked,function(a,b)
    if combined[a]~=combined[b] then return combined[a]>combined[b] end
    return a>b
  end)
  return {ranked[1],ranked[2]}
end

return M
