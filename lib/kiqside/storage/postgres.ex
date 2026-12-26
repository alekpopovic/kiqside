if Code.ensure_loaded?(Ecto.Adapters.SQL) and Code.ensure_loaded?(Postgrex) do
  defmodule Kiqside.Storage.Postgres do
    @moduledoc "PostgreSQL backend. Run Kiqside.Storage.Schema.migrate/1 before enabling consumers."
    use Kiqside.Storage.State
    alias Ecto.Adapters.SQL
    alias Kiqside.{Codec, Config, Job}
    @impl true
    def children, do: [{Kiqside.Storage.Listener, repo: repo()}]
    defdelegate ddl(), to: Kiqside.Storage.Schema
    defp repo, do: Application.fetch_env!(:kiqside, :repo)
    defp query(sql, args \\ []), do: SQL.query!(repo(), sql, [Config.key("") | args])
    defp rows(sql, args \\ []), do: query(sql, args).rows

    defp now,
      do:
        hd(
          hd(
            SQL.query!(
              repo(),
              "SELECT floor(extract(epoch FROM clock_timestamp())*1000)::bigint",
              []
            ).rows
          )
        )

    defp job_values({j, raw, _, _}, ids) do
      waits = j.depends_on |> Enum.uniq() |> Enum.filter(&MapSet.member?(ids, &1))

      state =
        cond do
          waits != [] -> "waiting"
          j.scheduled_at -> "scheduled"
          true -> "ready"
        end

      [j.id, j.queue, raw, state, ceil((j.scheduled_at || 0) * 1000), waits]
    end

    defp transaction(op) do
      case repo().transaction(fn -> perform(op) end) do
        {:ok, result} -> result
        {:error, :duplicate} -> {:ok, 0}
        error -> error
      end
    rescue
      error in Postgrex.Error -> {:error, {:postgres, error.postgres[:code]}}
      DBConnection.ConnectionError -> {:error, :postgres_unavailable}
      RuntimeError -> {:error, :repo_unavailable}
    catch
      :exit, _ -> {:error, :postgres_unavailable}
    end

    def reserve_many(queues, n) when n in 1..100, do: transaction({:reserve_many, queues, n})
    def ack_many(rows) when length(rows) in 1..100, do: transaction({:ack_many, rows})

    def history(n), do: transaction({:history, n})
    def counts, do: transaction({:counts})

    def move(id, q, pos), do: transaction({:move, id, q, pos})
    def commit(rows, changes), do: transaction({:commit, rows, changes})
    def metadata({:put, "controls", _, _} = op), do: transaction({:control, op})
    def metadata(op), do: transaction(op)
    def active, do: transaction({:active})
    def dead, do: transaction({:dead})
    def inventory(kind, offset \\ 0), do: transaction({:inventory, kind, offset})

    defp perform({:inventory, kind, offset}) do
      order = Map.fetch!(%{scheduled: "available,pos", ready: "pos", dead: "pos DESC"}, kind)

      {:ok,
       List.flatten(
         rows(
           "SELECT raw FROM kiqside_jobs WHERE ns=$1 AND state=$2 ORDER BY #{order} LIMIT 100 OFFSET $3",
           [Atom.to_string(kind), offset]
         )
       )}
    end

    defp perform({:dead_positions, anchor}) do
      {:ok,
       rows(
         """
         SELECT pos,raw FROM kiqside_jobs WHERE ns=$1 AND state='dead'
           AND pos <= COALESCE($2::bigint,9223372036854775807)
         ORDER BY pos DESC LIMIT 101
         """,
         [anchor]
       )}
    end

    defp perform({:dead}),
      do:
        {:ok,
         List.flatten(
           rows(
             "SELECT raw FROM kiqside_jobs WHERE ns=$1 AND state='dead' ORDER BY pos DESC LIMIT 100"
           )
         )}

    defp perform({:active}),
      do:
        {:ok,
         List.flatten(
           rows("SELECT raw FROM kiqside_jobs WHERE ns=$1 AND state='active' LIMIT 100")
         )}

    defp perform({:commit, rows, changes}) do
      Enum.each(changes, fn {k, old, v} ->
        if perform({:put, k, old, v}) != {:ok, 1}, do: repo().rollback(:conflict)
      end)

      if rows == [], do: {:ok, 1}, else: perform({:enqueue, rows})
    end

    defp perform({:control, op}) do
      query("SELECT pg_advisory_xact_lock(hashtext($1),-173)")
      perform(op)
    end

    defp perform({:flows, cursor}) do
      keys =
        rows(
          "SELECT k FROM kiqside_meta WHERE ns=$1 AND k LIKE 'flow:%' AND k>$2 ORDER BY k LIMIT 50",
          [cursor || ""]
        )
        |> List.flatten()

      {:ok, keys, if(length(keys) == 50, do: List.last(keys), else: :done)}
    end

    defp perform({:delete, k}),
      do: {:ok, query("DELETE FROM kiqside_meta WHERE ns=$1 AND k=$2", [k]).num_rows}

    defp perform({:get, k}),
      do:
        {:ok,
         List.first(List.flatten(rows("SELECT v FROM kiqside_meta WHERE ns=$1 AND k=$2", [k])))}

    defp perform({:put, k, nil, v}),
      do:
        {:ok,
         query("INSERT INTO kiqside_meta VALUES($1,$2,$3) ON CONFLICT DO NOTHING", [k, v]).num_rows}

    defp perform({:put, k, old, v}),
      do:
        {:ok,
         query("UPDATE kiqside_meta SET v=$4 WHERE ns=$1 AND k=$2 AND v=$3", [k, old, v]).num_rows}

    defp perform({:history, n}) do
      {:ok,
       List.flatten(
         rows("SELECT entry FROM kiqside_events WHERE ns=$1 ORDER BY pos DESC LIMIT $2", [n])
       )}
    end

    defp perform({:counts}) do
      counts =
        Map.new(rows("SELECT status,n FROM kiqside_counts WHERE ns=$1"), fn [k, v] -> {k, v} end)

      {:ok, Enum.map(~w(ack dead schedule), &counts[&1])}
    end

    defp perform({:enqueue, batch}) do
      admit(length(batch), Kiqside.Admission.limit())
      ids = MapSet.new(batch, &elem(&1, 0).id)
      time = now()

      batch
      |> Enum.filter(&(elem(&1, 3) > 0))
      |> Enum.sort_by(&elem(&1, 2))
      |> Enum.each(&unique(&1, time))

      batch
      |> Enum.chunk_every(500)
      |> Enum.each(fn group ->
        values =
          Enum.flat_map(group, &job_values(&1, ids))

        tuples =
          Enum.map_join(0..(length(group) - 1), ",", fn i ->
            params = Enum.map_join(2..7, ",", &("$" <> Integer.to_string(i * 6 + &1)))
            "($1,#{params})"
          end)

        query(
          "INSERT INTO kiqside_jobs(ns,id,queue,raw,state,available,waiting) VALUES " <> tuples,
          values
        )
      end)

      notify()
      {:ok, 1}
    end

    defp perform({:reserve_many, [q] = queues, n}) do
      if Kiqside.Admission.concurrency() == 0 and elem(Config.rate(q), 0) == 0 and
           Config.queue_option(q, :global_limit, 0) == 0 do
        query("SELECT pg_advisory_xact_lock_shared(hashtext($1),-173)")
        {:ok, value} = perform({:get, "controls"})

        if Jason.decode!(value || "{}")["suspended"] || paused?(q),
          do: {:ok, []},
          else: claim_batch(q, n)
      else
        perform({:serial, queues, n})
      end
    end

    defp perform({:reserve_many, queues, n}), do: perform({:serial, queues, n})

    defp perform({:serial, queues, n}) do
      claims =
        Enum.reduce_while(1..n, [], fn _, acc ->
          case perform({:reserve, queues}) do
            {:ok, nil} -> {:halt, acc}
            {:ok, t, raw} -> {:cont, [[t, raw] | acc]}
          end
        end)

      {:ok, Enum.reverse(claims)}
    end

    defp perform({:ack_many, batch}) do
      tokens = Enum.map(batch, &elem(&1, 0))

      locked =
        rows(
          "SELECT lease,id,raw,expires FROM kiqside_jobs WHERE ns=$1 AND lease=ANY($2) ORDER BY id FOR UPDATE",
          [tokens]
        )

      time = now()

      valid =
        for [lease, id, raw, expires] <- locked, expires > time, into: %{}, do: {lease, {id, raw}}

      {counts, _} =
        Enum.map_reduce(batch, valid, fn {lease, _}, left ->
          {if(Map.has_key?(left, lease), do: 1, else: 0), Map.delete(left, lease)}
        end)

      successes =
        for {{lease, us}, 1} <- Enum.zip(batch, counts) do
          {id, raw} = Map.fetch!(valid, lease)

          ttl =
            max(time, Jason.decode!(raw)["retain_until"] || 0) +
              Config.get(:result_ttl, 86_400) * 1000

          {id, ttl, Kiqside.History.event(raw, :ok, us)}
        end

      if successes != [], do: commit_acks(successes)
      {:ok, counts}
    end

    defp perform({:reserve, queues}) do
      query("SELECT pg_advisory_xact_lock_shared(hashtext($1),-173)")
      {:ok, value} = perform({:get, "controls"})

      if Jason.decode!(value || "{}")["suspended"] || full?(Kiqside.Admission.concurrency()),
        do: {:ok, nil},
        else: Enum.find_value(queues, {:ok, nil}, &claim/1)
    end

    defp perform({:renew, lease}) do
      r =
        query(
          "UPDATE kiqside_jobs SET expires=$3::bigint+15000 WHERE ns=$1 AND lease=$2 AND expires>$3::bigint",
          [lease, now()]
        )

      {:ok, r.num_rows}
    end

    defp perform({:finish, token, outcome, us}) do
      case rows("SELECT id,raw,expires FROM kiqside_jobs WHERE ns=$1 AND lease=$2 FOR UPDATE", [
             token
           ]) do
        [[id, raw, t]] -> if t > now(), do: complete(id, raw, outcome, us), else: {:ok, 0}
        [] -> {:ok, 0}
      end
    end

    defp perform({:move, id, q, pos}) do
      case rows(
             "SELECT raw FROM kiqside_jobs WHERE ns=$1 AND id=$2 AND state='ready' FOR UPDATE",
             [id]
           ) do
        [] ->
          {:ok, 0}

        [[raw]] ->
          with {:ok, new} <- Kiqside.Move.encode(raw, q) do
            query(
              "UPDATE kiqside_jobs SET queue=$3,raw=$4,pos=nextval('kiqside_order')*$5::bigint WHERE ns=$1 AND id=$2",
              [id, q, new, if(pos == :front, do: -1, else: 1)]
            )

            notify()
            {:ok, 1}
          end
      end
    end

    defp perform({:pending, id}) do
      case rows(
             "SELECT raw FROM kiqside_jobs WHERE ns=$1 AND id=$2 AND state IN ('ready','waiting','scheduled')",
             [id]
           ) do
        [[raw]] -> Job.decode(raw)
        [] -> {:error, :not_found}
      end
    end

    defp perform({:cancel, id}) do
      case rows(
             "DELETE FROM kiqside_jobs WHERE ns=$1 AND id=$2 AND state IN ('ready','waiting','scheduled') RETURNING raw",
             [id]
           ) do
        [[raw]] -> terminal(id, raw, "cancelled", nil)
        [] -> {:error, :not_found}
      end
    end

    defp perform({:retry_dead, id}) do
      case rows(
             "SELECT raw FROM kiqside_jobs WHERE ns=$1 AND id=$2 AND state='dead' FOR UPDATE",
             [id]
           ) do
        [[raw]] ->
          with {:ok, j} <- Job.decode(raw) do
            admit(1, Kiqside.Admission.limit())
            next = Kiqside.Queues.replay(j)

            query("DELETE FROM kiqside_results WHERE ns=$1 AND id=$2", [id])
            update(id, "ready", Codec.encode!(next), 0)
          end

        [] ->
          {:error, :not_found}
      end
    end

    defp perform({:results, ids}) do
      statuses =
        rows("SELECT id,status FROM kiqside_results WHERE ns=$1 AND id=ANY($2) AND expires>$3", [
          ids,
          now()
        ])
        |> Map.new(fn [id, s] -> {id, s} end)

      {:ok, Enum.map(ids, &statuses[&1])}
    end

    defp perform({:value, id}) do
      case rows("SELECT output FROM kiqside_results WHERE ns=$1 AND id=$2 AND expires>$3", [
             id,
             now()
           ]) do
        [[raw]] -> {:ok, raw}
        [] -> {:ok, nil}
      end
    end

    defp perform({cmd, q}) when cmd in [:pause, :resume] do
      name = to_string(q)

      if name in Config.queues() do
        sql =
          if cmd == :pause,
            do:
              "INSERT INTO kiqside_windows(ns,name,expires) VALUES ($1,$2,0) ON CONFLICT DO NOTHING",
            else: "DELETE FROM kiqside_windows WHERE ns=$1 AND name=$2"

        {:ok, query(sql, ["pause:" <> name]).num_rows}
      else
        {:error, :unknown_queue}
      end
    end

    defp perform({:stats}) do
      [[active, scheduled, dead, outstanding]] =
        rows(
          "SELECT count(*) FILTER(WHERE state='active'),count(*) FILTER(WHERE state='scheduled'),count(*) FILTER(WHERE state='dead'),count(*) FILTER(WHERE state<>'dead') FROM kiqside_jobs WHERE ns=$1"
        )

      queues =
        rows(
          """
          WITH ready AS (
            SELECT queue,count(*) AS size,min(pos) AS head
            FROM kiqside_jobs WHERE ns=$1 AND state='ready' AND queue=ANY($2::text[]) GROUP BY queue
          )
          SELECT names.q,coalesce(r.size,0),w.name IS NOT NULL,j.raw
          FROM unnest($2::text[]) WITH ORDINALITY AS names(q,ord)
          LEFT JOIN ready r ON r.queue=names.q
          LEFT JOIN kiqside_jobs j ON j.ns=$1 AND j.queue=names.q AND j.pos=r.head AND j.state='ready'
          LEFT JOIN kiqside_windows w ON w.ns=$1 AND w.name='pause:' || names.q
          ORDER BY names.ord
          """,
          [Config.queues()]
        )
        |> Enum.map(fn [name, size, paused, raw] ->
          %{name: name, size: size, paused: paused, head_age: Kiqside.Queues.age(raw)}
        end)

      {:ok,
       %{
         queues: queues,
         outstanding: outstanding,
         active: active,
         scheduled: scheduled,
         dead: dead
       }}
    end

    defp perform({:recover}) do
      time = now()
      query("DELETE FROM kiqside_results WHERE ns=$1 AND expires<=$2", [time])
      query("DELETE FROM kiqside_windows WHERE ns=$1 AND expires>0 AND expires<=$2", [time])
      release("state='active' AND expires<=$2", time)
    end

    defp perform({:promote}), do: release("state='scheduled' AND available<=$2", now())

    defp release(filter, time) do
      r =
        query(
          "UPDATE kiqside_jobs SET state='ready',pos=nextval('kiqside_order'),lease=NULL,expires=NULL WHERE ns=$1 AND id IN (SELECT id FROM kiqside_jobs WHERE ns=$1 AND #{filter} ORDER BY available,pos LIMIT 100 FOR UPDATE SKIP LOCKED)",
          [time]
        )

      if r.num_rows > 0, do: notify()
      {:ok, r.num_rows}
    end

    defp claim_batch(queue, n) do
      salt = Base.url_encode64(:crypto.strong_rand_bytes(16))

      claims =
        rows(
          """
          WITH picked AS (
            SELECT id,pos FROM kiqside_jobs WHERE ns=$1 AND queue=$2 AND state='ready'
            ORDER BY pos LIMIT $3 FOR UPDATE SKIP LOCKED
          ), claimed AS (
            UPDATE kiqside_jobs j SET state='active',lease=nextval('kiqside_order')::text || ':' || $4::text,
            expires=floor(extract(epoch FROM clock_timestamp())*1000)::bigint+15000
            FROM picked p WHERE j.ns=$1 AND j.id=p.id RETURNING j.pos,j.lease,j.raw
          ) SELECT lease,raw FROM claimed ORDER BY pos
          """,
          [queue, n, salt]
        )

      {:ok, claims}
    end

    defp commit_acks(successes) do
      ids = Enum.map(successes, &elem(&1, 0))
      keys = for id <- ids, prefix <- ~w(cursor: pause: redrive:), do: prefix <> id
      query("DELETE FROM kiqside_jobs WHERE ns=$1 AND id=ANY($2)", [ids])
      query("DELETE FROM kiqside_meta WHERE ns=$1 AND k=ANY($2)", [keys])

      query(
        "INSERT INTO kiqside_results(ns,id,status,expires) SELECT $1,id,'ack',ttl FROM unnest($2::text[],$3::bigint[]) AS x(id,ttl)",
        [ids, Enum.map(successes, &elem(&1, 1))]
      )

      query(
        """
        UPDATE kiqside_jobs j SET waiting=x.rest,state=CASE WHEN cardinality(x.rest)=0 THEN 'ready' ELSE 'waiting' END
        FROM (SELECT id,ARRAY(SELECT w FROM unnest(waiting) w WHERE NOT w=ANY($2::text[])) AS rest
          FROM kiqside_jobs WHERE ns=$1 AND waiting && $2::text[] AND state='waiting' ORDER BY id FOR UPDATE) x
        WHERE j.ns=$1 AND j.id=x.id
        """,
        [ids]
      )

      query("INSERT INTO kiqside_events(ns,entry) SELECT $1,e FROM unnest($2::jsonb[]) AS e", [
        Enum.map(successes, &elem(&1, 2))
      ])

      query(
        "INSERT INTO kiqside_counts(ns,status,n) VALUES($1,'ack',$2) ON CONFLICT(ns,status) DO UPDATE SET n=kiqside_counts.n+excluded.n",
        [length(ids)]
      )

      query(
        "DELETE FROM kiqside_events WHERE ns=$1 AND pos <= (SELECT pos FROM kiqside_events WHERE ns=$1 ORDER BY pos DESC OFFSET $2 LIMIT 1)",
        [Config.get(:history_limit, 1000)]
      )

      notify()
    end

    defp admit(_, 0), do: :ok

    defp admit(n, limit) do
      query("SELECT pg_advisory_xact_lock(hashtext($1))")
      [[count]] = rows("SELECT count(*) FROM kiqside_jobs WHERE ns=$1 AND state<>'dead'")
      if count + n > limit, do: repo().rollback(:overloaded)
    end

    defp unique({_, _, k, ttl}, time) do
      r =
        query(
          "INSERT INTO kiqside_windows(ns,name,expires) VALUES ($1,$2,$3) ON CONFLICT(ns,name) DO UPDATE SET expires=excluded.expires WHERE kiqside_windows.expires<=$4",
          ["unique:" <> k, time + ttl * 1000, time]
        )

      if r.num_rows == 0, do: repo().rollback(:duplicate)
    end

    defp paused?(q),
      do: rows("SELECT 1 FROM kiqside_windows WHERE ns=$1 AND name=$2", ["pause:" <> q]) != []

    defp claim(q) do
      {limit, ms} = Config.rate(q)
      cap = Config.queue_option(q, :global_limit, 0)

      if cap > 0 or limit > 0,
        do: query("SELECT pg_advisory_xact_lock(hashtext($1),hashtext($2))", [q])

      with false <- paused?(q),
           true <- capacity?(q, cap),
           [[id, raw, n]] <-
             rows(
               "SELECT id,raw,nextval('kiqside_order') FROM kiqside_jobs WHERE ns=$1 AND queue=$2 AND state='ready' ORDER BY pos LIMIT 1 FOR UPDATE SKIP LOCKED",
               [q]
             ),
           true <- rate?(q, limit, ms) do
        token = "#{n}:" <> Base.url_encode64(:crypto.strong_rand_bytes(16))

        query(
          "UPDATE kiqside_jobs SET state='active',lease=$3,expires=$4 WHERE ns=$1 AND id=$2",
          [id, token, now() + 15_000]
        )

        {:ok, token, raw}
      else
        _ -> nil
      end
    end

    defp full?(0), do: false

    defp full?(cap) do
      query("SELECT pg_advisory_xact_lock(hashtext($1),-174)")
      [[n]] = rows("SELECT count(*) FROM kiqside_jobs WHERE ns=$1 AND state='active'")
      n >= cap
    end

    defp capacity?(_, 0), do: true

    defp capacity?(q, cap) do
      [[n]] =
        rows("SELECT count(*) FROM kiqside_jobs WHERE ns=$1 AND queue=$2 AND state='active'", [q])

      n < cap
    end

    defp rate?(_, 0, _), do: true

    defp rate?(q, limit, ms) do
      t = now()

      query(
        """
        INSERT INTO kiqside_windows AS w(ns,name,expires,n) VALUES($1,$2,$3,1)
        ON CONFLICT(ns,name) DO UPDATE SET n=CASE WHEN w.expires<=$4 THEN 1 ELSE w.n+1 END,
          expires=CASE WHEN w.expires<=$4 THEN excluded.expires ELSE w.expires END
          WHERE w.expires<=$4 OR w.n<$5
        """,
        ["rate:" <> q, t + ms, t, limit]
      ).num_rows == 1
    end

    defp update(id, state, raw, at) do
      query(
        "UPDATE kiqside_jobs SET state=$3,raw=$4,available=$5,lease=NULL,expires=NULL,pos=nextval('kiqside_order') WHERE ns=$1 AND id=$2",
        [id, state, raw, at]
      )

      {:ok, 1}
    end

    defp complete(id, raw, outcome, us) do
      e = Kiqside.History.event(raw, outcome, us)
      reply = finish(id, raw, outcome, us)
      query("INSERT INTO kiqside_events(ns,entry) VALUES($1,$2)", [e])

      query(
        "INSERT INTO kiqside_counts(ns,status,n) VALUES($1,$2,1) ON CONFLICT(ns,status) DO UPDATE SET n=kiqside_counts.n+1",
        [e["status"]]
      )

      query(
        "DELETE FROM kiqside_events WHERE ns=$1 AND pos <= (SELECT pos FROM kiqside_events WHERE ns=$1 ORDER BY pos DESC OFFSET $2 LIMIT 1)",
        [Config.get(:history_limit, 1000)]
      )

      reply
    end

    defp finish(id, _, {:schedule, j}, _),
      do: update(id, "scheduled", Codec.encode!(j), ceil(j.scheduled_at * 1000))

    defp finish(id, raw, {:dead, bad}, _) do
      update(id, "dead", bad, 0)

      query(
        """
        WITH evicted AS (
          DELETE FROM kiqside_jobs WHERE ns=$1 AND id IN
            (SELECT id FROM kiqside_jobs WHERE ns=$1 AND state='dead' ORDER BY pos DESC OFFSET $2)
          RETURNING id
        )
        DELETE FROM kiqside_meta m USING evicted e WHERE m.ns=$1
          AND m.k IN ('cursor:' || e.id, 'pause:' || e.id, 'redrive:' || e.id)
        """,
        [Config.get(:dead_limit, 10_000)]
      )

      terminal(id, raw, "dead", nil)
    end

    defp finish(id, raw, outcome, _) do
      query(
        "WITH removed AS (DELETE FROM kiqside_jobs WHERE ns=$1 AND id=$2) DELETE FROM kiqside_meta WHERE ns=$1 AND k IN ('cursor:' || $2, 'pause:' || $2, 'redrive:' || $2)",
        [id]
      )

      terminal(id, raw, "ack", if(outcome == :ok, do: nil, else: elem(outcome, 1)))
    end

    defp terminal(id, raw, status, output) do
      expires =
        max(now(), Jason.decode!(raw)["retain_until"] || 0) +
          Config.get(:result_ttl, 86_400) * 1000

      query("INSERT INTO kiqside_results(ns,id,status,output,expires) VALUES ($1,$2,$3,$4,$5)", [
        id,
        status,
        output,
        expires
      ])

      query(
        "UPDATE kiqside_jobs SET waiting=array_remove(waiting,$2),state=CASE WHEN cardinality(waiting)=1 THEN 'ready' ELSE 'waiting' END WHERE ns=$1 AND waiting @> ARRAY[$2] AND state='waiting'",
        [id]
      )

      notify()
      {:ok, 1}
    end

    defp notify, do: query("SELECT pg_notify('kiqside_ready',md5($1::text))")
  end
end
