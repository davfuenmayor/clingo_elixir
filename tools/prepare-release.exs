# Build the pinned manifest from a single successful matrix run.
[directory] = System.argv()
Mix.start()
Code.require_file(Path.expand("../mix.exs", __DIR__))
alias Mix.Tasks.Compile.ClingoElixir, as: Native

fingerprint = Native.source_fingerprint()

artifacts =
  Map.new(Native.targets(), fn target ->
    file = Native.bundle_name(target)

    archive =
      case Path.wildcard(Path.join([directory, "**", file])) do
        [archive] -> archive
        _ -> raise "Expected one #{file} under #{directory}"
      end

    hash = :crypto.hash(:sha256, File.read!(archive)) |> Base.encode16(case: :lower)

    unless String.trim(File.read!(archive <> ".sha256")) == hash,
      do: raise("Checksum mismatch for #{file}")

    unless String.trim(File.read!(archive <> ".source")) == fingerprint,
      do: raise("Native sources differ from the build of #{file}")

    {target, hash}
  end)

File.write!(
  "native/manifest.json",
  JSON.encode!(%{source_sha256: fingerprint, artifacts: artifacts}) <> "\n"
)
