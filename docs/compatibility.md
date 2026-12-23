# Distribution and architecture compatibility

This is a candidate test matrix, not a list of certified installations.
Lifecycle data was checked on 2026-12-23. Package compatibility remains
unverified until each row passes build, clean install, `vitte doctor`,
compile/run, upgrade/reinstall, removal, and signature checks.

| Family | Maintained versions to test | Architectures | Current package status |
|---|---|---|---|
| Fedora | 45, 44 | x86_64, aarch64 | Fedora 45 aarch64 local end-to-end install test passed; no other target validated |
| RHEL | 10.3, 9.9 | x86_64, aarch64 | Not tested; subscription-backed image required |
| Rocky Linux | 10.3, 9.9 | x86_64, aarch64 | Candidate; no Vitte RPM install test yet |
| AlmaLinux | 10.3, 9.7 | x86_64, aarch64 | Candidate; no Vitte RPM install test yet |
| CentOS Stream | 10, 9 | x86_64, aarch64 | Candidate; Stream 9 lifecycle ends 2027-05-31 |
| Oracle Linux | 10, 9 | x86_64, aarch64 | Not tested; image/repository access must be verified |
| openSUSE Leap | 16.0 | x86_64, aarch64 | Candidate; no Vitte RPM install test yet |
| openSUSE Tumbleweed | Rolling | x86_64, aarch64 | Candidate; rolling updates require regular CI |
| SUSE Linux Enterprise | 16.0, 15 SP7 | x86_64, aarch64 | Not tested; service-pack image and repository access must be verified |

Current product sources map Linux `x86_64` to QBE `amd64_sysv`,
`aarch64` to QBE `arm64`, and `riscv64` to QBE `rv64`. A backend mapping is
not proof that the Vitte compiler, runtime, RPM, or installation is supported.
RISC-V is intentionally excluded from package claims until a native Vitte RPM
is installed and tested on riscv64.

## Lifecycle references

- [Fedora release lifecycle](https://docs.fedoraproject.org/en-US/releases/lifecycle/)
- [Rocky Linux release schedule](https://docs.rockylinux.org/10/releases/)
- [AlmaLinux release notes](https://wiki.almalinux.org/release-notes/)
- [Red Hat product life cycles](https://access.redhat.com/product-life-cycles)
- [CentOS Stream](https://www.centos.org/centos-stream/)
- [openSUSE Leap 16.0 release notes](https://doc.opensuse.org/release-notes/x86_64/openSUSE/Leap/16.0/html/release-notes-leap-160/)
- [SUSE Linux 15 package lifecycle](https://documentation.suse.com/smart/systems-management/html/SLES-sle15-packages-lifecycle/)

Lifecycle status and image tags can change. Refresh this table and the CI
matrix before every stable package publication. Fedora's official package
repository additionally requires approval of the project-specific
`LicenseRef-VFPL-1.0`; successful RPM builds alone do not provide that
approval.
