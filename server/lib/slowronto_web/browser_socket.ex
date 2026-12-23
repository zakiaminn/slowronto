# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# browser_socket.ex
# The live connection between one browser and the server

defmodule SlowrontoWeb.BrowserSocket do
  # makes this a Phoenix socket, and do not write a log line for every visitor
  use Phoenix.Socket, log: false

  # which code answers each topic, we only have one
  channel "live", SlowrontoWeb.LiveChannel

  # runs when a browser connects, everyone is welcome because nobody logs in
  @impl true
  def connect(_params, socket, _connect_info), do: {:ok, socket}

  # we have no names for browsers because we do not track people
  @impl true
  def id(_socket), do: nil
end
