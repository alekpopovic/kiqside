local now=redis.call('TIME')
local jobs=redis.call('ZRANGEBYSCORE',KEYS[1],'-inf',now[1]+now[2]/1000000,'LIMIT',0,100)
for _,raw in ipairs(jobs) do
  local ok,j=pcall(cjson.decode,raw)
  local queue=ok and type(j)=='table' and type(j.queue)=='string' and ARGV[1]..j.queue or KEYS[2]
  redis.call('LPUSH',queue,raw)
  redis.call('ZREM',KEYS[1],raw)
end
redis.call("LTRIM",KEYS[2],0,ARGV[2]-1)
return #jobs
