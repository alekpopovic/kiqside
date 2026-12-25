if not redis.call('ZSCORE',KEYS[1],ARGV[1]) then return 0 end
local now=redis.call('TIME')
redis.call('ZADD',KEYS[1],'XX','GT',now[1]*1000+math.floor(now[2]/1000)+15000,ARGV[1])
return 1
