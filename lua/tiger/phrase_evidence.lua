-- CC-BY-4.0. Read each bucket directly from one file. Words and clauses have
-- separate bounded caches shared across input sessions.
local word_index, left, right
local function open_index(name, kind, stride)
  local path = package.searchpath("tiger." .. name, (package.path:gsub("%?%.lua", "?.bin")))
  local file = path and io.open(path, "rb")
  local header = file and file:read(12)
  if header and #header == 12 then
    local magic, first, limit = string.unpack("<c4I4I4", header)
    if magic == kind and first < limit and limit <= 65536 then
      local bytes = 4 * (limit - first + 1)
      local offsets = file:read(bytes)
      local payload = 12 + bytes
      if offsets and #offsets == bytes and
          file:seek("end") == payload + stride * string.unpack("<I4", offsets, bytes - 3) then
        return {file=file, offsets=offsets, first=first, limit=limit, payload=payload}
      end
    end
  end
  if file then file:close() end
  log.error("Tiger: missing or invalid index " .. name .. ".bin")
  return false
end

local function read_bucket(cache, bucket, index, stride)
  local slot = bucket & 63
  local entry = cache[slot]
  if entry and entry.bucket == bucket then return entry.data end
  local first,last = string.unpack("<I4I4", index.offsets, 4*(bucket-index.first)+1)
  index.file:seek("set", index.payload + stride*first)
  local data = index.file:read(stride*(last-first)) or ""
  cache[slot] = {bucket=bucket, data=data}
  return data
end

local words, clauses = {}, {}
local M = {}

function M.word(text)
  if #text < 6 then return 0 end
  local a,b = utf8.codepoint(text, 1, 4)
  if not b or a<0x3400 or a>0x9fff or b<0x3400 or b>0x9fff then return 0 end
  if word_index == nil then
    word_index = open_index("joins", "TGW1", 1)
    if word_index and (word_index.first ~= 0 or word_index.limit ~= 65536) then
      word_index.file:close()
      word_index = false
      log.error("Tiger: incomplete word index")
    end
  end
  if not word_index then return 0 end
  local bucket = (251*a+b) & 65535
  local data = read_bucket(words, bucket, word_index, 1)
  local _,stop = data:find("\0"..text.."\0", 1, true)
  return stop and data:byte(stop+1) or 0
end

function M.clause(a,b,c,d)
  if left == nil then
    left = open_index("clauses_1", "TGC1", 6)
    right = open_index("clauses_2", "TGC1", 6)
    if not left or not right or left.first ~= 0 or left.limit ~= right.first or right.limit ~= 65536 then
      if left then left.file:close() end
      if right then right.file:close() end
      left, right = false, false
      log.error("Tiger: incomplete clause index")
    end
  end
  if not left then return 0 end
  local bucket = (251*a+b) & 65535
  local data = read_bucket(clauses, bucket, bucket < left.limit and left or right, 6)
  local key = ((a-0x33ff)<<30) | ((c and c-0x33ff or 0)<<15) | (d and d-0x33ff or 0)
  local lo,hi = 0,#data//6-1
  while lo<=hi do
    local mid = (lo+hi)//2
    local entry = string.unpack("<I6", data, 6*mid+1)
    local value = entry>>3
    if value==key then return entry & 7 end
    if value<key then lo=mid+1 else hi=mid-1 end
  end
  return 0
end
return M
