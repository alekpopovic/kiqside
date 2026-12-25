local now=tonumber(redis.call('TIME')[1])
if ARGV[1]~='' then
  redis.call('ZADD',KEYS[1],now+15,ARGV[1])
  redis.call('HSET',KEYS[2],ARGV[1],ARGV[2])
end
for _,id in ipairs(redis.call('ZRANGEBYSCORE',KEYS[1],'-inf',now)) do
  redis.call('HDEL',KEYS[2],id)
  redis.call('ZREM',KEYS[1],id)
end
return redis.call('HVALS',KEYS[2])
