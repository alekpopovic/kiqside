local raw=redis.call('HGET',KEYS[1],ARGV[1])
if not raw then return 0 end
local removed=redis.call('ZREM',KEYS[2],ARGV[1])
if removed==0 then removed=redis.call("HDEL",ARGV[#ARGV].."waiting",ARGV[1]) end
if removed==0 then
  local queue=ARGV[#ARGV]..'queue:'..cjson.decode(raw).queue
  removed=redis.call('LREM',queue,1,ARGV[1])
end
if removed==1 then
  redis.call('HDEL',KEYS[1],ARGV[1])
  redis.call('SET',KEYS[3],'cancelled','EX',ARGV[2])
  release(ARGV[#ARGV],string.sub(ARGV[1],2))
end
return removed
