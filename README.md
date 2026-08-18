<img src="docs/squirrel-transparent.png" alt="Kernut squirrel" width="42" align="middle"> <strong><font size="22">Kernut</font></strong>

Kernut is a native macOS menu-bar utility for managing AWS IAM Identity Center (AWS SSO) sessions and profiles.

It discovers local AWS CLI profiles, shows session health and remaining time, and lets you start an explicit `aws sso login` flow without handling passwords or credentials itself.

**Requirements**

- macOS
- Xcode
- AWS CLI v2
- AWS IAM Identity Center profiles configured in `~/.aws/config`

**Build and run**

Open `Kernut.xcodeproj` in Xcode, select the **Kernut** scheme, and run it. Kernut appears in the menu bar and reads AWS configuration locally.

To configure an SSO profile with the AWS CLI:

```bash
aws configure sso
aws sso login --profile <profile-name>
```

**Tests**

Run the fixture-based parser tests with **⌘U** in Xcode, or:

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
xcodebuild test \
  -project Kernut.xcodeproj \
  -scheme Kernut \
  -only-testing:KernutTests \
  -destination 'platform=macOS'
```

**Privacy and security**

Kernut is local-first. It does not have a backend, account system, or telemetry requirement. It delegates authentication to the installed AWS CLI, never asks for AWS passwords, and does not send AWS configuration or credentials to an external service.

**Status**

Kernut is an open-source macOS utility for AWS SSO session management. It includes menu-bar presentation, AWS CLI detection, profile discovery, SSO cache status, explicit login, automatic status monitoring, and fixture-based parser tests.

**License**

MIT License. See the repository license file.
