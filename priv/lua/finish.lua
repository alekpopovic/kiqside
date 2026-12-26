local payload,expires,slots
if batch then
  if batch.seen[ARGV[1]] then return 0 end
  batch.seen[ARGV[1]]=true
  payload,expires,slots=batch.payloads[idx],batch.scores[idx],batch.slots[idx]
else
  payload=redis.call("HGET",KEYS[1],ARGV[1])
  expires=redis.call("ZSCORE",KEYS[2],ARGV[1])
  slots=redis.call("HGET",ARGV[#ARGV].."owners",ARGV[1])
end
if not payload then return 0 end
local now=batch_time or redis.call("TIME")
if tonumber(expires or "0")<=now[1]*1000+math.floor(now[2]/1000) then return 0 end
local prefix=ARGV[#ARGV]
local ok,job=pcall(cjson.decode,payload)
if ok and type(job)=="table" and type(job.id)=="string" then
  local entry={id=job.id,queue=job.queue,worker=job.worker,status=ARGV[2],attempt=job.retry_count,at=now[1],duration_us=tonumber(ARGV[7])}
  if type(job.workflow_id)=="string" then entry.workflow_id=job.workflow_id entry.workflow_step=job.workflow_step end
  if ARGV[2]=="dead" then
    entry.error="Worker failed (details redacted)"
    local valid,bad=pcall(cjson.decode,ARGV[3])
    if valid and type(bad)=='table' then entry.category=bad.error_category end
  end
  if type(job.depends_on)=="table" and #job.depends_on>0 then entry.depends_on=job.depends_on end
  if batch then
    table.insert(batch.entries,cjson.encode(entry))
    for _,key in ipairs({"cursor:", "pause:", "redrive:"}) do table.insert(batch.meta,key..job.id) end
  else
    redis.call("LPUSH",prefix.."history",cjson.encode(entry))
    redis.call("LTRIM",prefix.."history",0,ARGV[8]-1)
    redis.call("HINCRBY",prefix.."counts",ARGV[2],1)
  end
end
if ARGV[2]~="schedule" then
  local j=job
  if ok and type(j)=="table" and type(j.id)=="string" then
    local ttl=tonumber(ARGV[5])
    if type(j.retain_until)=="number" then ttl=math.max(ttl,math.ceil(j.retain_until/1000)-tonumber(now[1])+ttl) end
    redis.call("SET",KEYS[5]..j.id,ARGV[2],"EX",ttl)
    if ARGV[2]=="ack" and ARGV[3]~="" then redis.call("SET",prefix.."value:"..j.id,ARGV[3],"EX",ttl) end
    if not batch and ARGV[2]=="ack" then redis.call("HDEL",prefix.."meta","cursor:"..j.id,"pause:"..j.id,"redrive:"..j.id) end
    if batch then
      table.insert(batch.parents,j.id)
      table.insert(batch.child_keys,prefix.."children:"..j.id)
    else release(prefix,j.id) end
  end
end
if ARGV[2]=='dead' then
  redis.call('LPUSH',KEYS[3],ARGV[3])
  local index=prefix..'dead-index'
  for _,raw in ipairs(redis.call('LRANGE',KEYS[3],ARGV[6],-1)) do
    local valid,j=pcall(cjson.decode,raw)
    if valid and type(j)=='table' and type(j.id)=='string' then
      redis.call('HDEL',index,j.id)
      redis.call('HDEL',prefix.."meta","cursor:"..j.id,"pause:"..j.id,"redrive:"..j.id)
    end
  end
  redis.call('LTRIM',KEYS[3],0,ARGV[6]-1)
  if ok and type(job)=='table' and type(job.id)=='string' then redis.call('HSET',index,job.id,ARGV[3]) end
end
if ARGV[2]=='schedule' then
  local ref='@'..cjson.decode(ARGV[3]).id
  redis.call('HSET',ARGV[#ARGV]..'jobs',ref,ARGV[3])
  redis.call('ZADD',KEYS[4],ARGV[4],ref)
end
if slots then
  redis.call("SREM",slots,ARGV[1])
  redis.call("HDEL",prefix.."owners",ARGV[1])
end
if batch then
  table.insert(batch.done,ARGV[1])
  return 1
end
redis.call('ZREM',KEYS[2],ARGV[1])
return redis.call('HDEL',KEYS[1],ARGV[1])
