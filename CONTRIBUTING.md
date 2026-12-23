# Contributing

## Before proposing a change

1. Keep Vitte source version, normalized RPM version, commit, and archive
   digest synchronized in `SOURCES/upstream.lock` and `SPECS/vitte.spec`.
2. Never claim a distribution or architecture is supported based only on
   QBE target names or a successful package build.
3. Keep Core, IO, Math, JSON, editor sources, and the VS Code extension out of
   the compiler RPM.
4. Do not add signing keys, credentials, downloaded RPMs, or source archives
   to Git.

## Validation

Run `bash scripts/build.sh` and `sudo bash scripts/test.sh` in a clean,
disposable RPM container. CI results for the exact distribution and
architecture are required before updating the compatibility matrix.

Changes to signing or publication require review from an authorized release
maintainer. Do not lower GPG verification settings to make a test pass.

## Pull requests

Include the distribution image, architecture, build logs, `rpmlint` result,
package inventory, installation test result, compiler output, and removal
result. Mark unsupported or blocked tests explicitly.
