local meta=ARGV[#ARGV]..'meta'
for i=#KEYS+2,#ARGV-1,3 do
  if (redis.call('HGET',meta,ARGV[i]) or '')~=ARGV[i+1] then return -2 end
end
local limit=tonumber(ARGV[#KEYS+1]) or 0
if limit>0 and redis.call('HLEN',ARGV[#ARGV]..'jobs')+redis.call('HLEN',ARGV[#ARGV]..'active')+#KEYS/2>limit then return -1 end
-- Preflight the entire group. A Lua runtime error does not roll back previous writes.
local jobs=ARGV[#ARGV]..'jobs'
local kind=redis.call('TYPE',jobs).ok
if kind~='none' and kind~='hash' then return redis.error_reply('WRONGTYPE jobs') end
local prefix=ARGV[#ARGV]
local seen,refs,parents,ids={},{},{},{}
local waiting=redis.call('TYPE',prefix..'waiting').ok
if waiting~='none' and waiting~='hash' then return redis.error_reply('WRONGTYPE waiting') end
for i=1,#KEYS,2 do
  local ok,job=pcall(cjson.decode,ARGV[i+1])
  if not ok or type(job)~='table' or type(job.id)~='string' then
    return redis.error_reply('INVALID job encoding')
  end
  refs[i]='@'..job.id
  parents[i]={}
  for _,id in ipairs(job.depends_on or {}) do
    if ids[id] then
      local key=prefix..'children:'..id
      local kind=redis.call('TYPE',key).ok
      if kind~='none' and kind~='set' then return redis.error_reply('WRONGTYPE children') end
      parents[i][key]=true
    end
  end
  ids[job.id]=true
  local queue=redis.call('TYPE',KEYS[i]).ok
  if queue~='none' and queue~='list' then return redis.error_reply('WRONGTYPE queue') end
  local key=KEYS[i+1]
  if tonumber(ARGV[i])>0 and (seen[key] or redis.call('EXISTS',key)==1) then return 0 end
  seen[key]=true
end
for i=1,#KEYS,2 do
  redis.call('HSET',jobs,refs[i],ARGV[i+1])
  local count=0
  for key,_ in pairs(parents[i]) do
    redis.call('SADD',key,refs[i])
    count=count+1
  end
  if count>0 then redis.call('HSET',prefix..'waiting',refs[i],count)
  else redis.call('LPUSH',KEYS[i],refs[i]) end
  if tonumber(ARGV[i])>0 then redis.call('SET',KEYS[i+1],'1','EX',ARGV[i]) end
end
for i=#KEYS+2,#ARGV-1,3 do
  redis.call('HSET',meta,ARGV[i],ARGV[i+2])
end
return 1
