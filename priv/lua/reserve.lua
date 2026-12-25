for i=4,#KEYS do
  local raw=redis.call('SISMEMBER',KEYS[3],KEYS[i])==0 and redis.call('LINDEX',KEYS[i],-1)
  local limit=tonumber(ARGV[i-2])
  local counter=KEYS[3]..':rate:'..KEYS[i]
  if raw and (limit==0 or tonumber(redis.call('GET',counter) or '0')<limit) then
    if limit>0 and redis.call('INCR',counter)==1 then redis.call('PEXPIRE',counter,1000) end
    local ok,j=pcall(cjson.decode,raw)
    local timeout=ok and type(j)=='table' and tonumber(j.timeout) or 30000
    local now=redis.call('TIME')
    local deadline=now[1]*1000+math.floor(now[2]/1000)+math.min(86400000,math.max(timeout,0))+5000
    redis.call('HSET',KEYS[1],ARGV[1],raw)
    redis.call('ZADD',KEYS[2],deadline,ARGV[1])
    return redis.call('RPOP',KEYS[i])
  end
end
