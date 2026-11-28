# Native bundles

The checksum manifest ships with the Hex package. Runtime archives are GitHub
Release assets. The archives include patched [clingo](https://github.com/potassco/clingo),
its upstream patch record and the applicable [licenses](licenses/).

Livebook uses the same bundled runtime when its Setup cell installs the Hex
package. The bundle matches the OS and CPU of the Livebook runtime.

See [build and release instructions](../MULTIPLATFORM.md).
