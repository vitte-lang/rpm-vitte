#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
usage() { printf 'Usage: %s --artifacts-root DIRECTORY\n' "$0"; }
artifacts_root=
while (($#)); do
	case $1 in
		--artifacts-root)
			(($# >= 2)) || { usage >&2; exit 2; }
			artifacts_root=$2
			shift 2
			;;
		--help|-h) usage; exit 0 ;;
		*) printf 'Unknown option: %s\n' "$1" >&2; usage >&2; exit 2 ;;
	esac
done
[[ -d $artifacts_root ]] || { usage >&2; exit 2; }
for tool in gpg rpm rpmkeys createrepo_c; do
	command -v "$tool" >/dev/null 2>&1 || {
		printf 'Required dry-run tool not found: %s\n' "$tool" >&2
		exit 1
	}
done

work=$(mktemp "${TMPDIR:-/tmp}/rpm-vitte-publish-dry-run.XXXXXX")
cleanup() { rm -rf -- "$work"; }
trap cleanup EXIT HUP INT TERM
gnupghome=$work/gnupg
scratch_root=$work/repository
site=$work/site
mkdir -m 0700 "$gnupghome"
mkdir -p "$scratch_root/scripts" "$scratch_root/SOURCES" "$scratch_root/keys"
cp "$root/scripts/publish.sh" "$root/scripts/sign.sh" "$scratch_root/scripts/"
cp "$root/SOURCES/upstream.lock" "$scratch_root/SOURCES/"

gpg --homedir "$gnupghome" --batch --pinentry-mode loopback --passphrase '' \
	--quick-generate-key 'Vitte RPM Dry Run <rpm-dry-run@example.invalid>' rsa2048 sign 1d
key_id=$(gpg --homedir "$gnupghome" --with-colons --list-secret-keys |
	awk -F: '$1 == "fpr" { print $10; exit }')
[[ $key_id =~ ^[0-9A-F]{40}$ ]] || {
	printf '%s\n' 'Unable to generate an ephemeral dry-run signing key.' >&2
	exit 1
}
RPM_SIGNING_KEY=$(gpg --homedir "$gnupghome" --batch --armor --export-secret-keys "$key_id")
export RPM_SIGNING_KEY RPM_SIGNING_KEY_ID="$key_id" RPM_SIGNING_PASSPHRASE=
gpg --homedir "$gnupghome" --batch --armor --export "$key_id" \
	> "$scratch_root/keys/RPM-GPG-KEY-vitte"

fedora=45
for arch in x86_64 aarch64; do
	artifact_dir=$artifacts_root/fedora/$fedora/$arch
	binary_dir=$artifact_dir/RPMS/$arch
	source_dir=$artifact_dir/SRPMS
	[[ -d $binary_dir && -d $source_dir ]] || {
		printf 'Missing build artifacts for Fedora %s %s under %s\n' "$fedora" "$arch" "$artifact_dir" >&2
		exit 1
	}
	bash "$scratch_root/scripts/publish.sh" --dry-run \
		--input-dir "$binary_dir" --source-dir "$source_dir" \
		--target "fedora/$fedora/$arch" --site-dir "$site"
	repo=$site/repo/fedora/$fedora/$arch
	repomd=$repo/repodata/repomd.xml
	gpg --homedir "$gnupghome" --batch --verify "$repomd.asc" "$repomd"
	rpmdb=$work/rpmdb-$fedora-$arch
	rpm --dbpath "$rpmdb" --initdb
	rpm --dbpath "$rpmdb" --import "$scratch_root/keys/RPM-GPG-KEY-vitte"
	rpmkeys --dbpath "$rpmdb" --checksig --verbose "$repo"/*.rpm
done

repo_count=$(find "$site/repo/fedora" -type f -name repomd.xml | wc -l | tr -d '[:space:]')
source_count=$(find "$site/sources/fedora" -type f -name repomd.xml | wc -l | tr -d '[:space:]')
[[ $repo_count == 2 && $source_count == 2 ]] || {
	printf 'Expected two binary and source repositories; got %s and %s.\n' "$repo_count" "$source_count" >&2
	exit 1
}
printf '%s\n' 'Publication dry-run passed for Fedora 45 on x86_64/aarch64; no files were deployed.'
