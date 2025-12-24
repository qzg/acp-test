defmodule AcpClientTest do
  use ExUnit.Case
  doctest AcpClient

  test "greets the world" do
    assert AcpClient.hello() == :world
  end
end
