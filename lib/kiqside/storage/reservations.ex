defmodule Kiqside.Storage.Reservations do
  @moduledoc "Low-level Redis reservation operations for custom consumers. Keep tokens private and renew leases before expiry."
  alias Kiqside.Config
  alias Kiqside.Storage.Adapter
  @keys ~w(active expires)
  @external_resource Path.expand("../../../priv/lua/reserve.lua", __DIR__)
  @claim File.read!(hd(@external_resource))
  @external_resource Path.expand("../../../priv/lua/bulk_reserve.lua", __DIR__)
  @bulk File.read!(hd(@external_resource))
  @guard """
  local function lease_deadline(raw,now)
    local ok,j=pcall(cjson.decode,raw)
    local timeout=ok and type(j)=='table' and tonumber(j.timeout) or 30000
    return now[1]*1000+math.floor(now[2]/1000)+math.min(10000,math.max(timeout,0))+5000
  end
  local controls=redis.call("HGET",ARGV[#ARGV].."meta","controls")
  local suspended=controls and cjson.decode(controls).suspended
  """
  @reserve Adapter.script(
             @guard <>
               "local batch_time,paused=nil,{}\n" <>
               "if suspended then return nil end\n" <> @claim
           )
  def reserve(queues) do
    token = Base.url_encode64(:crypto.strong_rand_bytes(18))

    args = [
      token
      | Enum.flat_map(queues, fn q ->
          {rate, ms} = Config.rate(q)
          [rate, Config.queue_option(q, :global_limit, 0), ms]
        end)
    ]

    case Adapter.eval(
           @reserve,
           @keys ++ ["paused"] ++ Enum.map(queues, &"queue:#{&1}"),
           args ++ [Kiqside.Admission.concurrency()]
         ) do
      {:ok, [lease, raw]} when is_binary(raw) -> {:ok, lease, raw}
      other -> other
    end
  end

  @external_resource Path.expand("../../../priv/lua/finish.lua", __DIR__)
  @body File.read!(hd(@external_resource))
  @external_resource Path.expand("../../../priv/lua/dependents.lua", __DIR__)
  @finish Kiqside.Storage.Adapter.script(
            "local batch_time,batch,idx=nil,nil,nil\n" <>
              File.read!(hd(@external_resource)) <> @body
          )
  def finish(token, result), do: finish(token, result, 0)
  def finish(token, :ok, us), do: finish(token, "ack", "", 0, us)
  def finish(token, {:value, raw}, us), do: finish(token, "ack", raw, 0, us)
  def finish(token, {:dead, raw}, us), do: finish(token, "dead", raw, 0, us)

  def finish(token, {:schedule, job}, us),
    do: finish(token, "schedule", Kiqside.Codec.encode!(job), job.scheduled_at, us)

  defp finish(token, action, raw, at, us),
    do:
      Adapter.eval(@finish, @keys ++ ~w(dead schedule result:), [
        token,
        action,
        raw,
        at,
        Config.get(:result_ttl, 86_400),
        Config.get(:dead_limit, 10_000),
        us,
        Config.get(:history_limit, 1000)
      ])

  @many Adapter.script("""
        #{@guard}
        if suspended then return {} end
        local batch_time=redis.call('TIME')
        local paused={}
        local function claim(ARGV, batch_time)
        #{@claim}
        end
        local count=tonumber(table.remove(ARGV,1))
        local seed=ARGV[1]
        #{@bulk}
        local rows={}
        for i=1,count do
          ARGV[1]=seed..':'..i
          local row=claim(ARGV,batch_time)
          if not row then break end
          rows[i]=row
        end
        return rows
        """)
  def reserve_many(queues, count) when count in 1..100 do
    args =
      Enum.flat_map(queues, fn q ->
        {rate, ms} = Config.rate(q)
        [rate, Config.queue_option(q, :global_limit, 0), ms]
      end)

    seed = Base.url_encode64(:crypto.strong_rand_bytes(18))

    Adapter.eval(@many, @keys ++ ["paused"] ++ Enum.map(queues, &"queue:#{&1}"), [
      count,
      seed | args ++ [Kiqside.Admission.concurrency()]
    ])
  end

  @acks Adapter.script("""
        local batch_time=redis.call("TIME")
        local prefix=ARGV[#ARGV]
        local tokens={}
        for i=4,#ARGV-1,2 do table.insert(tokens,ARGV[i]) end
        local batch={seen={}, entries={}, meta={}, done={}, parents={}, child_keys={},
          payloads=redis.call("HMGET",KEYS[1],unpack(tokens)),
          scores=redis.call("ZMSCORE",KEYS[2],unpack(tokens)),
          slots=redis.call("HMGET",prefix.."owners",unpack(tokens))}
        #{File.read!(hd(@external_resource))}
        local function ack(ARGV, batch_time, idx)
        #{@body}
        end
        local rows={}
        for i=4,#ARGV-1,2 do
          rows[#rows+1]=ack({ARGV[i],'ack','',0,ARGV[1],ARGV[2],ARGV[i+1],ARGV[3],ARGV[#ARGV]},batch_time,#rows+1)
        end
        if #batch.parents>0 and redis.call("EXISTS",unpack(batch.child_keys))>0 then
          for _,id in ipairs(batch.parents) do release(prefix,id) end
        end
        if #batch.entries>0 then
          redis.call("LPUSH",prefix.."history",unpack(batch.entries))
          redis.call("LTRIM",prefix.."history",0,ARGV[3]-1)
          redis.call("HINCRBY",prefix.."counts","ack",#batch.entries)
          redis.call("HDEL",prefix.."meta",unpack(batch.meta))
        end
        if #batch.done>0 then
          redis.call("ZREM",KEYS[2],unpack(batch.done))
          redis.call("HDEL",KEYS[1],unpack(batch.done))
        end
        return rows
        """)
  def ack_many(tokens) when is_list(tokens) and length(tokens) in 1..100 do
    tokens =
      Enum.flat_map(tokens, fn
        {token, us} -> [token, us]
        token -> [token, 0]
      end)

    Adapter.eval(@acks, @keys ++ ~w(dead schedule result:), [
      Config.get(:result_ttl, 86_400),
      Config.get(:dead_limit, 10_000),
      Config.get(:history_limit, 1000) | tokens
    ])
  end
end
