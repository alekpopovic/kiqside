-- Only unrestricted, single-queue bursts of unique internal references.
-- Fall through without writing for legacy payloads or missing references.
if #KEYS==4 and tonumber(ARGV[2])==0 and tonumber(ARGV[3])==0 and tonumber(ARGV[#ARGV-1])==0 then
  paused[4]=redis.call('SISMEMBER',KEYS[3],KEYS[4])
  if paused[4]==1 then return {} end
  local refs=redis.call('LRANGE',KEYS[4],-count,-1)
  if #refs==0 then return {} end
  local seen,valid={},true
  for _,ref in ipairs(refs) do
    if string.sub(ref,1,1)~='@' or seen[ref] then valid=false break end
    seen[ref]=true
  end
  if valid then
    local prefix=ARGV[#ARGV]
    local jobs=redis.call('HMGET',prefix..'jobs',unpack(refs))
    for i=1,#refs do if not jobs[i] then valid=false break end end
    if valid then
      local base=redis.call('INCRBY',prefix..'fence',#refs)-#refs
      local active,expires,rows={},{},{}
      for i=1,#refs do
        local raw=jobs[#refs-i+1]
        local token=(base+i)..':'..seed..':'..i
        table.insert(active,token)
        table.insert(active,raw)
        table.insert(expires,lease_deadline(raw,batch_time))
        table.insert(expires,token)
        rows[i]={token,raw}
      end
      redis.call('HSET',KEYS[1],unpack(active))
      redis.call('ZADD',KEYS[2],unpack(expires))
      redis.call('LTRIM',KEYS[4],0,-#refs-1)
      redis.call('HDEL',prefix..'jobs',unpack(refs))
      return rows
    end
  end
end
