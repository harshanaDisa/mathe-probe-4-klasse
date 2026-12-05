# Deploying to a connected iPad

The `Deploy iOS to connected iPad` workflow runs only when manually started on
`main`. It tests the app on the target iPad, then installs the app.

## Required setup

- Register a dedicated macOS self-hosted runner for this repository. Add labels
  `macOS` and `ios-device`.
- Install Xcode and connect, unlock, and trust the target iPad on that Mac.
- Sign in to Xcode with an Apple Developer account authorized for team
  `U38ZW5P9FK`. Automatic signing must be able to provision the app for the iPad.
- Add repository Actions secret `IOS_DEVICE_UDID` with the target iPad's UDID.
- In GitHub, select **Actions → Deploy iOS to connected iPad → Run workflow** and
  choose `main`.

This repository is public. Keep the runner dedicated to trusted deployment work;
do not run pull-request code or untrusted workflows on it.
