# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# live_channel.ex
# Gives a browser everything we know when it joins, after that LiveUpdates sends the changes

defmodule SlowrontoWeb.LiveChannel do
  # use the shared channel setup
  use SlowrontoWeb, :channel

  # a shorter name for the module that builds the messages
  alias SlowrontoWeb.LiveData

  # runs when a browser joins
  @impl true
  def join("live", _params, socket) do
    # send the data after joining is finished, so no update can slip by in between
    send(self(), :after_join)
    # let them in
    {:ok, socket}
  end

  # joining is finished
  @impl true
  def handle_info(:after_join, socket) do
    # send everything we have
    push(socket, "update", LiveData.everything())
    # keep the connection open
    {:noreply, socket}
  end

  # browsers have nothing to ask for yet, so ignore anything they send
  @impl true
  def handle_in(_event, _payload, socket), do: {:noreply, socket}
end
