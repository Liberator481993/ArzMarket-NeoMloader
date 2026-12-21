# Arizona Market 3.57 — NeoMloader

Android port for Arizona Mobile / NeoMloader. This project targets NeoMloader only — not MonetLoader or desktop MoonLoader.

## Install / update

Install **only** `ArzMarket_Updater.lua` into:

`/sdcard/Android/media/com.arizona21.game.web/neomloader/`

[Download ArzMarket_Updater.lua](https://raw.githubusercontent.com/Liberator481993/ArzMarket-NeoMloader/main/ArzMarket_Updater.lua)

[Download installer ZIP 0.1.11 (bootstrap package; updater fetches current client)](https://raw.githubusercontent.com/Liberator481993/-ArzMarket-Builds/main/releases/ArzMarket-0.1.11-NeoMloader.zip)

Keep the updater in that folder. It downloads the current client and item map automatically from this repository's release manifest.

## Commands

- `/crr` — open or close the market menu.
- `/arzmarket` — menu alias.
- `/arzrefresh` — refresh the marketplace feed.
- `/arzlogcopy` — add an updater diagnostic marker to `LogArz.txt`; it does not call Android clipboard APIs.

Client diagnostics are written to:

`/sdcard/Android/media/com.arizona21.game.web/neomloader/LogArz.txt`

## Current release: 0.1.15

The client now follows the original 3.57 marketplace data path more closely:

- Loads NeoMloader's `RakLua` bridge before subscribing to incoming RakNet packet 220, then reads `event.api.setToken` from Arizona sub-ID 17.
- Saves the game API token and server ID locally in `ArzMarketAuth.json`.
- Sends the original GET request to `https://api.arz.market/api/getMarketplace/<server>` with a JSON body containing `authKey`, `authToken`, `scriptVersion`, `serverId`, and `authClient`.
- Reads offers from the original response's `list` field.
- Uses an Android-friendly dark navy / violet sidebar layout instead of the earlier horizontal prototype.
- Adds a short sanitized CEF event sample to diagnostics: sensitive token/auth fields are replaced with `[REDACTED]`; the raw token and unsanitized packet text are never logged.

The game token is only used for the official Arizona marketplace API request and stored locally. It is not written to `LogArz.txt` or sent to GitHub. **Do not share `ArzMarketAuth.json`**; it contains the local game session token.

The client still does **not** implement the original Telegram/VK premium-key login, premium account flow, or actual buy/sell transaction actions. The sidebar is a mobile reconstruction of the original navigation and palette, not a pixel-perfect copy of all desktop effects and textures.

## Why this is not yet a full 1:1 port

The original main client was distributed as a 797 KB compiled LuaJIT bytecode file. It has now been decompiled successfully for analysis, which exposed the original UI structure, CEF token event, request payload and marketplace response format. The original source uses desktop-only dependencies, texture APIs, Windows calls and PC memory paths that cannot simply be copied to NeoMloader on Android.

The recovered source is kept separate from the runtime client. Each feature still needs an Android-specific implementation and testing.

## Automatic updates

The updater:
1. reads `release/update.json`;
2. downloads only from this repository's HTTPS raw URLs;
3. verifies byte size and SHA-256;
4. syntax-checks the staged Lua file with `loadfile`;
5. preserves a backup before replacing the client.

The client is installed under `lib/ArzMarket_Neo.lua` and is driven by the updater's main loop. New releases are installed on the next updater/game restart; no live hot-swap is attempted.

## Validation

GitHub Actions run [50786892134](https://github.com/Liberator481993/ArzMarket-NeoMloader/actions/runs/50788069818) passed:
- LuaJIT parsing for the updater and client;
- mocked packet-220 token capture and local auth save;
- assertion that the client calls the original `getMarketplace/-1` endpoint with a JSON GET body containing the captured token/server ID;
- parsing of original `{list, queue}` responses, object maps and empty lists;
- mocked sale/buy/lavka rendering;
- manifest byte-size and SHA-256 validation.

The installer ZIP [0.1.11](https://github.com/Liberator481993/-ArzMarket-Builds/blob/main/releases/ArzMarket-0.1.11-NeoMloader.zip) was also built and checked for ZIP integrity.

These are mock-runtime and build results, not proof of behavior inside the user's game process. NeoMloader packet delivery, actual CEF event timing, live API access and touch layout still require one device check.

## Main files

- `ArzMarket_Updater.lua` — self-updating bootstrap.
- `release/update.json` — current release metadata and checksums.
- `release/ArzMarket_Neo.lua` — Android NeoMloader client.
- `data/items.json` — item ID/name mapping.
- `tests/client_smoke.lua` — mock test for token capture, API request and UI.
- `.github/workflows/lua-check.yml` — LuaJIT and release validation.
- `.github/workflows/decompile-original.yml` — isolated bytecode recovery workflow.
- `cache (2).zip` — preserved original package archive; do not overwrite.

## Publishing

1. Update `release/ArzMarket_Neo.lua`.
2. Recalculate `client_size` and `client_sha256` in `release/update.json`.
3. Keep the download URL on this repository's HTTPS raw content.
4. Require the LuaJIT/mock/checksum workflow to pass before treating a release as validated.
