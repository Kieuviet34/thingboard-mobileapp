# 0001 - Live WebSocket uses the legacy telemetry path when /api/ws refuses the upgrade

Date: 2026-11-29. Status: accepted.

## Context
On thingsboard.democloud.xyz the upgrade to `wss://…/api/ws` returns 401 with any token location. REST works. The app showed OFFLINE for every session.

## Decision
- Keep `/api/ws` + `authCmd` as the primary transport.
- On a refused upgrade, retry `/api/ws/plugins/telemetry?token=<jwt>` and send the legacy command set only.
- Never await `sink.close()` on a channel whose handshake failed (its future never completes). Close subscription controllers without awaiting them.

## Consequences
- Live telemetry, attributes and entity-data streams work on this server (verified on device, LIVE header, live telemetry).
- The legacy path has no `authCmd`. Its auth is the query token, so session reauthentication means reconnecting with the new token.
- A regression test (`test/core/api/ws/telemetry_ws_fallback_test.dart`) fails when the blocking close comes back.

## Verification
- Node probe: `/api/ws` → 401 for every header variant; `/api/ws/plugins/telemetry?token=` → 101; `tsSubCmds` returns the device latest values.
- Flutter opt-in live test: `TB_TOKEN=<jwt> flutter test test/live/ws_live_test.dart --no-pub` reports `LIVE_WS_STATES=connecting,authenticated`.

Related: [[ARCHITECTURE.md]] (WebSocket transport), [[api-rules.md]] (legacy command set).
