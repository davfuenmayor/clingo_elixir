defmodule Clingo.Dispatcher do
  @moduledoc false
  use GenServer
  require Logger

  def init({owner, options}) do
    {:ok, workers} = Task.Supervisor.start_link()

    {:ok,
     %{
       owner: Process.monitor(owner),
       workers: workers,
       callbacks: %{},
       leases: %{},
       next: 0,
       native: nil,
       pending: %{},
       active: nil,
       command: nil,
       closing: [],
       queue: :queue.new(),
       max_queue: Keyword.get(options, :max_queue, 1024),
       max_callbacks: Keyword.get(options, :max_callbacks, 1024)
     }}
  end

  def handle_call({:attach, native}, _, state), do: {:reply, :ok, %{state | native: native}}

  def handle_call({:close, interrupt?}, from, %{closing: []} = state) do
    native = state.native
    if interrupt?, do: spawn(fn -> Clingo.Native.abort(native) end)

    for {waiting, _, _} <- :queue.to_list(state.queue),
        do: GenServer.reply(waiting, {:error, :closed})

    {:noreply, dispatch(%{state | closing: [from], queue: :queue.new()})}
  end

  def handle_call({:close, _}, from, state),
    do: {:noreply, %{state | closing: [from | state.closing]}}

  def handle_call({:lease, _}, _, %{closing: [_ | _]} = state),
    do: {:reply, {:error, :closed}, state}

  def handle_call({:lease, key}, {owner, _}, state) do
    if Map.has_key?(state.leases, key) do
      {:reply, {:error, :solve_active}, state}
    else
      ref = Process.monitor(owner)
      lease = %{owner: owner, ref: ref, cursor: nil}
      {:reply, {:ok, ref}, %{state | leases: Map.put(state.leases, key, lease)}}
    end
  end

  def handle_call({:release_lease, key, ref}, _, state) do
    state = if match?(%{ref: ^ref}, state.leases[key]), do: drop_lease(state, key), else: state
    {:reply, :ok, state}
  end

  def handle_call({:register, fun}, _, state) do
    {:reply, state.next,
     %{state | next: state.next + 1, callbacks: Map.put(state.callbacks, state.next, fun)}}
  end

  def handle_call({:unregister, id}, _, state),
    do: {:reply, :ok, %{state | callbacks: Map.delete(state.callbacks, id)}}

  def handle_call({:native, _, _}, _, %{closing: [_ | _]} = state),
    do: {:reply, {:error, :closed}, state}

  # Mutex waiters stay in BEAM processes; only the active call enters a dirty NIF.
  def handle_call({:native, operation, args}, from, state) do
    job = {from, operation, args}

    if state.active && :queue.len(state.queue) >= state.max_queue && !cleanup?(operation, args) do
      {:reply, {:error, :busy}, state}
    else
      {:noreply, dispatch(%{state | queue: :queue.in(job, state.queue)})}
    end
  end

  def handle_info({:clingo_result, pid, result}, %{active: {pid, ref, :close}} = state) do
    Process.demonitor(ref, [:flush])
    close_result(state, result)
  end

  def handle_info(
        {:clingo_result, pid, result},
        %{active: {pid, ref, from}, command: command} = state
      ) do
    Process.demonitor(ref, [:flush])
    state = retain_script_owner(state, command, result)
    state = retain_cursor_owner(state, command, result)
    GenServer.reply(from, result)
    {:noreply, dispatch(%{state | active: nil, command: nil})}
  end

  def handle_info({:clingo_callback, id, request, args}, state) do
    if map_size(state.pending) >= state.max_callbacks do
      Clingo.Native.reply(request, {:error, "callback admission limit exceeded"})
      {:noreply, state}
    else
      callback(state, id, request, args)
    end
  end

  def handle_info({:clingo_unregister, id}, state),
    do: {:noreply, %{state | callbacks: Map.delete(state.callbacks, id)}}

  def handle_info({:clingo_diagnostic, type, {:error, message}}, state) do
    Logger.error("clingo #{type} callback failed: #{inspect(message)}")
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, _, _}, %{owner: ref} = state),
    do: {:stop, :normal, state}

  def handle_info({:DOWN, ref, :process, _, reason}, %{active: {_, ref, :close}} = state),
    do: close_result(state, {:error, {:native_worker_exited, reason}})

  def handle_info({:DOWN, ref, :process, _, reason}, %{active: {_, ref, from}} = state) do
    GenServer.reply(from, {:error, {:native_worker_exited, reason}})
    {:noreply, dispatch(%{state | active: nil, command: nil})}
  end

  def handle_info({:DOWN, ref, :process, _, reason}, state) do
    case Enum.find(state.leases, fn {_, lease} -> lease.ref == ref end) do
      {key, lease} ->
        lease = %{lease | owner: nil}

        leases =
          cond do
            lease.cursor ->
              drain_cursor(state, key, lease)
              Map.put(state.leases, key, lease)

            pending_open?(state, key) ->
              Map.put(state.leases, key, lease)

            true ->
              Map.delete(state.leases, key)
          end

        {:noreply, %{state | leases: leases}}

      nil ->
        {request, pending} = Map.pop(state.pending, ref)

        if request,
          do: Clingo.Native.reply(request, {:error, "callback exited: #{inspect(reason)}"})

        {:noreply, %{state | pending: pending}}
    end
  end

  defp pending_open?(state, key) do
    opening_control(state.command) == key or
      Enum.any?(:queue.to_list(state.queue), fn {_, op, args} ->
        opening_control({op, args}) == key
      end)
  end

  defp retain_cursor_owner(state, command, result) do
    key = opening_control(command)

    case {state.leases[key], result} do
      {nil, _} ->
        state

      {lease, {:ok, cursor}} ->
        lease = %{lease | cursor: cursor}
        if is_nil(lease.owner), do: drain_cursor(state, key, lease)
        %{state | leases: Map.put(state.leases, key, lease)}

      {%{owner: nil}, _} ->
        drop_lease(state, key)

      _ ->
        state
    end
  end

  defp drain_cursor(state, key, lease) do
    session = %Clingo{native: state.native, dispatcher: self()}

    spawn(fn ->
      try do
        Clingo.Scope.run(
          fn -> Clingo.cancel_cursor(session, lease.cursor) end,
          fn -> Clingo.SolveHandle.close(session, key, lease.cursor, lease.ref) end
        )
      rescue
        ArgumentError -> :ok
      end
    end)
  end

  def terminate(_, %{native: native}) when not is_nil(native) do
    spawn(fn ->
      Clingo.Native.abort(native)
      Clingo.Native.close(native)
    end)

    :ok
  end

  def terminate(_, _), do: :ok

  defp callback(state, id, request, args) do
    fun = Map.fetch!(state.callbacks, id)
    session = %Clingo{native: state.native, dispatcher: self()}

    {:ok, pid} =
      Task.Supervisor.start_child(
        state.workers,
        fn ->
          Process.put({Clingo, :request}, request)
          Process.put({Clingo, :session}, session)

          result =
            try do
              {:ok, apply(fun, args)}
            rescue
              exception in Clingo.Error ->
                {:error, {exception.code, Exception.format(:error, exception, __STACKTRACE__)}}

              exception ->
                {:error, Exception.format(:error, exception, __STACKTRACE__)}
            catch
              kind, reason -> {:error, Exception.format(kind, reason, __STACKTRACE__)}
            end

          Clingo.Native.reply(request, result)
        end,
        shutdown: :brutal_kill
      )

    ref = Process.monitor(pid)

    {:noreply, %{state | pending: Map.put(state.pending, ref, request)}}
  end

  defp close_result(state, result) do
    for from <- state.closing, do: GenServer.reply(from, result)

    case result do
      :ok -> {:stop, :normal, %{state | native: nil}}
      _ -> {:noreply, %{state | active: nil, command: nil, closing: []}}
    end
  end

  defp dispatch(%{active: nil, closing: [_ | _]} = state),
    do: start_native(state, :close, :close, [])

  defp dispatch(%{active: nil} = state) do
    case :queue.out(state.queue) do
      {{:value, {from, operation, args}}, queue} ->
        if Process.alive?(elem(from, 0)) or cleanup?(operation, args) do
          start_native(%{state | queue: queue}, from, operation, args)
        else
          state = drop_lease(state, opening_control({operation, args}))
          dispatch(%{state | queue: queue})
        end

      {:empty, _} ->
        state
    end
  end

  defp dispatch(state), do: state

  defp start_native(state, from, operation, args) do
    dispatcher = self()
    native = state.native

    {pid, ref} =
      spawn_monitor(fn ->
        result = apply(Clingo.Native, operation, [native | args])
        send(dispatcher, {:clingo_result, self(), result})
      end)

    %{state | active: {pid, ref, from}, command: {operation, args}}
  end

  defp cleanup?(:run, [op, _, _]), do: op in [:scope_close, :values_close, :clingo_backend_end]
  defp cleanup?(_, _), do: false

  defp opening_control({:run, [:values_open, {key, _, _, _, _}, _]}), do: key
  defp opening_control(_), do: nil

  defp drop_lease(state, key) do
    case Map.pop(state.leases, key) do
      {nil, _} ->
        state

      {%{ref: ref}, leases} ->
        Process.demonitor(ref, [:flush])
        %{state | leases: leases}
    end
  end

  defp retain_script_owner(state, {:run, [operation, _, _]}, {:ok, true})
       when operation in [:clingo_register_script, "clingo_register_script"] do
    if state.owner, do: Process.demonitor(state.owner, [:flush])
    %{state | owner: nil}
  end

  defp retain_script_owner(state, _, _), do: state
end
