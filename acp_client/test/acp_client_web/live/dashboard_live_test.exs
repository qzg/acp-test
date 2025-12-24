defmodule AcpClientWeb.DashboardLiveTest do
  use AcpClientWeb.ConnCase
  import Phoenix.LiveViewTest

  test "disconnected and connected render", %{conn: conn} do
    {:ok, view, html} = live(conn, "/")

    assert html =~ "ACP Client"
    assert html =~ "Create New Agent Session"
  end

  test "shows form to create new agent session", %{conn: conn} do
    {:ok, view, _html} = live(conn, "/")

    assert has_element?(view, "form")
    assert has_element?(view, "#agent_path")
    assert has_element?(view, "#working_path")
    assert has_element?(view, "#system_prompt")
  end
end
