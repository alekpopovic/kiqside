local stats={redis.call('HLEN',KEYS[1]),redis.call('ZCARD',KEYS[2]),redis.call('LLEN',KEYS[3]),redis.call('HLEN',ARGV[#ARGV]..'jobs')}
local clock=redis.call("TIME")
local now=clock[1]*1000+math.floor(clock[2]/1000)
for i=5,#KEYS do
 local raw=redis.call("LINDEX",KEYS[i],-1)
 local age=0
 if raw then
   if string.sub(raw,1,1)=="@" then raw=redis.call("HGET",ARGV[#ARGV].."jobs",raw) end
   local ok,j=pcall(cjson.decode,raw)
   if ok and type(j)=="table" and tonumber(j.created_at) then
     local ready=math.max(tonumber(j.enqueued_ms) or j.created_at*1000, math.floor((tonumber(j.scheduled_at) or 0)*1000+0.5))
     age=math.max(0,math.floor((now-ready)/1000))
   end
 end
 table.insert(stats,{redis.call('LLEN',KEYS[i]),redis.call('SISMEMBER',KEYS[4],KEYS[i]),age})
end
if ARGV[1]=="metrics" then
 return {stats,redis.call("HMGET",ARGV[#ARGV].."counts","ack","dead","schedule")}
end
return stats
