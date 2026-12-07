<div align="center">

<img src="design/AppIcon-1024.png" width="128" alt="Rlogs icon" />

# Rlogs

**Local macOS network inspector for Flutter apps.**
iOS simulator · Android emulator · physical devices · HTTP + socket.io

<br />

<a href="https://github.com/raffazatyan/Rlogs/releases/latest/download/Rlogs.zip">
  <img src="https://img.shields.io/badge/Download_for_macOS-000000?style=for-the-badge&logo=apple&logoColor=white" alt="Download for macOS" height="48" />
</a>

<br />

[![Latest release](https://img.shields.io/github/v/release/raffazatyan/Rlogs?style=flat-square&label=version)](https://github.com/raffazatyan/Rlogs/releases/latest)
![macOS 14+](https://img.shields.io/badge/macOS-14%2B-blue?style=flat-square)
![Swift](https://img.shields.io/badge/Swift-6-orange?style=flat-square&logo=swift&logoColor=white)

</div>

---

## Install

1. **[Download Rlogs.zip](https://github.com/raffazatyan/Rlogs/releases/latest/download/Rlogs.zip)** and unzip it.
2. Move `Rlogs.app` to `~/Applications` (or `/Applications`).
3. The app isn't notarized, so clear the quarantine flag once:
   ```bash
   xattr -dr com.apple.quarantine ~/Applications/Rlogs.app
   ```
   (or right-click → **Open** → **Open**).

### Updates

Install once — that's it. On launch Rlogs checks GitHub for a new release and offers
**Update & Restart**. You can also check any time via **Rlogs → Check for Updates…**

## Connect your Flutter app

**HTTP (Dio)** — copy [`flutter/rlogs_interceptor.dart`](flutter/rlogs_interceptor.dart) into your project:

```dart
if (!kReleaseMode) dio.interceptors.add(RlogsInterceptor(project: 'my_app'));
```

Rlogs listens on `127.0.0.1:9876` — only your Mac is accepted, other devices on the same Wi-Fi are ignored.

**Physical Android device:**

```bash
adb reverse tcp:9876 tcp:9876
flutter run --dart-define=RLOGS_HOST=127.0.0.1
```

**socket.io** — copy [`flutter/rlogs_socket_tap.dart`](flutter/rlogs_socket_tap.dart) and call it from your socket client
(see header comment). Events arrive over the Dart VM service (no host setup) as `WS ↓` / `WS ↑` / `WS` rows.

## Logs on disk

Every request is also written as JSONL — easy to grep, `jq`, or hand to an AI assistant:

```
~/Library/Logs/Rlogs/<project>.jsonl
~/Library/Logs/Rlogs/all.jsonl
```

## Build from source

```bash
./build-app.sh          # builds and installs ~/Applications/Rlogs.app
```

## Releasing (maintainers)

```bash
./release.sh 1.1.0 "What changed"
```

Bumps `VERSION`, builds, zips, tags, pushes and publishes a GitHub release.
Everyone running Rlogs gets the update prompt on next launch.
