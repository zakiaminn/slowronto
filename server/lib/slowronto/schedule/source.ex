# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# source.ex
# Finds the newest schedule on Toronto Open Data and downloads it

defmodule Slowronto.Schedule.Source do
  # the page that lists the schedule files for all TTC lines, including the subway
  @package_url "https://ckan0.cf.opendata.inter.prod-toronto.ca/api/3/action/package_show?id=b811ead4-6eaf-4adb-8408-d389fb5a069c"
  # tells the city who is asking
  @user_agent "Slowronto/0.1 (student transit map project)"

  # asks for the current download link and when the file last changed
  def latest do
    # get the list
    case Req.get(request(), url: @package_url) do
      # we got a list of files
      {:ok, %{status: 200, body: %{"result" => %{"resources" => files}}}} -> pick_zip(files)
      # we got some other answer
      {:ok, response} -> {:error, "schedule list answered with code #{response.status}"}
      # we got no answer
      {:error, error} -> {:error, "schedule list failed: #{Exception.message(error)}"}
    end
  end

  # saves the file at this link to this path
  def download(url, path) do
    # write it to disk as it arrives so it never fills the memory
    case Req.get(request(), url: url, raw: true, into: File.stream!(path)) do
      # it worked
      {:ok, %{status: 200}} -> :ok
      # we got some other answer
      {:ok, response} -> {:error, "schedule download answered with code #{response.status}"}
      # we got no answer
      {:error, error} -> {:error, "schedule download failed: #{Exception.message(error)}"}
    end
  end

  # finds the zip in the list of files
  defp pick_zip(files) do
    # look at the type of each file
    case Enum.find(files, &(&1["format"] == "ZIP")) do
      # there is no zip
      nil -> {:error, "schedule list has no zip file"}
      # hand back the link and the time it changed, new files may only have a created time
      file -> {:ok, %{url: file["url"], updated_at: file["last_modified"] || file["created"]}}
    end
  end

  # the settings every request shares
  defp request do
    # say who we are and wait up to a minute for each piece of the answer
    [headers: [user_agent: @user_agent], receive_timeout: 60_000]
    # tests add their own settings here so they never use the web
    |> Keyword.merge(Application.get_env(:slowronto, :schedule_http, []))
    # build the request
    |> Req.new()
  end
end
