-- CC-BY-4.0. Offer only readings that consume the complete original input.
local charset = require("hertz.charset_filter")
local full_codes = require("tiger.blind_map")
local rank_reading = require("hertz.context_rank")
local fluency = require("hertz.phrase_fallback")
local short_codes = require("tiger.short_word_codes")
local M = {}

-- Look for a complete tiling by actual full character codes, including at least
-- one four-key code. Reuse earlier positions when one key was appended.
function M.full_spelling(env, raw)
  local scores, begin = env.full_scores, #raw
  if not scores or raw:sub(1, -2) ~= env.previous_raw then
    scores, begin = {[0] = 0}, 1
    env.full_scores = scores
  end
  for stop = begin, #raw do
    local best = -1
    for length = 2, math.min(stop, 4) do
      local prefix = scores[stop - length]
      if prefix and prefix >= 0 and full_codes[raw:sub(stop - length + 1, stop)] then
        best = math.max(best, prefix + (length == 4 and 1 or 0))
      end
    end
    scores[stop] = best
  end
  env.previous_raw = raw
  return scores[#raw] > 0
end

function M.conventional(env, seg, raw, previous)
  if not env.full_sentence then
    env.full_sentence = Component.Translator(env.engine, "", "script_translator@full_sentence")
  end
  local result = env.full_sentence:query(raw, seg)
  if result then
    for alt in result:iter() do
      if alt._end == seg._end and alt.text ~= previous and charset.common(env, alt.text) then return alt end
      break
    end
  end
end

function M.after_prefix(env, seg, raw, prefix, previous)
  if not prefix or prefix.start ~= seg.start or prefix._end <= seg.start or prefix._end >= seg._end then return end
  if not env.suffix_sentence then
    env.suffix_sentence = Component.Translator(env.engine, "", "script_translator@suffix_sentence")
  end
  local tail = Segment(prefix._end, seg._end)
  tail.tags = Set({"dynamic_entry"})
  local result = env.suffix_sentence:query(raw:sub(prefix._end - seg.start + 1), tail)
  if result then
    for suffix in result:iter() do
      local text = prefix.text .. suffix.text
      if suffix._end == seg._end and (not previous or text ~= previous.text) and charset.common(env, text) then
        local alt = Candidate("tiger_sentence_alt", seg.start, seg._end, text, "")
        alt.preedit = raw
        local ctx = env.engine.context
        if previous and previous.type=="phrase" and prefix.type=="phrase" and seg.start==0
            and seg._end==#ctx.input and #raw<=27 and seg._end-prefix._end>=3
            and utf8.len(previous.text)>=4 then
          -- A dictionary suffix or a simple pair of words can be meaningful even when rare.
          local sentence=suffix:to_sentence()
          if sentence and sentence.entrys_size>=3
              and not fluency.accepts(text,#raw,fluency.left(ctx,0)) then
            return alt, {raw=raw, cut=prefix._end, prefix=prefix.text, suffix=suffix.text,
                         common=ctx:get_option("extended_char")}
          end
        end
        return alt
      end
      break
    end
  end
end

-- If the user deliberately selects the first half of an omitted join, its exact
-- second half remains available even when native context ranks a different suffix.
function M.continuation(env, seg)
  local saved = env.omitted_join
  if not saved or seg.start~=saved.cut or seg._end~=#saved.raw then return end
  local ctx = env.engine.context
  if ctx.input~=saved.raw or ctx:get_option("extended_char")~=saved.common then return end
  local spans = ctx.composition:toSegmentation()
  local preceding = spans.size>=2 and spans:get_at(-2)
  if not preceding or preceding.start~=0 or preceding._end~=seg.start then return end
  local chosen = preceding:get_selected_candidate()
  if chosen and (chosen.text==saved.prefix or (chosen.type=="simplified"
      and utf8.codepoint(chosen.text)>=0x3400 and utf8.codepoint(chosen.text)<=0x9fff
      and require("hertz.candidate_origin")(chosen).text==saved.prefix)) then
    local cand = Candidate("tiger_sentence_alt",seg.start,seg._end,saved.suffix,"")
    cand.preedit = saved.raw:sub(seg.start+1)
    return cand
  end
end

function M.first_complete(translator, segment, input)
  local stream = translator:query(input, segment)
  if stream then
    for cand in stream:iter() do
      if cand._end == segment._end then return cand end
      break
    end
  end
end

-- The normal stream lost its complete reading. Search the common-character table.
function M.common(env, segment, input)
  if not env.common_sentence then
    env.common_sentence = Component.Translator(env.engine, "", "script_translator@common_sentence")
  end
  return M.first_complete(env.common_sentence, segment, input)
end

-- Both words have the same regular spelling. Certify the text on either side
-- against the source keys before offering the second complete reading.
local function aligned_peer(env, seg, text, code, first, second)
  local a, b = text:find(first, 1, true)
  local replacement = second
  if not a then
    a, b = text:find(second, 1, true)
    replacement = first
  end
  if not a then return end
  local raw = env.engine.context.input:sub(seg.start + 1, seg._end)
  local pos
  if a == 1 then pos = raw:sub(1,#code) == code and 1
  elseif b == #text then pos = raw:sub(-#code) == code and (#raw-#code+1)
  else
    pos = raw:find(code,1,true)
    if pos and raw:find(code,pos+#code,true) then return end
  end
  if not pos or not raw:match("^[a-z]+$") then return end
  local function matches(keys, piece, offset)
    if #keys == 0 or #piece == 0 then return keys == piece end
    local span = Segment(offset, offset+#keys)
    span.tags = Set({"dynamic_entry", "common_entry"})
    local found = M.common(env, span, keys)
    return found and found.text == piece
  end
  local left, right = text:sub(1,a-1), text:sub(b+1)
  if matches(raw:sub(1,pos-1), left, seg.start) and matches(raw:sub(pos+#code), right, seg.start+pos+#code-1) then
    local cand = Candidate("tiger_word_alt",seg.start,seg._end,left .. replacement .. right,"")
    cand.preedit = raw
    return cand
  end
end

function M.shared_word(env, seg, text)
  for _, pair in ipairs(short_codes.pairs) do
    local alt = aligned_peer(env, seg, text, pair[1], pair[2], pair[3])
    if alt then return alt end
  end
end

-- A pair of two-key entries still goes through the short-input spelling
-- prism. Offer the native word-code reading alongside its existing first choice.
function M.short_words(env, seg, previous)
  local keys = env.engine.context.input:sub(seg.start+1,seg._end)
  if not short_codes.split[keys:sub(1,2)] and not short_codes.split[keys:sub(3)] then return end
  if not keys:match("^[a-z]+$") then return end
  local split = Segment(seg.start,seg._end+1)
  split.tags = Set({"dynamic_entry"})
  local result = M.common(env,split,keys:sub(1,2) .. "_" .. keys:sub(3))
  if result and result.text ~= previous then
    local alt = Candidate("tiger_word_alt",seg.start,seg._end,result.text,"")
    alt.preedit = keys
    return alt
  end
end

-- Both original keys and the preceding native context matter when editing a
-- composition. Keep the two recent whole-input queries, including empty results.
local function as_candidate(seg, raw, entry)
  if not entry.text then return end
  local candidate = Candidate("tiger_contextual", seg.start, seg._end, entry.text, "")
  candidate.preedit = raw
  return candidate, entry.promote
end

function M.contextual(env, seg, raw, original)
  if #raw < 8 or #raw > 96 then return end
  local ctx = env.engine.context
  local complete = seg.start == 0 and seg._end == #ctx.input
  local history = complete and ctx.commit_history:latest_text()
  local extended = ctx:get_option("extended_char")
  if complete then
    for _, entry in ipairs(env.recent_readings or {}) do
      if entry.raw == raw and entry.primary == original.text and
         entry.history == history and entry.extended == extended then
        return as_candidate(seg, raw, entry)
      end
    end
  end
  if not env.contextual_translator then
    env.contextual_translator = Component.Translator(env.engine, "", "script_translator@contextual_reading")
  end
  local entry = {raw=raw, primary=original.text, history=history, extended=extended}
  local stream = env.contextual_translator:query(raw, seg)
  if stream then
    for other in stream:iter() do
      if other._end == seg._end and other.text ~= original.text and charset.common(env, other.text) then
        entry.text, entry.promote = other.text, rank_reading.promote(original, other)
      end
      break
    end
  end
  if complete then
    local previous = env.recent_readings
    env.recent_readings = {entry, previous and previous[1]}
  end
  return as_candidate(seg, raw, entry)
end

return M
