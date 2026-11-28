# clingo_elixir

[![Native Clingo builds](https://github.com/davfuenmayor/clingo_elixir/actions/workflows/native.yml/badge.svg?branch=main)](https://github.com/davfuenmayor/clingo_elixir/actions/workflows/native.yml)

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

Add the Hex dependency:

```elixir
{:clingo_elixir, "~> 0.1.0"}
```

Requires Elixir 1.20 and 64-bit Erlang/OTP 29 or newer. Mix downloads the
[clingo 5.8.3](https://github.com/potassco/clingo/releases/tag/v5.8.3) runtime
for Linux (x86-64 and ARM64), macOS (Intel and Apple Silicon) and Windows
(x86-64). See [MULTIPLATFORM.md](MULTIPLATFORM.md) to build your own bundle.

## Learn and extend

- [Elixir API](docs/ELIXIR_API.md) covers solving, callbacks, ASTs, and export.
- [Livebook course](livebooks/intro.livemd) starts with ASP facts and rules.
- [Contributor guide](CONTRIBUTING.md) covers bindings, testing, and ownership.

Licensed under [MIT](LICENSE). Vendored material retains its original licenses.
