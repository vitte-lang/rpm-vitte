# RPM release configuration

The canonical candidate configuration is SOURCES/upstream.lock. It is
version-controlled, contains public metadata only, and keeps production
publication disabled.

| Field | Meaning |
|---|---|
| upstream_repository | Official Vitte Git repository |
| upstream_ref | Upstream branch used for snapshot synchronization |
| upstream_release_tag | Official release tag, or none for an unreleased snapshot |
| vitte_version | Version string from the pinned upstream tree |
| vitte_rpm_version | RPM Version, with underscores normalized to dots |
| vitte_rpm_release | Positive decimal RPM Release, incremented for each new commit that keeps the same upstream version |
| vitte_commit | Immutable upstream commit SHA |
| vitte_source_url | Codeload archive URL for exactly that commit |
| vitte_source_sha256 | SHA-256 of the downloaded archive |
| backend | Native backend used by this source snapshot |
| llvm_min_version | Minimum supported LLVM version for this candidate |
| supported_fedora | Fedora releases in the candidate CI matrix |
| supported_arch | Architectures in that matrix |
| build_requires | Human-readable build dependency summary; the spec remains authoritative |
| runtime_requires | Human-readable runtime dependency summary; RPM metadata remains authoritative |
| public_signing_key_fingerprint | Verified public signing key fingerprint, or unconfigured |
| public_repository_base_url | Verified HTTPS repository URL, or unconfigured |
| publication_enabled | Explicit production publication gate |

## Current candidate

<!-- upstream-snapshot:start -->
Candidate pin: 2.1_01.2026, RPM Version 2.1.01.2026, Release 1; upstream main commit 9c3ab876b095b710a59a7a247bed53c97434e56f; codeload SHA-256 28183f85e61b3fd691542b8e3d8b5f1daa194949140f698d773a9a7596376c95; LLVM 23.1.8 or newer.
<!-- upstream-snapshot:end -->

The latest published upstream GitHub release is 1.0_12.2026_3, published
2026-12-23. Its release notes identify QBE 1.3. It is distinct from this
unreleased main snapshot. The RPM candidate must not be labelled as a build
of that tag.

Fedora 45 on x86_64 and aarch64 is the candidate target. Fedora 44 is
excluded: its official `llvm-devel` package is LLVM 22.1.8, below this
compiler's LLVM 23.1.8 minimum. Fedora 45 currently provides LLVM 23.1.8.
See the [Fedora 44 package](https://packages.fedoraproject.org/pkgs/llvm/llvm-devel/fedora-44.html)
and the [Fedora LLVM version overview](https://packages.fedoraproject.org/pkgs/llvm/llvm/).
The target becomes a release claim only after the current candidate passes
each Fedora 45 build and install matrix job. Upstream modules such as Math are
not part of this RPM payload, so the package test does not claim their coverage.

## Version ordering

RPM compares Version first, then Release. The normalized compiler version
uses only numeric dot-separated components. If a new snapshot keeps the
same upstream version but changes the commit, the synchronization script
increments the numeric RPM Release. It never uses a Git hash as an ordering
field. When the upstream version changes, Release resets to 1 because the
new RPM Version determines ordering.

The script refuses malformed, duplicated, or missing lock fields, validates
the spec replacements before writing, stages all three generated files, and
restores their previous contents if replacement fails. Upstream network
requests have connection, total-duration, speed, and retry bounds. The
scheduled sync workflow is serialized to keep competing updates from
overwriting one another.

## Updating the pin

Run:

    make sync-version

The command resolves upstream main using the GitHub API, reads VERSION at
that commit, downloads the commit archive, calculates SHA-256, and updates
the lock, spec, and generated README snapshot block together. Review the
result and run the complete build and install matrix before merging a sync
change. A branch commit is a snapshot, not an official release.

To package a tagged upstream release instead, record its tag and immutable
tag commit explicitly, verify the release notes and backend at that commit,
and regenerate the archive checksum. Do not copy a checksum from another
archive format or fabricate an official release tag.

## Publication fields

The signing fingerprint and repository URL are currently unconfigured, and
publication_enabled is false. No production key, passphrase, token, or
credential is stored here. Production requires the protected GitHub
environment to hold RPM_SIGNING_KEY, RPM_SIGNING_KEY_ID, and
RPM_SIGNING_PASSPHRASE, plus an independently verified public key and
hosting endpoint. Provisioning those secrets, changing repository
protection, or publishing is a separate authorized operation.
