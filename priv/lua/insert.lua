if tonumber(ARGV[3])>0 and redis.call('EXISTS',KEYS[3])==1 then return 0 end
if ARGV[2]=='' then
  redis.call('LPUSH',KEYS[1],ARGV[1])
else
  redis.call('ZADD',KEYS[2],ARGV[2],ARGV[1])
end
if tonumber(ARGV[3])>0 then redis.call('SET',KEYS[3],'1','EX',ARGV[3]) end
return 1
