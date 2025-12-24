# ACP Client - Elixir/Phoenix

An Agent Client Protocol (ACP) client implementation in Elixir and Phoenix Framework, designed to work with Claude Code and other ACP-compliant AI coding agents.

## Features

- **Multiple Agent Sessions**: Create and manage multiple independent agent sessions simultaneously
- **GenServer Architecture**: Each agent session runs as a GenServer, managed by a DynamicSupervisor
- **Phoenix LiveView Interface**: Real-time web interface for interacting with agents
- **Raw Communication Monitoring**: View all JSON-RPC messages exchanged with agents (sent in green, received in red)
- **Capability Display**: See what features each agent supports
- **Session Configuration**: Configure system prompts and working paths for each session
- **Prompt Caching Support**: Maintains session context for efficient LLM interactions

## Architecture

```
AcpClient.Application
├── Registry (AcpClient.SessionRegistry)
│   └── Session name lookups
├── DynamicSupervisor (AcpClient.AgentSupervisor)
│   └── AgentSession GenServers (one per agent)
├── Phoenix.PubSub
│   └── Real-time event broadcasting
└── AcpClientWeb.Endpoint
    └── Phoenix LiveView dashboard
```

## ACP Implementation

This client implements the [Agent Client Protocol](https://agentclientprotocol.com) specification.

### Client Methods Implemented

- `fs/read_text_file` - Read file contents
- `fs/write_text_file` - Write file contents
- `terminal/create` - Create terminal processes
- `terminal/output` - Get terminal output
- `terminal/wait_for_exit` - Wait for terminal completion
- `terminal/kill` - Kill terminal process
- `terminal/release` - Release terminal resources
- `session/request_permission` - Handle permission requests

### Agent Methods Used

- `initialize` - Protocol version negotiation
- `session/new` - Create new agent session
- `session/prompt` - Send prompts to agent
- `session/cancel` - Cancel ongoing operations

## Installation

### Prerequisites

- Elixir 1.14+
- Erlang/OTP 25+
- Claude Code or another ACP-compliant agent

### Setup

1. Navigate to the project directory:
```bash
cd acp_client
```

2. Install dependencies:
```bash
mix deps.get
```

3. Start the Phoenix server:
```bash
mix phx.server
```

4. Visit `http://localhost:4000` in your browser

## Usage

### Creating an Agent Session

1. In the web interface, fill in the form:
   - **Agent Path**: Path to your ACP agent executable (e.g., `/path/to/claude-code`)
   - **Working Path**: Project directory for the agent to work in
   - **System Prompt** (optional): Initial context/instructions for the agent

2. Click "Create Session"

### Sending Prompts

1. In the session panel, type your prompt in the text area
2. Click "Send Prompt"
3. Watch the raw communication stream to see messages exchanged
4. The agent's responses will appear in the communication log

### Monitoring Communication

Each session displays:
- **Session Info**: ID, working path, current mode
- **Agent Capabilities**: What the agent supports
- **Available Modes**: Operating modes (ask, code, etc.)
- **Raw Communication**: All JSON-RPC messages (sent in green, received in red)

## Testing

### Unit Tests

```bash
mix test
```

### Integration Tests with Claude Code

Set the path to Claude Code and run integration tests:

```bash
export CLAUDE_CODE_PATH=/path/to/claude-code
mix test --include integration
```

## Resources

- [Agent Client Protocol Documentation](https://agentclientprotocol.com)
- [ACP GitHub Repository](https://github.com/agentclientprotocol/agent-client-protocol)
- [Phoenix Framework](https://phoenixframework.org)
- [Phoenix LiveView](https://hexdocs.pm/phoenix_live_view)
