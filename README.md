# rpm-vitte

RPM packaging and repository publication tooling for Vitte.

**Publication is disabled.** This repository has no verified public RPM
signing key, configured production signing environment, or verified public
repository endpoint. The checked-in repository configuration files are
disabled templates. Do not install packages from them.

## Upstream source

<!-- upstream-snapshot:start -->
Current upstream main snapshot: 2.1_01.2026 (RPM Version 2.1.01.2026, Release 1), pinned to 9c3ab876b095b710a59a7a247bed53c97434e56f. This is a candidate snapshot; the latest published upstream release is recorded separately below.
<!-- upstream-snapshot:end -->

The candidate is pinned by SOURCES/upstream.lock, including its source URL
and SHA-256. It uses the LLVM backend and requires LLVM 23.1.8 or newer.
The latest published upstream release remains
[1.0_12.2026_3](https://github.com/vitte-lang/vitte/releases/tag/1.0_12.2026_3),
which uses QBE. The local RPM candidate follows upstream main and is not
described as that released tag.

The RPM version replaces upstream underscores with dots. RPM Release is a
monotonic integer for successive snapshots of the same upstream version;
the Git commit is only the immutable source identifier. A version change
resets Release to 1 because RPM compares Version before Release.

## Candidate package

The `vitte` package installs `vittec`, the command-line driver, language
server, formatter, debugger client, runtime C sources, and compiler
documentation. The `vitte-devel` subpackage provides the C header and static
library. The upstream shared library has no versioned SONAME, so it is not
shipped as a runtime library until upstream defines that ABI. The candidate
has no QBE subpackage or QBE dependency.

Candidate build targets are Fedora 45 on x86_64 and aarch64.
These are intended targets, not release claims: each target must pass the
current build and install workflow before it can be called validated. Other
RPM distributions and architectures are not advertised as tested.

Core, IO, Math, and JSON modules are not included in this compiler package.
The installed smoke test uses a verified standalone Vitte program; it does
not claim Math module coverage.

## Build and tests

On Fedora 45, install the build tools:

    sudo dnf install -y gcc gcc-c++ make curl xz tar binutils rpm-build \
      rpm-sign rpmlint rpmdevtools python3 openssl gnupg2 createrepo_c llvm-devel

Run the local checks:

    make check
    make build
    sudo make test

make test must run as root inside a disposable Fedora container. It builds
the candidate RPM, generates a temporary signing key, verifies package and
repository signatures with both checks enabled, installs the package, runs
vitte --version, vitte doctor, vitte check, and a native compile/run smoke
test, then reinstalls and removes it. A system-wide flock prevents parallel
test runs from uninstalling each other's packages.

The build verifies the pinned archive checksum, LLVM minimum, package
metadata, and RPM ordering against the preceding Vitte package and the next
snapshot Release. Output directories may contain older artifacts without
affecting the current build's package-count checks.

For an offline rebuild, set `RPM_VITTE_SOURCE_ARCHIVE` to a local archive of
the pinned commit. The same locked SHA-256 check is required before extraction.

## Release configuration

SOURCES/upstream.lock is the configuration source for upstream identity,
immutable source pin, compiler and RPM versions, backend, LLVM minimum,
candidate targets, dependency names, public-key fingerprint, repository URL,
and publication enablement. Its current fingerprint and repository URL are
explicitly unconfigured, and publication_enabled=false.

See docs/release-config.md for field meanings, update rules, and the snapshot
workflow.

## Signing and publication

The publication workflow is a dry-run only. It accepts a successful trusted
build run from main, checks matching Fedora 45 install-test evidence for
x86_64 and aarch64, downloads the complete artifact set, signs local
repositories with a temporary test key, and does not deploy them.

Production publication requires an authorized maintainer to provision and
verify an official public key and protected secrets, verify a hosting
endpoint, obtain the necessary human approval, and explicitly enable
publication in the release configuration. See docs/signing.md. No secret or
private key belongs in Git.

The repository configuration files under repositories/ remain disabled and
are not usable installation instructions. Fedora's official repository
policy also needs a review of the upstream LicenseRef-VFPL-1.0 terms; this
project does not replace those terms or claim Fedora policy approval.

## License

The RPM preserves the upstream expression
GPL-3.0-only AND LicenseRef-VFPL-1.0 and ships the upstream license texts.
See LICENSE and COPYING.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [SECURITY.md](SECURITY.md).
