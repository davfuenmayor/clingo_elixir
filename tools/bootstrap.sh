#!/usr/bin/env bash
set -euo pipefail
project_root=$(cd "$(dirname "$0")/.." && pwd)
cd "$project_root"
source tools/prepare-source.sh
clingo_source=${CLINGO_SOURCE:-"$project_root/_source-$clingo_version"}
build_dir=${CLINGO_BUILD_DIR:-"$project_root/_native"}
install_dir=${CLINGO_INSTALL_DIR:-"$project_root/_upstream"}
sanitizer_flags=${CLINGO_SANITIZERS:+"-fsanitize=$CLINGO_SANITIZERS -fno-omit-frame-pointer"}
mkdir -p "$build_dir"
build_dir=$(cd "$build_dir" && pwd)
prepare_source "$clingo_source" "$build_dir"
cmake -S "$build_dir/source" -B "$build_dir/build" \
  -DCMAKE_BUILD_TYPE=Release -DCLINGO_BUILD_SHARED=ON \
  -DCLINGO_BUILD_APPS=OFF -DCLINGO_BUILD_TESTS=OFF \
  -DCMAKE_DISABLE_FIND_PACKAGE_RE2C=ON \
  -DCLINGO_BUILD_WITH_PYTHON="${CLINGO_PYTHON:-OFF}" \
  -DCLINGO_BUILD_WITH_LUA="${CLINGO_LUA:-OFF}" \
  -DCMAKE_C_FLAGS="${sanitizer_flags:-}" -DCMAKE_CXX_FLAGS="${sanitizer_flags:-}" \
  -DCMAKE_INSTALL_PREFIX="$install_dir"
cmake --build "$build_dir/build" --parallel "${BUILD_JOBS:-4}"
cmake --install "$build_dir/build"
mkdir -p "$install_dir/share/clingo_elixir"
cp "$clingo_patch" "$install_dir/share/clingo_elixir/upstream.patch"
