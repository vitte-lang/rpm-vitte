#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
usage() {
	printf 'Usage: %s --dry-run --input-dir RPM_DIRECTORY [--source-dir SRPM_DIRECTORY] --target TARGET_PATH --site-dir SITE_DIRECTORY\n' "$0"
}

input_dir=
source_dir=
target=
site_dir=
dry_run=0
while (($#)); do
	case $1 in
		--dry-run) dry_run=1; shift ;;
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
publication_enabled=$(awk -F= '$1 == "publication_enabled" { print substr($0, index($0, "=") + 1); found++ } END { if (found != 1) exit 1 }' "$root/SOURCES/upstream.lock") || {
	printf '%s\n' 'Invalid publication_enabled value in upstream.lock.' >&2
	exit 1
}
if (( ! dry_run )) && [[ $publication_enabled != true ]]; then
	printf '%s\n' 'Production publication is disabled by SOURCES/upstream.lock.' >&2
	exit 1
fi
if (( dry_run )) && [[ $publication_enabled != false ]]; then
	printf '%s\n' 'Dry-run publication expects production publication to remain disabled.' >&2
	exit 1
fi
[[ -z $source_dir || -d $source_dir ]] || {
	printf 'Source RPM directory does not exist: %s\n' "$source_dir" >&2
	exit 1
}
[[ $target =~ ^fedora/([0-9]+)/((x86_64|aarch64))$ ]] || {
	printf 'Unsupported repository target path: %s\n' "$target" >&2
	exit 1
}
fedora_version=${BASH_REMATCH[1]}
expected_arch=${BASH_REMATCH[2]}
supported_fedora=$(awk -F= '$1 == "supported_fedora" { print substr($0, index($0, "=") + 1); found++ } END { if (found != 1) exit 1 }' "$root/SOURCES/upstream.lock")
supported_arch=$(awk -F= '$1 == "supported_arch" { print substr($0, index($0, "=") + 1); found++ } END { if (found != 1) exit 1 }' "$root/SOURCES/upstream.lock")
case ",$supported_fedora," in
	*,"$fedora_version",*) ;;
	*) printf 'Fedora %s is not a configured candidate target.\n' "$fedora_version" >&2; exit 1 ;;
esac
case ",$supported_arch," in
	*,"$expected_arch",*) ;;
	*) printf '%s is not a configured candidate architecture.\n' "$expected_arch" >&2; exit 1 ;;
esac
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
vitte_version=$(awk -F= '$1 == "vitte_rpm_version" { print substr($0, index($0, "=") + 1); found++ } END { if (found != 1) exit 1 }' "$root/SOURCES/upstream.lock")
vitte_release=$(awk -F= '$1 == "vitte_rpm_release" { print substr($0, index($0, "=") + 1); found++ } END { if (found != 1) exit 1 }' "$root/SOURCES/upstream.lock")
[[ $vitte_version =~ ^[0-9]+([.][0-9]+)*$ && $vitte_release =~ ^[1-9][0-9]*$ ]] || {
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
	case $name in
		vitte|vitte-devel|vitte-debuginfo|vitte-debugsource) ;;
		*) printf 'Unexpected binary RPM package in repository input: %s (%s)\n' "$package" "$name" >&2; exit 1 ;;
	esac
	[[ $version == "$vitte_version" && $release == "$vitte_release"* ]] || {
		printf 'RPM version/release does not match the upstream lock: %s (%s-%s)\n' "$package" "$version" "$release" >&2
		exit 1
	}
	[[ -z ${package_names[$name]:-} ]] || {
		printf 'Duplicate binary RPM package name in repository input: %s\n' "$name" >&2
		exit 1
	}
	package_names["$name"]=1
done
[[ -n ${package_names[vitte]:-} ]] || {
	printf '%s\n' 'Binary repository must contain the main Vitte package.' >&2
	exit 1
}
[[ -n ${package_names[vitte-devel]:-} ]] || {
	printf '%s\n' 'Binary repository must contain the Vitte devel package.' >&2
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
		$source_release == "$vitte_release"* ]] || {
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
if (( dry_run )); then
	printf 'Signed RPM repository dry-run generated at %s (not published).\n' "$repo"
else
	printf 'Signed RPM repository generated at %s\n' "$repo"
fi
