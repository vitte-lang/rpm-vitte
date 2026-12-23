# RPM repository implementation report

**Status:** packaging and Fedora CI validation are in place, but no packages or
signed metadata have been published. The initial pull request remains a draft.

## Repository

- Public repository: <https://github.com/vitte-lang/rpm-vitte>
- GitHub Pages fallback planned: <https://vitte-lang.github.io/rpm-vitte/>
- Custom domain `rpm.vitte-lang.org`: not configured or verified.
- Initial packaging commit: `2f3a16d`
- CI dependency fix: `f513296`
- Draft pull request: <https://github.com/vitte-lang/rpm-vitte/pull/1>
- The PR has not been merged. Branch protection requires successful CI and
  review; no approval or merge has been recorded.

## Source inputs

- Current upstream `main` version: `1.0_12.2026_3`.
- Pinned upstream commit: `36a0470df426c839be6ea84b3c3306a521e30b48`.
- Vitte source archive SHA-256:
  `4c3e68a19a55c15f400be25b0e593d539bdf607df27746db7da9e54658b1c248`.
- QBE version: `1.3`.
- QBE source archive SHA-256:
  `d587905d620dc5e1d2bfa7c2cc642b9b837aa89a3188c6e37b53d756cf66e320`.
- Latest GitHub release at inspection was the prerelease
  `Experimental_Version`; this RPM snapshot is not represented as a stable
  upstream release.

## Tests and limitations

- The Vitte and QBE source archive SHA-256 values matched the pinned lock.
- Built the `vitte` and `vitte-qbe` binary RPMs and one SRPM on Fedora 45
  aarch64. RPM version: `1.0.12.2026.3`; upstream version:
  `1.0_12.2026_3`.
- `rpmlint`: 0 errors, 14 warnings. Warnings include the custom VFPL license
  identifier, missing manual pages, runtime C source files, and minimal QBE
  documentation; Fedora license acceptance remains unresolved.
- End-to-end test passed in a disposable Fedora 45 aarch64 container. It
  built the packages, generated an ephemeral test GPG key, signed packages
  and binary/source repository metadata, verified hashes/signatures,
  installed via DNF from a local repository with `gpgcheck=1` and
  `repo_gpgcheck=1`, ran `vitte doctor`, compiled and ran a program, validated
  a package scaffold, reinstalled the package, and removed both packages.
- The ephemeral test key is not an official release key. No public packages
  have been published and no external DNF/Zypper install was performed.
- GitHub Actions RPM build matrix passed on Fedora 44 and Fedora 45 for
  x86_64 and aarch64:
  <https://github.com/vitte-lang/rpm-vitte/actions/runs/51406494030>.
- GitHub Actions install tests passed on Fedora 45 for x86_64 and aarch64.
  The first attempt failed because the test image did not install the
  `openssl` runtime dependency; the workflow now installs it before exercising
  the RPMs:
  <https://github.com/vitte-lang/rpm-vitte/actions/runs/51406493952>.
- `make check` passed after the workflow fix (shell syntax, ShellCheck, and
  actionlint). CI reports Node.js 20 deprecation warnings for pinned
  `actions/checkout@v4` and `actions/upload-artifact@v4`; these were warnings,
  not failed checks.
- No EL, SUSE, RHEL, Rocky, AlmaLinux, Oracle Linux, or CentOS Stream package
  installation test has passed. Only Fedora 45 x86_64 and aarch64
  have passed the CI install test; Fedora 44 x86_64 and aarch64 have passed
  the build/lint workflow only. No distribution or architecture beyond these
  listed checks is validated.
- `rpm.vitte-lang.org` DNS/HTTPS, public key distribution, public repository
  metadata, and public downloads remain unverified.
- RISC-V remains excluded because no Vitte RPM install-and-run test has been
  performed.
- The upstream license is GPL-3.0-only with supplemental
  `LicenseRef-VFPL-1.0` terms. Fedora's allowed-license policy needs review
  before submission to Fedora's official package repository.

## Release blocker

An authorized maintainer must provision and verify the public signing key,
configure protected signing secrets, and approve hosting/DNS before the
repository can be published as an installable source. No private key or
authentication token has been written to this repository.
