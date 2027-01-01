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

for tool in curl sha256sum rpmbuild rpmlint rpm rpmdev-vercmp llvm-config python3; do
	command -v "$tool" >/dev/null 2>&1 || {
		printf 'Required build tool not found: %s\n' "$tool" >&2
		exit 1
	}
done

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
vitte_rpm_release=$(lock_value vitte_rpm_release)
vitte_commit=$(lock_value vitte_commit)
vitte_url=$(lock_value vitte_source_url)
vitte_sha256=$(lock_value vitte_source_sha256)
llvm_min_version=$(lock_value llvm_min_version)
supported_arch=$(lock_value supported_arch)
arch=$(rpm --eval '%{_target_cpu}')
case ",$supported_arch," in
	*,"$arch",*) ;;
	*) printf 'Unsupported RPM build architecture: %s\n' "$arch" >&2; exit 1 ;;
esac
[[ $vitte_version =~ ^[0-9]+([._][0-9]+)*$ &&
	$vitte_rpm_version =~ ^[0-9]+([.][0-9]+)*$ &&
	$vitte_rpm_release =~ ^[1-9][0-9]*$ &&
	$vitte_commit =~ ^[0-9a-f]{40}$ &&
	$vitte_sha256 =~ ^[0-9a-f]{64}$ &&
	$llvm_min_version =~ ^[0-9]+[.][0-9]+[.][0-9]+$ ]] || {
	printf '%s\n' 'Vitte RPM release configuration is malformed.' >&2
	exit 1
}
[[ $vitte_url == "https://codeload.github.com/vitte-lang/vitte/tar.gz/$vitte_commit" ]] || {
	printf '%s\n' 'The source URL must be the codeload archive for the pinned commit.' >&2
	exit 1
}
normalized_version=${vitte_version//_/.}
[[ $normalized_version == "$vitte_rpm_version" ]] || {
	printf 'RPM version mismatch: lock says %s, expected %s from %s.\n' \
		"$vitte_rpm_version" "$normalized_version" "$vitte_version" >&2
	exit 1
}
python3 - "$llvm_min_version" "$(llvm-config --version)" <<'PY'
import sys

def version(value: str) -> tuple[int, ...]:
    try:
        parts = tuple(int(part) for part in value.split("."))
    except ValueError as exc:
        raise SystemExit(f"invalid LLVM version: {value}") from exc
    if not parts:
        raise SystemExit("empty LLVM version")
    return parts

minimum, actual = map(version, sys.argv[1:])
if actual < minimum:
    raise SystemExit(f"LLVM {'.'.join(map(str, actual))} is older than required {'.'.join(map(str, minimum))}")
PY
compare_versions() {
	local newer=$1 older=$2 result
	result=$(rpmdev-vercmp "$newer" "$older" 2>&1 || true)
	[[ $result == *' > '* ]] || {
		printf 'RPM version ordering failed: %s is not newer than %s (%s)\n' \
			"$newer" "$older" "$result" >&2
		exit 1
	}
}
compare_versions "$vitte_rpm_version-$vitte_rpm_release" \
	1.0.12.2026.3-0.1.git36a0470
next_release=$((vitte_rpm_release + 1))
compare_versions "$vitte_rpm_version-$next_release" \
	"$vitte_rpm_version-$vitte_rpm_release"

grep -Fqx "%global upstream_version $vitte_version" "$root/SPECS/vitte.spec"
grep -Fqx "%global upstream_commit $vitte_commit" "$root/SPECS/vitte.spec"
grep -Fqx "%global upstream_rpm_release $vitte_rpm_release" "$root/SPECS/vitte.spec"
grep -Fqx "%global llvm_min_version $llvm_min_version" "$root/SPECS/vitte.spec"
grep -Eq "^Version:[[:space:]]+$vitte_rpm_version$" "$root/SPECS/vitte.spec"
grep -Eq '^Release:[[:space:]]+%\{upstream_rpm_release\}%\{\?dist\}$' "$root/SPECS/vitte.spec"

output=$(mkdir -p "$output" && cd "$output" && pwd -P)
work=$(mktemp -d "${TMPDIR:-/tmp}/rpm-vitte-build.XXXXXX")
cleanup() { rm -rf -- "$work"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$work"/{BUILD,BUILDROOT,RPMS,SOURCES,SPECS,SRPMS}
cp "$root/SPECS/vitte.spec" "$work/SPECS/vitte.spec"

vitte_archive="$work/SOURCES/$vitte_commit"
if [[ -n ${RPM_VITTE_SOURCE_ARCHIVE:-} ]]; then
	[[ -f $RPM_VITTE_SOURCE_ARCHIVE && -r $RPM_VITTE_SOURCE_ARCHIVE ]] || {
		printf 'Pinned Vitte source archive is not a readable file: %s\n' \
			"$RPM_VITTE_SOURCE_ARCHIVE" >&2
		exit 1
	}
	cp -- "$RPM_VITTE_SOURCE_ARCHIVE" "$vitte_archive"
else
	curl --fail --location --proto '=https' --proto-redir '=https' --tlsv1.2 \
		--connect-timeout 20 --max-time 300 --speed-time 30 --speed-limit 1024 \
		--retry 3 --retry-all-errors --output "$vitte_archive" "$vitte_url"
fi
printf '%s  %s\n' "$vitte_sha256" "$vitte_archive" | sha256sum --check --status

rpmbuild -ba "$work/SPECS/vitte.spec" \
	--define "_topdir $work" \
	--define "_builddir $work/BUILD" \
	--define "_buildrootdir $work/BUILDROOT" \
	--define "_rpmdir $work/RPMS" \
	--define "_srcrpmdir $work/SRPMS" \
	--define "_sourcedir $work/SOURCES" \
	--define "_specdir $work/SPECS"

mapfile -d '' binary_rpms < <(find "$work/RPMS" -type f -name '*.rpm' -print0)
mapfile -d '' source_rpms < <(find "$work/SRPMS" -type f -name '*.src.rpm' -print0)
((${#binary_rpms[@]} >= 1 && ${#source_rpms[@]} == 1)) || {
 printf 'Expected binary RPMs and one SRPM from this build, found %s and %s.\n' \
		"${#binary_rpms[@]}" "${#source_rpms[@]}" >&2
	exit 1
}
main_rpm=
declare -A package_names=()
for package in "${binary_rpms[@]}"; do
 package_name=$(rpm -qp --qf '%{NAME}' "$package")
 candidate_arch=$(rpm -qp --qf '%{ARCH}' "$package")
 candidate_version=$(rpm -qp --qf '%{VERSION}' "$package")
 candidate_release=$(rpm -qp --qf '%{RELEASE}' "$package")
 case $package_name in
  vitte|vitte-devel|vitte-debuginfo|vitte-debugsource) ;;
  *) printf 'Unexpected binary RPM package from spec: %s (%s)\n' "$package" "$package_name" >&2; exit 1 ;;
 esac
 [[ $candidate_arch == "$arch" && $candidate_version == "$vitte_rpm_version" &&
  $candidate_release == "$vitte_rpm_release"* ]] || {
  printf 'Binary RPM metadata does not match the candidate lock: %s (%s %s-%s)\n' \
   "$package" "$candidate_arch" "$candidate_version" "$candidate_release" >&2
  exit 1
 }
 [[ -z ${package_names[$package_name]:-} ]] || {
  printf 'Duplicate binary RPM package name: %s\n' "$package_name" >&2
  exit 1
 }
 package_names["$package_name"]=1
 if [[ $package_name == vitte ]]; then main_rpm=$package; fi
done
[[ -n $main_rpm ]] || {
 printf '%s\n' 'The build did not produce the main Vitte RPM.' >&2
 exit 1
}
[[ -n ${package_names[vitte-devel]:-} ]] || {
 printf '%s\n' 'The build did not produce the Vitte devel RPM.' >&2
 exit 1
}
package_arch=$(rpm -qp --qf '%{ARCH}' "$main_rpm")
package_version=$(rpm -qp --qf '%{VERSION}' "$main_rpm")
package_release=$(rpm -qp --qf '%{RELEASE}' "$main_rpm")
[[ $package_arch == "$arch" && $package_version == "$vitte_rpm_version" &&
	$package_release == "$vitte_rpm_release"* ]] || {
	printf 'Built RPM metadata does not match the candidate lock: %s %s %s-%s\n' \
		"$package_name" "$package_arch" "$package_version" "$package_release" >&2
	exit 1
}

# Validate only artifacts produced by this invocation; output may contain older
# versions or another architecture from earlier build jobs.
mkdir -p "$output/RPMS/$arch" "$output/SRPMS"
cp "${binary_rpms[@]}" "$output/RPMS/$arch/"
cp "${source_rpms[0]}" "$output/SRPMS/"
rpmlint_filtered=()
rpmlint_plain=()
for package in "${binary_rpms[@]}"; do
	if [[ $(rpm -qp --qf '%{NAME}' "$package") == vitte-devel ]]; then
		rpmlint_filtered+=("$package")
	else
		rpmlint_plain+=("$package")
	fi
done
rpmlint --rpmlintrc "$root/SOURCES/vitte.rpmlintrc" "${rpmlint_filtered[@]}"
rpmlint "${rpmlint_plain[@]}" "${source_rpms[0]}"
printf 'RPM build and rpmlint checks passed for %s (Vitte %s, LLVM >= %s, commit %s).\n' \
	"$arch" "$vitte_version" "$llvm_min_version" "$vitte_commit"
