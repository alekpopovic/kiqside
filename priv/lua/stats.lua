local stats={redis.call('HLEN',KEYS[1]),redis.call('ZCARD',KEYS[2]),redis.call('LLEN',KEYS[3])}
for i=5,#KEYS do
 local raw=redis.call("LINDEX",KEYS[i],-1)
 local age=0
 if raw then
   if string.sub(raw,1,1)=="@" then raw=redis.call("HGET",ARGV[#ARGV].."jobs",raw) end
   local ok,j=pcall(cjson.decode,raw)
   if ok and type(j)=="table" and tonumber(j.created_at) then
     age=math.max(0,tonumber(redis.call("TIME")[1])-tonumber(j.created_at))
   end
 end
 table.insert(stats,{redis.call('LLEN',KEYS[i]),redis.call('SISMEMBER',KEYS[4],KEYS[i]),age})
end
return stats
