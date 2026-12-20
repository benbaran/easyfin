# Contributing

All repository changes must follow the branch and pull request workflow. Automated agents must also follow the consolidated requirements in [AGENTS.md](AGENTS.md).

## Workflow

1. Start from an up-to-date `main`.
2. Create a focused branch using a descriptive prefix such as `feature/`, `fix/`, `chore/`, or `docs/`.
3. Make and verify the change on that branch.
4. Push the branch to GitHub.
5. Open a pull request targeting `main`.
6. Merge only through the GitHub pull request.

Direct pushes and force pushes to `main` are not permitted. Do not merge a pull request until its required status checks pass and all review conversations are resolved.

## Before opening a pull request

Install the shared local validation gate once per clone:

```sh
brew bundle
make install-hooks
```

Run the full validation suite before opening a pull request:

```sh
make validate
```

This is the same command invoked by GitHub Actions and the local pre-push hook. It runs SwiftLint, enforces 85% line coverage for testable `EasyFinCore` sources, and runs the iOS and Apple TV UI tests concurrently on separate simulators. GitHub requires the `Validate iOS and Apple TV` check to pass before a pull request can be merged.

Keep pull requests focused and describe both the reason for the change and how it was verified.
