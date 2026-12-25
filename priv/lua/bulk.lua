local seen={}
for i=1,#KEYS,2 do
  local key=KEYS[i+1]
  if tonumber(ARGV[i])>0 and (seen[key] or redis.call('EXISTS',key)==1) then return 0 end
  seen[key]=true
end
for i=1,#KEYS,2 do
  redis.call('LPUSH',KEYS[i],ARGV[i+1])
  if tonumber(ARGV[i])>0 then redis.call('SET',KEYS[i+1],'1','EX',ARGV[i]) end
end
return 1
