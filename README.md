# Cursomo

A small macOS menu bar app that shows how much of your Cursor plan you've used this month.

Click the ring in the menu bar to see usage, spend by day, models, recent requests and a projection for the rest of the billing cycle. Cursomo is an independent project and isn't affiliated with Cursor.

## Install

1. Download **Cursomo.dmg** from the [latest release](https://github.com/alfital2/cursomo/releases/latest).
2. Open it and drag **Cursomo** into **Applications**.
3. Open Cursomo from Applications, then click its icon in the menu bar and sign in to Cursor.

Needs macOS 14 or later. Works on Apple silicon and Intel Macs.

### If macOS says it can't check the app

Until the releases are notarized by Apple, macOS may block the first launch. Either:

- Open **System Settings > Privacy & Security**, scroll down and click **Open Anyway** next to Cursomo, or
- Run this once in Terminal:

```
xattr -dr com.apple.quarantine /Applications/Cursomo.app
```

## Updates

Cursomo checks for new versions once a day and asks before installing. You can also click the download arrow in the popover to check right away. Updates are signed, and the app only installs updates signed with the project's key.

## Privacy

Signing in opens Cursor's own sign-in page in a small window. Cursomo keeps the resulting session in a file only your user can read, under `~/Library/Application Support/Cursomo`, and only sends it to cursor.com to read your usage.

## Build from source

```
./build.sh
```

This builds `Cursomo.app`, `Cursomo.zip` and `Cursomo.dmg`. It signs with your Developer ID if one is in your keychain, otherwise ad-hoc. `./notarize.sh` also notarizes and staples the app.

## Releasing

Push a tag like `v1.2.0`, or publish a release with such a tag on GitHub. The GitHub Actions workflow builds the app, signs the update for Sparkle, and publishes a release with the dmg, the zip and `appcast.xml`, which installed copies read to find updates.

If the release already has any of those files, the workflow leaves them alone. To ship a build notarized on your own Mac, create the release with all three files attached.

Repository secrets used by the workflow:

| Secret | Needed for |
| --- | --- |
| `SPARKLE_PRIVATE_KEY` | Signing updates (required for releases) |
| `APPLE_CERTIFICATE_P12_BASE64`, `APPLE_CERTIFICATE_PASSWORD` | Signing with a Developer ID (optional) |
| `APPLE_ID`, `APPLE_TEAM_ID`, `APPLE_APP_PASSWORD` | Notarizing (optional, needs the certificate too) |
