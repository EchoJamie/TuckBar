#!/bin/bash
set -euo pipefail
PROJECT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_DIR"
swift build -Xswiftc -warnings-as-errors
swift run --skip-build TuckBar --self-check
for script in scripts/*.sh; do bash -n "$script"; done
git diff --check
git diff --cached --check
# Include new files: this repository may not have an initial commit yet.
while IFS= read -r -d '' path; do
    # --no-index also returns 1 for an ordinary difference without errors.
    git diff --no-index --check -- /dev/null "$path" || {
        check_status=$?
        if [[ "$check_status" -ne 1 ]]; then exit "$check_status"; fi
    }
done < <(git ls-files --others --exclude-standard -z)
