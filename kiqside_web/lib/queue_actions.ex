defmodule Kiqside.Web.QueueActions do
  @moduledoc false
  import Phoenix.Component, only: [assign: 2]
  import Kiqside.Web.DashboardState, only: [refresh: 1, scoped: 2, allowed?: 3]

  defp targets_allowed?(socket, action, ids) do
    case Application.get_env(:kiqside_web, :authorize) do
      {m, :allowed?} ->
        not function_exported?(m, :allowed_targets?, 4) or
          m.allowed_targets?(socket, action, socket.assigns[:tenant], ids) == true

      _ ->
        true
    end
  end

  def mutate(socket, action, ids, target) do
    if allowed?(socket, action, socket.assigns[:tenant]) and targets_allowed?(socket, action, ids) do
      actor = to_string(socket.assigns[:audit_actor] || "operator")

      count =
        scoped(socket, fn ->
          Enum.count(ids, fn id ->
            result = operation(action, id, target)
            Kiqside.Insights.audit(action, id, elem(result, 0), actor)
            match?({:ok, _}, result) and result != {:ok, 0}
          end)
        end)

      if count > 0, do: Kiqside.Web.Feed.changed()

      {:noreply,
       refresh(
         assign(socket,
           notice:
             "#{count} #{Kiqside.Web.I18n.t(socket.assigns[:locale], "operations confirmed")}",
           detail: nil
         )
       )}
    else
      {:noreply, assign(socket, notice: "Access denied")}
    end
  end

  defp operation("alert_depth", _, n), do: Kiqside.Runtime.set_alert_depth(n)

  defp operation("move", id, {q, pos}),
    do: Kiqside.move(id, q, if(pos == "front", do: :front, else: :back))

  defp operation("move", _, _), do: {:error, :invalid_target}

  defp operation("rate", id, target) when is_binary(target) do
    case Integer.parse(target) do
      {n, ""} -> Kiqside.Runtime.set_rate(id, n)
      _ -> {:error, :invalid_rate}
    end
  end

  defp operation("rate", _, _), do: {:error, :invalid_rate}
  defp operation("cron_write", id, {expr, worker}), do: Kiqside.Calendar.save(id, expr, worker)
  defp operation("cron_on", id, _), do: Kiqside.Runtime.set_cron(id, true)
  defp operation("cron_off", id, _), do: Kiqside.Runtime.set_cron(id, false)
  defp operation("drain", _, _), do: Kiqside.Runtime.suspend(true)
  defp operation("restart", _, _), do: Kiqside.Runtime.suspend(false)

  defp operation("outbox_retry", id, _) do
    with {n, ""} <- Integer.parse(id),
         {:ok, repo} <- Application.fetch_env(:kiqside, :outbox_repo) do
      apply(Kiqside.Outbox, :retry, [repo, n])
    else
      _ -> {:error, :invalid_outbox}
    end
  end

  defp operation("pause", id, _), do: Kiqside.pause(id)
  defp operation("resume", id, _), do: Kiqside.resume(id)

  defp operation("stop_job", id, _) do
    with {:ok, nodes} <- Kiqside.Nodes.list(),
         true <- Enum.any?(nodes, &(id in (&1["active"] || []))) do
      Kiqside.Checkpoint.cancel(id)
    else
      _ -> {:error, :not_running}
    end
  end

  defp operation("cancel", id, _), do: Kiqside.cancel(id)
  defp operation("retry", id, _), do: Kiqside.retry_dead(id)

  defp operation("create_queue", id, target) do
    case Integer.parse(target) do
      {n, ""} -> Kiqside.Runtime.create_queue(id, n)
      _ -> {:error, :invalid_target}
    end
  end

  defp operation("scale", id, target) do
    case Integer.parse(if(is_binary(target), do: target, else: "")) do
      {n, ""} when n in 0..100 -> Kiqside.Runtime.set_capacity(id, n)
      _ -> {:error, :invalid_target}
    end
  end
end
