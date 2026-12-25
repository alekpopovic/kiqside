local cap=tonumber(ARGV[#ARGV-1]) or 0
if cap>0 and redis.call('HLEN',KEYS[1])>=cap then return nil end
local controls=redis.call("HGET",ARGV[#ARGV].."meta","controls")
if controls and cjson.decode(controls).suspended then return nil end
for i=4,#KEYS do
  local raw=redis.call('SISMEMBER',KEYS[3],KEYS[i])==0 and redis.call('LINDEX',KEYS[i],-1)
  local offset=2+(i-4)*3
  local limit=tonumber(ARGV[offset])
  local max=tonumber(ARGV[offset+1])
  local slots=ARGV[#ARGV]..'slots:'..KEYS[i]
  local counter=KEYS[3]..':rate:'..KEYS[i]
  if raw and (max==0 or redis.call('SCARD',slots)<max) and (limit==0 or tonumber(redis.call('GET',counter) or '0')<limit) then
    if limit>0 and redis.call('INCR',counter)==1 then redis.call('PEXPIRE',counter,ARGV[offset+2]) end
    local ref=raw
    if string.sub(ref,1,1)=='@' then
      raw=redis.call('HGET',ARGV[#ARGV]..'jobs',ref)
      if not raw then redis.call('RPOP',KEYS[i]) return nil end
    end
    local ok,j=pcall(cjson.decode,raw)
    local timeout=ok and type(j)=='table' and tonumber(j.timeout) or 30000
    local now=redis.call('TIME')
    local deadline=now[1]*1000+math.floor(now[2]/1000)+math.min(10000,math.max(timeout,0))+5000
    ARGV[1]=redis.call("INCR",ARGV[#ARGV].."fence")..":"..ARGV[1]
    if max>0 then
      redis.call('SADD',slots,ARGV[1])
      redis.call('HSET',ARGV[#ARGV]..'owners',ARGV[1],slots)
    end
    redis.call('HSET',KEYS[1],ARGV[1],raw)
    redis.call('ZADD',KEYS[2],deadline,ARGV[1])
    redis.call('RPOP',KEYS[i])
    if ref~=raw then redis.call('HDEL',ARGV[#ARGV]..'jobs',ref) end
    return {ARGV[1],raw}
  end
end
