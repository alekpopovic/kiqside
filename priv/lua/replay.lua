if not redis.call('LPOS',KEYS[1],ARGV[1]) then return 0 end
local prefix=ARGV[#ARGV]
local limit=tonumber(ARGV[3]) or 0
if limit>0 and redis.call('HLEN',prefix..'jobs')+redis.call('HLEN',prefix..'active')>=limit then return -1 end
redis.call('DEL',KEYS[3])
local ref='@'..cjson.decode(ARGV[2]).id
redis.call("HDEL",ARGV[#ARGV].."dead-index",cjson.decode(ARGV[2]).id)
redis.call('HSET',ARGV[#ARGV]..'jobs',ref,ARGV[2])
redis.call('LPUSH',KEYS[2],ref)
return redis.call('LREM',KEYS[1],1,ARGV[1])
