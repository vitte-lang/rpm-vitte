#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
output="$root/dist/rpms"
while (($#)); do
	case $1 in
		--output)
			(($# >= 2)) || { printf '%s\n' '--output needs a directory' >&2; exit 2; }
			output=$2
			shift 2
			;;
		--help|-h)
			printf 'Usage: %s [--output DIRECTORY]\n' "$0"
			exit 0
			;;
		*)
			printf 'Unknown option: %s\n' "$1" >&2
			exit 2
			;;
	esac
done

for tool in curl sha256sum rpmbuild rpmlint; do
	command -v "$tool" >/dev/null 2>&1 || {
		printf 'Required build tool not found: %s\n' "$tool" >&2
		exit 1
	}
done

arch=$(rpm --eval '%{_target_cpu}')
case $arch in
	x86_64|aarch64) ;;
	*)
		printf 'Unsupported RPM build architecture: %s\n' "$arch" >&2
		exit 1
		;;
esac

lock_value() {
	local key=$1 value
	value=$(awk -F= -v key="$key" '$1 == key { print substr($0, index($0, "=") + 1); found++ } END { if (found != 1) exit 1 }' "$root/SOURCES/upstream.lock") || {
		printf 'Invalid or missing lock value: %s\n' "$key" >&2
		exit 1
	}
	printf '%s' "$value"
}

vitte_version=$(lock_value vitte_version)
vitte_rpm_version=$(lock_value vitte_rpm_version)
vitte_commit=$(lock_value vitte_commit)
vitte_sha256=$(lock_value vitte_source_sha256)
qbe_version=$(lock_value qbe_version)
qbe_sha256=$(lock_value qbe_source_sha256)

[[ $vitte_commit =~ ^[0-9a-f]{40}$ && $vitte_sha256 =~ ^[0-9a-f]{64}$ ]] || {
	printf '%s\n' 'Vitte source lock is malformed' >&2
	exit 1
}
[[ $qbe_sha256 =~ ^[0-9a-f]{64}$ ]] || {
	printf '%s\n' 'QBE source checksum is malformed' >&2
	exit 1
}
grep -Fqx "%global upstream_version $vitte_version" "$root/SPECS/vitte.spec"
grep -Fqx "%global upstream_commit $vitte_commit" "$root/SPECS/vitte.spec"
grep -Fqx "%global qbe_version $qbe_version" "$root/SPECS/vitte.spec"
grep -Eq "^Version:[[:space:]]+$vitte_rpm_version$" "$root/SPECS/vitte.spec"

output=$(mkdir -p "$output" && cd "$output" && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/rpm-vitte-build.XXXXXX")
cleanup() {
	rm -rf -- "$work"
}
trap cleanup EXIT HUP INT TERM
mkdir -p "$work"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}
cp "$root/SPECS/vitte.spec" "$work/SPECS/vitte.spec"

vitte_archive="$work/SOURCES/$vitte_commit"
qbe_archive="$work/SOURCES/qbe-$qbe_version.tar.xz"
curl --fail --location --proto '=https' --proto-redir '=https' --tlsv1.2 \
	--output "$vitte_archive" "https://codeload.github.com/vitte-lang/vitte/tar.gz/$vitte_commit"
curl --fail --location --proto '=https' --proto-redir '=https' --tlsv1.2 \
	--output "$qbe_archive" "https://c9x.me/compile/release/qbe-$qbe_version.tar.xz"
printf '%s  %s\n' "$vitte_sha256" "$vitte_archive" | sha256sum --check --status
printf '%s  %s\n' "$qbe_sha256" "$qbe_archive" | sha256sum --check --status

rpmbuild -ba "$work/SPECS/vitte.spec" \
	--define "_topdir $work" \
	--define "_builddir $work/BUILD" \
	--define "_buildrootdir $work/BUILDROOT" \
	--define "_rpmdir $work/RPMS" \
	--define "_srcrpmdir $work/SRPMS" \
	--define "_sourcedir $work/SOURCES" \
	--define "_specdir $work/SPECS"

mkdir -p "$output/RPMS/$arch" "$output/SRPMS"
while IFS= read -r -d '' package; do
	name=$(rpm -qp --qf '%{NAME}' "$package")
	if [[ $name == vitte || $name == vitte-qbe ]]; then
		cp "$package" "$output/RPMS/$arch/"
	fi
done < <(find "$work/RPMS" -type f -name '*.rpm' -print0)
while IFS= read -r -d '' package; do
	if [[ $package == *.src.rpm ]]; then
		cp "$package" "$output/SRPMS/"
	fi
done < <(find "$work/SRPMS" -type f -name '*.rpm' -print0)
binary_count=$(find "$output/RPMS" -type f -name '*.rpm' | wc -l | tr -d '[:space:]')
source_count=$(find "$output/SRPMS" -type f -name '*.src.rpm' | wc -l | tr -d '[:space:]')
[[ $binary_count == 2 && $source_count == 1 ]] || {
	printf 'Expected 2 binary RPMs and 1 SRPM, found %s and %s.\n' "$binary_count" "$source_count" >&2
	exit 1
}
find "$work/RPMS" "$work/SRPMS" -type f -name '*.rpm' -print0 | LC_ALL=C xargs -0 rpmlint
printf 'RPM build and rpmlint checks passed for %s (%s upstream %s).\n' "$arch" "$vitte_version" "$vitte_commit"
