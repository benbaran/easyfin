# Agent requirements

These requirements apply to every automated or human-led change in this repository.

## Required change workflow

1. Begin from the latest `main`.
2. Create a new, descriptively named branch for every change; never reuse a branch from a previous change.
3. Never commit, amend, rebase, or push changes directly to `main`.
4. Keep each branch and pull request focused on one change.
5. Run focused checks when useful; do not wait for full local validation before pushing or opening the pull request. Required GitHub validation must pass before merge.
6. Automatically push the branch and open a pull request targeting `main` without asking for additional permission.
7. Resolve all review conversations before merging.
8. Merge only through GitHub pull requests; do not bypass branch protection.
9. Never force-push or delete `main`.
10. Delete the feature branch locally and on GitHub after its pull request is merged or closed, unless it is intentionally retained for active follow-up work.

Suggested branch prefixes are `feature/`, `fix/`, `chore/`, and `docs/`.

When all required checks pass and review conversations are resolved, agents must automatically complete the pull request by merging it through GitHub or enabling GitHub auto-merge, without asking for additional permission. Do not stop after pushing the branch or opening the pull request. Verify that it merged and complete branch cleanup before starting the next change. If validation, review, or branch protection blocks completion, report the blocker and keep the pull request open; never bypass a failing check or branch protection.

Dependabot pull requests may be automatically rebase-requested when stale and may have squash auto-merge enabled. Their required validation checks and all branch protection requirements must still pass before GitHub merges them.

## Implementation requirements

- The main product goal is an application that is simple and intuitive for non-technical users.
- All UI must be "grandma-friendly": understandable at a glance by someone with no networking, server, or media-platform knowledge.
- Default UI must avoid unexplained terms such as Jellyfin, server address, IP address, port, protocol, codec, URL, container, transcode, or token.
- Hide technical values behind an explicit Details or Advanced action; never require a non-technical user to read them to continue.
- Prefer familiar Apple patterns, plain language, sensible defaults, and one clear primary action per screen.
- Hide protocol, codec, networking, and server-administration complexity unless advanced users explicitly request it.
- Use progressive disclosure: solve the common path immediately and place uncommon configuration in secondary settings.
- Never make users interpret raw technical errors; explain what happened, what they can try, and how to recover.
- Favor automatic discovery, Quick Connect, and guided choices over manual entry while always retaining an accessible fallback.
- Make precise, complete changes that address the requested behavior.
- Add focused automated tests alongside every behavior change, bug fix, and testable integration change.
- Add or update automated UI tests for applicable user-interface and interaction changes.
- Keep Demo Mode and `make demo` current with every user-visible feature so the live walkthrough represents the latest app capabilities.
- When a feature cannot be represented in Demo Mode, document the limitation and the manual preview path in the pull request.
- When a change cannot be practically automated (for example, device-only UI or Apple entitlement behavior), document the manual verification and reason in the pull request.
- Preserve existing behavior unless the requested change intentionally alters it.
- Reuse shared code and existing project patterns instead of duplicating logic.
- Put new code where [docs/where-code-belongs.md](docs/where-code-belongs.md) says, and split a file that reaches a size limit instead of raising the limit.
- Keep changes type-safe and avoid broad exception handling or silent failures.
- Do not commit credentials, tokens, private server URLs, or generated build artifacts.
- Keep third-party GitHub Actions pinned to immutable commit SHAs; Dependabot may update them through pull requests.
- Do not add dependencies with known critical or high-severity vulnerabilities.
- Route suspected security vulnerabilities through private vulnerability reporting, never public issues.
- Update directly related documentation when behavior or setup changes.
- Keep `docs/recommended-features.md` and `docs/client-feature-checklist.md` current in the same pull request as any feature, product-scope, or roadmap change.
- Mark completed checklist items only after implementation is verified, and add newly discovered requirements or constraints instead of leaving the roadmap stale.
- Avoid unrelated refactors, dependency additions, and formatting-only changes.

## iOS and tvOS requirements

- Keep shared app behavior in the existing SwiftUI and `CinewispCore` source areas.
- Use platform conditionals only for behavior or APIs that genuinely differ.
- Keep both the iOS and tvOS targets buildable for every source change.
- Preserve Keychain-backed storage for Jellyfin sessions.

## Required validation

Required validation runs on GitHub pull requests. Do not run the full suite automatically on push or require it before opening a pull request. Run the smallest local checks that cover the change when useful. The full local suite remains available for explicit verification or troubleshooting:

```sh
make validate
```

This checks patch whitespace, runs SwiftLint, enforces at least 85% line coverage for the testable `CinewispCore` sources, executes the iOS UI tests, and builds tvOS. Platform-specific Keychain and UDP adapters are excluded from coverage because they require device integration. Install development tools with `brew bundle` and the lightweight main-branch protection hook with `make install-hooks` in each clone. Do not bypass a failing GitHub validation gate; local failures must be investigated, not hidden.

## Pull request requirements

Every pull request must:

- Explain what changed and why.
- List the validation performed.
- Use the repository pull request template.
- Meet the required 85% `CinewispCore` line coverage threshold.
- Pass the required `Validate iOS and Apple TV` GitHub Actions check.
- Remain open until all applicable checks pass and conversations are resolved.

