if redis.call('HEXISTS',KEYS[1],ARGV[1])==0 then return 0 end
if ARGV[2]~="schedule" then
  local ok,j=pcall(cjson.decode,redis.call("HGET",KEYS[1],ARGV[1]))
  if ok and type(j)=="table" and type(j.id)=="string" then
    redis.call("SET",KEYS[5]..j.id,ARGV[2],"EX",ARGV[5])
  end
end
if ARGV[2]=='dead' then redis.call('LPUSH',KEYS[3],ARGV[3]) redis.call('LTRIM',KEYS[3],0,ARGV[6]-1) end
if ARGV[2]=='schedule' then
  local ref='@'..cjson.decode(ARGV[3]).id
  redis.call('HSET',ARGV[#ARGV]..'jobs',ref,ARGV[3])
  redis.call('ZADD',KEYS[4],ARGV[4],ref)
end
redis.call('ZREM',KEYS[2],ARGV[1])
return redis.call('HDEL',KEYS[1],ARGV[1])
