# Distribution and architecture compatibility

The candidate release matrix is Fedora 45 on x86_64 and aarch64. The table
records the current evidence and does not infer install support from a
successful package build.

| Distribution | Architecture | RPM build | Install and native smoke test | Status |
|---|---|---|---|---|
| Fedora 45 | x86_64 | Pending current candidate CI | Pending current candidate CI | Candidate |
| Fedora 45 | aarch64 | Pass (local) | Pass (local) | Candidate; current-head CI pending |

Fedora 44 is not a candidate target because its official `llvm-devel` package
is LLVM 22.1.8, below the compiler's LLVM 23.1.8 minimum. Fedora 45 currently
provides LLVM 23.1.8. See the [Fedora 44 package](https://packages.fedoraproject.org/pkgs/llvm/llvm-devel/fedora-44.html)
and the [Fedora LLVM version overview](https://packages.fedoraproject.org/pkgs/llvm/llvm/).

The previous pull request head 113b9e0c7c721b969243a4472dc73dbbaa957f1e
passed RPM builds for all four rows. Its installation workflow covered only
Fedora 45 x86_64 and aarch64 and packaged the older QBE backend. Those runs
are not evidence for the current LLVM candidate.

The candidate compiler requires LLVM 23.1.8 or newer. Current-head CI must
still demonstrate both architectures after this change is pushed. The spec
requires llvm-devel at build time and llvm-libs at runtime. No
compatibility claim is made for RHEL, Rocky Linux, AlmaLinux, CentOS Stream,
Oracle Linux, openSUSE, SUSE, or other RPM distributions.

## Licensing

The package metadata preserves the upstream expression
GPL-3.0-only AND LicenseRef-VFPL-1.0 and ships both upstream license texts
plus the runtime license. This repository has not received a Fedora policy
determination for LicenseRef-VFPL-1.0. Official Fedora packaging remains
blocked on that review.

## Lifecycle references

- [Fedora release lifecycle](https://docs.fedoraproject.org/en-US/releases/lifecycle/)
- [RPM version comparison](https://rpm.org/docs/6.0.x/man/rpm-version.7)

Refresh distro lifecycle and available LLVM versions before adding a target.
An architecture mapping in LLVM alone is not evidence that Vitte, its
runtime, the RPM, and the installation flow work there.
