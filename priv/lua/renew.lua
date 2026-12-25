local now=redis.call('TIME')
local score=redis.call("ZSCORE",KEYS[1],ARGV[1])
if not score or tonumber(score)<=now[1]*1000+math.floor(now[2]/1000) then return 0 end
redis.call('ZADD',KEYS[1],'XX','GT',now[1]*1000+math.floor(now[2]/1000)+15000,ARGV[1])
return 1
