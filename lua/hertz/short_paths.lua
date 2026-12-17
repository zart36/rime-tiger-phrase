-- CC-BY-4.0. Decode regular short spellings using the existing Chinese character model.
local lex = require("hertz.local_reading")

local function offer(list, text, score, context, width)
  local size = #list
  if size == width and score < list[size].score then return end
  local previous = list.scores[text]
  if previous then
    if previous >= score then return end
    for i=1,size do
      if list[i].text==text then table.remove(list,i); break end
    end
  end
  local pos = #list + 1
  while pos > 1 do
    local above = list[pos-1]
    if above.score > score or (above.score == score and above.text > text) then break end
    pos = pos - 1
  end
  table.insert(list, pos, {text=text, score=score, context=context})
  list.scores[text]=score
  if #list > width then
    list.scores[list[width+1].text]=nil
    list[width+1] = nil
  end
end

local function last_two(s)
  local i = utf8.offset(s,-2)
  return i and s:sub(i) or s
end

-- The beam uses only the fixed lexicon, the character model and its explicit
-- history. Reuse complete results across edits and sessions without retaining
-- engine objects or growing a frame table for every spelling ever entered.
local results, used = {}, 0
return function(env, raw, history, step, width)
  width = width or 4
  local key = width.."/"..history.."/"..raw
  if results[key] then return results[key] end
  local frames = env.short_frames
  local matched = 0
  if frames and env.short_history == history then
    local previous = env.short_input
    while matched < math.min(#previous,#raw) and previous:byte(matched+1) == raw:byte(matched+1) do
      matched = matched + 1
    end
  else
    frames = {[0]={{text="", score=0, context=last_two(history)}}}
    env.short_frames, env.short_history = frames, history
  end
  for stop = matched+1, #raw do
    local next_frame = {scores={}}
    for start = math.max(0,stop-4), stop-1 do
      local entries = lex.spellings(raw:sub(start+1,stop))
      for i = 1,#entries,2 do
        local word, alias = entries[i], entries[i+1]
        local length = utf8.len(word)
        for _, path in ipairs(frames[start]) do
          local score, ctx = path.score - 4.5*alias, path.context
          -- Frames are descending. A log probability is at most zero, so
          -- each added character can contribute at most its unit bonus.
          -- Keep exact ties and a margin for floating-point addition.
          if #next_frame == width and score+length+1e-9 < next_frame[width].score then break end
          if #word<=4 then
            -- A single CJK codepoint in the regular lexicon. Losing paths
            -- need neither a concatenated candidate nor a new UTF-8 context.
            local seq=ctx..word
            score=score+step(seq)+1
            if #next_frame<width or score>=next_frame[width].score then
              offer(next_frame,path.text..word,score,last_two(seq),width)
            end
          else
            for _, cp in utf8.codes(word) do
              local seq = ctx .. utf8.char(cp)
              score, ctx = score + step(seq) + 1, last_two(seq)
            end
            offer(next_frame,path.text..word,score,ctx,width)
          end
        end
      end
    end
    frames[stop] = next_frame
  end
  -- A backspace can reuse a shorter frame without forgetting the following
  -- frame. A different next key overwrites all positions after the mismatch.
  if matched<#raw or not env.short_input then env.short_input = raw end
  local final = {scores={}}
  for _,path in ipairs(frames[#raw]) do
    offer(final,path.text,path.score+step(path.context.."$"),path.context,width)
  end
  if used>=384 then results,used={},0 end
  local texts={}
  for i,path in ipairs(final) do texts[i]=path.text end
  local packed=table.concat(texts,"|")
  results[key],used=packed,used+1
  return packed
end
