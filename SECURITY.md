# Security policy

## Reporting

Report security issues privately to the Vitte maintainers through the
organization's GitHub security advisories. Do not include signing keys,
tokens, or other credentials in an issue or pull request.

## Package and repository guarantees

- Source archives are pinned by commit/version and checked against SHA-256
  values in `SOURCES/upstream.lock`.
- The compiler and its LLVM backend are built from the checksum-verified
  upstream source archive; no compiler or backend executable is downloaded at
  install time.
- Published RPMs and `repomd.xml` must be signed. Repository files must keep
  both package and metadata verification enabled.
- Signing material is accepted only through protected Actions secrets. It
  must never be committed, logged, or stored in release artifacts.
- A release is blocked if a signature is absent or invalid, a source digest
  changes unexpectedly, or an installation test fails.

The repository is not currently publishing packages. Do not treat its
configuration templates as an active trusted package source.
