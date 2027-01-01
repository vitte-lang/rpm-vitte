%global upstream_version 2.1_01.2026
%global upstream_commit 9c3ab876b095b710a59a7a247bed53c97434e56f
%global upstream_rpm_release 1
%global llvm_min_version 23.1.8

Name:           vitte
Version:        2.1.01.2026
Release:        %{upstream_rpm_release}%{?dist}
Summary:        Compiler and development tools
License:        GPL-3.0-only AND LicenseRef-VFPL-1.0
URL:            https://vitte-lang.org/
Source0:        https://codeload.github.com/vitte-lang/vitte/tar.gz/%{upstream_commit}
BuildRequires:  gcc
BuildRequires:  gcc-c++
BuildRequires:  make
BuildRequires:  python3 >= 3.10
BuildRequires:  llvm-devel >= %{llvm_min_version}
Requires:       binutils
Requires:       gcc
Requires:       python3 >= 3.10
Requires:       openssl
Requires:       llvm-libs%{?_isa} >= %{llvm_min_version}
Obsoletes:      vitte-qbe < %{version}-%{release}

%description
Vitte is a statically typed programming language with a native LLVM backend.
This package provides the compiler, command-line tools, language server, code
formatting tool, debugger client, hosted runtime sources, and documentation.
The upstream snapshot version is %{upstream_version}. This is an unpublished
main branch snapshot from commit %{upstream_commit}.

%package devel
Summary:        C headers and static library
Requires:       vitte%{?_isa} = %{version}-%{release}

%description devel
This package contains headers and the static C library for programs that embed
the compiler. The upstream shared library has no versioned SONAME and is not
included, so this package does not claim a stable shared-library ABI.

%prep
%autosetup -n vitte-%{upstream_commit}

%build
rm -rf .bin .cache
%make_build CC="%{__cc}" CXX="%{__cxx}" \
    CFLAGS="%{build_cflags} -std=c11 -D_XOPEN_SOURCE=700 -Iinclude -Wall -Wextra -Werror -pedantic" \
    LDFLAGS="%{build_ldflags}" LLVM_CONFIG=llvm-config \
    LLVM_MIN_VERSION="%{llvm_min_version}" LLVM_LINK_MODE=shared all

%check
set -eu
python3 - "%{llvm_min_version}" "$(llvm-config --version)" <<'PY'
import sys
if tuple(map(int, sys.argv[2].split("."))) < tuple(map(int, sys.argv[1].split("."))):
    raise SystemExit("installed LLVM is older than the RPM requirement")
PY
./.bin/vittec -v | grep -F "%{upstream_version}"
test -n "$(ar t .bin/libvitte.a)"
cat > .rpm-vitte-smoke.vit <<'EOF'
proc main()
    println("vitte-rpm-smoke",)
EOF
VITTE_ROOT="$PWD" VITTEC="$PWD/.bin/vittec" ./.bin/vitte check .rpm-vitte-smoke.vit
test "$(VITTE_ROOT="$PWD" VITTEC="$PWD/.bin/vittec" ./.bin/vitte run .rpm-vitte-smoke.vit)" = "vitte-rpm-smoke"

%install
%make_install PREFIX="%{_prefix}" BINDIR="%{_bindir}" \
    CC="%{__cc}" CXX="%{__cxx}" \
    CFLAGS="%{build_cflags} -std=c11 -D_XOPEN_SOURCE=700 -Iinclude -Wall -Wextra -Werror -pedantic" \
    LDFLAGS="%{build_ldflags}" \
    LLVM_CONFIG=llvm-config LLVM_MIN_VERSION="%{llvm_min_version}" LLVM_LINK_MODE=shared

# Keep architecture-dependent libraries and the hosted runtime under libdir.
install -d "%{buildroot}%{_libdir}/vitte/package" "%{buildroot}%{_libexecdir}/vitte"
install -D -m 0644 LICENSE "%{buildroot}%{_licensedir}/vitte/LICENSE"
install -D -m 0644 COPYING "%{buildroot}%{_licensedir}/vitte/COPYING"
install -D -m 0644 rt/COPYING "%{buildroot}%{_licensedir}/vitte/runtime-COPYING"
mv "%{buildroot}%{_prefix}/lib/libvitte.a" "%{buildroot}%{_libdir}/libvitte.a"
# Do not publish the unversioned shared object as a runtime ABI.
rm -f "%{buildroot}%{_prefix}/lib/libvitte.so"
mv "%{buildroot}%{_prefix}/lib/vitte/VERSION" "%{buildroot}%{_libdir}/vitte/VERSION"
mv "%{buildroot}%{_prefix}/lib/vitte/vitte.c" "%{buildroot}%{_libdir}/vitte/vitte.c"
mv "%{buildroot}%{_prefix}/lib/vitte/vitte_io.c" "%{buildroot}%{_libdir}/vitte/vitte_io.c"
mv "%{buildroot}%{_prefix}/lib/vitte/vitte.h" "%{buildroot}%{_libdir}/vitte/vitte.h"
mv "%{buildroot}%{_prefix}/lib/vitte/cli/vitte_cli.py" "%{buildroot}%{_libexecdir}/vitte/vitte_cli.py"
mv "%{buildroot}%{_prefix}/lib/vitte/cli/vitte_packages.py" "%{buildroot}%{_libexecdir}/vitte/vitte_packages.py"
chmod 0755 "%{buildroot}%{_libexecdir}/vitte/vitte_cli.py" \
    "%{buildroot}%{_libexecdir}/vitte/vitte_packages.py"
if [ -d "%{buildroot}%{_prefix}/lib/vitte/cli/package-keys" ]; then
    mv "%{buildroot}%{_prefix}/lib/vitte/cli/package-keys" "%{buildroot}%{_libexecdir}/vitte/package-keys"
fi
rm -rf "%{buildroot}%{_prefix}/lib/vitte"
rm -rf "%{buildroot}%{_datadir}/vitte"
rm -rf "%{buildroot}%{_docdir}/vitte/lsp" \
    "%{buildroot}%{_docdir}/vitte/formatter" \
    "%{buildroot}%{_docdir}/vitte/debugger"
mv "%{buildroot}%{_bindir}/vitte" "%{buildroot}%{_libexecdir}/vitte/vitte"
cat > "%{buildroot}%{_bindir}/vitte" <<'EOF'
#!/bin/sh
VITTE_ROOT=${VITTE_ROOT:-%{_libdir}/vitte}
VITTEC=${VITTEC:-%{_bindir}/vittec}
export VITTE_ROOT VITTEC
exec %{_libexecdir}/vitte/vitte "$@"
EOF
chmod 0755 "%{buildroot}%{_bindir}/vitte"

%files
%{_bindir}/vitte
%{_bindir}/vittec
%{_bindir}/vitte-lsp
%{_bindir}/vitte-fmt
%{_bindir}/vitte-dbg
%{_libexecdir}/vitte/vitte
%{_libexecdir}/vitte/vitte_cli.py
%{_libexecdir}/vitte/vitte_packages.py
%{_libexecdir}/vitte/package-keys/*.pem
%{_libdir}/vitte/VERSION
%{_libdir}/vitte/vitte.c
%{_libdir}/vitte/vitte_io.c
%{_libdir}/vitte/vitte.h
%dir %{_libdir}/vitte/package
%doc %{_docdir}/vitte/STDLIB.md
%doc %{_docdir}/vitte/CLI_SYSTEM.md
%doc %{_docdir}/vitte/DEBUGGER_SYSTEM.md
%doc %{_docdir}/vitte/PACKAGE_MANAGER.md
%doc %{_docdir}/vitte/LSP_SYSTEM.md
%doc %{_docdir}/vitte/FORMATTER_SYSTEM.md
%license %{_licensedir}/vitte/LICENSE
%license %{_licensedir}/vitte/COPYING
%license %{_licensedir}/vitte/runtime-COPYING

%files devel
%{_libdir}/libvitte.a
%{_includedir}/vitte/libvitte.h
%doc %{_docdir}/vitte/libvitte.md

%changelog
* Thu Dec 31 2026 Vitte RPM maintainers <rpm@vitte-lang.org> - 2.1.01.2026-1
- Prepare an unpublished LLVM-backed snapshot candidate from upstream main.
- Remove the obsolete QBE subpackage and pin LLVM 23.1.8 or newer.
