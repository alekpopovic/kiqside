defmodule Kiqside.Scheduler do
  @moduledoc false
  use GenServer
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  def start_link(_), do: GenServer.start_link(__MODULE__, nil)
  @impl true
  def init(nil), do: {:ok, nil, 0}
  @impl true
  def handle_info(:timeout, nil) do
    delay = if promote() == {:ok, 100}, do: 0, else: 200
    {:noreply, nil, delay}
  end

  @promote """
  local now=redis.call('TIME')
  local jobs=redis.call('ZRANGEBYSCORE',KEYS[1],'-inf',now[1]+now[2]/1000000,'LIMIT',0,100)
  for _,raw in ipairs(jobs) do
    local ok,j=pcall(cjson.decode,raw)
    local queue=ok and type(j)=='table' and type(j.queue)=='string' and ARGV[1]..j.queue or KEYS[2]
    redis.call('LPUSH',queue,raw)
    redis.call('ZREM',KEYS[1],raw)
  end
  redis.call("LTRIM",KEYS[2],0,ARGV[2]-1)
  return #jobs
  """
  def promote,
    do:
      Adapter.eval(@promote, ~w(schedule dead), [
        Config.key("queue:"),
        Config.get(:dead_limit, 10000)
      ])
end
