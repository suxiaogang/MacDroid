# MacDroid

A lightweight macOS app for browsing and transferring files between your Mac and an Android device over ADB. Native SwiftUI, dual-pane layout, no full Xcode required to build.

## Features

**File management**
- Dual-pane browser: Mac and Android side by side, with breadcrumb navigation and hidden-files toggle
- Quick access menu in both panes: Downloads, Documents, Desktop, iCloud Drive (Mac) / Camera, Screenshots, DCIM and more (Android) — only folders that actually exist are listed
- Full current path shown next to each pane title (hover for the complete path, select to copy)
- Upload / download with live progress (multiple transfers queued)
- Create folders, delete (Mac deletions go to Trash), and reveal in Finder
- Rename files and folders on the Android device
- Click the Size header to sort either pane: descending → ascending → back to default (folders always on top)
- Second-precision modification timestamps on both sides

**Wireless & multiple devices**
- Wireless connection over Wi‑Fi (`adb tcpip 5555`): connect once over USB, then unplug the cable — the app keeps using the wireless device
- USB and Wi‑Fi devices can be connected at the same time, and several wireless devices at once. Switch the active device from the device menu next to the Android pane title
- Devices connected over wireless are remembered; at launch the app reconnects them automatically even if the phone's IP address changed (local subnet scan, verified by device serial)
- The wireless capsule menu lets you enable wireless for a USB device, disconnect a specific device, or enter an address manually
- Header capsules show connected device names and addresses (e.g. `MEIZU 20 Pro (192.168.7.169:5555)`) with icons colored by connection state

**Android tools**
- One-click screenshot saved straight to your Mac — set a default save folder in Settings to skip the dialog, with an in-app toast on success
- Installed apps view: search, filter user apps, sort, export APKs, uninstall, view package details, copy package name

**Device insights**
- Storage usage bars for both Mac volumes and the device
- Device info at a glance: model, Android version, CPU, battery

**General**
- 8 languages: English, 简体中文, 繁體中文, 日本語, 한국어, Deutsch, Français, Español — switch instantly in Settings; file sizes follow the UI language too
- Universal binary (Apple Silicon + Intel), built with Xcode Command Line Tools only

## Requirements

- macOS 14.0 or later
- [ADB (platform-tools)](https://developer.android.com/tools/releases/platform-tools) installed
- USB debugging enabled on your Android device

If `adb` isn't found automatically, set its path in **Settings → adb**.

## Build & Run

```bash
./build.sh
open MacDroid.app
```

This produces `MacDroid.app` as a Universal binary (arm64 + x86_64), ad-hoc signed. Move it to `/Applications` if you like.

## Usage

1. Connect your Android device via USB and allow USB debugging when prompted.
2. Launch MacDroid — the device is detected automatically.
3. Browse both panes, select items, and use the action buttons at the bottom of each pane to transfer or manage files.
4. For wireless: click the Wi‑Fi capsule in the header, choose your device (once USB is attached), then unplug the cable. A second device can be connected the same way.

## Screenshot

![MacDroid app window](screenshots/shot-1.png)

## Troubleshooting

**"MacDroid is damaged and can't be opened"** — macOS adds a quarantine flag when the app is downloaded or copied from another machine, which ad-hoc signed apps don't satisfy. Two ways to fix it:

- **System Settings → Privacy & Security**: scroll down and click **Open Anyway** next to the MacDroid message (appears after a blocked launch attempt).
- Or remove the quarantine flag manually:

  ```bash
  xattr -cr /Applications/MacDroid.app
  ```

The `xattr -cr` step is already built into `build.sh`, so a locally built app opens without either workaround.