# Native runtime bundles

Mix checks the checksum, target, C header, and required native files before
installing `clingo-5.8.3-<target>.tar.gz`. A complete archive contains the
patched library, NIF, CLI driver, header, and licenses.

The tracked 5.8.2 archives belong to the previous runtime. Build 5.8.3 from
source or select a matching bundle. See [MULTIPLATFORM.md](../MULTIPLATFORM.md)
for platform status, build/test commands, and overrides.
