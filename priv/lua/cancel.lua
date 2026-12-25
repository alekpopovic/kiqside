local removed
if KEYS[1]==KEYS[3] then removed=redis.call('ZREM',KEYS[1],ARGV[1])
else removed=redis.call('LREM',KEYS[1],1,ARGV[1]) end
if removed==1 then redis.call('SET',KEYS[2],'cancelled','EX',ARGV[2]) end
return removed
