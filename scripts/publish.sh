#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
usage() {
	printf 'Usage: %s --input-dir RPM_DIRECTORY [--source-dir SRPM_DIRECTORY] --target TARGET_PATH --site-dir SITE_DIRECTORY\n' "$0"
}

input_dir=
source_dir=
target=
site_dir=
while (($#)); do
	case $1 in
		--input-dir|--source-dir|--target|--site-dir)
			(($# >= 2)) || { usage >&2; exit 2; }
			case $1 in
				--input-dir) input_dir=$2 ;;
				--source-dir) source_dir=$2 ;;
				--target) target=$2 ;;
				--site-dir) site_dir=$2 ;;
			esac
			shift 2
			;;
		--help|-h) usage; exit 0 ;;
		*) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
	esac
done
[[ -d $input_dir && -n $target && -n $site_dir ]] || { usage >&2; exit 2; }
[[ -z $source_dir || -d $source_dir ]] || {
	printf 'Source RPM directory does not exist: %s\n' "$source_dir" >&2
	exit 1
}
[[ $target =~ ^(fedora|enterprise-linux|opensuse)/[A-Za-z0-9._-]+/(x86_64|aarch64)$ ]] || {
	printf 'Unsupported repository target path: %s\n' "$target" >&2
	exit 1
}
for tool in createrepo_c gpg rpmkeys; do
	command -v "$tool" >/dev/null 2>&1 || {
		printf 'Required publication tool not found: %s\n' "$tool" >&2
		exit 1
	}
done
[[ -f $root/keys/RPM-GPG-KEY-vitte ]] || {
	printf '%s\n' 'The approved public RPM signing key is not installed in keys/.' >&2
	exit 1
}
[[ -n ${RPM_SIGNING_KEY:-} && -n ${RPM_SIGNING_KEY_ID:-} ]] || {
	printf '%s\n' 'Protected RPM signing secrets are required; publication is refused.' >&2
	exit 1
}
if grep -q 'BEGIN PGP PRIVATE KEY BLOCK' "$root/keys/RPM-GPG-KEY-vitte"; then
	printf '%s\n' 'The repository key file must contain only the public key.' >&2
	exit 1
fi
public_fingerprint=$(gpg --batch --show-keys --with-colons "$root/keys/RPM-GPG-KEY-vitte" |
	awk -F: '$1 == "fpr" { print toupper($10); exit }')
[[ -n $public_fingerprint && $public_fingerprint == "${RPM_SIGNING_KEY_ID^^}" ]] || {
	printf '%s\n' 'The checked-in public key fingerprint does not match RPM_SIGNING_KEY_ID.' >&2
	exit 1
}

repo="$site_dir/repo/$target"
mkdir -p "$repo"
mkdir -p "$site_dir/keys"
mapfile -d '' rpms < <(find "$input_dir" -type f -name '*.rpm' -print0)
((${#rpms[@]} > 0)) || {
	printf 'No RPM files found in %s\n' "$input_dir" >&2
	exit 1
}
expected_arch=${target##*/}
vitte_version=$(awk -F= '$1 == "vitte_rpm_version" { print substr($0, index($0, "=") + 1); found++ } END { if (found != 1) exit 1 }' "$root/SOURCES/upstream.lock")
vitte_commit=$(awk -F= '$1 == "vitte_commit" { print substr($0, index($0, "=") + 1); found++ } END { if (found != 1) exit 1 }' "$root/SOURCES/upstream.lock")
[[ $vitte_version =~ ^[0-9]+([.][0-9]+)*$ && $vitte_commit =~ ^[0-9a-f]{40}$ ]] || {
	printf '%s\n' 'Invalid upstream version lock; refusing to publish.' >&2
	exit 1
}
declare -A package_names=()
for package in "${rpms[@]}"; do
	name=$(rpm -qp --qf '%{NAME}' "$package")
	arch=$(rpm -qp --qf '%{ARCH}' "$package")
	version=$(rpm -qp --qf '%{VERSION}' "$package")
	release=$(rpm -qp --qf '%{RELEASE}' "$package")
	[[ $arch == "$expected_arch" ]] || {
		printf 'RPM architecture mismatch for %s: expected %s, got %s\n' "$package" "$expected_arch" "$arch" >&2
		exit 1
	}
	[[ $version == "$vitte_version" && $release == *"git${vitte_commit:0:7}"* ]] || {
		printf 'RPM version/release does not match the upstream lock: %s (%s-%s)\n' "$package" "$version" "$release" >&2
		exit 1
	}
	package_names["$name"]=1
done
[[ ${#package_names[@]} -eq 2 && -n ${package_names[vitte]:-} && -n ${package_names[vitte-qbe]:-} ]] || {
	printf '%s\n' 'Binary repository must contain exactly the vitte and vitte-qbe packages.' >&2
	exit 1
}
cp "${rpms[@]}" "$repo/"
bash "$root/scripts/sign.sh" packages "$repo"/*.rpm
createrepo_c --database --update --general-compress-type=gz "$repo"
bash "$root/scripts/sign.sh" metadata "$repo/repodata/repomd.xml"
cp "$root/keys/RPM-GPG-KEY-vitte" "$site_dir/keys/RPM-GPG-KEY-vitte"
(
	cd "$repo"
	find . -maxdepth 1 -type f -name '*.rpm' -print0 |
		sort -z | xargs -0 sha256sum > SHA256SUMS
)
if [[ -n $source_dir ]]; then
	source_repo="$site_dir/sources/$target"
	mkdir -p "$source_repo"
	mapfile -d '' srpms < <(find "$source_dir" -type f -name '*.src.rpm' -print0)
	((${#srpms[@]} > 0)) || {
		printf 'No source RPM files found in %s\n' "$source_dir" >&2
		exit 1
	}
	((${#srpms[@]} == 1)) || {
		printf 'Expected exactly one Vitte SRPM, found %s.\n' "${#srpms[@]}" >&2
		exit 1
	}
	source_name=$(rpm -qp --qf '%{NAME}' "${srpms[0]}")
	source_version=$(rpm -qp --qf '%{VERSION}' "${srpms[0]}")
	source_release=$(rpm -qp --qf '%{RELEASE}' "${srpms[0]}")
	[[ $source_name == vitte && $source_version == "$vitte_version" &&
		$source_release == *"git${vitte_commit:0:7}"* ]] || {
		printf 'SRPM does not match the upstream lock: %s (%s-%s)\n' "${srpms[0]}" "$source_version" "$source_release" >&2
		exit 1
	}
	cp "${srpms[@]}" "$source_repo/"
	bash "$root/scripts/sign.sh" packages "$source_repo"/*.src.rpm
	createrepo_c --database --update --general-compress-type=gz "$source_repo"
	bash "$root/scripts/sign.sh" metadata "$source_repo/repodata/repomd.xml"
	(
		cd "$source_repo"
		find . -maxdepth 1 -type f -name '*.src.rpm' -print0 |
			sort -z | xargs -0 sha256sum > SHA256SUMS
	)
fi
printf 'Signed RPM repository generated at %s\n' "$repo"
