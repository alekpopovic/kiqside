-- Preflight the entire group. A Lua runtime error does not roll back previous writes.
local jobs=ARGV[#ARGV]..'jobs'
local kind=redis.call('TYPE',jobs).ok
if kind~='none' and kind~='hash' then return redis.error_reply('WRONGTYPE jobs') end
local seen,refs={},{}
for i=1,#KEYS,2 do
  local ok,job=pcall(cjson.decode,ARGV[i+1])
  if not ok or type(job)~='table' or type(job.id)~='string' then
    return redis.error_reply('INVALID job encoding')
  end
  refs[i]='@'..job.id
  local queue=redis.call('TYPE',KEYS[i]).ok
  if queue~='none' and queue~='list' then return redis.error_reply('WRONGTYPE queue') end
  local key=KEYS[i+1]
  if tonumber(ARGV[i])>0 and (seen[key] or redis.call('EXISTS',key)==1) then return 0 end
  seen[key]=true
end
for i=1,#KEYS,2 do
  redis.call('HSET',jobs,refs[i],ARGV[i+1])
  redis.call('LPUSH',KEYS[i],refs[i])
  if tonumber(ARGV[i])>0 then redis.call('SET',KEYS[i+1],'1','EX',ARGV[i]) end
end
return 1
