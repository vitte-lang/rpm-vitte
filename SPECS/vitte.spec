%global upstream_version 1.0_12.2026_3
%global upstream_commit 36a0470df426c839be6ea84b3c3306a521e30b48
%global qbe_version 1.3

Name:           vitte
Version:        1.0.12.2026.3
Release:        0.1.git36a0470%{?dist}
Summary:        Native compiler and command-line tools for Vitte
License:        GPL-3.0-only AND LicenseRef-VFPL-1.0
URL:            https://vitte-lang.org/
Source0:        https://codeload.github.com/vitte-lang/vitte/tar.gz/%{upstream_commit}
Source1:        https://c9x.me/compile/release/qbe-%{qbe_version}.tar.xz
BuildRequires:  gcc
BuildRequires:  make
BuildRequires:  python3 >= 3.10
Requires:       binutils
Requires:       gcc
Requires:       python3 >= 3.10
Requires:       openssl
Requires:       vitte-qbe = %{version}-%{release}

%description
Vitte is a statically typed programming language with a native compiler.
This package provides the compiler executable, POSIX command-line driver, and
hosted runtime sources required to compile Vitte programs. Core, IO, Math,
and JSON modules are distributed separately and are not bundled here.

The upstream version is %{upstream_version}. Source commit:
%{upstream_commit}
The original version is retained in the installed VERSION file; the RPM
version replaces upstream underscores with dots.

%package qbe
Summary:        Pinned QBE backend used by Vitte
License:        MIT

%description qbe
QBE 1.3 compiler backend built from its upstream source archive and installed
separately from the Vitte compiler package. It does not replace a system QBE
binary and is selected by the packaged vitte wrapper.

%prep
%autosetup -n vitte-%{upstream_commit} -a 1

%build
%make_build -C qbe-%{qbe_version} CC="%{__cc}" CFLAGS="%{build_cflags}" LDFLAGS="%{build_ldflags}"
%make_build CC="%{__cc}" ARCH="%{_target_cpu}" VERSION="%{upstream_version}" \
    CFLAGS="%{build_cflags} -std=c11 -D_XOPEN_SOURCE=700 -Iinclude -Wall -Wextra -Werror -pedantic -Wno-unused-parameter" \
    LDFLAGS="%{build_ldflags}" .bin/vittec .bin/vitte

%check
set -eu
case "$(uname -m)" in
    x86_64) qbe_target=amd64_sysv ;;
    aarch64|arm64) qbe_target=arm64 ;;
    *) echo "Unsupported RPM build architecture: $(uname -m)" >&2; exit 1 ;;
esac
printf 'export function w $main() {\n@start\n\tret 0\n}\n' > .rpm-qbe-smoke.ssa
qbe-%{qbe_version}/qbe -t "$qbe_target" -o .rpm-qbe-smoke.s .rpm-qbe-smoke.ssa
test -s .rpm-qbe-smoke.s
cat > .rpm-vitte-smoke.vit <<'EOF'
proc main()
    println("vitte-rpm-smoke",)
EOF
output=$(VITTE_ROOT="$PWD" VITTE_QBE="$PWD/qbe-%{qbe_version}/qbe" \
    VITTEC="$PWD/.bin/vittec" ./.bin/vitte run "$PWD/.rpm-vitte-smoke.vit")
test "$output" = "vitte-rpm-smoke"

%install
install -D -m 0755 .bin/vittec "%{buildroot}%{_bindir}/vittec"
install -D -m 0755 scripts/vitte "%{buildroot}%{_libexecdir}/vitte/vitte"
install -D -m 0755 scripts/vitte_cli.py "%{buildroot}%{_libexecdir}/vitte/vitte_cli.py"
install -D -m 0755 scripts/vitte_packages.py "%{buildroot}%{_libexecdir}/vitte/vitte_packages.py"
install -d "%{buildroot}%{_libexecdir}/vitte/package-keys"
for key in scripts/package-keys/*.pem; do
    test -f "$key" || continue
    install -m 0644 "$key" "%{buildroot}%{_libexecdir}/vitte/package-keys/"
done
install -D -m 0644 VERSION "%{buildroot}%{_libdir}/vitte/VERSION"
install -D -m 0644 rt/vitte.c "%{buildroot}%{_libdir}/vitte/vitte.c"
install -D -m 0644 rt/vitte_io.c "%{buildroot}%{_libdir}/vitte/vitte_io.c"
install -D -m 0644 rt/vitte.h "%{buildroot}%{_libdir}/vitte/vitte.h"
install -d "%{buildroot}%{_libdir}/vitte/package"
install -D -m 0644 LICENSE "%{buildroot}%{_licensedir}/vitte/LICENSE"
install -D -m 0644 COPYING "%{buildroot}%{_licensedir}/vitte/COPYING"
install -D -m 0644 rt/COPYING "%{buildroot}%{_licensedir}/vitte/runtime-COPYING"
install -D -m 0644 CLI_SYSTEM.md "%{buildroot}%{_docdir}/vitte/CLI_SYSTEM.md"
install -D -m 0644 PACKAGE_MANAGER.md "%{buildroot}%{_docdir}/vitte/PACKAGE_MANAGER.md"
install -d "%{buildroot}%{_bindir}"
cat > "%{buildroot}%{_bindir}/vitte" <<'EOF'
#!/bin/sh
VITTE_ROOT=${VITTE_ROOT:-%{_libdir}/vitte}
VITTE_QBE=${VITTE_QBE:-%{_libexecdir}/vitte/qbe}
VITTEC=${VITTEC:-%{_bindir}/vittec}
export VITTE_ROOT VITTE_QBE VITTEC
exec %{_libexecdir}/vitte/vitte "$@"
EOF
chmod 0755 "%{buildroot}%{_bindir}/vitte"
install -D -m 0755 qbe-%{qbe_version}/qbe "%{buildroot}%{_libexecdir}/vitte/qbe"
install -D -m 0644 qbe-%{qbe_version}/LICENSE "%{buildroot}%{_licensedir}/vitte-qbe/LICENSE"

%files
%{_bindir}/vitte
%{_bindir}/vittec
%{_libexecdir}/vitte/vitte
%{_libexecdir}/vitte/vitte_cli.py
%{_libexecdir}/vitte/vitte_packages.py
%{_libexecdir}/vitte/package-keys/*.pem
%{_libdir}/vitte/VERSION
%{_libdir}/vitte/vitte.c
%{_libdir}/vitte/vitte_io.c
%{_libdir}/vitte/vitte.h
%dir %{_libdir}/vitte/package
%license %{_licensedir}/vitte/LICENSE
%license %{_licensedir}/vitte/COPYING
%license %{_licensedir}/vitte/runtime-COPYING
%doc %{_docdir}/vitte/CLI_SYSTEM.md
%doc %{_docdir}/vitte/PACKAGE_MANAGER.md

%files qbe
%{_libexecdir}/vitte/qbe
%license %{_licensedir}/vitte-qbe/LICENSE

%changelog
* Wed Dec 23 2026 Vitte RPM maintainers <rpm@vitte-lang.org> - 1.0.12.2026.3-0.1.git36a0470
- Add initial RPM packaging for the current upstream source snapshot.
- Build QBE 1.3 as a separate package from its SHA-256-pinned source archive.
