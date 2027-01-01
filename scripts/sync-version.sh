#!/usr/bin/env bash
set -euo pipefail

root=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd -P)
for tool in curl python3 sha256sum; do
	command -v "$tool" >/dev/null 2>&1 || {
		printf 'Required synchronization tool not found: %s\n' "$tool" >&2
		exit 1
	}
done

commit_json=$(mktemp "${TMPDIR:-/tmp}/vitte-upstream-commit.XXXXXX")
version_file=$(mktemp "${TMPDIR:-/tmp}/vitte-upstream-version.XXXXXX")
archive=$(mktemp "${TMPDIR:-/tmp}/vitte-source.XXXXXX")
cleanup() { rm -f -- "$commit_json" "$version_file" "$archive"; }
trap cleanup EXIT HUP INT TERM
curl --fail --location --proto '=https' --proto-redir '=https' --tlsv1.2 \
	--connect-timeout 15 --max-time 30 --speed-time 10 --speed-limit 1024 \
	--retry 3 --retry-all-errors --header 'Accept: application/vnd.github+json' \
	--header 'X-GitHub-Api-Version: 2022-11-28' \
	--output "$commit_json" 'https://api.github.com/repos/vitte-lang/vitte/commits/main'
commit=$(python3 - "$commit_json" <<'PY'
import json
import re
import sys

with open(sys.argv[1], encoding="utf-8") as source:
    value = json.load(source).get("sha", "")
if not re.fullmatch(r"[0-9a-f]{40}", value):
    raise SystemExit("GitHub returned an invalid upstream commit SHA")
print(value)
PY
)
source_url="https://codeload.github.com/vitte-lang/vitte/tar.gz/$commit"
curl --fail --location --proto '=https' --proto-redir '=https' --tlsv1.2 \
	--connect-timeout 15 --max-time 30 --speed-time 10 --speed-limit 1024 \
	--retry 3 --retry-all-errors --output "$version_file" \
	"https://raw.githubusercontent.com/vitte-lang/vitte/$commit/VERSION"
version=$(tr -d '\r\n' < "$version_file")
[[ $version =~ ^[0-9]+([._][0-9]+)*$ ]] || {
	printf 'Unsupported upstream version format: %s\n' "$version" >&2
	exit 1
}
rpm_version=${version//_/.}
curl --fail --location --proto '=https' --proto-redir '=https' --tlsv1.2 \
	--connect-timeout 20 --max-time 300 --speed-time 30 --speed-limit 1024 \
	--retry 3 --retry-all-errors --output "$archive" "$source_url"
source_sha256=$(sha256sum "$archive" | awk '{print $1}')

python3 - "$root/SOURCES/upstream.lock" "$root/SPECS/vitte.spec" "$root/README.md" \
	"$root/CHANGELOG.md" "$root/docs/release-config.md" \
	"$version" "$rpm_version" "$commit" "$source_url" "$source_sha256" <<'PY'
import os
import pathlib
import re
import sys
import tempfile

lock_path, spec_path, readme_path, changelog_path, release_doc_path, version, rpm_version, commit, source_url, source_sha = sys.argv[1:]
lock_path = pathlib.Path(lock_path)
spec_path = pathlib.Path(spec_path)
readme_path = pathlib.Path(readme_path)
changelog_path = pathlib.Path(changelog_path)
release_doc_path = pathlib.Path(release_doc_path)

def read_values(path: pathlib.Path) -> tuple[str, dict[str, str]]:
    text = path.read_text(encoding="utf-8")
    values: dict[str, str] = {}
    for line in text.splitlines():
        if not line or line.lstrip().startswith("#"):
            continue
        key, separator, value = line.partition("=")
        if not separator or key in values:
            raise SystemExit(f"invalid or duplicate lock entry in {path}: {line}")
        values[key] = value
    return text, values

_, old = read_values(lock_path)
required = {
    "upstream_repository", "upstream_ref", "upstream_release_tag", "vitte_version",
    "vitte_rpm_version", "vitte_rpm_release", "vitte_commit", "vitte_source_url",
    "vitte_source_sha256", "backend", "llvm_min_version", "supported_fedora",
    "supported_arch", "build_requires", "runtime_requires",
    "public_signing_key_fingerprint", "public_repository_base_url", "publication_enabled",
}
if set(old) != required:
    raise SystemExit(f"upstream lock fields differ from the expected schema: missing={sorted(required-set(old))}, extra={sorted(set(old)-required)}")
if old["backend"] != "llvm" or old["publication_enabled"] != "false":
    raise SystemExit("upstream sync only updates the disabled LLVM snapshot candidate")
try:
    release = int(old["vitte_rpm_release"])
except ValueError as exc:
    raise SystemExit("invalid previous RPM release number") from exc
if version == old["vitte_version"]:
    release = release if commit == old["vitte_commit"] else release + 1
else:
    release = 1

new_values = {
    "upstream_repository": "https://github.com/vitte-lang/vitte",
    "upstream_ref": "main",
    "upstream_release_tag": "none",
    "vitte_version": version,
    "vitte_rpm_version": rpm_version,
    "vitte_rpm_release": str(release),
    "vitte_commit": commit,
    "vitte_source_url": source_url,
    "vitte_source_sha256": source_sha,
    "backend": "llvm",
    "llvm_min_version": old["llvm_min_version"],
    "supported_fedora": old["supported_fedora"],
    "supported_arch": old["supported_arch"],
    "build_requires": old["build_requires"],
    "runtime_requires": old["runtime_requires"],
    "public_signing_key_fingerprint": old["public_signing_key_fingerprint"],
    "public_repository_base_url": old["public_repository_base_url"],
    "publication_enabled": "false",
}
new_lock_lines = ["# Verified candidate snapshot configuration. Keep secrets out of this file."]
new_lock_lines.extend(f"{key}={value}" for key, value in new_values.items())
new_lock = "\n".join(new_lock_lines) + "\n"

spec = spec_path.read_text(encoding="utf-8")
spec_replacements = [
    (r"^%global upstream_version .*$", f"%global upstream_version {version}"),
    (r"^%global upstream_commit .*$", f"%global upstream_commit {commit}"),
    (r"^%global upstream_rpm_release .*$", f"%global upstream_rpm_release {release}"),
    (r"^%global llvm_min_version .*$", f"%global llvm_min_version {new_values['llvm_min_version']}"),
    (r"^Version:[ \t]*.*$", f"Version:        {rpm_version}"),
]
for pattern, replacement in spec_replacements:
    spec, count = re.subn(pattern, replacement, spec, count=1, flags=re.MULTILINE)
    if count != 1:
        raise SystemExit(f"expected exactly one RPM spec setting for {pattern}, found {count}")

start = "<!-- upstream-snapshot:start -->"
end = "<!-- upstream-snapshot:end -->"
def replace_snapshot(path: pathlib.Path, content: str) -> str:
    if content.count(start) != 1 or content.count(end) != 1:
        raise SystemExit(f"snapshot markers are missing or duplicated in {path}")
    return re.sub(
        re.escape(start) + r".*?" + re.escape(end),
        lambda _: f"{start}\n{content_block[path]}\n{end}",
        content,
        count=1,
        flags=re.DOTALL,
    )

content_block = {
    readme_path: (f"Current upstream main snapshot: {version} (RPM Version {rpm_version}, "
                  f"Release {release}), pinned to {commit}. This is a candidate snapshot; "
                  "the latest published upstream release is recorded separately below."),
    changelog_path: (f"- Prepare Vitte {version} (RPM Version {rpm_version}, Release {release}), pinned to {commit}.\n"
                     f"- Package the upstream LLVM backend with LLVM {new_values['llvm_min_version']} or newer; remove the QBE subpackage.\n"
                     "- Keep production publication disabled and use ephemeral signing keys in local dry-runs."),
    release_doc_path: (f"Candidate pin: {version}, RPM Version {rpm_version}, Release {release}; upstream main commit {commit}; "
                       f"codeload SHA-256 {source_sha}; LLVM {new_values['llvm_min_version']} or newer."),
}
readme = replace_snapshot(readme_path, readme_path.read_text(encoding="utf-8"))
changelog = replace_snapshot(changelog_path, changelog_path.read_text(encoding="utf-8"))
release_doc = replace_snapshot(release_doc_path, release_doc_path.read_text(encoding="utf-8"))

outputs = {
    lock_path: new_lock,
    spec_path: spec,
    readme_path: readme,
    changelog_path: changelog,
    release_doc_path: release_doc,
}
temps: dict[pathlib.Path, pathlib.Path] = {}
originals = {path: path.read_bytes() for path in outputs}
try:
    for path, content in outputs.items():
        fd, name = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=path.parent)
        temp = pathlib.Path(name)
        temps[path] = temp
        with os.fdopen(fd, "w", encoding="utf-8", newline="") as destination:
            destination.write(content)
            destination.flush()
            os.fsync(destination.fileno())
    for path, temp in temps.items():
        os.replace(temp, path)
except Exception:
    for path, content in originals.items():
        fd, name = tempfile.mkstemp(prefix=f".{path.name}.restore.", dir=path.parent)
        with os.fdopen(fd, "wb") as destination:
            destination.write(content)
            destination.flush()
            os.fsync(destination.fileno())
        os.replace(name, path)
    raise
finally:
    for temp in temps.values():
        temp.unlink(missing_ok=True)

print(f"Synchronized unpublished Vitte snapshot {version} ({commit}), RPM {rpm_version}-{release}; publication remains disabled.")
PY
