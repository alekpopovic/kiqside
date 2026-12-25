local function release(prefix,id)
  local children=prefix..'children:'..id
  local waits=prefix..'waiting'
  for _,ref in ipairs(redis.call('SMEMBERS',children)) do
    if redis.call('HEXISTS',waits,ref)==1 and redis.call('HINCRBY',waits,ref,-1)==0 then
      redis.call('HDEL',waits,ref)
      local raw=redis.call('HGET',prefix..'jobs',ref)
      if raw then redis.call('LPUSH',prefix..'queue:'..cjson.decode(raw).queue,ref) end
    end
  end
  redis.call('DEL',children)
end
