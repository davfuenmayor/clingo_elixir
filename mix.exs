defmodule ClingoElixir.MixProject do
  use Mix.Project

  def project,
    do: [
      app: :clingo_elixir,
      version: "0.1.0",
      elixir: "~> 1.20.0",
      description: "Scoped Elixir interface and C NIF for clingo 5.8.3",
      package: [
        licenses: ["MIT"],
        build_tools: ["mix"],
        links: %{"Upstream clingo" => "https://github.com/potassco/clingo"},
        files: [
          ".formatter.exs",
          ".clang-format",
          "lib",
          "c_src",
          "tools/bootstrap.sh",
          "tools/build-runtime.sh",
          "tools/prepare-source.sh",
          "native/manifest.json",
          "native/README.md",
          "native/licenses",
          "MULTIPLATFORM.md",
          "tools/patches",
          "tools/ast_constructors.json",
          "mix.exs",
          "Makefile",
          "README.md",
          "LICENSE",
          "CONTRIBUTING.md",
          "docs"
        ]
      ],
      test_ignore_filters: [~r/support/, ~r/fixtures/],
      compilers: [:clingo_elixir] ++ Mix.compilers(),
      deps: []
    ]

  def application, do: [extra_applications: [:logger, :crypto], mod: {Clingo.Application, []}]
end

defmodule Mix.Tasks.Compile.ClingoElixir do
  use Mix.Task.Compiler

  @release_url "https://github.com/davfuenmayor/clingo_elixir/releases/download"
  @clingo_version "5.8.3"
  @targets ~w(linux-x86_64 linux-aarch64 macos-x86_64 macos-aarch64 windows-x86_64)

  def run(_) do
    home = priv_dir()
    if match?({:ok, _}, File.read_link(home)), do: File.rm!(home)

    if prefix = System.get_env("CLINGO_PREFIX") do
      build_from_source!(home, prefix)
    else
      install_bundle!(home)
    end
  end

  defp build_from_source!(home, prefix) do
    unless File.read(Path.join(prefix, "share/clingo_elixir/upstream.patch")) ==
             {:ok, File.read!("tools/patches/clingo-#{@clingo_version}.patch")},
           do: Mix.raise("CLINGO_PREFIX requires the pinned fixes. See MULTIPLATFORM.md.")

    if File.regular?(Path.join(home, ".bundle")), do: File.rm_rf!(home)
    File.mkdir_p!(home)

    {output, status} =
      System.cmd("make", ["--no-print-directory", "DESTDIR=#{home}"], stderr_to_stdout: true)

    if status != 0, do: Mix.raise(output)
    if output != "", do: Mix.shell().info(output)
    {:ok, []}
  end

  defp install_bundle!(home) do
    if :erlang.system_info(:wordsize) != 8,
      do: Mix.raise("clingo_elixir requires a 64-bit Erlang runtime")

    os = :os.type()

    arch =
      if os == {:win32, :nt},
        do: System.get_env("PROCESSOR_ARCHITECTURE", "unknown"),
        else: to_string(:erlang.system_info(:system_architecture))

    target = target(os, arch)
    {:ok, _} = Application.ensure_all_started(:crypto)

    {archive, expected, url} =
      case System.get_env("CLINGO_ELIXIR_BUNDLE") do
        nil -> release_bundle!(target)
        path -> {path, checksum!(path), nil}
      end

    files =
      case os do
        {:win32, :nt} -> ~w(clingo_elixir.dll clingo.exe libclingo.dll)
        {:unix, :darwin} -> ~w(clingo_elixir.so clingo libclingo.4.dylib)
        _ -> ~w(clingo_elixir.so clingo libclingo.so.4)
      end

    header = File.read!("c_src/clingo.h")

    if is_nil(url) and not valid_archive?(archive, expected),
      do: Mix.raise("Clingo runtime archive checksum mismatch")

    if File.read(Path.join(home, ".bundle")) == {:ok, expected} &&
         bundle_valid?(home, files, target, header) do
      {:noop, []}
    else
      download!(url, archive, expected)

      unless valid_archive?(archive, expected),
        do: Mix.raise("Clingo runtime archive checksum mismatch")

      unpack!(archive, home, expected, files, target, header)
      {:ok, []}
    end
  end

  defp unpack!(archive, home, expected, files, target, header) do
    stage = home <> ".unpack-#{System.pid()}-#{System.unique_integer([:positive])}"
    File.mkdir_p!(stage)

    try do
      case :erl_tar.extract(String.to_charlist(archive), [
             :compressed,
             {:cwd, String.to_charlist(stage)}
           ]) do
        :ok -> :ok
        {:error, reason} -> Mix.raise("Cannot unpack Clingo runtime: #{inspect(reason)}")
      end

      staged = Path.join(stage, "clingo")

      case bundle_error(staged, files, target, header) do
        nil -> :ok
        reason -> Mix.raise("Clingo bundle #{reason}")
      end

      File.write!(Path.join(staged, ".bundle"), expected)
      File.rm_rf!(home)
      File.rename!(staged, home)
    after
      File.rm_rf!(stage)
    end
  end

  defp bundle_valid?(home, files, target, header),
    do: is_nil(bundle_error(home, files, target, header))

  defp bundle_error(home, files, target, header) do
    cond do
      File.read(Path.join(home, "target")) != {:ok, target <> "\n"} ->
        "does not match #{target}"

      not Enum.all?(files, &File.regular?(Path.join(home, &1))) ->
        "is missing native files"

      File.read(Path.join(home, "clingo.h")) != {:ok, header} ->
        "does not match the pinned clingo header"

      true ->
        nil
    end
  end

  defp checksum!(path) do
    unless File.regular?(path), do: Mix.raise("Clingo bundle not found at #{path}")

    case File.read(path <> ".sha256") do
      {:ok, digest} -> String.trim(digest)
      {:error, _} -> Mix.raise("Keep the .sha256 checksum beside the Clingo bundle at #{path}")
    end
  end

  defp release_bundle!(target) do
    manifest = JSON.decode!(File.read!("native/manifest.json"))
    hash = manifest["artifacts"][target]
    version = Mix.Project.config()[:version]
    file = bundle_name(target)

    unless is_binary(hash) and Regex.match?(~r/^[a-f0-9]{64}$/, hash) and
             manifest["source_sha256"] == source_fingerprint() do
      Mix.raise("""
      No matching Clingo bundle for #{target} in clingo_elixir #{version}.
      Use a published version or set CLINGO_ELIXIR_BUNDLE to a local archive.
      See MULTIPLATFORM.md for source builds.
      """)
    end

    cache =
      System.get_env("CLINGO_CACHE_DIR") ||
        to_string(:filename.basedir(:user_cache, ~c"clingo_elixir"))

    base = System.get_env("CLINGO_RELEASE_BASE_URL", @release_url) |> String.trim_trailing("/")
    {Path.join([cache, hash, file]), hash, "#{base}/v#{version}/#{file}"}
  end

  defp download!(nil, _, _), do: :ok

  defp download!(url, path, expected) do
    unless valid_archive?(path, expected) do
      data =
        case fetch(url) do
          {:ok, data} -> data
          {:error, reason} -> download_error!(url, reason)
        end

      unless digest(data) == expected, do: download_error!(url, "archive checksum mismatch")

      File.mkdir_p!(Path.dirname(path))
      temporary = path <> ".#{System.pid()}-#{System.unique_integer([:positive])}.tmp"

      try do
        File.write!(temporary, data, [:exclusive])

        case File.rename(temporary, path) do
          :ok ->
            :ok

          {:error, reason} ->
            unless valid_archive?(path, expected) do
              File.rm(path)

              case File.rename(temporary, path) do
                :ok ->
                  :ok

                {:error, _} ->
                  unless valid_archive?(path, expected), do: download_error!(url, reason)
              end
            end
        end
      after
        File.rm(temporary)
      end
    end
  end

  defp fetch(url) do
    uri = URI.parse(url)

    unless uri.scheme == "https" or
             (uri.scheme == "http" and uri.host in ["localhost", "127.0.0.1"]),
           do: Mix.raise("Clingo bundle downloads require HTTPS")

    case fetch_http(url, uri.scheme) do
      {:ok, data} -> {:ok, data}
      {:http_error, status} -> {:error, "HTTP #{status}"}
      {:error, reason} when uri.scheme == "https" -> fetch_with_curl(url, reason)
      {:error, reason} -> {:error, reason}
    end
  end

  defp fetch_http(url, scheme) do
    {:ok, _} = Application.ensure_all_started(:inets)
    options = [timeout: 120_000, connect_timeout: 15_000]

    options =
      if scheme == "https" do
        {:ok, _} = Application.ensure_all_started(:ssl)
        Keyword.put(options, :ssl, :httpc.ssl_verify_host_options(true))
      else
        options
      end

    case :httpc.request(:get, {String.to_charlist(url), []}, options, body_format: :binary) do
      {:ok, {{_, 200, _}, _, data}} -> {:ok, data}
      {:ok, {{_, status, _}, _, _}} -> {:http_error, status}
      {:error, reason} -> {:error, reason}
    end
  rescue
    error -> {:error, Exception.message(error)}
  end

  defp fetch_with_curl(url, reason) do
    if curl = System.find_executable("curl") do
      args = ~w(-q -fsSL --connect-timeout 15 --max-time 120 --proto =https --proto-redir =https)

      case System.cmd(curl, args ++ ["--", url]) do
        {data, 0} -> {:ok, data}
        {_, _} -> {:error, reason}
      end
    else
      {:error, reason}
    end
  rescue
    _ in ErlangError -> {:error, reason}
  end

  defp download_error!(url, reason) do
    detail = if is_binary(reason), do: reason, else: inspect(reason)

    Mix.raise("""
    Cannot install Clingo bundle from #{url}
    #{detail}
    For manual installation, save the archive and its .sha256 file together.
    Set CLINGO_ELIXIR_BUNDLE to the archive path before running Mix.install.
    """)
  end

  defp valid_archive?(path, expected) do
    case File.read(path) do
      {:ok, data} -> digest(data) == expected
      _ -> false
    end
  end

  defp digest(data), do: Base.encode16(:crypto.hash(:sha256, data), case: :lower)

  @doc false
  def source_fingerprint do
    paths =
      Enum.sort(
        Path.wildcard("c_src/*") ++
          Path.wildcard("native/licenses/*") ++
          Path.wildcard("tools/patches/*.patch") ++
          ~w(Makefile tools/build-runtime.sh tools/prepare-source.sh)
      )

    digest([
      Mix.Project.config()[:version],
      <<0>>,
      Enum.map(paths, &[&1, <<0>>, File.read!(&1), <<0>>])
    ])
  end

  @doc false
  def targets, do: @targets

  @doc false
  def bundle_name(target), do: "clingo-#{@clingo_version}-#{target}.tar.gz"

  def clean do
    File.rm_rf!(priv_dir())
    :ok
  end

  defp priv_dir, do: Path.join(Mix.Project.app_path(), "priv")

  def target(os, arch) do
    cpu = arch |> String.split("-") |> hd()

    case {os, cpu, String.contains?(arch, "musl")} do
      {{:unix, :linux}, "x86_64", false} ->
        "linux-x86_64"

      {{:unix, :linux}, "aarch64", false} ->
        "linux-aarch64"

      {{:unix, :darwin}, "x86_64", false} ->
        "macos-x86_64"

      {{:unix, :darwin}, cpu, false} when cpu in ["aarch64", "arm64"] ->
        "macos-aarch64"

      {{:win32, :nt}, cpu, false} when cpu in ["AMD64", "amd64", "x86_64"] ->
        "windows-x86_64"

      _ ->
        Mix.raise("Unsupported clingo platform: #{inspect(os)} / #{arch}. See MULTIPLATFORM.md")
    end
  end
end
