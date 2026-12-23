# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# .formatter.exs
# Tells mix format how to tidy the database migrations

[
  # use the same style rules as the SQL package
  import_deps: [:ecto_sql],
  # tidy every migration in this folder
  inputs: ["*.exs"]
]
