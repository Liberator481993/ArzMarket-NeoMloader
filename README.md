# Arizona Market 3.57 — NeoMloader

Android-focused clean-room client for Arizona Mobile / NeoMloader. This is not MonetLoader or desktop MoonLoader.

## Install / update

Install **only** `ArzMarket_Updater.lua` into:

`/sdcard/Android/media/com.arizona21.game.web/neomloader/`

[Download ArzMarket_Updater.lua](https://raw.githubusercontent.com/Liberator481993/ArzMarket-NeoMloader/main/ArzMarket_Updater.lua)

The updater downloads the current client and item map automatically. Keep the updater in the folder; future client releases are installed from `release/update.json`.

## Commands

- `/crr` — open or close the market menu.
- `/arzmarket` — menu alias.
- `/arzrefresh` — refresh the marketplace feed.
- `/arzlogcopy` — add an updater diagnostic marker to `LogArz.txt`; it does not use Android clipboard APIs.

Client diagnostics are also written to:

`/sdcard/Android/media/com.arizona21.game.web/neomloader/LogArz.txt`

When troubleshooting, copy the text from that file and paste it into the support chat. Do not send passwords, account tokens or private authentication codes.

## Current release: 0.1.8

The current client is a **read-only Android marketplace browser**, not a recovered copy of the original PC application. It currently provides:
- Sale and Buy offer lists;
- item-name mapping;
- search and server filters;
- price sorting;
- lavka directory;
- manual and periodic refresh;
- API diagnostics (HTTP status, response size, root keys, detected data path, record count and sample record keys).

The 0.1.8 parser can unwrap common nested JSON response shapes and object maps. If the API returns an empty list, the client reports that honestly instead of inventing listings.

**Not implemented:** original Telegram/VK authentication, premium account flow, actual buy/sell execution, and the original PC menu. Their request protocols and Android-compatible behavior have not been verified. No credentials are requested or collected.

## Why this is not yet a 1:1 port

The original 3.57 package contains a 797 KB compiled LuaJIT bytecode client and desktop-specific dependencies. The binary is not equivalent to readable Lua source. Windows APIs, DirectX calls, desktop memory addresses and texture bindings cannot be copied unchanged into NeoMloader on Android.

NeoMloader includes many MoonLoader-compatible Lua modules, but the presence of a compatibility module does not make desktop-only APIs available. The port must validate each feature against the target runtime.

## Automatic updates

The updater:
1. reads `release/update.json`;
2. downloads only from this repository's HTTPS raw URLs;
3. verifies byte size and SHA-256;
4. syntax-checks the staged Lua file with `loadfile`;
5. preserves a backup before replacing the client.

The client is installed under `lib/ArzMarket_Neo.lua` and is driven by the updater's main loop. New releases are loaded on the next updater/game restart; no live hot-swap is attempted.

## Validation

`.github/workflows/lua-check.yml` is configured to parse the updater/client with LuaJIT, run the mocked client smoke test, and verify manifest sizes/checksums. The smoke test now calls the returned `tick()` entrypoint so it exercises the same pending-refresh path that the updater drives.

A mock test is not a substitute for testing the game process, live marketplace data, mimgui touch handling, or Android file permissions. The 0.1.8 device check remains pending.

## Project files

- `ArzMarket_Updater.lua` — self-updating bootstrap.
- `release/update.json` — version, URLs, size and SHA-256.
- `release/ArzMarket_Neo.lua` — NeoMloader client.
- `data/items.json` — public item ID/name mapping.
- `tests/client_smoke.lua` — mocked client test.
- `.github/workflows/lua-check.yml` — LuaJIT and release validation.
- `cache (2).zip` — preserved original package archive; do not overwrite.

## Publishing

1. Update `release/ArzMarket_Neo.lua`.
2. Recalculate `client_size` and `client_sha256` in `release/update.json`.
3. Keep the URL on this repository's HTTPS raw content.
4. Run the LuaJIT/checksum workflow before treating a release as validated.
