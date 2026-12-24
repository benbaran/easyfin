#!/usr/bin/env bash

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
while IFS= read -r variable; do
    unset "$variable"
done < <(git rev-parse --local-env-vars)
test_dir="$(mktemp -d "${TMPDIR:-/tmp}/cinewisp-pre-push-test.XXXXXX")"
trap 'rm -rf "$test_dir"' EXIT
mkdir -p "$test_dir/repo/.githooks" "$test_dir/repo/Scripts"
cp "$repo_root/.githooks/pre-push" "$test_dir/repo/.githooks/"
cat >"$test_dir/repo/Scripts/validate.sh" <<'EOF'
#!/usr/bin/env bash
echo "Unexpected local validation" >&2
exit 99
EOF
chmod +x "$test_dir/repo/Scripts/validate.sh"
cd "$test_dir/repo"
git init -q
git checkout -qb main
git config core.hooksPath .githooks
git add .
git -c user.name=Test -c user.email=test@example.invalid \
    -c commit.gpgsign=false commit -qm fixture \
    -m 'Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>'
git init --bare -q "$test_dir/remote.git"
git remote add origin "$test_dir/remote.git"

if git push origin main >"$test_dir/output" 2>&1; then
    echo "Expected a push from main to be blocked." >&2
    exit 1
fi
grep -q 'Push blocked:' "$test_dir/output"
git checkout -qb feature/test
git push -u origin feature/test >"$test_dir/output" 2>&1 || {
    cat "$test_dir/output" >&2
    exit 1
}
if [[ "$(git --git-dir="$test_dir/remote.git" rev-parse refs/heads/feature/test)" != "$(git rev-parse HEAD)" ]]; then
    echo "Expected the feature branch to be pushed without local validation." >&2
    exit 1
fi
echo "Main-branch protection checks passed."
