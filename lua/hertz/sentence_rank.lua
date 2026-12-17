-- CC-BY-4.0. Rank short Chinese readings and extend the deep menu of long sentences.
local function init(env)
  env.page_size = env.engine.schema.page_size
end

local function tags_match(seg,env)
  if seg.start~=0 or seg._end<5 or seg._end>96 or (seg._end>14 and seg._end<28)
     or not seg:has_tag("dynamic_entry") then return false end
  local raw=env.engine.context.input
  if #raw~=seg._end or not raw:match("^[a-z]+$") then return false end
  env.raw=raw
  return true
end

local function filter(input,env)
  if #env.raw <= 14 then
    require("hertz.daily_reading").filter(input,env)
    return
  end
  local raw,base,first,seen,n=env.raw,nil,true,{},0
  -- Keep the six established long-sentence choices and any wider first page.
  local protected_count = math.max(6, env.page_size)
  local function additional()
    if not base then return end
    local search=require("hertz.local_reading")
    for _,t in ipairs(search.double_readings(base,raw,env.engine.context.commit_history:latest_text(),seen)) do
      local c=Candidate("tiger_double_reading",0,#raw,t,"")
      c.preedit=raw
      yield(c)
    end
    base=nil
  end
  for c in input:iter() do
    if first and c.start==0 and c._end==#raw and
       (c.type=="sentence" or c.type=="tiger_contextual") and utf8.len(c.text)>=21 then base=c.text end
    first=false
    if base then
      if n>=protected_count then additional()
      elseif not seen[c.text] then seen[c.text]=true; n=n+1 end
    end
    yield(c)
  end
  additional()
end

return {init=init,func=filter,tags_match=tags_match}
