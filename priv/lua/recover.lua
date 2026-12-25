local now=redis.call('TIME')
local tokens=redis.call('ZRANGEBYSCORE',KEYS[2],'-inf',now[1]*1000+math.floor(now[2]/1000),'LIMIT',0,100)
for _,token in ipairs(tokens) do
  local raw=redis.call('HGET',KEYS[1],token)
  if raw then
    local ok,j=pcall(cjson.decode,raw)
    local queue=ok and type(j)=='table' and type(j.queue)=='string' and ARGV[1]..j.queue or KEYS[3]
    local ref=raw
    if ok and type(j)=='table' and type(j.id)=='string' and queue~=KEYS[3] then
      ref='@'..j.id
      redis.call('HSET',ARGV[#ARGV]..'jobs',ref,raw)
    end
    redis.call('LPUSH',queue,ref)
    redis.call('HDEL',KEYS[1],token)
  end
  local slots=redis.call("HGET",ARGV[#ARGV].."owners",token)
  if slots then
    redis.call("SREM",slots,token)
    redis.call("HDEL",ARGV[#ARGV].."owners",token)
  end
  redis.call('ZREM',KEYS[2],token)
end
redis.call("LTRIM",KEYS[3],0,ARGV[2]-1)
return #tokens
