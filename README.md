# clingo_elixir

An Elixir NIF for [clingo](https://potassco.org/clingo/). Write ASP and get
copied Elixir models back.

```elixir
Clingo.solve!("a. b :- a.").models |> Enum.map(& &1.shown)
# [["a", "b"]]

Clingo.models("{a;b;c}.", models: :all) |> Enum.take(2)
```

Keep a control for incremental solving.

```elixir
alias Clingo.Control

Clingo.with_control(fn control ->
  Control.add!(control, "#external enabled. answer :- enabled.")
  Control.ground!(control)
  Control.assign_external!(control, "enabled", true)
  Control.solve!(control)
end)
```

## Platforms and installation

Requires 64-bit Elixir 1.20 and OTP 29 or newer. The source targets patched
[clingo 5.8.3](https://github.com/potassco/clingo/releases/tag/v5.8.3).
Build locally from the checkout:

```sh
tools/bootstrap.sh
CLINGO_PREFIX="$PWD/_upstream" mix test
```

If you already cloned upstream alongside this repo, run
`CLINGO_SOURCE="$PWD/../clingo" tools/bootstrap.sh` to reuse it. The builder
takes the pinned commit from the clone.

Mix also accepts a complete 5.8.3 bundle via `CLINGO_ELIXIR_BUNDLE`. See
[MULTIPLATFORM.md](MULTIPLATFORM.md) for build prerequisites, target status,
and bundle overrides.

## Learn and extend

- [Elixir API](docs/ELIXIR_API.md) covers solving, callbacks, ASTs, and export.
- [Livebook course](livebooks/intro.livemd) starts with ASP facts and rules.
  Run it with the same native runtime selected for Mix.
- [Contributor guide](CONTRIBUTING.md) covers bindings, testing, and ownership.

Licensed under [MIT](LICENSE). Vendored material retains its original licenses.
