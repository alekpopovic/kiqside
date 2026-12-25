defmodule Kiqside.Recovery do
  @moduledoc false
  use GenServer
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  def start_link(_), do: GenServer.start_link(__MODULE__, nil)
  @impl true
  def init(nil), do: {:ok, nil, 0}
  @impl true
  def handle_info(:timeout, nil) do
    recover()
    {:noreply, nil, 1000}
  end

  @recover """
  local now=redis.call('TIME')
  local tokens=redis.call('ZRANGEBYSCORE',KEYS[2],'-inf',now[1]*1000+math.floor(now[2]/1000),'LIMIT',0,100)
  for _,token in ipairs(tokens) do
    local raw=redis.call('HGET',KEYS[1],token)
    if raw then
      local ok,j=pcall(cjson.decode,raw)
      local queue=ok and type(j)=='table' and type(j.queue)=='string' and ARGV[1]..j.queue or KEYS[3]
      redis.call('LPUSH',queue,raw)
      redis.call('HDEL',KEYS[1],token)
    end
    redis.call('ZREM',KEYS[2],token)
  end
  redis.call("LTRIM",KEYS[3],0,ARGV[2]-1)
  return #tokens
  """
  def recover,
    do:
      Adapter.eval(@recover, ~w(active expires dead), [
        Config.key("queue:"),
        Config.get(:dead_limit, 10000)
      ])
end
