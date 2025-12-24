import Config

# Runtime configuration (for releases)
if config_env() == :prod do
  # Configure your endpoint for production
  config :acp_client, AcpClientWeb.Endpoint,
    server: true,
    secret_key_base: System.get_env("SECRET_KEY_BASE") || raise("SECRET_KEY_BASE not set")
end
