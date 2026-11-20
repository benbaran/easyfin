# Agent requirements

These requirements apply to every automated or human-led change in this repository.

## Required change workflow

1. Begin from the latest `main`.
2. Create a new, descriptively named branch for every change.
3. Never commit, amend, rebase, or push changes directly to `main`.
4. Keep each branch and pull request focused on one change.
5. Run all relevant validation before opening the pull request.
6. Push the branch and open a pull request targeting `main`.
7. Resolve all review conversations before merging.
8. Merge only through GitHub pull requests; do not bypass branch protection.
9. Never force-push or delete `main`.

Suggested branch prefixes are `feature/`, `fix/`, `chore/`, and `docs/`.

When all required checks pass and review conversations are resolved, agents may enable GitHub auto-merge or merge the pull request automatically. Automatic completion must still use the GitHub pull request and must not bypass branch protection.

## Implementation requirements

- Make precise, complete changes that address the requested behavior.
- Preserve existing behavior unless the requested change intentionally alters it.
- Reuse shared code and existing project patterns instead of duplicating logic.
- Keep changes type-safe and avoid broad exception handling or silent failures.
- Do not commit credentials, tokens, private server URLs, or generated build artifacts.
- Update directly related documentation when behavior or setup changes.
- Avoid unrelated refactors, dependency additions, and formatting-only changes.

## iOS and tvOS requirements

- Keep shared app behavior in the existing SwiftUI and `EasyFinCore` source areas.
- Use platform conditionals only for behavior or APIs that genuinely differ.
- Keep both the iOS and tvOS targets buildable for every source change.
- Preserve Keychain-backed storage for Jellyfin sessions.

## Required validation

Run the smallest checks that cover the change. For source or project-structure changes, run the full baseline:

```sh
swift test

xcodebuild -project EasyFin.xcodeproj -scheme EasyFin \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  build CODE_SIGNING_ALLOWED=NO

xcodebuild -project EasyFin.xcodeproj -scheme EasyFinTV \
  -configuration Debug \
  -destination 'generic/platform=tvOS Simulator' \
  build CODE_SIGNING_ALLOWED=NO
```

Also run `git diff --check` before committing.

## Pull request requirements

Every pull request must:

- Explain what changed and why.
- List the validation performed.
- Use the repository pull request template.
- Remain open until all applicable checks pass and conversations are resolved.

