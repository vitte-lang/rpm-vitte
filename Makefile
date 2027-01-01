.PHONY: build test sync-version check

build:
	bash scripts/build.sh

test:
	bash scripts/test.sh

sync-version:
	bash scripts/sync-version.sh

check:
	bash -n scripts/build.sh scripts/test.sh scripts/sign.sh scripts/publish.sh scripts/publish-dry-run.sh scripts/sync-version.sh
	shellcheck scripts/build.sh scripts/test.sh scripts/sign.sh scripts/publish.sh scripts/publish-dry-run.sh scripts/sync-version.sh
	actionlint .github/workflows/*.yml
	python3 scripts/check_release_readiness.py
