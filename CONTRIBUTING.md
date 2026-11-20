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

Run the checks relevant to the files changed. For the EasyFin app, the baseline checks are:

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

Keep pull requests focused and describe both the reason for the change and how it was verified.
