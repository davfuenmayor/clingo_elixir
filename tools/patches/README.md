# Clingo 5.8.3 patches

Both builders apply [clingo-5.8.3.patch](clingo-5.8.3.patch) to the pinned
upstream release. The patched files retain their upstream licenses.

- **Integer literals.** Unsigned accumulation and negation preserve clingo's
  32-bit wrapping without signed overflow, including when parsing or negating
  `-2147483648`. `Symbol.number/1` still rejects out-of-range Elixir integers.
- **Parallel controls.** Clasp's mutable true-atom sentinel belongs to each
  logic program. The default solver configuration belongs to each context.
- **Interrupts.** The interrupt flag and handler pointer use Clasp's atomic
  types. A per-solve mutex guards strategy publication and access from the
  interrupt path. Parallel solve interrupts and shutdown share a lock for the
  synchronization timer. The lock releases before waking workers or reporting
  progress.
- **Statistics.** A narrow mutex guards registration and lookup of statistics
  vtables. It releases before calling a vtable.
- **Control initialization.** Set the solver's theory output when parsing,
  after the control's solver facade has been constructed.

Run the integer boundary tests and ASan/UBSan checks for lexer changes. The
standalone probes in `tools/reproduce_integer_literals.c` and
`tools/reproduce_parallel_controls.c` exercise the C API independently of
BEAM. Use the latter with the TSan build for concurrency changes. See
[validation](../../docs/VALIDATION.md).
