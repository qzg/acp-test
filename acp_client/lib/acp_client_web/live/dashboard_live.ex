defmodule AcpClientWeb.DashboardLive do
  use AcpClientWeb, :live_view
  alias AcpClient.{AgentSession, AgentSupervisor}
  alias Phoenix.PubSub

  @impl true
  def mount(_params, _session, socket) do
    if connected?(socket) do
      # Get all running agent sessions
      sessions = list_sessions()

      # Subscribe to all sessions
      Enum.each(sessions, fn session ->
        PubSub.subscribe(AcpClient.PubSub, "agent:#{session.id}")
      end)
    end

    socket =
      socket
      |> assign(:sessions, list_sessions())
      |> assign(:new_session_form, %{
        "agent_path" => "/path/to/agent",
        "working_path" => System.user_home!(),
        "system_prompt" => ""
      })

    {:ok, socket}
  end

  @impl true
  def handle_event("create_session", params, socket) do
    agent_path = params["agent_path"]
    working_path = params["working_path"]
    system_prompt = params["system_prompt"]

    id = generate_session_id()

    opts = [
      id: id,
      agent_path: agent_path,
      working_path: working_path
    ]

    opts = if system_prompt != "" do
      Keyword.put(opts, :system_prompt, system_prompt)
    else
      opts
    end

    case DynamicSupervisor.start_child(
           AcpClient.AgentSupervisor,
           {AgentSession, opts}
         ) do
      {:ok, _pid} ->
        # Subscribe to this session
        PubSub.subscribe(AcpClient.PubSub, "agent:#{id}")

        {:noreply,
         socket
         |> assign(:sessions, list_sessions())
         |> put_flash(:info, "Agent session created: #{id}")}

      {:error, reason} ->
        {:noreply,
         socket
         |> put_flash(:error, "Failed to create session: #{inspect(reason)}")}
    end
  end

  @impl true
  def handle_event("send_prompt_" <> session_id, %{"prompt" => prompt}, socket) do
    case AgentSession.send_prompt(session_id, prompt) do
      :ok ->
        {:noreply, socket |> put_flash(:info, "Prompt sent to #{session_id}")}

      {:error, reason} ->
        {:noreply, socket |> put_flash(:error, "Error: #{inspect(reason)}")}
    end
  end

  @impl true
  def handle_event("stop_session_" <> session_id, _params, socket) do
    AgentSession.stop(session_id)

    {:noreply,
     socket
     |> assign(:sessions, list_sessions())
     |> put_flash(:info, "Session #{session_id} stopped")}
  end

  @impl true
  def handle_event("cancel_" <> session_id, _params, socket) do
    AgentSession.cancel(session_id)
    {:noreply, socket |> put_flash(:info, "Cancelled #{session_id}")}
  end

  @impl true
  def handle_info({:message, direction, message}, socket) do
    # Message received from agent session - refresh sessions
    {:noreply, assign(socket, :sessions, list_sessions())}
  end

  @impl true
  def handle_info({:event, _event_type, _data}, socket) do
    # Event received from agent session - refresh sessions
    {:noreply, assign(socket, :sessions, list_sessions())}
  end

  @impl true
  def handle_info(:state_updated, socket) do
    # State update from agent session - refresh sessions
    {:noreply, assign(socket, :sessions, list_sessions())}
  end

  defp list_sessions do
    DynamicSupervisor.which_children(AcpClient.AgentSupervisor)
    |> Enum.map(fn {_, pid, _, _} ->
      case Process.info(pid, :dictionary) do
        {:dictionary, dict} ->
          case Keyword.get(dict, :"$initial_call") do
            {AgentSession, :init, 1} ->
              # Extract the session ID from the process
              [{_, id}] = Registry.keys(AcpClient.SessionRegistry, pid)
              AgentSession.get_state(id)

            _ ->
              nil
          end

        _ ->
          nil
      end
    end)
    |> Enum.filter(& &1)
  end

  defp generate_session_id do
    "session_#{:crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)}"
  end

  @impl true
  def render(assigns) do
    ~H"""
    <div class="container">
      <h1>ACP Client - Agent Sessions</h1>

      <div class="agent-session">
        <h2>Create New Agent Session</h2>
        <form phx-submit="create_session">
          <div class="form-group">
            <label for="agent_path">Agent Path</label>
            <input
              type="text"
              id="agent_path"
              name="agent_path"
              value={@new_session_form["agent_path"]}
              placeholder="/path/to/claude-code or agent executable"
            />
          </div>

          <div class="form-group">
            <label for="working_path">Working Path</label>
            <input
              type="text"
              id="working_path"
              name="working_path"
              value={@new_session_form["working_path"]}
              placeholder="/path/to/project"
            />
          </div>

          <div class="form-group">
            <label for="system_prompt">System Prompt (optional)</label>
            <textarea
              id="system_prompt"
              name="system_prompt"
              placeholder="Enter a system prompt or leave blank"
            ><%= @new_session_form["system_prompt"] %></textarea>
          </div>

          <button type="submit">Create Session</button>
        </form>
      </div>

      <div :if={@sessions == []}>
        <p style="color: #888; padding: 20px; text-align: center;">
          No active agent sessions. Create one above to get started.
        </p>
      </div>

      <div :for={session <- @sessions} class="agent-session">
        <h2>Agent Session: <%= session.id %></h2>

        <div class="info-grid">
          <div class="info-card">
            <div class="info-label">Session ID</div>
            <div class="info-value"><%= session.session_id || "Initializing..." %></div>
          </div>

          <div class="info-card">
            <div class="info-label">Working Path</div>
            <div class="info-value"><%= session.working_path %></div>
          </div>

          <div class="info-card">
            <div class="info-label">Current Mode</div>
            <div class="info-value">
              <span :if={session.current_mode} class="mode-badge">
                <%= session.current_mode %>
              </span>
              <span :if={!session.current_mode} style="color: #888;">-</span>
            </div>
          </div>
        </div>

        <div :if={session.system_prompt} class="info-card" style="margin: 15px 0;">
          <div class="info-label">System Prompt</div>
          <div class="info-value"><%= session.system_prompt %></div>
        </div>

        <div :if={session.capabilities} class="capabilities">
          <h3>Agent Capabilities</h3>
          <%= render_capabilities(session.capabilities) %>
        </div>

        <div :if={session.modes && length(session.modes) > 0} class="capabilities">
          <h3>Available Modes</h3>
          <div :for={mode <- session.modes}>
            <div class="capability-item">
              <strong><%= mode["name"] || mode["id"] %></strong>
              <span :if={mode["description"]} style="color: #888;">
                - <%= mode["description"] %>
              </span>
            </div>
          </div>
        </div>

        <div style="margin: 20px 0;">
          <h3>Send Prompt</h3>
          <form phx-submit={"send_prompt_#{session.id}"}>
            <div class="form-group">
              <textarea
                name="prompt"
                placeholder="Enter your prompt here..."
                style="min-height: 80px;"
              ></textarea>
            </div>
            <button type="submit">Send Prompt</button>
            <button
              type="button"
              class="secondary"
              phx-click={"cancel_#{session.id}"}
            >
              Cancel Operation
            </button>
            <button
              type="button"
              class="danger"
              phx-click={"stop_session_#{session.id}"}
              data-confirm="Are you sure you want to stop this session?"
            >
              Stop Session
            </button>
          </form>
        </div>

        <div>
          <h3>Raw Communication</h3>
          <div class="raw-messages" id={"messages-#{session.id}"}>
            <%= render_messages(session.raw_messages) %>
          </div>
        </div>
      </div>
    </div>
    """
  end

  defp render_capabilities(capabilities) when is_map(capabilities) do
    assigns = %{capabilities: capabilities}

    ~H"""
    <div>
      <%= for {key, value} <- @capabilities do %>
        <%= render_capability(key, value) %>
      <% end %>
    </div>
    """
  end

  defp render_capabilities(_), do: nil

  defp render_capability(key, value) when is_map(value) do
    assigns = %{key: key, value: value}

    ~H"""
    <div class="capability-item">
      <strong><%= humanize_key(@key) %>:</strong>
      <div style="margin-left: 20px;">
        <%= for {k, v} <- @value do %>
          <%= render_capability(k, v) %>
        <% end %>
      </div>
    </div>
    """
  end

  defp render_capability(key, value) when is_boolean(value) do
    class = if value, do: "capability-true", else: "capability-false"
    symbol = if value, do: "✓", else: "✗"
    assigns = %{key: key, class: class, symbol: symbol}

    ~H"""
    <div class={"capability-item #{@class}"}>
      <%= @symbol %> <%= humanize_key(@key) %>
    </div>
    """
  end

  defp render_capability(key, value) do
    assigns = %{key: key, value: inspect(value)}

    ~H"""
    <div class="capability-item">
      <strong><%= humanize_key(@key) %>:</strong> <%= @value %>
    </div>
    """
  end

  defp render_messages(messages) when is_list(messages) do
    assigns = %{messages: messages}

    ~H"""
    <%= for msg <- Enum.reverse(@messages) do %>
      <div class={"message-#{msg.direction}"}>
        <div class="message-header">
          <%= String.upcase(msg.direction) %> - <%= format_timestamp(msg.timestamp) %>
        </div>
        <pre><%= Jason.encode!(msg.message, pretty: true) %></pre>
        <div class="message-divider"></div>
      </div>
    <% end %>
    """
  end

  defp render_messages(_), do: nil

  defp humanize_key(key) when is_atom(key) do
    key |> Atom.to_string() |> humanize_key()
  end

  defp humanize_key(key) when is_binary(key) do
    key
    |> String.replace("_", " ")
    |> String.split()
    |> Enum.map_join(" ", &String.capitalize/1)
  end

  defp format_timestamp(timestamp) do
    Calendar.strftime(timestamp, "%H:%M:%S")
  end
end
