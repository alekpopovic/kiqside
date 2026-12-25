local first=tonumber(ARGV[1])
local scheduled=KEYS[1]==KEYS[2]
local rows=redis.call(scheduled and 'ZRANGE' or 'LRANGE',KEYS[1],first,first+99)
for index,raw in ipairs(rows) do
  if string.sub(raw,1,1)~='@' then
    local ok,j=pcall(cjson.decode,raw)
    if ok and type(j)=='table' and type(j.id)=='string' then
      local ref='@'..j.id
      redis.call('HSET',KEYS[3],ref,raw)
      if scheduled then
        local score=redis.call('ZSCORE',KEYS[1],raw)
        redis.call('ZADD',KEYS[1],score,ref)
        redis.call('ZREM',KEYS[1],raw)
      else
        redis.call('LSET',KEYS[1],first+index-1,ref)
      end
    end
  end
end
return #rows
