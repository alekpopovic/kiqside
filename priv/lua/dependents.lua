local function release(prefix,id)
  local children=prefix..'children:'..id
  local waits=prefix..'waiting'
  local refs=redis.call('SMEMBERS',children)
  if #refs==0 then return end
  for _,ref in ipairs(refs) do
    if redis.call('HEXISTS',waits,ref)==1 and redis.call('HINCRBY',waits,ref,-1)==0 then
      redis.call('HDEL',waits,ref)
      local raw=redis.call('HGET',prefix..'jobs',ref)
      if raw then redis.call('LPUSH',prefix..'queue:'..cjson.decode(raw).queue,ref) end
    end
  end
  redis.call('DEL',children)
end
