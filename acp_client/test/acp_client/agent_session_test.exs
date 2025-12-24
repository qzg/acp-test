defmodule AcpClient.AgentSessionTest do
  use ExUnit.Case, async: false
  alias AcpClient.AgentSession

  @moduletag :integration

  describe "agent session with Claude Code" do
    @tag :skip
    test "can initialize and create a session" do
      # This test requires Claude Code to be installed and available
      # Set CLAUDE_CODE_PATH environment variable to run this test
      agent_path = System.get_env("CLAUDE_CODE_PATH")

      if agent_path && File.exists?(agent_path) do
        opts = [
          id: "test_session",
          agent_path: agent_path,
          working_path: System.tmp_dir!()
        ]

        {:ok, pid} = AgentSession.start_link(opts)

        # Give it time to initialize
        Process.sleep(2000)

        state = AgentSession.get_state("test_session")

        assert state.session_id != nil
        assert state.capabilities != nil

        AgentSession.stop("test_session")
      else
        IO.puts("Skipping integration test - CLAUDE_CODE_PATH not set or invalid")
      end
    end

    @tag :skip
    test "can send a prompt" do
      agent_path = System.get_env("CLAUDE_CODE_PATH")

      if agent_path && File.exists?(agent_path) do
        opts = [
          id: "test_prompt_session",
          agent_path: agent_path,
          working_path: System.tmp_dir!()
        ]

        {:ok, _pid} = AgentSession.start_link(opts)

        # Wait for initialization
        Process.sleep(2000)

        # Send a simple prompt
        :ok = AgentSession.send_prompt("test_prompt_session", "Hello, what is 2+2?")

        # Give it time to process
        Process.sleep(3000)

        state = AgentSession.get_state("test_prompt_session")

        # Check that messages were exchanged
        assert length(state.raw_messages) > 0

        AgentSession.stop("test_prompt_session")
      else
        IO.puts("Skipping integration test - CLAUDE_CODE_PATH not set or invalid")
      end
    end
  end

  describe "agent session error handling" do
    test "returns error when agent path is invalid" do
      opts = [
        id: "invalid_session",
        agent_path: "/nonexistent/path/to/agent",
        working_path: System.tmp_dir!()
      ]

      # This should fail to start
      result = AgentSession.start_link(opts)

      case result do
        {:error, _} ->
          assert true

        {:ok, _pid} ->
          # If it started, it should fail quickly
          Process.sleep(100)
          assert !Process.alive?(elem(result, 1))
      end
    end
  end
end
