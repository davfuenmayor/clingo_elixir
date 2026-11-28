# shellcheck shell=bash
# Sourced by the native builders from the project root.
clingo_version=$(sed -n 's/^#define CLINGO_VERSION "\([0-9.]*\)"$/\1/p' c_src/clingo.h)
clingo_commit=2ef91640ed3355c3211e9995edecdb20b16b0e38
clingo_patch="$PWD/tools/patches/clingo-$clingo_version.patch"

prepare_source() {
  local checkout=$1 work=$2
  if [[ "$checkout" -ef "$work/source" ]]; then
    echo 'CLINGO_SOURCE must be separate from the private build source.' >&2
    return 1
  fi
  if [[ ! -d "$checkout" ]]; then
    git clone --depth 1 --branch "v$clingo_version" https://github.com/potassco/clingo.git "$checkout"
  fi
  if ! git -C "$checkout" cat-file -e "$clingo_commit^{commit}"; then
    echo "The clingo checkout needs tag v$clingo_version ($clingo_commit)." >&2
    return 1
  fi
  git -C "$checkout" show "$clingo_commit:libclingo/clingo.h" | cmp c_src/clingo.h -

  if [[ ! -d "$work/source" ]] ||
      [[ $(cat "$work/.upstream.commit" 2>/dev/null) != "$clingo_commit" ]] ||
      ! cmp -s "$clingo_patch" "$work/.upstream.patch"; then
    rm -rf "$work/source"
    mkdir -p "$work/source"
    git -C "$checkout" archive "$clingo_commit" | tar -x -C "$work/source"
    git -C "$work/source" apply "$clingo_patch"
    cp "$clingo_patch" "$work/.upstream.patch"
    printf '%s\n' "$clingo_commit" > "$work/.upstream.commit"
  fi
}
