# Signing and publication

No signing key is currently configured. This page describes required
provisioning; it does not claim the repository is signed or live.

## Required protected secrets

Configure these only in the GitHub Actions environment that is allowed to
publish releases:

- `RPM_SIGNING_KEY`: ASCII-armored private key, never committed or printed.
- `RPM_SIGNING_KEY_ID`: full signing-key fingerprint.
- `RPM_SIGNING_PASSPHRASE`: passphrase for the signing key.

The key must be generated and approved by an authorized Vitte maintainer.
Add only its public half as `keys/RPM-GPG-KEY-vitte`; verify the fingerprint
out-of-band before publishing the public key. Do not paste private material
into chat, issues, workflow files, or logs.

## Release checks

1. Run the clean build and install matrix.
2. Sign every binary RPM and SRPM, then verify each with `rpmkeys --checksig`.
3. Generate repository metadata with `createrepo_c`.
4. Sign each `repodata/repomd.xml` and verify the detached signature.
5. Test the final `.repo` configuration with package and metadata checks
   enabled; never use `--nogpgcheck`, `gpgcheck=0`, or
   `repo_gpgcheck=0`.
6. Publish only after the public key, HTTPS endpoint, checksums, and
   clean-install tests all verify.

## Hosting

The intended fallback is GitHub Pages at
`https://vitte-lang.github.io/rpm-vitte/`. The custom domain
`rpm.vitte-lang.org` requires DNS and HTTPS configuration by the domain
maintainer; it is not assumed to exist. The repository's publish workflow
must fail closed while the public key or protected signing secrets are
missing.
