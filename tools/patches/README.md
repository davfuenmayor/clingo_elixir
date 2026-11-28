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
- **[Error reset](#error-reset-on-macos).** A null message clears the stored
  exception without passing a null string to `std::runtime_error`.

Run the integer boundary tests and ASan/UBSan checks for lexer changes. The
standalone probes in `tools/reproduce_integer_literals.c` and
`tools/reproduce_parallel_controls.c` exercise the C API independently of
BEAM. Use the latter with the TSan build for concurrency changes. See
[validation](../../docs/VALIDATION.md).

## Error reset on macOS

The wrapper calls `clingo_set_error(clingo_error_success, NULL)` before a
native dispatch so a previous error cannot leak into the next call. Clingo
5.8.3 constructs `std::runtime_error(message)` in
`libclingo/src/control.cc`. Passing a null message segfaults under libc++.
The NIF can load successfully and still crash on the first plain solve.
The patch records the supplied code and clears the stored exception directly
when the message is null.

When upgrading Clingo, link this probe against the unpatched upstream build
using libc++ and run it before dropping the `control.cc` hunk:

```c
#include <assert.h>
#include <clingo.h>

int main(void) {
    clingo_set_error(clingo_error_runtime, "previous error");
    assert(clingo_error_message() != NULL);
    clingo_set_error(clingo_error_success, NULL);
    assert(clingo_error_code() == clingo_error_success);
    assert(clingo_error_message() == NULL);
}
```

Remove the hunk once upstream handles a null reset and the probe passes.
Then run the package smoke check on Intel and Apple Silicon macOS.
