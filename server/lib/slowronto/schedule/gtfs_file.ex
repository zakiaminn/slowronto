# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# gtfs_file.ex
# Reads csv files inside the schedule zip a little at a time, so the huge ones never fill the memory

defmodule Slowronto.Schedule.GtfsFile do
  # a shorter name for the csv reader
  alias NimbleCSV.RFC4180, as: CSV

  # opens the zip, runs the given function with it and always closes it after
  def open(path, fun) do
    # open the file on disk
    file = Unzip.LocalFile.open(path)

    try do
      # read the list of files inside, this crashes if the zip is broken
      {:ok, zip} = Unzip.new(file)
      # do the work
      fun.(zip)
    after
      # close it even if the work crashed
      Unzip.LocalFile.close(file)
    end
  end

  # gives back the rows of one csv file as maps, like %{"stop_id" => "123"}
  # only: {"trip_id", ids} skips rows with other ids before doing any slow work
  def rows(zip, name, opts \\ []) do
    # which rows to keep, or nil for all of them
    only = Keyword.get(opts, :only)

    # start unzipping the file in small pieces
    zip
    |> Unzip.file_stream!(name)
    # each piece can come as a list, so turn it into plain bytes
    |> Stream.map(&IO.iodata_to_binary/1)
    # add one last line break so the final line is not lost
    |> Stream.concat(["\n"])
    # go through the pieces, remembering the half line at the end and the column names
    |> Stream.transform({"", nil}, fn piece, {half_line, columns} ->
      # cut the piece into lines
      lines = :binary.split(half_line <> piece, "\n", [:global])
      # the last line may not be finished yet, so keep it for the next piece
      {lines, [half_line]} = Enum.split(lines, -1)
      # the very first line has the column names
      {columns, lines} = take_columns(columns, lines)
      # hand out the good rows and remember the rest
      {read_lines(lines, columns, only), {half_line, columns}}
    end)
  end

  # we do not have the names yet and there is no full line yet
  defp take_columns(nil, []), do: {nil, []}

  # we do not have the names yet, so the first line must be them
  defp take_columns(nil, [first | lines]) do
    # remove the hidden mark some files start with
    first = String.trim_leading(first, "\uFEFF")
    # split it into names
    [columns] = CSV.parse_string(first <> "\n", skip_headers: false)
    # hand back the names and the other lines
    {columns, lines}
  end

  # we already have the names
  defp take_columns(columns, lines), do: {columns, lines}

  # keep every row
  defp read_lines(lines, columns, nil) do
    # skip empty lines and read the others
    for line <- lines, String.trim(line) != "", do: read_line(line, columns)
  end

  # there are no lines to look at yet
  defp read_lines([], _columns, _only), do: []

  # keep only rows with an id we want
  defp read_lines(lines, columns, {column, ids}) do
    # find which column has the id
    place = Enum.find_index(columns, &(&1 == column))
    # check the id first because it is much faster than reading the whole row
    for line <- lines, MapSet.member?(ids, value_at(line, place)), do: read_line(line, columns)
  end

  # the first value is everything before the first comma
  defp value_at(line, 0), do: line |> :binary.split(",") |> hd()
  # other values need the whole line cut up
  defp value_at(line, place), do: line |> :binary.split(",", [:global]) |> Enum.at(place)

  # turns one line into a map
  defp read_line(line, columns) do
    # read it as proper csv
    [values] = CSV.parse_string(String.trim_trailing(line, "\r") <> "\n", skip_headers: false)

    # a row with missing values means the file is damaged
    if length(values) != length(columns) do
      # stop the whole import, the old schedule stays in use
      raise "broken row in the schedule: #{inspect(line)}"
    end

    # match each name with its value
    columns |> Enum.zip(values) |> Map.new()
  end
end
