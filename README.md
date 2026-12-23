# rpm-vitte

Official RPM packaging work for the Vitte programming language.

**Repository status: packaging is under development. No signed RPM repository
is currently published. Do not configure DNF or Zypper from the files here
until a signed release and public signing key are announced.**

## Upstream and version source

The package source is pinned to the upstream Vitte commit in
[`SOURCES/upstream.lock`](SOURCES/upstream.lock). The current snapshot is
`1.0_12.2026_3`, normalized to RPM version `1.0.12.2026.3`, from upstream
commit `36a0470df426c839be6ea84b3c3306a521e30b48`. The archive checksum is
recorded in the lock file and verified before `rpmbuild`.

The latest GitHub release visible during repository initialization was the
prerelease `Experimental_Version`; `1.0_12.2026_3` is the current `main`
source version, not a published stable release. The RPM release is therefore
marked as a development snapshot. The upstream version remains available as
`/usr/lib64/vitte/VERSION` (or the platform's RPM library directory).

## Contents and dependencies

The `vitte` RPM contains `vittec`, the `vitte` command, Python CLI helpers,
runtime C sources, version metadata, license texts, and CLI/package-manager
documentation. It does not bundle Core, IO, Math, JSON, Vittesh, Shoebill
Editor, VFD-E, or the VS Code extension. The upstream-pinned public keys
needed to verify signed Vitte packages are included with the package-manager
helper.

QBE 1.3 is built from its upstream source archive and packaged separately as
`vitte-qbe`; this avoids overwriting or conflicting with a distribution's
`/usr/bin/qbe`. The `vitte` wrapper selects the separate backend package.
Building Vitte programs also requires GCC, binutils, OpenSSL, and Python 3.10
or later.

## Candidate platform matrix

Candidate distribution versions and evidence are tracked in
[`docs/compatibility.md`](docs/compatibility.md). Only x86_64 and aarch64 are
currently included as build targets. RISC-V is intentionally not declared
supported: QBE has an `rv64` backend, but this repository has not validated a
Vitte RPM install-and-run flow on riscv64.

The end-to-end local container test passed on Fedora 45 aarch64: Vitte and
QBE built, the RPM and repository metadata were signed with an ephemeral test
key, DNF installed from the signature-checked local repository, `vitte doctor`
passed, a program compiled and ran, and reinstall/removal succeeded. This
does not validate the official release key or certify other distributions or
architectures.

## Installation

There are no installable packages, public repository metadata, or approved
public signing key yet. The repository configuration files are templates for
the eventual HTTPS repository and have `gpgcheck=1` and
`repo_gpgcheck=1`; they are not a working install source until a signed
publication exists.

Do not use `--nogpgcheck`, `gpgcheck=0`, or `repo_gpgcheck=0`. The intended
post-publication commands will be:

```sh
sudo dnf install vitte
vitte --version
vittec --version
vitte doctor
```

For openSUSE/SUSE:

```sh
sudo zypper install vitte
vitte --version
vittec --version
vitte doctor
```

The exact repository configuration and public key URL will be published only
after DNS/HTTPS, repository signatures, and installation tests are verified.

## Build and test locally

Run inside a disposable Fedora 45 container as root with these tools:

```sh
dnf install -y gcc make curl xz tar binutils rpm-build rpm-sign rpmlint \
  python3 openssl gnupg2 createrepo_c
```

```sh
bash scripts/build.sh --output "$PWD/dist/rpms"
sudo bash scripts/test.sh
```

The build downloads only the commit-pinned Vitte source and the pinned QBE
1.3 archive, checks both SHA-256 digests, builds the two RPMs, runs the
compiler smoke check, and runs `rpmlint`. The integration test signs with an
ephemeral test key, generates signed binary/source repository metadata,
installs from that local repository with DNF signature checks enabled, checks
`vitte doctor`, compiles and runs a small program, exercises the package
initializer, reinstalls, and removes the packages. It does not validate the
official release key or a public repository.

## Repository publication

The planned static repository endpoint is the GitHub Pages fallback
`https://vitte-lang.github.io/rpm-vitte/`. The preferred custom domain
`https://rpm.vitte-lang.org` is not configured or verified. Publishing is
blocked until an authorized maintainer provisions the public key in
`keys/RPM-GPG-KEY-vitte` and the protected GitHub Actions secrets documented
in [`docs/signing.md`](docs/signing.md). No private key belongs in Git.

## License

The Vitte source package carries the upstream `COPYING`, `LICENSE`, and
runtime license notices. The compiler source documents GPL-3.0-only with
supplemental Vitte Foundation terms; the RPM's `LicenseRef-VFPL-1.0` still
requires Fedora license-policy review before Fedora's official repositories
can accept the package. This independent repository does not imply Fedora,
Red Hat, SUSE, or upstream distribution endorsement.

## Contributions

See [`CONTRIBUTING.md`](CONTRIBUTING.md) and [`SECURITY.md`](SECURITY.md).
Only distributions and architectures with successful clean install, compile,
run, upgrade, removal, and signature checks may be called validated.
