defmodule AcpClientWeb.CoreComponents do
  @moduledoc """
  Provides core UI components.
  """
  use Phoenix.Component
  alias Phoenix.LiveView.JS

  @doc """
  Renders flash notices.
  """
  attr :flash, :map, required: true
  attr :kind, :atom

  def flash(assigns) do
    ~H"""
    """
  end

  def flash_group(assigns) do
    ~H"""
    <div>
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />
    </div>
    """
  end

  @doc """
  Renders a simple form.
  """
  attr :for, :any, required: true
  attr :rest, :global
  slot :inner_block, required: true

  def simple_form(assigns) do
    ~H"""
    <form {@rest}>
      <%= render_slot(@inner_block) %>
    </form>
    """
  end

  @doc """
  Renders an input with label.
  """
  attr :id, :any, default: nil
  attr :name, :any
  attr :label, :string, default: nil
  attr :value, :any
  attr :type, :string, default: "text"
  attr :rest, :global

  def input(assigns) do
    ~H"""
    <div class="form-group">
      <label :if={@label} for={@id}><%= @label %></label>
      <input
        type={@type}
        name={@name}
        id={@id}
        value={@value}
        {@rest}
      />
    </div>
    """
  end

  @doc """
  Renders a button.
  """
  attr :type, :string, default: nil
  attr :class, :string, default: ""
  attr :rest, :global, include: ~w(disabled form name value)
  slot :inner_block, required: true

  def button(assigns) do
    ~H"""
    <button type={@type} class={@class} {@rest}>
      <%= render_slot(@inner_block) %>
    </button>
    """
  end

  @doc """
  Generates a generic error message.
  """
  attr :errors, :list, default: []

  def error(assigns) do
    ~H"""
    <div :for={msg <- @errors} style="color: #ef5350; font-size: 0.875rem; margin-top: 0.25rem;">
      <%= msg %>
    </div>
    """
  end
end
