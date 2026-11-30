# Performance baseline (P0)

Measured 2026-11-30 on LDPlayer 9 (SM-S908N, emulator-5554), profile build,
demo account against thingsboard.democloud.xyz. Use the same method to compare later.

## How to measure
- Build: `flutter build apk --profile --no-pub`, then `adb install -r` (adb.exe of LDPlayer, serial emulator-5554).
- Cold start: `adb shell am force-stop <pkg>` then `adb shell am start -W -n <pkg>/.MainActivity`, read `TotalTime`.
- Frames: the profile build logs `PERF frames=… janky=… p50/p90/p99` every 60 frames
  (`lib/core/perf/frame_probe.dart`). Run `adb logcat -d -t 2000 | grep PERF` after the navigation sequence.
- Server: `curl` with `X-Authorization` and `%{time_total}`, median of 3.

## Results
| Metric | Value |
|---|---|
| Cold start (TotalTime), 4 runs | 5670 ms (first run after install, excluded from the median), 2064 ms, 1548 ms, 3224 ms. Median of the last three: 2064 ms |
| Navigation Devices/Alarms/Home/More ×3 | 445 frames, 196 janky (~44%) |
| Frame p50 per batch | 9–21 ms |
| Frame p99 per batch | 17–667 ms (worst batch is the first load) |
| `/api/auth/user` | 46 ms |
| `/api/deviceProfileInfos` | 44 ms |
| `/api/entitiesQuery/find` | 46 ms |
| `/api/deviceInfos/all` | 404 in ~380 ms, then the app falls back to `entitiesQuery/find` |

## Findings
- The device list calls `/api/deviceInfos/all` first. On this server it returns 404 after ~380 ms, so every
  device list load pays one wasted round trip before the fallback. P1 caches this capability.
- Janky frames are high on an emulator with software GPU; compare changes against this baseline, not an absolute target.
- A 100× speed-up cannot be measured against these numbers. P1 targets are set relative to this baseline.
