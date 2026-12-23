#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
for tool in curl git python3 sha256sum; do
	command -v "$tool" >/dev/null 2>&1 || {
		printf 'Required synchronization tool not found: %s\n' "$tool" >&2
		exit 1
	}
done

commit=$(git ls-remote https://github.com/vitte-lang/vitte.git refs/heads/main | awk 'NR == 1 {print $1}')
[[ $commit =~ ^[0-9a-f]{40}$ ]] || {
	printf '%s\n' 'Unable to resolve the upstream main commit.' >&2
	exit 1
}
version=$(curl --fail --location --proto '=https' --proto-redir '=https' --tlsv1.2 \
	"https://raw.githubusercontent.com/vitte-lang/vitte/$commit/VERSION")
[[ $version =~ ^[0-9]+([._][0-9]+)*$ ]] || {
	printf 'Unsupported upstream version format: %s\n' "$version" >&2
	exit 1
}
rpm_version=${version//_/.}
archive=$(mktemp "${TMPDIR:-/tmp}/vitte-source.XXXXXX")
cleanup() {
	rm -f -- "$archive"
}
trap cleanup EXIT HUP INT TERM
curl --fail --location --proto '=https' --proto-redir '=https' --tlsv1.2 \
	--output "$archive" "https://codeload.github.com/vitte-lang/vitte/tar.gz/$commit"
source_sha256=$(sha256sum "$archive" | awk '{print $1}')

python3 - "$root/SOURCES/upstream.lock" "$root/SPECS/vitte.spec" \
	"$version" "$rpm_version" "$commit" "$source_sha256" <<'PY'
import pathlib
import re
import sys

lock_path, spec_path, version, rpm_version, commit, source_sha = sys.argv[1:]
lock = pathlib.Path(lock_path)
spec = pathlib.Path(spec_path)

def update_lock(text: str) -> str:
    values = {
        "vitte_version": version,
        "vitte_rpm_version": rpm_version,
        "vitte_commit": commit,
        "vitte_source_sha256": source_sha,
    }
    for key, value in values.items():
        pattern = rf"^{re.escape(key)}=.*$"
        text, count = re.subn(pattern, f"{key}={value}", text, flags=re.MULTILINE)
        if count != 1:
            raise SystemExit(f"expected exactly one {key} lock entry, found {count}")
    return text

lock.write_text(update_lock(lock.read_text(encoding="utf-8")), encoding="utf-8")
text = spec.read_text(encoding="utf-8")
replacements = [
    (r"^%global upstream_version .*$", f"%global upstream_version {version}"),
    (r"^%global upstream_commit .*$", f"%global upstream_commit {commit}"),
    (r"^Version:[ \t]*.*$", f"Version:        {rpm_version}"),
    (r"^Release:[ \t]*.*$", f"Release:        0.1.git{commit[:7]}%{{?dist}}"),
]
for pattern, replacement in replacements:
    text, count = re.subn(pattern, replacement, text, count=1, flags=re.MULTILINE)
    if count != 1:
        raise SystemExit(f"expected one spec setting for {pattern}, found {count}")
spec.write_text(text, encoding="utf-8")
PY

printf 'Synchronized Vitte %s (%s), normalized RPM version %s.\n' "$version" "$commit" "$rpm_version"
