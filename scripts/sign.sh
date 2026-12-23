#!/usr/bin/env bash
set -euo pipefail

usage() {
	printf 'Usage: %s packages RPM... | metadata REPOMD.XML\n' "$0"
}

for tool in gpg rpmsign rpm rpmkeys; do
	command -v "$tool" >/dev/null 2>&1 || {
		printf 'Required signing tool not found: %s\n' "$tool" >&2
		exit 1
	}
done

(($# >= 2)) || {
	usage >&2
	exit 2
}

mode=$1
shift
[[ -n ${RPM_SIGNING_KEY:-} && -n ${RPM_SIGNING_KEY_ID:-} ]] || {
	printf '%s\n' 'RPM_SIGNING_KEY and RPM_SIGNING_KEY_ID must be configured as protected CI secrets.' >&2
	exit 1
}
RPM_SIGNING_PASSPHRASE=${RPM_SIGNING_PASSPHRASE:-}
export RPM_SIGNING_PASSPHRASE

gnupghome=$(mktemp -d "${TMPDIR:-/tmp}/rpm-vitte-signing.XXXXXX")
keyfile=$(mktemp "${TMPDIR:-/tmp}/rpm-vitte-key.XXXXXX")
public_key=$(mktemp "${TMPDIR:-/tmp}/rpm-vitte-public-key.XXXXXX")
rpmdb=$(mktemp -d "${TMPDIR:-/tmp}/rpm-vitte-rpmdb.XXXXXX")
cleanup() {
	rm -f -- "$keyfile" "$public_key"
	rm -rf -- "$gnupghome" "$rpmdb"
}
trap cleanup EXIT HUP INT TERM
chmod 0700 "$gnupghome"
umask 077
export GNUPGHOME=$gnupghome
printf '%s' "$RPM_SIGNING_KEY" > "$keyfile"
gpg --batch --import "$keyfile" >/dev/null 2>&1
rm -f -- "$keyfile"
gpg --batch --armor --export "$RPM_SIGNING_KEY_ID" > "$public_key"
[[ -s $public_key ]] || {
	printf 'Unable to export public key %s from the signing secret.\n' "$RPM_SIGNING_KEY_ID" >&2
	exit 1
}
rpm --dbpath "$rpmdb" --initdb
rpm --dbpath "$rpmdb" --import "$public_key"

case $mode in
	packages)
		(("$#" > 0)) || { usage >&2; exit 2; }
		for package in "$@"; do
			[[ -f $package && $package == *.rpm ]] || {
				printf 'Not an RPM file: %s\n' "$package" >&2
				exit 1
			}
			sign_options=(
				--define "_gpg_name $RPM_SIGNING_KEY_ID"
				--define "_gpg_path $gnupghome"
			)
			if [[ -n $RPM_SIGNING_PASSPHRASE ]]; then
				sign_options+=(--define '_gpg_passphrase %{getenv:RPM_SIGNING_PASSPHRASE}')
			fi
			rpmsign "${sign_options[@]}" --addsign "$package"
			rpmkeys --dbpath "$rpmdb" --checksig --verbose "$package"
		done
		;;
	metadata)
		(("$#" == 1)) || { usage >&2; exit 2; }
		repomd=$1
		[[ -f $repomd && ${repomd##*/} == repomd.xml ]] || {
			printf 'Expected a repodata/repomd.xml file: %s\n' "$repomd" >&2
			exit 1
		}
		gpg --batch --yes --pinentry-mode loopback \
			--passphrase "$RPM_SIGNING_PASSPHRASE" \
			--local-user "$RPM_SIGNING_KEY_ID" --armor --detach-sign \
			--output "$repomd.asc" "$repomd"
		gpg --batch --verify "$repomd.asc" "$repomd"
		;;
	*)
		usage >&2
		exit 2
		;;
esac
