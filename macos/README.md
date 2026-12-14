# NetStatus for macOS

A native macOS menu bar app that shows live network speed — no terminal needed.

```
↓12.3 MB ↑1.2 MB      ← menu bar
```

Click the menu bar item for a detail panel: download/upload cards with peak,
gauge and sparkline, per-interface breakdown, today/boot cumulative totals,
plus settings (interfaces, refresh interval, launch at login, speed alerts).

## Requirements

- macOS 13 or later
- Swift 5.9+ toolchain (CommandLineTools is enough — no Xcode required)
- No root, no special permissions (notifications are optional)

## Build & run

```bash
./build.sh              # debug build, ad-hoc signed
./build.sh --release    # release build
open build/NetStatus.app
```

The app is a menu bar agent (`LSUIElement`): it has no Dock icon and no
window — look at the right side of the menu bar. Quit from the panel.

## Statistics

- **Scope**: physical interfaces only. An interface counts when it is an
  `en*` device that is up/running **and** holds a routable IPv4 address —
  inactive built-in port groups (en1…en6 on recent Macs) also report
  `IFF_RUNNING`, so the address check is what excludes them. VPN/tunnel
  interfaces (`utun*` etc.) are excluded — their traffic is already counted on the
  underlying physical interface, so nothing is double-counted.
  Manual interface selection in Settings takes precedence over auto-detection.
- **Units**: MB/s (bytes), fixed.
- **Cumulative totals**: session (since launch), today (persisted, resettable),
  boot (kernel counters).

## Distribution

For personal use the ad-hoc signature from `build.sh` is enough. To distribute:

```bash
# 1. Sign with a Developer ID certificate (hardened runtime + timestamp)
SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build.sh --release

# 2. Notarize (one-time keychain profile setup: xcrun notarytool store-credentials)
xcrun notarytool submit build/NetStatus.app --keychain-profile netstatus --wait

# 3. Staple
xcrun stapler staple build/NetStatus.app
```

Unsigned/ad-hoc builds handed to another Mac need a right-click → Open the
first time (Gatekeeper).

Before distributing, change `CFBundleIdentifier` in `Info.plist` to your own
reverse-domain id (currently `com.netstatus.menubar`, a placeholder).

## Relationship to the Python TUI

This directory is fully self-contained and shares no code with the Python
`netstatus/` TUI at the repo root. Both read the same kernel counters
(`getifaddrs` / `psutil.net_io_counters`), so numbers agree — a useful
cross-check when debugging.

See `REQUIREMENTS.md` (what & why) and `PLAN.md` (how) for details.

## License

MIT
