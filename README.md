# Arizona Market 3.57 — NeoMloader

Android port for Arizona Mobile / NeoMloader. This project targets NeoMloader only — not MonetLoader or desktop MoonLoader.

## Install / update

Install **only** `ArzMarket_Updater.lua` into:

`/sdcard/Android/media/com.arizona21.game.web/neomloader/`

[Download ArzMarket_Updater.lua](https://raw.githubusercontent.com/Liberator481993/ArzMarket-NeoMloader/main/ArzMarket_Updater.lua)


Keep the updater in that folder. It downloads the current client and item map automatically from this repository's release manifest; no manual ZIP replacement is needed.

## Commands

- `/crr` — open or close the market menu.
- `/arzmarket` — menu alias.
- `/arzrefresh` — refresh the marketplace feed.
- `/arzlogcopy` — add an updater diagnostic marker to `LogArz.txt`; it does not call Android clipboard APIs.

Client diagnostics are written to:

`/sdcard/Android/media/com.arizona21.game.web/neomloader/LogArz.txt`

## Current release: 0.1.28 (updater 1.3.4)

- Replaces packet-driven game-token capture with explicit user entry in the Аккаунт panel.
- Saves the entered game API token and server ID locally in `ArzMarketAuth.json`; the token is never displayed in logs or diagnostics.
- Removes RakLua packet hooks, raw-packet scanning, CEF packet parsing, and packet-hook retry logic from the active client.
- Keeps the Marketplace key flow, API request body, read-only marketplace browser, and automatic updater.
- Adds a clear-token action that removes the local game-auth file and clears in-memory credentials.

**Important:** only enter a game API token if you obtained it through a method authorized by the game/API provider. The client sends it to the configured ArzMarket API endpoint as `authToken`.

The account screen and key validation are implemented, but real device authorization, live marketplace results, original purchase/sale actions, and pixel-perfect UI parity are not yet device-verified.

## Automatic updates

The updater:
1. reads `release/update.json`;
2. downloads only from this repository's HTTPS raw URLs;
3. verifies byte size and SHA-256;
4. syntax-checks the staged Lua file with `loadfile`;
5. preserves a backup before replacing the client.

The client is installed under `lib/ArzMarket_Neo.lua` and is driven by the updater's main loop. New releases are installed on the next updater/game restart; no live hot-swap is attempted.

## Validation

The automated smoke test verifies manual token/server entry, local persistence, Marketplace key validation, authenticated request-body construction, token redaction from logs, and credential clearing. Build checks also validate LuaJIT syntax and exact release sizes/SHA-256.

These are mock-runtime and build results, not proof of behavior inside the user's game process. Live API access, server authorization, and touch layout still require a device check.

## Main files

- `ArzMarket_Updater.lua` — self-updating bootstrap.
- `release/update.json` — current release metadata and checksums.
- `release/ArzMarket_Neo.lua` — Android NeoMloader client.
- `data/items.json` — item ID/name mapping.
- `tests/client_smoke.lua` — mock tests for manual game-auth entry, bot-key validation, authenticated API request and UI.
- `.github/workflows/lua-check.yml` — LuaJIT and release validation.
- `.github/workflows/decompile-original.yml` — isolated bytecode recovery workflow.
- `cache (2).zip` — preserved original package archive; do not overwrite.

## Publishing

1. Update `release/ArzMarket_Neo.lua`.
2. Recalculate `client_size` and `client_sha256` in `release/update.json`.
3. Keep the download URL on this repository's HTTPS raw content.
4. Require the LuaJIT/mock/checksum workflow to pass before treating a release as validated.
