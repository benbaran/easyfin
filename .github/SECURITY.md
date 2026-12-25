# Security policy

## Supported versions

Only the latest version on `main` is currently supported.

## Reporting a vulnerability

Do not open a public issue for suspected vulnerabilities, especially reports involving Jellyfin credentials, access tokens, private server addresses, playback URLs, or Keychain data.

On the repository's **Security** tab, choose **Report a vulnerability**. Only the maintainers can see the report. Include:

- A clear description and impact
- Reproduction steps or a proof of concept
- Affected platform and version
- Any relevant logs with secrets and private addresses removed

You will receive an acknowledgement as soon as reasonably possible. Public disclosure should wait until a fix is available.

## Automated checks

- Secret scanning looks for credentials in the repository, and push protection blocks a push that contains one. If a push is blocked, remove the credential and replace it at its source; don't bypass the block.
- Code scanning checks the GitHub workflows and Ruby scripts on every pull request, and the app's Swift code every week. Results appear only on the repository's private Security tab.
- Dependabot opens pull requests for outdated or vulnerable dependencies.
