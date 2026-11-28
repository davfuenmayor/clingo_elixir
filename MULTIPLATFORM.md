# Building and testing native bundles

The bundle contains patched clingo 5.8.3, the Elixir NIF and the CLI. Install
the Hex package normally. Mix selects the bundle for the running Erlang VM
and verifies its checksum.

| OS | CPU | Build tools |
| --- | --- | --- |
| Linux (glibc 2.38+) | x86-64, ARM64 | GCC/G++, make, CMake, Ninja, binutils, patchelf |
| macOS (target 12+) | Intel, Apple Silicon | Xcode Command Line Tools, CMake, Ninja |
| Windows | x86-64 | MSYS2 MINGW64, POSIX MinGW-w64 GCC/G++, make, CMake, Ninja |

Building also needs Git, curl, tar, Elixir 1.20 and 64-bit OTP 29 or newer.
Build on the target OS and CPU. Linux can also cross-build for ARM64 and
Windows with the corresponding POSIX toolchains.

```sh
tools/build-runtime.sh
export CLINGO_ELIXIR_BUNDLE="$(pwd)/_release/native/clingo-5.8.3-<target>.tar.gz"
CLINGO_RETAINED_COVERAGE=1 mix test
```

Replace `<target>` with the filename suffix the build produced. Keep the
`.sha256` file next to the archive. On Windows set this variable in PowerShell
with `$env:CLINGO_ELIXIR_BUNDLE = 'C:\path\to\clingo-5.8.3-windows-x86_64.tar.gz'`.
Set it before starting Livebook to use your own archive there. The builder
reuses an upstream clone if you set `CLINGO_SOURCE` to its path.

For native development, run `tools/bootstrap.sh`, then set
`CLINGO_PREFIX="$PWD/_upstream"` to compile against the patched library.

## Release

The native workflow builds all five bundles when native inputs change or when
run manually. It installs the Hex source package and checks solving, callbacks,
model streaming and the CLI on each platform. The full suite also runs on Linux
x86-64.

1. Set the release version in `mix.exs` and run the native workflow for that
   revision. Replace `RUN_ID` with the ID of the successful run.

   ```sh
   run=RUN_ID
   gh run download "$run" --pattern 'native-*' --dir "_release/$run"
   elixir tools/prepare-release.exs "_release/$run"
   ```

2. Commit the manifest locally. Push the tag and publish the assets before
   pushing the branch. Replace `VERSION` with the version in `mix.exs`.

   ```sh
   git tag vVERSION
   git push origin vVERSION
   gh release create vVERSION "_release/$run"/native-*/*.tar.gz "_release/$run"/native-*/*.tar.gz.sha256 --verify-tag
   ```

3. Check the downloaded bundle from a fresh install, push the branch, then
   publish to Hex.

   ```sh
   unset CLINGO_ELIXIR_BUNDLE CLINGO_PREFIX
   mix hex.build -o _release/clingo.tar
   elixir tools/check_package.exs _release/clingo.tar
   git push
   mix hex.publish
   ```
