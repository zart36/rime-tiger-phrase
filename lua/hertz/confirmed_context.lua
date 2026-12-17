-- CC-BY-4.0. Read confirmed segments by their spelling boundary.
local genuine = require("hertz.candidate_origin")
local M = {}

function M.previous(ctx, start)
  local segments = ctx.composition:toSegmentation()
  for i = segments.size - 1, 0, -1 do
    local seg = segments:get_at(i)
    if seg._end <= start then
      if seg._end == start then return seg:get_selected_candidate() end
      return
    end
  end
end

function M.prefix(ctx, stop, with_display)
  local segments = ctx.composition:toSegmentation()
  local source, display, finish = {}, with_display and {}, 0
  for i = 0, segments.size - 1 do
    local seg = segments:get_at(i)
    if seg.start ~= finish or seg._end > stop then return end
    local cand = seg:get_selected_candidate()
    if not cand or cand._end ~= seg._end then return end
    source[#source+1] = genuine(cand).text
    if display then display[#display+1] = cand.text end
    finish = seg._end
    if finish == stop then return table.concat(source), display and table.concat(display) end
  end
end
return M
