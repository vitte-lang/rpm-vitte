#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
output=$(mktemp -d "${TMPDIR:-/tmp}/rpm-vitte-test.XXXXXX")
test_gnupghome=$(mktemp -d "${TMPDIR:-/tmp}/rpm-vitte-test-key.XXXXXX")
test_public_key=$(mktemp "${TMPDIR:-/tmp}/rpm-vitte-test-public.XXXXXX")
publish_root=
work=
repo_config=
test_key_package=
installed_vitte=0
installed_qbe=0
cleanup() {
	if [[ $installed_vitte == 1 ]] && rpm -q vitte >/dev/null 2>&1; then rpm -e vitte; fi
	if [[ $installed_qbe == 1 ]] && rpm -q vitte-qbe >/dev/null 2>&1; then rpm -e vitte-qbe; fi
	if [[ -n $test_key_package ]] && rpm -q "$test_key_package" >/dev/null 2>&1; then rpm -e "$test_key_package"; fi
	rm -rf -- "$output" "$test_gnupghome"
	[[ -z $publish_root ]] || rm -rf -- "$publish_root"
	[[ -z $work ]] || rm -rf -- "$work"
	[[ -z $repo_config ]] || rm -f -- "$repo_config"
	rm -f -- "$test_public_key"
}
trap cleanup EXIT HUP INT TERM

vitte_version=$(awk -F= '$1 == "vitte_version" { print substr($0, index($0, "=") + 1); found++ } END { if (found != 1) exit 1 }' "$root/SOURCES/upstream.lock")
[[ -n $vitte_version ]] || {
	printf '%s\n' 'Unable to read the pinned Vitte version.' >&2
	exit 1
}

[[ $(id -u) -eq 0 ]] || {
	printf '%s\n' 'Run this integration test in a disposable RPM container as root.' >&2
	exit 1
}
if rpm -q vitte >/dev/null 2>&1 || rpm -q vitte-qbe >/dev/null 2>&1; then
	printf '%s\n' 'Refusing to run where Vitte or vitte-qbe is already installed; use a clean disposable RPM container.' >&2
	exit 1
fi

bash "$root/scripts/build.sh" --output "$output"
mapfile -d '' rpms < <(find "$output/RPMS" -type f -name '*.rpm' -print0)
((${#rpms[@]} == 2)) || {
	printf 'Expected the vitte and vitte-qbe packages, found %s RPM files.\n' "${#rpms[@]}" >&2
	exit 1
}
source_rpm=$(find "$output/SRPMS" -type f -name '*.src.rpm' -print -quit)
[[ -n $source_rpm ]] || {
	printf '%s\n' 'Expected a source RPM for the pinned Vitte version.' >&2
	exit 1
}

gpg --homedir "$test_gnupghome" --batch --pinentry-mode loopback --passphrase '' \
	--quick-generate-key 'Vitte RPM Test Key <rpm-test@example.invalid>' rsa2048 sign 1d
test_key_id=$(gpg --homedir "$test_gnupghome" --with-colons --list-secret-keys |
	awk -F: '$1 == "fpr" { print $10; exit }')
[[ $test_key_id =~ ^[0-9A-F]{40}$ ]] || {
	printf '%s\n' 'Unable to generate a temporary signing key for package tests.' >&2
	exit 1
}
RPM_SIGNING_KEY=$(gpg --homedir "$test_gnupghome" --batch --armor --export-secret-keys "$test_key_id")
export RPM_SIGNING_KEY RPM_SIGNING_KEY_ID="$test_key_id" RPM_SIGNING_PASSPHRASE=
gpg --homedir "$test_gnupghome" --batch --armor --export "$test_key_id" > "$test_public_key"

publish_root=$(mktemp -d "${TMPDIR:-/tmp}/rpm-vitte-publish-test.XXXXXX")
mkdir -p "$publish_root/scripts" "$publish_root/SOURCES" "$publish_root/keys"
cp "$root/scripts/publish.sh" "$root/scripts/sign.sh" "$publish_root/scripts/"
cp "$root/SOURCES/upstream.lock" "$publish_root/SOURCES/"
cp "$test_public_key" "$publish_root/keys/RPM-GPG-KEY-vitte"
arch=$(rpm --eval '%{_target_cpu}')
target=${RPM_REPO_TARGET:-fedora/45/$arch}
bash "$publish_root/scripts/publish.sh" \
	--input-dir "$output/RPMS/$arch" \
	--source-dir "$output/SRPMS" \
	--target "$target" \
	--site-dir "$publish_root/site"

binary_repo="$publish_root/site/repo/$target"
source_repo="$publish_root/site/sources/$target"
primary=$(find "$binary_repo/repodata" -type f -name '*-primary.xml.gz' -print -quit)
[[ -s $primary && -s $binary_repo/repodata/repomd.xml.asc &&
	-s $source_repo/repodata/repomd.xml.asc ]] || {
	printf '%s\n' 'Signed repository metadata was not generated.' >&2
	exit 1
}
gpg --homedir "$test_gnupghome" --batch --verify \
	"$binary_repo/repodata/repomd.xml.asc" "$binary_repo/repodata/repomd.xml"
gpg --homedir "$test_gnupghome" --batch --verify \
	"$source_repo/repodata/repomd.xml.asc" "$source_repo/repodata/repomd.xml"
gzip -dc "$primary" | grep -F '<name>vitte</name>' >/dev/null
grep -q '\.rpm' "$binary_repo/SHA256SUMS"
grep -q '\.src\.rpm' "$source_repo/SHA256SUMS"

for package in "${rpms[@]}"; do
	files=$(rpm -qpl "$package")
	if grep -Eiq '/(core|io|math|json|shoebill|vfd-editor|editors)(/|$)|/package/(core|io|math|json)(/|$)' <<<"$files"; then
		printf 'Unexpected separately distributed component in %s:\n%s\n' "$package" "$files" >&2
		exit 1
	fi
done

rpm --import "$publish_root/site/keys/RPM-GPG-KEY-vitte"
mapfile -d '' repo_rpms < <(find "$binary_repo" -maxdepth 1 -type f -name '*.rpm' -print0)
((${#repo_rpms[@]} == 2)) || {
	printf 'Expected 2 signed packages in the generated repository, found %s.\n' "${#repo_rpms[@]}" >&2
	exit 1
}
rpmkeys --checksig --verbose "${repo_rpms[@]}"
source_repo_rpm=$(find "$source_repo" -maxdepth 1 -type f -name '*.src.rpm' -print -quit)
[[ -n $source_repo_rpm ]] || {
	printf '%s\n' 'The generated source repository does not contain its SRPM.' >&2
	exit 1
}
rpmkeys --checksig --verbose "$source_repo_rpm"
test_key_short=$(tr '[:upper:]' '[:lower:]' <<<"${test_key_id: -8}")
find_test_key_package() {
	rpm -qa 'gpg-pubkey*' --qf '%{NAME} %{VERSION} %{RELEASE}\n' |
		awk -v key="$test_key_short" '$2 == key { print $1 "-" $2 "-" $3 }'
}
existing_test_key_package=$(find_test_key_package)
rpm --import "$publish_root/site/keys/RPM-GPG-KEY-vitte"
if [[ -z $existing_test_key_package ]]; then
	test_key_package=$(find_test_key_package)
fi
repo_config=$(mktemp /etc/yum.repos.d/vitte-test-XXXXXX.repo)
repo_id=${repo_config##*/}
repo_id=${repo_id%.repo}
cat > "$repo_config" <<EOF
[$repo_id]
name=Temporary signed Vitte test repository
baseurl=file://$binary_repo/
enabled=1
gpgcheck=1
repo_gpgcheck=1
gpgkey=file://$publish_root/site/keys/RPM-GPG-KEY-vitte
EOF
installed_vitte=1
installed_qbe=1
dnf -y --repo="$repo_id" install vitte
vitte --version | grep -F "$vitte_version"
vittec -v | grep -F "$vitte_version"
vitte doctor

work=$(mktemp -d "${TMPDIR:-/tmp}/rpm-vitte-smoke.XXXXXX")
cat > "$work/hello.vit" <<'EOF'
proc main()
    println("vitte-rpm-installed",)
EOF
test "$(vitte run "$work/hello.vit")" = 'vitte-rpm-installed'

(
	cd "$work"
	vitte package init rpm-smoke
	cd rpm-smoke
	vitte package validate
)

dnf -y --repo="$repo_id" reinstall vitte
rpm -Uvh --replacepkgs "${repo_rpms[@]}"
dnf -y remove vitte
if rpm -q vitte >/dev/null 2>&1; then
	printf '%s\n' 'vitte remained installed after RPM removal' >&2
	exit 1
fi
installed_vitte=0
if rpm -q vitte-qbe >/dev/null 2>&1; then dnf -y remove vitte-qbe; fi
if rpm -q vitte-qbe >/dev/null 2>&1; then
	printf '%s\n' 'vitte-qbe remained installed after RPM removal' >&2
	exit 1
fi
installed_qbe=0
printf '%s\n' 'RPM install, compiler, doctor, package-manager, reinstall, and removal smoke tests passed.'
