if not redis.call('LPOS',KEYS[1],ARGV[1]) then return 0 end
redis.call('DEL',KEYS[3])
redis.call('LPUSH',KEYS[2],ARGV[2])
return redis.call('LREM',KEYS[1],1,ARGV[1])
