# Signing and publication

## Current state

Production publication is disabled in SOURCES/upstream.lock. No approved
public signing key is checked in, no production key fingerprint is
configured, and no RPM production GitHub Actions environment or secrets are
configured. The Pages API currently returns 404 for this repository, and
neither rpm.vitte-lang.org nor the GitHub Pages fallback has been verified
as a live package endpoint. Do not configure a package manager from the
repository templates.

The current publish workflow is a dry-run only. It has read-only Actions
and contents permissions, accepts no repository target or artifact name,
checks that the selected build is a successful main-branch push from this
repository, checks install-test evidence for Fedora 45 on x86_64 and aarch64,
and produces locally signed repository trees using an ephemeral key. It has no
Pages deployment permission and receives no production signing secrets.

## Future production configuration

An authorized maintainer must provision and independently verify:

- Public RPM signing key at keys/RPM-GPG-KEY-vitte.
- Matching full public fingerprint in SOURCES/upstream.lock.
- Public HTTPS repository base URL after hosting and DNS are verified.
- publication_enabled=true in a reviewed release change.
- A protected GitHub environment named rpm-production with the following
  secrets:
  - RPM_SIGNING_KEY
  - RPM_SIGNING_KEY_ID
  - RPM_SIGNING_PASSPHRASE
- Environment deployment branch restrictions and required reviewers.

Keep all private key material, passphrases, and credentials exclusively in
the approved secrets store. Never commit them, print them, place them in
workflow inputs, or expose them to pull-request jobs. Do not alter branch
protection or environment policy as part of local packaging work.

The key file checked into Git must contain only the public key. Verify its
full fingerprint out of band and require that it matches RPM_SIGNING_KEY_ID.

## Release checks

1. Build and install-test every advertised Fedora and architecture target
   from the exact trusted source commit.
2. Verify RPM and SRPM metadata, file ownership, permissions, architecture,
   license expression, and runtime dependencies.
3. Sign every binary RPM and SRPM and verify each with rpmkeys --checksig.
4. Generate repository metadata and sign every repomd.xml file.
5. Verify detached metadata signatures and test DNF/Zypper with
   gpgcheck=1 and repo_gpgcheck=1.
6. Publish only after the official public key and hosted HTTPS endpoint are
   verified and the final installation tests pass.

Never use --nogpgcheck, gpgcheck=0, or repo_gpgcheck=0.

## Hosting and retained content

Before enabling production, choose and verify one hosting service and
document its exact base URL. A publication must be cumulative across every
supported target; deploying one target must not remove paths for another.
The current dry-run creates both candidate target paths locally, and
deliberately does not deploy or claim to preserve a production Pages tree. A future deployment
must use a source that is actually maintained by the chosen hosting flow and
must verify the full site before replacing the live publication.
