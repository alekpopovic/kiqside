local stats={redis.call('HLEN',KEYS[1]),redis.call('ZCARD',KEYS[2]),redis.call('LLEN',KEYS[3])}
for i=5,#KEYS do
 table.insert(stats,{redis.call('LLEN',KEYS[i]),redis.call('SISMEMBER',KEYS[4],KEYS[i])})
end
return stats
