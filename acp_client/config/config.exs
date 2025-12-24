import Config

# Configure the endpoint
config :acp_client, AcpClientWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Phoenix.Endpoint.Cowboy2Adapter,
  render_errors: [
    formats: [html: AcpClientWeb.ErrorHTML],
    layout: false
  ],
  pubsub_server: AcpClient.PubSub,
  live_view: [signing_salt: "acp_signing_salt"]

# Configure esbuild (optional, we're using simple CSS)
config :esbuild,
  version: "0.17.11",
  default: [
    args: ~w(js/app.js --bundle --target=es2017 --outdir=../priv/static/assets --external:/fonts/* --external:/images/*),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => Path.expand("../deps", __DIR__)}
  ]

# Configure JSON library
config :phoenix, :json_library, Jason

# Import environment specific config
import_config "#{config_env()}.exs"
