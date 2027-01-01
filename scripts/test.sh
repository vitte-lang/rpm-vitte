#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
lock_path=${RPM_VITTE_TEST_LOCK:-/run/lock/rpm-vitte-test.lock}
mkdir -p "$(dirname -- "$lock_path")"
exec 9>"$lock_path"
flock -n 9 || {
	printf 'Another RPM install test is already using this root: %s\n' "$lock_path" >&2
	exit 1
}
output=$(mktemp -d "${TMPDIR:-/tmp}/rpm-vitte-test.XXXXXX")
test_gnupghome=$(mktemp -d "${TMPDIR:-/tmp}/rpm-vitte-test-key.XXXXXX")
test_public_key=$(mktemp "${TMPDIR:-/tmp}/rpm-vitte-test-public.XXXXXX")
publish_root=
work=
repo_config=
test_key_package=
installed_vitte=0
cleanup() {
	local status=$?
	trap - EXIT HUP INT TERM
	if [[ $installed_vitte == 1 ]] && rpm -q vitte >/dev/null 2>&1; then rpm -e vitte-devel vitte >/dev/null 2>&1 || true; fi
	if [[ -n $test_key_package ]] && rpm -q "$test_key_package" >/dev/null 2>&1; then rpm -e "$test_key_package" >/dev/null 2>&1 || true; fi
	rm -rf -- "$output" "$test_gnupghome"
	[[ -z $publish_root ]] || rm -rf -- "$publish_root"
	[[ -z $work ]] || rm -rf -- "$work"
	[[ -z $repo_config ]] || rm -f -- "$repo_config"
	rm -f -- "$test_public_key"
	exit "$status"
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
if rpm -q vitte >/dev/null 2>&1; then
	printf '%s\n' 'Refusing to run where Vitte is already installed; use a clean disposable RPM container.' >&2
	exit 1
fi

bash "$root/scripts/build.sh" --output "$output"
mapfile -d '' rpms < <(find "$output/RPMS" -type f -name '*.rpm' -print0)

main_rpm=
declare -A package_names=()
for package in "${rpms[@]}"; do
	package_name=$(rpm -qp --qf '%{NAME}' "$package")
	case $package_name in
		vitte|vitte-devel|vitte-debuginfo|vitte-debugsource) ;;
		*) printf 'Unexpected binary RPM package in build output: %s (%s)\n' "$package" "$package_name" >&2; exit 1 ;;
	esac
	[[ -z ${package_names[$package_name]:-} ]] || {
		printf 'Duplicate binary RPM package in build output: %s\n' "$package_name" >&2
		exit 1
	}
	package_names["$package_name"]=1
	if [[ $package_name == vitte ]]; then main_rpm=$package; fi
done
[[ -n $main_rpm ]] || {
	printf 'Expected one main Vitte RPM, found %s RPM files.\n' "${#rpms[@]}" >&2
	exit 1
}
[[ -n ${package_names[vitte-devel]:-} ]] || {
	printf '%s\n' 'Expected a Vitte devel RPM in the build output.' >&2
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
	--dry-run \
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
	[[ $(rpm -qp --qf '%{ARCH}' "$package") == "$arch" ]] || {
		printf 'Unexpected RPM architecture in %s\n' "$package" >&2
		exit 1
	}
	files=$(rpm -qpl "$package")
	if grep -Eiq '/(core|io|math|json|shoebill|vfd-editor|editors)(/|$)|/package/(core|io|math|json)(/|$)' <<<"$files"; then
		printf 'Unexpected separately distributed component in %s:\n%s\n' "$package" "$files" >&2
		exit 1
	fi
done

rpm --import "$publish_root/site/keys/RPM-GPG-KEY-vitte"
mapfile -d '' repo_rpms < <(find "$binary_repo" -maxdepth 1 -type f -name '*.rpm' -print0)
((${#repo_rpms[@]} == ${#rpms[@]})) || {
	printf 'Expected %s signed packages in the generated repository, found %s.\n' \
		"${#rpms[@]}" "${#repo_rpms[@]}" >&2
	exit 1
}
main_repo_rpm=
for package in "${repo_rpms[@]}"; do
	if [[ $(rpm -qp --qf '%{NAME}' "$package") == vitte ]]; then main_repo_rpm=$package; fi
done
[[ -n $main_repo_rpm ]] || {
	printf '%s\n' 'The signed binary repository is missing the main Vitte RPM.' >&2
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
dnf -y --repo="$repo_id" install vitte vitte-devel
test "$(rpm -q --qf '%{LICENSE}' vitte)" = 'GPL-3.0-only AND LicenseRef-VFPL-1.0'
test "$(rpm -q --qf '%{ARCH}' vitte)" = "$arch"
rpm -q --requires vitte | grep -E '^llvm-libs([[:space:](]|$)' >/dev/null
installed_files=$(rpm -ql vitte)
installed_requires=$(rpm -q --requires vitte)
grep -Fx '/usr/bin/vittec' <<<"$installed_files" >/dev/null
grep -Fx '/usr/bin/vitte-lsp' <<<"$installed_files" >/dev/null
grep -Fx '/usr/bin/vitte-fmt' <<<"$installed_files" >/dev/null
grep -Fx '/usr/bin/vitte-dbg' <<<"$installed_files" >/dev/null
devel_files=$(rpm -ql vitte-devel)
grep -Fx '/usr/lib64/libvitte.a' <<<"$devel_files" >/dev/null
grep -Fx '/usr/include/vitte/libvitte.h' <<<"$devel_files" >/dev/null
if grep -Eq '/libvitte\.so$' <<<"$devel_files"; then
	printf '%s\n' 'The devel RPM must not claim an unversioned shared-library ABI.' >&2
	exit 1
fi
if grep -Eiq '/qbe([./]|$)' <<<"$installed_files" ||
	grep -Eiq 'vitte-qbe' <<<"$installed_requires"; then
	printf '%s\n' 'LLVM candidate unexpectedly contains a QBE file or dependency.' >&2
	exit 1
fi
rpm -V vitte vitte-devel
test -x /usr/bin/vitte && test -x /usr/bin/vittec &&
	test -x /usr/bin/vitte-lsp && test -x /usr/bin/vitte-fmt &&
	test -x /usr/bin/vitte-dbg
vitte --version | grep -F "$vitte_version"
vittec -v | grep -F "$vitte_version"
vitte --help >/dev/null
vitte doctor

work=$(mktemp -d "${TMPDIR:-/tmp}/rpm-vitte-smoke.XXXXXX")
cat > "$work/hello.vit" <<'EOF'
proc main()
    println("vitte-rpm-installed",)
EOF
vitte build --output "$work/hello-built" "$work/hello.vit"
test "$("$work/hello-built")" = 'vitte-rpm-installed'
test "$(vitte run "$work/hello.vit")" = 'vitte-rpm-installed'
vitte check "$work/hello.vit"

(
	cd "$work"
	vitte package init rpm-smoke
	cd rpm-smoke
	vitte package validate
)

dnf -y --repo="$repo_id" reinstall vitte
rpm -Uvh --replacepkgs "$main_repo_rpm"
dnf -y remove vitte vitte-devel
if rpm -q vitte vitte-devel >/dev/null 2>&1; then
	printf '%s\n' 'Vitte packages remained installed after RPM removal' >&2
	exit 1
fi
installed_vitte=0
printf '%s\n' 'RPM install, metadata, compiler, doctor, package-manager, native build/run, reinstall, and removal tests passed.'
