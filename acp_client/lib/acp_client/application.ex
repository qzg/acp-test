defmodule AcpClient.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    children = [
      # Start the Telemetry supervisor
      AcpClientWeb.Telemetry,
      # Start the PubSub system
      {Phoenix.PubSub, name: AcpClient.PubSub},
      # Start the Registry for session lookups
      {Registry, keys: :unique, name: AcpClient.SessionRegistry},
      # Start the DynamicSupervisor for agent sessions
      {DynamicSupervisor, name: AcpClient.AgentSupervisor, strategy: :one_for_one},
      # Start the Endpoint (http/https)
      AcpClientWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: AcpClient.Supervisor]
    Supervisor.start_link(children, opts)
  end

  @impl true
  def config_change(changed, _new, removed) do
    AcpClientWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
