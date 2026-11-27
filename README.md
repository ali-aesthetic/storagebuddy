# StorageBuddy

A free, open-source Mac app that shows what's filling your disk and clears it safely.

**It never permanently deletes anything.** Cleaned files are moved to a `to delete` folder on your Desktop (or the Trash, your choice). You empty it yourself.

![Overview](screenshots/overview.png)

## What it does

- **Free space at a glance**: big number, a colour level, and free space in the menu bar.
- **What fills your Mac**: a donut chart (Apps, Movies, Photos, Documents, and more).
- **Clean Up**: one button per usual space hog (app caches, Xcode files, AI tool downloads…).
- **Big Files**: finds files over 300 MB. Move them to the bin or to an external drive.
- **External drive**: pick any drive. Files are copied, checked file by file, and only then is the Mac copy moved to the bin.
- **Put back**: every move can be undone from History.
- **Days until full**: learns your pace.

| Clean Up | Big Files |
|---|---|
| ![Clean Up](screenshots/cleanup.png) | ![Big Files](screenshots/bigFiles.png) |

## Install

1. Download `StorageBuddy-0.1.dmg` from the [Releases](../../releases) page.
2. Open it and drag **StorageBuddy** into **Applications**.
3. The app is **not signed** with an Apple developer certificate. The first time, **right-click the app → Open → Open**. (If macOS still blocks it: System Settings → Privacy & Security → "Open Anyway".)

Needs macOS 26 or newer.

## Build it yourself

```bash
git clone https://github.com/ali-aesthetic/storagebuddy.git
cd storagebuddy
./build.sh --open
```

Tests: `swift test` and `tools/selftest.sh`.

## Notes

- Everything stays on your Mac. No account, no network, no tracking.
- The cleanup list in `Sources/StorageBuddyKit/Catalog.swift` is easy to edit.
- Use at your own risk. Read what a button does before you press it.

## Licence

[MIT](LICENSE)
