[archive | options] = System.argv()
{:ok, outer} = :erl_tar.extract(String.to_charlist(archive), [:memory])
{_, contents} = List.keyfind(outer, ~c"contents.tar.gz", 0)
{:ok, files} = :erl_tar.extract({:binary, contents}, [:compressed, :memory])

for {name, _} <- files do
  if to_string(name) =~
       ~r/\.(so(?:\.\d+)*|dll|dylib|a|lib|exe|pdb|zip|tar(?:\.gz|\.xz|\.zst)?|tgz)$/i,
     do: raise("Native binary in the Hex package: #{name}")
end

unless List.keymember?(files, ~c"native/manifest.json", 0), do: raise("Missing native manifest")
IO.puts("PASS source-only Hex package")

unless options == ["--source-only"] do
  root = System.get_env("RUNNER_TEMP") || System.tmp_dir!()

  scratch =
    Path.join(root, "clingo package #{System.pid()}-#{System.unique_integer([:positive])}")

  source = Path.join(scratch, "source")
  File.mkdir_p!(source)
  System.put_env("MIX_INSTALL_DIR", Path.join(scratch, "installs"))
  System.put_env("CLINGO_CACHE_DIR", Path.join(scratch, "cache"))
  System.delete_env("CLINGO_PREFIX")

  :ok = :erl_tar.extract({:binary, contents}, [:compressed, {:cwd, String.to_charlist(source)}])
  # Windows keeps the loaded DLL open until this VM exits.
  IO.puts("Installing the unpacked Hex package")
  Mix.install([{:clingo_elixir, path: source}])
  false = File.exists?(Path.join(source, "priv"))

  IO.puts("Loading the Clingo NIF and checking its version")
  {5, 8, 3} = Clingo.version()

  IO.puts("Opening a control")

  Clingo.with_control(fn control ->
    IO.puts("Adding a fact")
    :ok = Clingo.Control.add!(control, "a.")
    IO.puts("Grounding the fact")
    :ok = Clingo.Control.ground!(control)
    IO.puts("Solving the grounded fact")
    %{status: :satisfiable, models: [%{shown: ["a"]}]} = Clingo.Control.solve!(control)
    IO.puts("Closing the control")
  end)

  IO.puts("Solving with a grounding callback")

  %{status: :satisfiable, models: [%{shown: ["a(42)"]}]} =
    Clingo.solve!("a(@value()).", context: %{"value" => fn [] -> Clingo.Symbol.number(42) end})

  IO.puts("Reading one model from an asynchronous stream")
  [%{shown: _}] = Clingo.models("{a;b}.", models: :all, async: true) |> Enum.take(1)

  IO.puts("Running the bundled CLI")
  %{exit_code: 0, output: output} = Clingo.CLI.run!(["--version"])
  true = String.contains?(output, "5.8.3")
  IO.puts("PASS fresh package install, native solving, callback, stream, and CLI")
end
