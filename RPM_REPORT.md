# RPM Vitte release readiness

## Candidate

- Pull request: <https://github.com/vitte-lang/rpm-vitte/pull/1>
- Upstream candidate: `2.1_01.2026`, RPM `2.1.01.2026-1`
- Upstream commit: `9c3ab876b095b710a59a7a247bed53c97434e56f`
- Source SHA-256: `28183f85e61b3fd691542b8e3d8b5f1daa194949140f698d773a9a7596376c95`
- Backend: LLVM, minimum `23.1.8`
- Candidate target matrix: Fedora 45 x86_64 and aarch64
- Production publication: disabled
- PR implementation head: `2a5e527149f03a615fbce5a7f7d33e8912035d07`

The latest published upstream release remains `1.0_12.2026_3`, which uses
QBE 1.3. The candidate packages the pinned, unreleased LLVM-backed main
snapshot. The RPM provides `vitte` and `vitte-devel`; it does not ship an
unversioned shared library ABI or a QBE package.

## Validation evidence

Verified locally on Fedora 45 aarch64 using the checksum-verified source
archive:

- `make check` passed locally: shell syntax, ShellCheck, actionlint, and
  release configuration checks.
- `rpmbuild -ba` completed and produced the main, devel, debuginfo,
  debugsource, and source RPMs. RPM version ordering checks passed.
- `rpmlint` reported zero errors and 15 warnings. Warnings include the
  unresolved `LicenseRef-VFPL-1.0` Fedora policy status and missing man pages.
- A temporary signing key signed the RPMs and binary/source repository
  metadata. RPM package signatures and detached `repomd.xml` signatures
  verified with signature checks enabled.
- DNF installed `vitte` and `vitte-devel` from the local signed repository.
  `vitte --version`, `vitte --help`, `vitte doctor`, and `vitte check` passed;
  a native Vitte program compiled and ran successfully. Package scaffold
  validation, reinstall, and removal passed.
- This exercised reinstall of the candidate, not an upgrade from a previous
  published RPM. No prior public Vitte RPM is available for that test.

Current-head GitHub Actions passed both Fedora 45 architectures for RPM build
and install testing: [build run 53113444739](https://github.com/vitte-lang/rpm-vitte/actions/runs/53113444739)
and [install run 53113444700](https://github.com/vitte-lang/rpm-vitte/actions/runs/53113444700).
The earlier PR runs package the QBE backend and do not validate this LLVM
candidate. Fedora 44 is excluded:
its official `llvm-devel` package is LLVM 22.1.8, below this candidate's
minimum; Fedora 45 provides LLVM 23.1.8. No Fedora 44 compatibility claim is
made.

Core, IO, Math, and JSON modules are not included in this compiler RPM. The
smoke tests do not claim those modules are covered.

## Merge blockers

PR #1 is open and mergeable at the Git level, but GitHub reports `BLOCKED` and
`REVIEW_REQUIRED`. Protected `main` requires a human
approval and approval of the latest push. Its required checks still include
`fedora-44 / x86_64` and `fedora-44 / aarch64`, in addition to the Fedora 45
build and install checks. Those Fedora 44 jobs cannot honestly validate this
candidate with the official LLVM package, so a repository administrator must
update the required-check configuration. No protection or review setting was
changed and no check was fabricated.

The Sourcery check on this push was skipped, so it supplied no new review.

## Publication blockers

- No verified public RPM signing-key fingerprint is configured.
- No protected production signing environment or secrets are configured.
- No live package hosting endpoint has been verified; GitHub Pages was not
  configured as a package endpoint.
- Fedora policy review of `LicenseRef-VFPL-1.0` remains unresolved.

The publication workflow is a dry-run only. Repository templates remain
disabled and retain `gpgcheck=1` and `repo_gpgcheck=1`. No package or
repository was published.

## Reproduction

```sh
make check
RPM_VITTE_SOURCE_ARCHIVE=/path/to/the/verified-commit-archive.tar.gz \
  sudo -E bash scripts/test.sh
```

Run the integration command as root inside a clean Fedora 45 container with
LLVM 23.1.8 or newer and the dependencies listed in `README.md` installed.
