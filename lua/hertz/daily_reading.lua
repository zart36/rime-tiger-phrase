-- CC-BY-4.0. Score complete paths in the existing regular-spelling lexicon.
local lex = require("hertz.local_reading")
local general = require("hertz.context_rank")
local native_paths = require("hertz.daily_paths")
local M = {}
local index, total, weights
local empty = {}

local function cached(limit, compute)
  local values, size = {}, 0
  return function(key)
    local v = values[key]
    if v == nil then
      v = compute(key)
      if size >= limit then values, size = {}, 0 end
      values[key], size = v, size + 1
    end
    return v
  end
end

local count = cached(512, function(s) return tonumber(index:lookup(s)) or 0 end)
local indexed = cached(128, function(raw)
  local packed = index:lookup("k" .. raw)
  if packed == "" then return empty end
  local out = {}
  for alias, word in packed:gmatch("([01])([^01]+)") do
    out[#out+1] = {word, tonumber(alias)}
  end
  return out
end)

local pieces = cached(256, function(raw)
  local native = lex.spellings(raw)
  local out = {}
  if native[1] then out[1] = {native[1], native[2]} end
  for _, item in ipairs(indexed(raw)) do
    if not out[1] or out[1][1] ~= item[1] then out[#out+1] = item end
    if #out == 2 then return out end
  end
  if native[3] and (#out == 0 or out[1][1] ~= native[3]) then
    out[#out+1] = {native[3], native[4]}
  end
  return out
end)

local proposals = cached(64, function(raw)
  local found = {}
  for _, item in ipairs(indexed(raw)) do found[item[1]] = item[2] end
  for pos = 1, #raw-1 do
    for _, left in ipairs(pieces(raw:sub(1,pos))) do
      for _, right in ipairs(pieces(raw:sub(pos+1))) do
        local word = left[1] .. right[1]
        if utf8.len(word) <= 6 then
          local cost = left[2] + right[2]
          if not found[word] or cost < found[word] then found[word] = cost end
        end
      end
    end
  end
  return found
end)

local function tail(s, n)
  local pos = utf8.offset(s, -n)
  return pos and s:sub(pos) or s
end

local function history_tail(text)
  local s = ""
  for _, ch in utf8.codes(tail(text or "", 3)) do
    s = ch >= 0x3400 and ch <= 0x9fff and (s .. utf8.char(ch)) or ""
  end
  return s ~= "" and s or "^"
end

local step = cached(512, function(seq)
  local i = utf8.offset(seq,-1)
  local ch, context = seq:sub(i), seq:sub(1,i-1)
  local p = (count(ch) + 0.1) / total
  for n = 1, utf8.len(context) do
    local h = tail(context,n)
    p = (count(h .. ch) + 8*p) / (count(h) + 8)
  end
  return math.log(p)
end)

local function language(text, history)
  local value, ctx = 0, history
  for _, cp in utf8.codes(text .. "$") do
    local seq = ctx .. utf8.char(cp)
    value, ctx = value + step(seq), tail(seq,3)
  end
  return value
end

-- The short completion scorer backs off over a fixed quantized model.
-- Cache its resolved transition separately from raw corpus counts.
local quantized = cached(384, function(seq)
  local value = count("q"..seq)
  local pair = tail(seq,2)
  if value==0 and pair~=seq then value=count("q"..pair) end
  if value==0 then value=count("q"..tail(seq,1)) end
  if value==0 then value=count("q?") end
  return value+1
end)

local lexical = cached(128,function(text) return count("w" .. text)/32 end)
local weak = cached(128,function(text)
  local previous, least
  for _,cp in utf8.codes(text) do
    local ch = utf8.char(cp)
    if previous then
      local value = general.count(previous .. ch)
      least = least and math.min(least,value) or value
    end
    previous = ch
  end
  return math.log(1+(least or 0))
end)
local language_pair = cached(128,function(key)
  local history,text = key:match("^([^/]*)/(.*)$")
  return {language(text,history),general.fragment(tail(history,2),text.."$")}
end)

local function readings(env,raw,original,history)
  if #raw > 7 then
    local possible = false
    for n = 5,7 do
      if indexed(raw:sub(1,n)) ~= empty or indexed(raw:sub(-n)) ~= empty then possible=true; break end
    end
    if not possible then return empty end
  end
  local edges = lex.alignment(original,raw)
  if not edges then return empty end
  local baseline, scores = language_pair(history.."/"..original), {}
  local original_size = utf8.len(original)
  local weak_old = weak(original)
  local function compare(first, last, old_cost, word, cost)
    local old = original:sub(first,last-1)
    if old == word then return end
    local text = original:sub(1,first-1) .. word .. original:sub(last)
    local lm = language_pair(history.."/"..text)
    local size = utf8.len(text)
    local daily, wide = lm[1]-baseline[1],lm[2]-baseline[2]
    local lift = 0
    if old~=original or history~="^" then
      local a,b = language_pair("^/"..old),language_pair("^/"..word)
      lift = (daily-b[1]+a[1]+wide-b[2]+a[2])*.5
    end
    local a,b = lexical(old),lexical(word)
    local old_frequency,new_frequency = math.log(1+count(old)),math.log(1+count(word))
    local weak_new = weak(text)
    local f = {daily,size-original_size,old_cost-cost,new_frequency-old_frequency,wide,b-a,a,b,
      weak_new-weak_old,old_cost,cost,original:sub(1,#text)==text and 1 or 0,
      text:sub(1,#original)==original and 1 or 0,old_frequency,new_frequency,weak_old,weak_new,
      lm[1]/(size+1)-baseline[1]/(original_size+1),lm[2]/(size+1)-baseline[2]/(original_size+1),lift}
    local score = weights[1]
    for i,v in ipairs(f) do score=score+weights[i+1]*v end
    if not scores[text] or score>scores[text][2] then scores[text]={text,score,lift} end
  end
  if #raw <= 7 then
    local model = proposals(raw)
    local other = native_paths(env,raw)
    for word,cost in pairs(model) do compare(1,#original+1,edges[1].cost,word,math.min(cost,other[word] or cost)) end
    for word,cost in pairs(other) do
      if model[word]==nil then compare(1,#original+1,edges[1].cost,word,cost) end
    end
  else
    for i = 1,#edges-1 do
      local cost = 0
      for j = i+1,#edges do
        cost = cost + edges[j-1].alias
        local a,b = edges[i],edges[j]
        local n = b.j-a.j
        if n > 7 then break end
        if n >= 5 and (i==1 or j==#edges) then
          for _, item in ipairs(indexed(raw:sub(a.j,b.j-1))) do compare(a.i,b.i,cost,item[1],item[2]) end
        end
      end
    end
  end
  local out = {}
  for _, item in pairs(scores) do out[#out+1] = item end
  table.sort(out,function(a,b) return a[2]>b[2] or (a[2]==b[2] and a[1]<b[1]) end)
  return out
end

-- The short-phrase model supplies alternatives at the first prefix candidate.
-- The original space choice, visible repairs and exact English take priority.
local function ready()
  if not index then
    index = ReverseDb("build/tiger_daily.reverse.bin")
    total = tonumber(index:lookup("total"))
    weights = {}
    for value in index:lookup("weights"):gmatch("[^,]+") do weights[#weights+1]=tonumber(value) end
  end
  return total and #weights>=21 and general.ready()
end

function M.filter(input,env)
  local raw, original, first = env.raw, nil, true
  local seen, later = {}, nil
  -- Use the original candidate order to rank the extra complete spelling.
  -- Show the native prefix first so it can be confirmed without an extra page.
  local emitted, page, head, done = {}, 0, nil, env.page_size<5
  local wide_after, held, shown_prefix, prefix_visible, omitted
  local function complete()
    done=true
    if not head or not ready() or count(head)>0 then return end
    local history=history_tail(env.engine.context.commit_history:latest_text())
    local text=require("hertz.short_completion").best(env,raw,head,history,emitted,language_pair,count,step,quantized)
    if text and text~=omitted then
      local extra=Candidate("tiger_daily",0,#raw,text,"")
      extra.preedit=raw
      yield(extra)
    end
  end
  local function emit(cand)
    if omitted and cand.type=="tiger_daily" and cand.text==omitted then return end
    if not done then
      if cand.type=="english_mix" then done=true; head=nil end
      if page==0 then
        if cand.start==0 and cand._end==#raw and not cand.text:find("[%z\1-\127]") then head=cand.text else done=true end
      end
      local text=cand.text
      if not emitted[text] then
        emitted[text]=true
        page=page+1
        if page==env.page_size then
          if not done and cand._end<#raw then
            if prefix_visible then complete() else wide_after=true end
          end
          done=true
        end
      end
    end
    if held and head and page>2 then
      held[#held+1]=cand
    elseif cand~=shown_prefix then
      if cand._end<#raw then prefix_visible=true end
      yield(cand)
    end
    if wide_after then wide_after=nil; complete() end
  end

  local function boundaries(native, history)
    if count(native) > 0 then return end
    local size = utf8.len(native)
    local baseline = language_pair(history.."/"..native)[1]
    local uncertain = baseline < -4.5*(size+1)
    if not uncertain and (size < 4 or baseline >= -3.5*(size+1)) then return end
    local paths = require("hertz.short_paths")(env, raw, history, step)
    local added = 0
    for text in paths:gmatch("[^|]+") do
      if not seen[text] and language(text,history) + 2.5*(utf8.len(text)-size) >= baseline-(uncertain and 1 or 0) then
        local cand = Candidate("tiger_daily", 0, #raw, text, "")
        cand.preedit = raw
        seen[text] = true
        emit(cand)
        added = added + 1
        if added == (uncertain and 2 or 1) then break end
      end
    end
    -- Reuse the regular-code edges and the neighbouring characters of the
    -- native reading. Preserve the complete choices that already precede it.
    if not uncertain then return end
    local complete = 0
    for _ in pairs(seen) do complete = complete + 1 end
    if complete >= math.min(5,env.page_size) then return end
    for _,text in ipairs(lex.readings(native,raw,history,seen)) do
      if language(text,history)+2.5*(utf8.len(text)-size) >= baseline-3 then
        local cand = Candidate("tiger_daily",0,#raw,text,"")
        cand.preedit = raw
        emit(cand)
        break
      end
    end
  end
  local function additions(prefix)
    if not original or not ready() then return end
    local history = history_tail(env.engine.context.commit_history:latest_text())
    local key = raw .. "/" .. original .. "/" .. history
    if env.daily_key ~= key then
      env.daily_options = readings(env,raw,original,history)
      env.daily_key = key
    end
    local native = original
    original = nil
    if prefix and head and env.page_size>=5 then held={} end
    for i=1,math.min(2,#env.daily_options) do
      local item = env.daily_options[i]
      if item[2]>=-2 and not seen[item[1]] then
        local cand = Candidate("tiger_daily",0,#raw,item[1],"")
        cand.preedit = raw
        seen[item[1]] = true
        emit(cand)
      end
    end
    -- On a compact menu a native word repair can occupy the sixth slot.
    if env.page_size < 5 and #raw >= 6 and #raw <= 8 and env.engine.context:get_option("tiger_typo") then
      later = function() boundaries(native,history) end
    else
      boundaries(native,history)
    end
    if held then
      local queued=held
      held=nil
      local available=#queued>0 and not seen[prefix.text]
      for _,item in ipairs(queued) do
        if item.text==prefix.text then available=false; break end
      end
      if available then shown_prefix=prefix; prefix_visible=true; yield(prefix) end
      for _,item in ipairs(queued) do yield(item) end
    end
  end
  -- A word repair can follow its first native prefix. Inspect only the slots
  -- left on that page and emit the prefix and its repair in their old order.
  local queued, protected, position = nil, 0, 0
  local function flush()
    for i=1,protected do emit(queued[i]) end
    additions(queued[protected+1])
    for i=protected+1,#queued do emit(queued[i]) end
    queued = nil
  end
  for cand in input:iter() do
    position = position + 1
    if later and position > 6 then later(); later = nil end
    if first then
      first = false
      if cand.start==0 and cand._end==#raw and not cand.text:find("[%z\1-\127]") then original=cand.text end
    end
    if cand.type=="english_mix" then original=nil end
    if cand._end==#raw then seen[cand.text]=true end
    if cand.type=="tiger_join_prefix" and not queued then
      local keys,text=env.engine.context:get_property("tiger_omitted_join"):match("^([^/]+)/(.*)$")
      if keys==raw then omitted=text end
      emit(cand)
    elseif queued then
      queued[#queued+1] = cand
      if cand._end==#raw then protected=#queued end
      if position >= env.page_size then flush() end
    elseif original and cand._end<#raw and #raw>=6 and #raw<=8 and position < env.page_size then
      queued = {cand}
    else
      if cand._end<#raw then additions(cand) end
      emit(cand)
    end
  end
  if queued then flush() end
  additions()
  if later then later() end
  if not done then complete() end
end

return M
