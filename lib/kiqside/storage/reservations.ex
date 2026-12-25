defmodule Kiqside.Storage.Reservations do
  @moduledoc false
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  @keys ~w(active expires)
  @reserve """
  for i=4,#KEYS do
    local raw=redis.call('SISMEMBER',KEYS[3],KEYS[i])==0 and redis.call('LINDEX',KEYS[i],-1)
    local limit=tonumber(ARGV[i-2])
    local counter=KEYS[3]..':rate:'..KEYS[i]
    if raw and (limit==0 or tonumber(redis.call('GET',counter) or '0')<limit) then
      if limit>0 and redis.call('INCR',counter)==1 then redis.call('PEXPIRE',counter,1000) end
      local ok,j=pcall(cjson.decode,raw)
      local timeout=ok and type(j)=='table' and tonumber(j.timeout) or 30000
      local now=redis.call('TIME')
      local deadline=now[1]*1000+math.floor(now[2]/1000)+math.min(86400000,math.max(timeout,0))+5000
      redis.call('HSET',KEYS[1],ARGV[1],raw)
      redis.call('ZADD',KEYS[2],deadline,ARGV[1])
      return redis.call('RPOP',KEYS[i])
    end
  end
  """
  def reserve(queues) do
    token = Base.url_encode64(:crypto.strong_rand_bytes(18))

    limits =
      Map.new(Config.get(:rate_limits, []), fn {queue, count} ->
        {to_string(queue), Config.count!(count)}
      end)

    args = [token | Enum.map(queues, &Map.get(limits, &1, 0))]

    case Adapter.eval(@reserve, @keys ++ ["paused"] ++ Enum.map(queues, &"queue:#{&1}"), args) do
      {:ok, raw} when is_binary(raw) -> {:ok, token, raw}
      other -> other
    end
  end

  @finish """
  if redis.call('HEXISTS',KEYS[1],ARGV[1])==0 then return 0 end
  if ARGV[2]~="schedule" then
    local ok,j=pcall(cjson.decode,redis.call("HGET",KEYS[1],ARGV[1]))
    if ok and type(j)=="table" and type(j.id)=="string" then
      redis.call("SET",KEYS[5]..j.id,ARGV[2],"EX",ARGV[5])
    end
  end
  if ARGV[2]=='dead' then redis.call('LPUSH',KEYS[3],ARGV[3]) redis.call('LTRIM',KEYS[3],0,ARGV[6]-1) end
  if ARGV[2]=='schedule' then redis.call('ZADD',KEYS[4],ARGV[4],ARGV[3]) end
  redis.call('ZREM',KEYS[2],ARGV[1])
  return redis.call('HDEL',KEYS[1],ARGV[1])
  """
  def finish(token, :ok), do: finish(token, "ack", "", 0)
  def finish(token, {:dead, raw}), do: finish(token, "dead", raw, 0)

  def finish(token, {:schedule, job}),
    do: finish(token, "schedule", Jason.encode!(job), job.scheduled_at)

  defp finish(token, action, raw, at),
    do:
      Adapter.eval(@finish, @keys ++ ~w(dead schedule result:), [
        token,
        action,
        raw,
        at,
        Config.get(:result_ttl, 86_400),
        Config.get(:dead_limit, 10000)
      ])
end
