# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# map_controller.ex
# Sends the stations and tracks to the browser

defmodule SlowrontoWeb.MapController do
  # use the shared controller setup
  use SlowrontoWeb, :controller

  # a shorter name for the schedule
  alias Slowronto.Schedule

  # answers /map.json
  def show(conn, _params) do
    # ask the schedule
    case Schedule.city_map() do
      # send it and let browsers keep it for 5 minutes, it only changes with a new schedule
      {:ok, map} ->
        conn |> put_resp_header("cache-control", "public, max-age=300") |> json(map)

      # the first schedule is still being imported
      {:error, :no_schedule} ->
        conn |> put_status(503) |> json(%{error: "the schedule is not ready yet"})
    end
  end
end
