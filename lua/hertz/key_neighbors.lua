-- CC-BY-4.0. Same-row substitutions for character and word repairs.
local neighbors = {}
for _, row in ipairs({ "qwertyuiop", "asdfghjkl", "zxcvbnm" }) do
  for i = 1, #row do
    neighbors[row:sub(i, i)] = row:sub(math.max(1, i - 1), i - 1) .. row:sub(i + 1, i + 1)
  end
end
return neighbors
