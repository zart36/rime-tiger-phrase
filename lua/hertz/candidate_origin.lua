-- CC-BY-4.0. Native get_genuine unwraps only one ShadowCandidate layer.
-- Two OpenCC filters plus annotations can leave another wrapper underneath.
return function(cand)
  for _ = 1, 8 do
    local kind = cand:get_dynamic_type()
    if kind ~= "Shadow" and kind ~= "Uniquified" then break end
    cand = cand:get_genuine()
  end
  return cand
end
