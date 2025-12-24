defmodule AcpClient.AgentSession do
  @moduledoc """
  GenServer that manages a single ACP agent session.

  This GenServer:
  - Spawns and manages the agent subprocess
  - Handles JSON-RPC 2.0 communication over stdin/stdout
  - Maintains session state (capabilities, modes, etc.)
  - Broadcasts raw communication messages via PubSub
  - Implements required client methods (fs/*, terminal/*, etc.)
  """

  use GenServer
  require Logger

  alias Phoenix.PubSub

  @type session_id :: String.t()
  @type terminal_id :: String.t()

  defmodule State do
    @moduledoc false
    defstruct [
      :id,
      :agent_path,
      :working_path,
      :system_prompt,
      :port,
      :next_request_id,
      :pending_requests,
      :session_id,
      :capabilities,
      :modes,
      :current_mode,
      :terminals,
      :raw_messages,
      :buffer
    ]

    @type t :: %__MODULE__{
            id: String.t(),
            agent_path: String.t(),
            working_path: String.t(),
            system_prompt: String.t() | nil,
            port: port() | nil,
            next_request_id: integer(),
            pending_requests: map(),
            session_id: session_id() | nil,
            capabilities: map() | nil,
            modes: list(map()) | nil,
            current_mode: String.t() | nil,
            terminals: map(),
            raw_messages: list(map()),
            buffer: String.t()
          }
  end

  # Client API

  @doc """
  Starts a new agent session.

  Options:
    - `:agent_path` - Path to the agent executable (required)
    - `:working_path` - Working directory for the agent (required)
    - `:system_prompt` - Initial system prompt (optional)
  """
  def start_link(opts) do
    id = Keyword.fetch!(opts, :id)
    GenServer.start_link(__MODULE__, opts, name: via_tuple(id))
  end

  @doc """
  Sends a prompt to the agent session.
  """
  def send_prompt(id, content) do
    GenServer.call(via_tuple(id), {:send_prompt, content}, :infinity)
  end

  @doc """
  Gets the current state of the session.
  """
  def get_state(id) do
    GenServer.call(via_tuple(id), :get_state)
  end

  @doc """
  Cancels the current operation.
  """
  def cancel(id) do
    GenServer.cast(via_tuple(id), :cancel)
  end

  @doc """
  Stops the agent session.
  """
  def stop(id) do
    GenServer.stop(via_tuple(id))
  end

  # Server Callbacks

  @impl true
  def init(opts) do
    id = Keyword.fetch!(opts, :id)
    agent_path = Keyword.fetch!(opts, :agent_path)
    working_path = Keyword.fetch!(opts, :working_path)
    system_prompt = Keyword.get(opts, :system_prompt)

    state = %State{
      id: id,
      agent_path: agent_path,
      working_path: working_path,
      system_prompt: system_prompt,
      next_request_id: 1,
      pending_requests: %{},
      terminals: %{},
      raw_messages: [],
      buffer: ""
    }

    {:ok, state, {:continue, :start_agent}}
  end

  @impl true
  def handle_continue(:start_agent, state) do
    case start_agent_process(state.agent_path) do
      {:ok, port} ->
        new_state = %{state | port: port}
        send(self(), :initialize)
        {:noreply, new_state}

      {:error, reason} ->
        Logger.error("Failed to start agent: #{inspect(reason)}")
        {:stop, {:error, reason}, state}
    end
  end

  @impl true
  def handle_info(:initialize, state) do
    request = %{
      "jsonrpc" => "2.0",
      "id" => state.next_request_id,
      "method" => "initialize",
      "params" => %{
        "protocolVersion" => 1,
        "clientCapabilities" => %{
          "readTextFile" => true,
          "writeTextFile" => true,
          "terminal" => true
        },
        "clientInfo" => %{
          "name" => "acp-client-elixir",
          "title" => "ACP Client - Elixir/Phoenix",
          "version" => "0.1.0"
        }
      }
    }

    new_state = send_request(state, request, fn response ->
      {:handle_initialize_response, response}
    end)

    {:noreply, new_state}
  end

  @impl true
  def handle_info({:handle_initialize_response, response}, state) do
    result = Map.get(response, "result", %{})
    capabilities = Map.get(result, "agentCapabilities", %{})

    Logger.info("Agent initialized with capabilities: #{inspect(capabilities)}")

    new_state = %{state | capabilities: capabilities}

    # Now create a new session
    send(self(), :create_session)

    {:noreply, new_state}
  end

  @impl true
  def handle_info(:create_session, state) do
    params = %{
      "workingPath" => state.working_path
    }

    params = if state.system_prompt do
      Map.put(params, "prompt", state.system_prompt)
    else
      params
    end

    request = %{
      "jsonrpc" => "2.0",
      "id" => state.next_request_id,
      "method" => "session/new",
      "params" => params
    }

    new_state = send_request(state, request, fn response ->
      {:handle_session_new_response, response}
    end)

    {:noreply, new_state}
  end

  @impl true
  def handle_info({:handle_session_new_response, response}, state) do
    result = Map.get(response, "result", %{})
    session_id = Map.get(result, "sessionId")
    modes = Map.get(result, "availableModes", [])
    current_mode = Map.get(result, "currentModeId")

    Logger.info("Session created: #{session_id}, mode: #{current_mode}")

    new_state = %{
      state
      | session_id: session_id,
        modes: modes,
        current_mode: current_mode
    }

    # Broadcast state update
    broadcast_state_update(new_state)

    {:noreply, new_state}
  end

  @impl true
  def handle_info({port, {:data, data}}, %{port: port} = state) do
    # Append data to buffer
    buffer = state.buffer <> data

    # Process complete lines
    {messages, remaining_buffer} = process_buffer(buffer)

    new_state = %{state | buffer: remaining_buffer}

    # Handle each message
    new_state = Enum.reduce(messages, new_state, fn message, acc_state ->
      handle_message(message, acc_state)
    end)

    {:noreply, new_state}
  end

  @impl true
  def handle_info({port, {:exit_status, status}}, %{port: port} = state) do
    Logger.warning("Agent process exited with status: #{status}")
    {:stop, {:agent_exit, status}, state}
  end

  @impl true
  def handle_call({:send_prompt, content}, _from, state) do
    unless state.session_id do
      {:reply, {:error, :no_session}, state}
    else
      # Build content blocks
      content_blocks = case content do
        text when is_binary(text) -> [%{"type" => "text", "text" => text}]
        blocks when is_list(blocks) -> blocks
      end

      request = %{
        "jsonrpc" => "2.0",
        "id" => state.next_request_id,
        "method" => "session/prompt",
        "params" => %{
          "sessionId" => state.session_id,
          "content" => content_blocks
        }
      }

      new_state = send_request(state, request, fn response ->
        {:handle_prompt_response, response}
      end)

      {:reply, :ok, new_state}
    end
  end

  @impl true
  def handle_call(:get_state, _from, state) do
    state_map = %{
      id: state.id,
      session_id: state.session_id,
      working_path: state.working_path,
      system_prompt: state.system_prompt,
      capabilities: state.capabilities,
      modes: state.modes,
      current_mode: state.current_mode,
      raw_messages: Enum.reverse(Enum.take(state.raw_messages, 100))
    }

    {:reply, state_map, state}
  end

  @impl true
  def handle_cast(:cancel, state) do
    if state.session_id do
      notification = %{
        "jsonrpc" => "2.0",
        "method" => "session/cancel",
        "params" => %{
          "sessionId" => state.session_id
        }
      }

      send_json(state.port, notification)
      log_message(state, "sent", notification)
    end

    {:noreply, state}
  end

  # Private Functions

  defp via_tuple(id) do
    {:via, Registry, {AcpClient.SessionRegistry, id}}
  end

  defp start_agent_process(agent_path) do
    # Start the agent as a subprocess
    port = Port.open({:spawn_executable, agent_path}, [
      :binary,
      :exit_status,
      {:line, 10000},
      {:cd, "/"},
      {:env, []}
    ])

    {:ok, port}
  rescue
    e -> {:error, e}
  end

  defp send_request(state, request, callback) do
    request_id = request["id"]
    pending_requests = Map.put(state.pending_requests, request_id, callback)

    send_json(state.port, request)
    log_message(state, "sent", request)

    %{state | next_request_id: state.next_request_id + 1, pending_requests: pending_requests}
  end

  defp send_json(port, data) do
    json = Jason.encode!(data)
    Port.command(port, json <> "\n")
  end

  defp process_buffer(buffer) do
    lines = String.split(buffer, "\n")

    case List.last(lines) do
      "" ->
        # Buffer ends with newline, all messages are complete
        messages = lines |> Enum.slice(0..-2//1) |> Enum.map(&parse_json/1) |> Enum.filter(& &1)
        {messages, ""}

      _ ->
        # Last line is incomplete
        messages = lines |> Enum.slice(0..-2//1) |> Enum.map(&parse_json/1) |> Enum.filter(& &1)
        remaining = List.last(lines)
        {messages, remaining}
    end
  end

  defp parse_json(line) do
    case Jason.decode(line) do
      {:ok, json} -> json
      {:error, _} -> nil
    end
  end

  defp handle_message(message, state) do
    log_message(state, "received", message)

    cond do
      # Response to a request
      Map.has_key?(message, "id") and Map.has_key?(message, "result") ->
        handle_response(message, state)

      # Error response
      Map.has_key?(message, "id") and Map.has_key?(message, "error") ->
        handle_error_response(message, state)

      # Notification from agent
      Map.has_key?(message, "method") and not Map.has_key?(message, "id") ->
        handle_notification(message, state)

      # Request from agent (requires response)
      Map.has_key?(message, "method") and Map.has_key?(message, "id") ->
        handle_agent_request(message, state)

      true ->
        Logger.warning("Unknown message format: #{inspect(message)}")
        state
    end
  end

  defp handle_response(response, state) do
    request_id = response["id"]

    case Map.get(state.pending_requests, request_id) do
      nil ->
        Logger.warning("Received response for unknown request: #{request_id}")
        state

      callback ->
        # Call the callback with the response
        case callback.(response) do
          {msg_type, data} ->
            send(self(), {msg_type, data})

          _ ->
            :ok
        end

        # Remove from pending requests
        %{state | pending_requests: Map.delete(state.pending_requests, request_id)}
    end
  end

  defp handle_error_response(response, state) do
    error = response["error"]
    Logger.error("Agent returned error: #{inspect(error)}")

    request_id = response["id"]
    %{state | pending_requests: Map.delete(state.pending_requests, request_id)}
  end

  defp handle_notification(notification, state) do
    method = notification["method"]
    params = notification["params"]

    case method do
      "session/update" ->
        handle_session_update(params, state)

      _ ->
        Logger.info("Received notification: #{method}")
        state
    end
  end

  defp handle_agent_request(request, state) do
    method = request["method"]
    params = request["params"]
    request_id = request["id"]

    case method do
      "fs/read_text_file" ->
        handle_read_file(request_id, params, state)

      "fs/write_text_file" ->
        handle_write_file(request_id, params, state)

      "session/request_permission" ->
        handle_request_permission(request_id, params, state)

      "terminal/create" ->
        handle_terminal_create(request_id, params, state)

      "terminal/output" ->
        handle_terminal_output(request_id, params, state)

      "terminal/wait_for_exit" ->
        handle_terminal_wait(request_id, params, state)

      "terminal/kill" ->
        handle_terminal_kill(request_id, params, state)

      "terminal/release" ->
        handle_terminal_release(request_id, params, state)

      _ ->
        Logger.warning("Unknown agent request method: #{method}")
        send_error_response(state, request_id, -32601, "Method not found")
        state
    end
  end

  defp handle_session_update(params, state) do
    # Broadcast the update
    broadcast_event(state, "session_update", params)
    state
  end

  defp handle_read_file(request_id, params, state) do
    path = params["path"]

    result = case File.read(path) do
      {:ok, content} ->
        %{"content" => content}

      {:error, reason} ->
        send_error_response(state, request_id, -32002, "File not found: #{inspect(reason)}")
        return state
    end

    send_response(state, request_id, result)
    state
  end

  defp handle_write_file(request_id, params, state) do
    path = params["path"]
    content = params["content"]

    # Ensure directory exists
    Path.dirname(path) |> File.mkdir_p!()

    case File.write(path, content) do
      :ok ->
        send_response(state, request_id, nil)

      {:error, reason} ->
        send_error_response(state, request_id, -32000, "Failed to write file: #{inspect(reason)}")
    end

    state
  end

  defp handle_request_permission(request_id, params, state) do
    tool_call_id = params["toolCallId"]
    description = params["description"]

    # For now, auto-approve all requests
    # In a real implementation, this would prompt the user via the UI
    Logger.info("Permission requested for tool call #{tool_call_id}: #{description}")

    result = %{"decision" => "allow_once"}
    send_response(state, request_id, result)

    state
  end

  defp handle_terminal_create(request_id, params, state) do
    command = params["command"]
    args = params["args"] || []
    env = params["env"] || %{}
    cwd = params["cwd"]

    terminal_id = UUID.uuid4()

    # Start the terminal process
    env_list = Enum.map(env, fn {k, v} -> {to_charlist(k), to_charlist(v)} end)

    port = Port.open({:spawn_executable, command}, [
      :binary,
      :exit_status,
      {:args, args},
      {:cd, cwd},
      {:env, env_list}
    ])

    terminal_state = %{
      id: terminal_id,
      port: port,
      output: "",
      exit_info: nil
    }

    terminals = Map.put(state.terminals, terminal_id, terminal_state)

    result = %{"terminalId" => terminal_id}
    send_response(state, request_id, result)

    %{state | terminals: terminals}
  end

  defp handle_terminal_output(request_id, params, state) do
    terminal_id = params["terminalId"]

    case Map.get(state.terminals, terminal_id) do
      nil ->
        send_error_response(state, request_id, -32002, "Terminal not found")
        state

      terminal ->
        result = %{
          "output" => terminal.output,
          "truncated" => false
        }

        result = if terminal.exit_info do
          Map.put(result, "exitInfo", terminal.exit_info)
        else
          result
        end

        send_response(state, request_id, result)

        # Clear the output buffer
        terminals = Map.update!(state.terminals, terminal_id, &%{&1 | output: ""})
        %{state | terminals: terminals}
    end
  end

  defp handle_terminal_wait(request_id, params, state) do
    # This is a simplified implementation
    # A real implementation would need to handle async waiting
    send_response(state, request_id, %{"exitCode" => 0})
    state
  end

  defp handle_terminal_kill(request_id, params, state) do
    terminal_id = params["terminalId"]

    case Map.get(state.terminals, terminal_id) do
      nil ->
        send_error_response(state, request_id, -32002, "Terminal not found")

      terminal ->
        Port.close(terminal.port)
        send_response(state, request_id, nil)
    end

    state
  end

  defp handle_terminal_release(request_id, params, state) do
    terminal_id = params["terminalId"]
    terminals = Map.delete(state.terminals, terminal_id)

    send_response(state, request_id, nil)
    %{state | terminals: terminals}
  end

  defp send_response(state, request_id, result) do
    response = %{
      "jsonrpc" => "2.0",
      "id" => request_id,
      "result" => result
    }

    send_json(state.port, response)
    log_message(state, "sent", response)
  end

  defp send_error_response(state, request_id, code, message) do
    response = %{
      "jsonrpc" => "2.0",
      "id" => request_id,
      "error" => %{
        "code" => code,
        "message" => message
      }
    }

    send_json(state.port, response)
    log_message(state, "sent", response)
  end

  defp log_message(state, direction, message) do
    message_log = %{
      direction: direction,
      timestamp: DateTime.utc_now(),
      message: message
    }

    raw_messages = [message_log | state.raw_messages]
    new_state = %{state | raw_messages: raw_messages}

    # Broadcast to UI
    broadcast_message(new_state, direction, message)

    new_state
  end

  defp broadcast_message(state, direction, message) do
    PubSub.broadcast(
      AcpClient.PubSub,
      "agent:#{state.id}",
      {:message, direction, message}
    )
  end

  defp broadcast_event(state, event_type, data) do
    PubSub.broadcast(
      AcpClient.PubSub,
      "agent:#{state.id}",
      {:event, event_type, data}
    )
  end

  defp broadcast_state_update(state) do
    PubSub.broadcast(
      AcpClient.PubSub,
      "agent:#{state.id}",
      :state_updated
    )
  end

  # Simple UUID implementation (in production, use a proper library)
  defmodule UUID do
    def uuid4 do
      :crypto.strong_rand_bytes(16)
      |> Base.encode16(case: :lower)
      |> String.slice(0, 32)
      |> format_uuid()
    end

    defp format_uuid(<<p1::binary-8, p2::binary-4, p3::binary-4, p4::binary-4, p5::binary-12>>) do
      "#{p1}-#{p2}-#{p3}-#{p4}-#{p5}"
    end
  end
end
