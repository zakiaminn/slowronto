# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# wait.ex
# Lets tests wait for something that happens in another process

defmodule Slowronto.Wait do
  # tries again every 10 milliseconds, for up to 2 seconds
  def wait_until(check, tries \\ 200) do
    cond do
      # it happened
      check.() -> :ok
      # we waited long enough
      tries == 0 -> ExUnit.Assertions.flunk("waited too long")
      # wait a little and try again
      true -> Process.sleep(10) && wait_until(check, tries - 1)
    end
  end
end
