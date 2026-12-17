-- CC-BY-4.0. Bounded repairs in the existing two-character word index.
local M = {}
local codes
local adjacent = require("hertz.key_neighbors")

local function candidate(item, start, raw)
  local label = "词语纠错→"
  if item.repeated ~= nil then
    label = item.repeated and "重按纠错→" or "换序纠错→"
  end
  local cand = Candidate("tiger_word_typo", start, start + #raw, item.text, label .. item.code)
  cand.preedit = raw
  return cand
end

function M.neighbors(first, env, start, stop)
  local context = env.engine.context
  if not first or first.start ~= start or not context:get_option("tiger_typo") then return end
  local input = context.input
  local length = #input - start
  if length < 6 or length > 8 or stop ~= #input then return end
  local raw = start == 0 and input or input:sub(start + 1)
  if not raw:match("^[a-z]+$") then return end
  -- Existing whole vocabulary candidates are authoritative. Auto-assembled
  -- sentences are kept first, but may still receive low-ranked alternatives.
  if first._end == #input and first:get_genuine().type ~= "sentence" then return end
  if not codes then codes = require("tiger.word_map") end
  if codes[raw] then return end
  local common_only = context:get_option("extended_char")
  local found, seen = {}, {}
  for i = 1, #raw do
    for letter in adjacent[raw:sub(i, i)]:gmatch(".") do
      local code = raw:sub(1, i - 1) .. letter .. raw:sub(i + 1)
      local payload = codes[code]
      if payload then
        for weight, common, text in payload:gmatch("([^: ]+):([01]):([^ ]+)") do
          weight = tonumber(weight)
          local previous = seen[text]
          if (not common_only or common == "1") and (not previous
              or weight > previous.weight or (weight == previous.weight and code < previous.code)) then
            if previous then
              previous.weight, previous.code = weight, code
            else
              local item = {text = text, code = code, weight = weight}
              seen[text] = item
              found[#found + 1] = item
            end
          end
        end
      end
    end
  end
  if #found == 0 then return end
  table.sort(found, function(a, b)
    if a.weight ~= b.weight then return a.weight > b.weight end
    if a.code ~= b.code then return a.code < b.code end
    return a.text < b.text
  end)
  local result = {}
  local initial_quality = start == 0 and math.min(-10, first.quality - 0.01)
  for i = 1, math.min(2, #found) do
    result[i] = candidate(found[i], start, raw)
    if initial_quality then result[i].quality = initial_quality - i * 0.001 end
  end
  return result
end

-- A swap and a repeated key compete in the same lookup. Ambiguous repairs abstain.
local function ordered_keys(raw, common_only)
  if not codes then codes = require("tiger.word_map") end
  if codes[raw] then return end
  local result
  for i=1,#raw-1 do
    local left, right = raw:sub(i,i), raw:sub(i+1,i+1)
    local code
    if left==right then
      if #raw>=7 then code=raw:sub(1,i)..raw:sub(i+2) end
    elseif #raw<=8 then
      code=raw:sub(1,i-1)..right..left..raw:sub(i+2)
    end
    local payload = code and codes[code]
    if payload then
      for common, word in payload:gmatch("[^: ]+:([01]):([^ ]+)") do
        if not common_only or common=="1" then
          if result and word~=result.text then return end
          if not result or code<result.code then result={text=word,code=code,repeated=left==right,common=common=="1"} end
        end
      end
    end
  end
  return result
end

-- After a real prefix selection, offer at most one repair for the active span.
-- Its absolute endpoints let Rime commit the preceding selection intact.
function M.suffix(first, env, start, stop, raw)
  if first.start ~= start then return end
  local head = first.text
  local kind = first._end == stop and first:get_genuine().type
  local lexical = kind and kind ~= "sentence"
  if lexical and (kind ~= "phrase" or #raw < 7 or not raw:match("(.)%1") or utf8.len(head) ~= 3) then return end
  local repair = ordered_keys(raw, env.engine.context:get_option("extended_char"))
  if repair then
    local contains = head:find(repair.text, 1, true)
    if lexical or contains then
      -- Rime may type the three-character reading as a phrase or a sentence.
      -- Only an unambiguous repeated key can offer its contained common word.
      if not (contains and repair.repeated and repair.common and first._end == stop and utf8.len(head) == 3
          and not head:find("[%z\1-\127]")) then return end
    end
    return candidate(repair, start, raw)
  end
  if lexical then return end
  local neighbors = M.neighbors(first, env, start, stop)
  return neighbors and neighbors[1]
end

function M.init(env)
  env.enabled=env.engine.schema.config:get_bool("word_typo/enable")
end

function M.tags_match(seg,env)
  if not env.enabled or seg.start~=0 or seg._end<6 or seg._end>9 or not seg:has_tag("dynamic_entry") then return false end
  local ctx=env.engine.context
  local raw=ctx.input
  if #raw~=seg._end or not ctx:get_option("tiger_typo") or not raw:match("^[a-z]+$")
      or (#raw==9 and not raw:match("(.)%1")) then return false end
  local common=ctx:get_option("extended_char")
  if raw~=env.raw or common~=env.common then
    env.raw,env.common,env.repair=raw,common,ordered_keys(raw,common)
  end
  return env.repair~=nil
end

function M.func(input,env)
  local repair, raw = env.repair, env.raw
  local items={}
  for cand in input:iter() do
    if repair then
      local text=cand.text
      local reliable=#items==0 and cand._end==#raw and
          (cand:get_genuine().type~="sentence" or text:find(repair.text,1,true))
      if reliable or text==repair.text or cand.type=="english_mix" or cand.type=="tiger_word_typo" or #items>=32 then
        repair=nil
        for _,previous in ipairs(items) do yield(previous) end
      end
    end
    if repair then items[#items+1]=cand else yield(cand) end
  end
  if not repair or #items==0 then return end
  local suggestion=candidate(repair,0,raw)
  local first
  for _,cand in ipairs(items) do
    yield(cand)
    if not first then first=cand.text
    elseif suggestion and cand.text~=first then yield(suggestion); suggestion=nil end
  end
  if suggestion then yield(suggestion) end
end

return M
