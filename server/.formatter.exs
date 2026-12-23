# Code Created by: Zaki Amin Ahmad
# December 23, 2026
# .formatter.exs
# Tells mix format how to tidy our code

[
  # use the same style rules as these packages
  import_deps: [:ecto, :ecto_sql, :phoenix],
  # migrations have their own rules file
  subdirectories: ["priv/*/migrations"],
  # tidy the HTML templates too
  plugins: [Phoenix.LiveView.HTMLFormatter],
  # which files to tidy
  inputs: ["*.{heex,ex,exs}", "{config,lib,test}/**/*.{heex,ex,exs}"]
]
