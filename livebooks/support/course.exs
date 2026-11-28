defmodule ASPCourse do
  @moduledoc false
  @compile {:no_warn_undefined,
            [Kino.Download, Kino.DataTable, Kino.FS, Kino.Layout, Kino.Markdown]}

  # Every notebook gets a writable copy. Re-evaluation cannot overwrite the course.
  def workspace(source \\ nil) do
    target =
      Path.join(
        System.tmp_dir!(),
        "asp-course-#{System.pid()}-#{System.unique_integer([:positive])}"
      )

    cond do
      is_nil(source) -> File.mkdir_p!(target)
      File.dir?(source) -> File.cp_r!(source, target)
      true -> copy_notebook_assets!(source, target)
    end

    target
  end

  defp copy_notebook_assets!(source, target) do
    archive = Kino.FS.file_path("course.zip") |> String.to_charlist()
    prefix = "clingo_elixir-main/livebooks/assets/#{Path.basename(source)}/"

    {:ok, entries} = :zip.list_dir(archive)

    files =
      for {:zip_file, name, _, _, _, _} <- entries,
          path = to_string(name),
          String.starts_with?(path, prefix) and not String.ends_with?(path, "/"),
          do: name

    if files == [], do: raise("Missing course files for #{Path.basename(source)}")

    {:ok, contents} = :zip.extract(archive, [:memory, file_list: files])

    for {name, data} <- contents do
      relative = name |> to_string() |> String.replace_prefix(prefix, "")
      path = Path.join(target, relative)
      File.mkdir_p!(Path.dirname(path))
      File.write!(path, data)
    end
  end

  def write(dir, name, text) do
    path = Path.join(dir, name)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, text)
    IO.puts("Wrote #{name} (#{byte_size(text)} bytes)")
  end

  def read(dir, name), do: File.read!(Path.join(dir, name))

  # Presentation is separate from solving: callers keep the original result.
  def table_data(%{models: models}) do
    Enum.map(models, fn model ->
      %{
        model: model.number,
        shown: Enum.join(model.shown, " "),
        cost: inspect(model.cost),
        optimality_proven: model.optimality_proven
      }
    end)
  end

  def display(result) do
    summary =
      Kino.Markdown.new("""
      **#{result.status}** · #{length(result.models)} models collected ·
      search exhausted: **#{result.exhausted}** · interrupted: **#{result.interrupted}**

      Each row is a copied model; an empty shown column is a valid result.
      Satisfiability alone does not establish optimality.
      """)

    views =
      if result.models == [],
        do: [summary],
        else: [summary, Kino.DataTable.new(table_data(result))]

    Kino.Layout.grid(views, columns: 1)
  end

  def expect_error(fun) do
    try do
      fun.()
      raise "The deliberately invalid example unexpectedly succeeded"
    rescue
      error in Clingo.Error ->
        if error.message in ["grounding stopped because of errors", "parsing failed"] do
          %{expected_error: error.message, code: error.code}
        else
          reraise error, __STACKTRACE__
        end
    end
  end

  def archive(dir, name) do
    dir = Path.expand(dir)

    files =
      Path.wildcard(Path.join(dir, "**/*"))
      |> Enum.filter(&File.regular?/1)
      |> Enum.map(&(Path.relative_to(&1, dir) |> String.to_charlist()))

    {:ok, {_, binary}} =
      :zip.create(String.to_charlist(name), files, [:memory, cwd: String.to_charlist(dir)])

    Kino.Download.new(fn -> binary end, filename: name)
  end
end
