#!/usr/bin/env python3
"""Fast static and argument-boundary regression checks for RPM release tooling."""

from __future__ import annotations

import re
import subprocess
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


def fail(message: str) -> None:
    raise SystemExit(f"release-readiness check failed: {message}")


def read_lock() -> dict[str, str]:
    values: dict[str, str] = {}
    for line in (ROOT / "SOURCES/upstream.lock").read_text(encoding="utf-8").splitlines():
        if not line or line.lstrip().startswith("#"):
            continue
        key, separator, value = line.partition("=")
        if not separator or key in values:
            fail(f"invalid or duplicated upstream.lock entry: {line}")
        values[key] = value
    expected = {
        "upstream_repository", "upstream_ref", "upstream_release_tag",
        "vitte_version", "vitte_rpm_version", "vitte_rpm_release",
        "vitte_commit", "vitte_source_url", "vitte_source_sha256", "backend",
        "llvm_min_version", "supported_fedora", "supported_arch",
        "build_requires", "runtime_requires", "public_signing_key_fingerprint",
        "public_repository_base_url", "publication_enabled",
    }
    if set(values) != expected:
        fail(f"lock schema differs: missing={sorted(expected-set(values))}, extra={sorted(set(values)-expected)}")
    if values["vitte_rpm_version"] != values["vitte_version"].replace("_", "."):
        fail("RPM Version does not match the normalized upstream version")
    if not re.fullmatch(r"[1-9][0-9]*", values["vitte_rpm_release"]):
        fail("RPM Release must be a positive numeric sequence")
    if not re.fullmatch(r"[0-9a-f]{40}", values["vitte_commit"]):
        fail("upstream commit is not a full SHA-1")
    if not re.fullmatch(r"[0-9a-f]{64}", values["vitte_source_sha256"]):
        fail("source archive checksum is not SHA-256")
    if values["vitte_source_url"] != (
        "https://codeload.github.com/vitte-lang/vitte/tar.gz/" + values["vitte_commit"]
    ):
        fail("source URL is not pinned to the locked commit")
    if values["backend"] != "llvm" or values["publication_enabled"] != "false":
        fail("candidate must use LLVM with publication disabled")
    if values["supported_fedora"] != "45":
        fail("candidate targets must match the verified LLVM 23.1.8 Fedora release")
    if values["public_signing_key_fingerprint"] != "unconfigured":
        fail("no verified public signing fingerprint is recorded")
    if values["public_repository_base_url"] != "unconfigured":
        fail("no verified public repository URL is recorded")
    return values


def check_workflow() -> None:
    workflow = (ROOT / ".github/workflows/publish.yml").read_text(encoding="utf-8")
    run_blocks = re.findall(r"(?m)^        run: \|\n((?:          [^\n]*\n)*)", workflow)
    if not run_blocks:
        fail("publish workflow run block was not found")
    if any("${{ inputs." in block for block in run_blocks):
        fail("workflow_dispatch input is interpolated into shell source")
    for required in (
        "if: github.ref == 'refs/heads/main'",
        "ref: main",
        'build=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$BUILD_RUN_ID")',
        'tests=$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/test.yml/runs?head_sha=$commit&per_page=100")',
        'test_run=$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$test_run_id/jobs?per_page=100")',
        "test \"$(jq -r '.event' <<<\"$build\")\" = push",
        "test \"$(jq -r '.head_branch' <<<\"$build\")\" = main",
        "head_repository.full_name",
        "Fedora 45 / x86_64",
        "Fedora 45 / aarch64",
        "rpm-fedora-45-x86_64",
        "rpm-fedora-45-aarch64",
        "scripts/publish-dry-run.sh",
    ):
        if required not in workflow:
            fail(f"publish workflow is missing a required guard or target: {required}")
    if "headRepository" in workflow or "gh run view" in workflow or "gh run list" in workflow:
        fail("publication evidence lookup uses unsupported GitHub CLI JSON fields")
    if "Fedora 44" in workflow or "rpm-fedora-44" in workflow:
        fail("publication must not use a Fedora 44 artifact below the LLVM minimum")
    if "pages: write" in workflow.lower() or "id-token: write" in workflow.lower():
        fail("dry-run workflow has deployment permissions")
    if "secrets." in workflow:
        fail("dry-run workflow accesses production secrets")
    if "environment:" in workflow:
        fail("dry-run workflow must not enter a production environment")

    tests = (ROOT / ".github/workflows/test.yml").read_text(encoding="utf-8")
    for fedora in ("45",):
        for arch in ("x86_64", "aarch64"):
            if f"fedora: {fedora}" not in tests or f"arch: {arch}" not in tests:
                fail(f"install-test matrix is missing Fedora {fedora} {arch}")
    build = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
    if "fedora:44" in build or "fedora-44" in build or "fedora:44" in tests:
        fail("Fedora 44 cannot satisfy the compiler's LLVM 23.1.8 minimum")

    dry_run = (ROOT / "scripts/publish-dry-run.sh").read_text(encoding="utf-8")
    if "fedora=45" not in dry_run or "for arch in x86_64 aarch64; do" not in dry_run or "repo_count == 2" not in dry_run:
        fail("publication dry-run target count does not match Fedora 45's two architectures")


def check_scripts() -> None:
    spec = (ROOT / "SPECS/vitte.spec").read_text(encoding="utf-8")
    if "License:        GPL-3.0-only AND LicenseRef-VFPL-1.0" not in spec:
        fail("RPM license expression changed")
    if re.search(r"(?im)^(?:BuildRequires|Requires|Source[0-9]*|%package).*qbe", spec):
        fail("candidate spec still depends on QBE")
    if "llvm-devel >= %{llvm_min_version}" not in spec or "llvm-libs%{?_isa} >= %{llvm_min_version}" not in spec:
        fail("LLVM build/runtime dependency is missing from the spec")
    if "%package devel" not in spec or "no versioned SONAME" not in spec:
        fail("unstable shared ABI must not be published as a runtime library")

    build = (ROOT / "scripts/build.sh").read_text(encoding="utf-8")
    if "--max-time 300" not in build or "--connect-timeout" not in build:
        fail("build download lacks bounded network timeouts")
    if "RPM_VITTE_SOURCE_ARCHIVE" not in build or 'cp -- "$RPM_VITTE_SOURCE_ARCHIVE"' not in build:
        fail("offline builds must still accept only a checksum-verified local source archive")
    if 'find "$work/RPMS"' not in build:
        fail("build output validation must inspect only this build's artifacts")
    for package in ("vitte-devel", "vitte-debuginfo", "vitte-debugsource"):
        if package not in build:
            fail(f"build output validation does not account for Fedora's {package} subpackage")
    if 'cp "${binary_rpms[@]}"' not in build:
        fail("build artifacts must retain all validated binary RPMs")
    if 'package_names[vitte-devel]' not in build:
        fail("build output must require the Vitte devel RPM")
    if 'rpmlint --rpmlintrc "$root/SOURCES/vitte.rpmlintrc"' not in build:
        fail("RPM lint must use only the documented static-archive false-positive filter")
    rpmlintrc = (ROOT / "SOURCES/vitte.rpmlintrc").read_text(encoding="utf-8")
    if "readelf-failed .*libvitte\\.a" not in rpmlintrc:
        fail("static archive lint exception is not narrowly scoped")

    publish = (ROOT / "scripts/publish.sh").read_text(encoding="utf-8")
    if "vitte|vitte-devel|vitte-debuginfo|vitte-debugsource" not in publish:
        fail("publication does not validate the main and generated debug RPMs")
    if '[[ -n ${package_names[vitte]:-} ]]' not in publish:
        fail("publication does not require the main Vitte RPM")
    if '[[ -n ${package_names[vitte-devel]:-} ]]' not in publish:
        fail("publication does not require the Vitte devel RPM")

    test = (ROOT / "scripts/test.sh").read_text(encoding="utf-8")
    if "flock -n 9" not in test:
        fail("system-wide install test has no concurrency lock")
    if "vitte|vitte-devel|vitte-debuginfo|vitte-debugsource" not in test:
        fail("install tests do not account for the devel and generated debug RPMs")
    if "install vitte vitte-devel" not in test:
        fail("install tests must exercise the devel subpackage")
    if 'package_names[vitte-devel]' not in test:
        fail("install tests must require the devel RPM artifact")
    if re.search(r"\b(?:install|remove)\s+vitte-qbe\b", test):
        fail("install test still expects the removed QBE package")

    sync = (ROOT / "scripts/sync-version.sh").read_text(encoding="utf-8")
    if "--max-time 30" not in sync or "--max-time 300" not in sync:
        fail("upstream synchronization requests lack total-duration limits")
    if "release + 1" not in sync:
        fail("successive snapshots do not monotonically increment RPM Release")

    with tempfile.TemporaryDirectory(prefix="vitte-rpm-input-check-") as directory:
        marker = Path(directory) / "injected"
        invalid_target = f"fedora/45/x86_64;touch {marker}"
        result = subprocess.run(
            [
                "bash", str(ROOT / "scripts/publish.sh"), "--dry-run",
                "--input-dir", directory, "--target", invalid_target,
                "--site-dir", str(Path(directory) / "site"),
            ],
            capture_output=True,
            text=True,
            check=False,
        )
        if result.returncode == 0 or marker.exists():
            fail("untrusted repository target was accepted or executed")
        if "Unsupported repository target path" not in result.stderr:
            fail("invalid repository target did not fail at validation")


def main() -> None:
    read_lock()
    check_workflow()
    check_scripts()
    print("RPM release configuration and security regression checks passed.")


if __name__ == "__main__":
    main()
