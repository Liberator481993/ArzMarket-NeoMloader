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

## Current release: 0.1.26 (updater 1.3.3)

The client now follows the original 3.57 marketplace data path more closely:
- Fixes the Lua forward-declaration scope so a game `setToken` arriving after Marketplace key verification immediately triggers a fresh Marketplace request.

- Reconstructs the original Telegram/VK marketplace authorization screen: open the official bot/contact through Arizona CEF, obtain the access key with `/start`, enter it in **Аккаунт**, and validate it through `POST /api/checkKey/<key>`.
- Stores the marketplace key and returned temporary user-agent key locally in `ArzMarketPremium.json`; the key is never written to `LogArz.txt`.
- Starts the installed client before network update checks and before waiting for SA-MP readiness, because Arizona can emit `event.api.setToken` only once during initial CEF startup.
- Loads NeoMloader's `RakLua` bridge before UI and HTTP libraries to reduce startup delay before installing the Arizona packet hooks.
- Parses the documented Arizona CEF packet variants `onArizonaLoadJs` (220/10), `onArizonaLoadHtml` (220/16) and `onArizonaDisplay` (220/17); inspects JS and auxiliary text for the one-time `event.api.setToken` bootstrap without writing credential values to logs.
- Loads NeoMloader's `RakLua` bridge, rewinds the shared packet-220 BitStream to bit zero, parses it, and restores the original cursor so other callbacks are not disturbed.
- Accepts both packet callback layouts: full packet (`220` followed by Arizona sub-ID) and body-only (sub-ID at offset zero); records safe sub-ID counts, packet size, cursor API availability and offsets without logging token contents.
- Does not queue or repeat Marketplace HTTP requests until both the game API token and the Marketplace key are ready.
- Saves the game API token and server ID locally in `ArzMarketAuth.json`.
- Sends the original GET request to `https://api.arz.market/api/getMarketplace/<server>` with `authClient` set to the validated marketplace key.
- Reads offers from the original response's `list` field and keeps the original `{list, queue}` response structure.
- Uses an Android-friendly mimgui sidebar and delays chat command registration until the SA-MP API is ready.
- Adds a shared heartbeat lock so a second updater bootstrap does not launch a duplicate client.

**Do not share `ArzMarketAuth.json` or `ArzMarketPremium.json`**. They contain private session/access credentials. Neither file is uploaded to GitHub or included in diagnostics.

The account screen and key validation are implemented, but real device authorization, live marketplace results, original purchase/sale actions, and pixel-perfect UI parity are not yet device-verified.

## Why this is not yet a full 1:1 port

The original main client was distributed as a 797 KB compiled LuaJIT bytecode file. It has now been decompiled successfully for analysis (1.7 MB recovered Lua), which exposed the original UI structure, Telegram/VK key-auth flow, CEF token event, request payload and marketplace response format. The original source uses desktop-only dependencies, texture APIs, Windows calls and PC memory paths that cannot simply be copied to NeoMloader on Android.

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

GitHub Actions run [0.1.22 validation](https://github.com/Liberator481993/ArzMarket-NeoMloader/actions) passed:
- LuaJIT parsing for the updater and client;
- assertion that the packet hook is installed before menu construction;
- mocked packet-220 token capture with a deliberately non-zero BitStream cursor and exact cursor restoration;
- both full-packet and body-only Arizona packet layouts;
- no Marketplace retries while either credential is missing;
- mocked packet-220 token capture and local auth save;
- mocked Telegram/VK CEF links and `/api/checkKey/` key validation;
- assertion that the client calls the original `getMarketplace/-1` endpoint with the captured game token, server ID and validated marketplace key;
- parsing of original `{list, queue}` responses, object maps and empty lists;
- mocked sale/buy/lavka rendering;
- manifest byte-size and SHA-256 validation.

The installer ZIP [0.1.11](https://github.com/Liberator481993/-ArzMarket-Builds/blob/main/releases/ArzMarket-0.1.11-NeoMloader.zip) was also built and checked for ZIP integrity.

These are mock-runtime and build results, not proof of behavior inside the user's game process. NeoMloader packet delivery, actual CEF event timing, live API access, the bot-issued key and touch layout still require one device check.

## Main files

- `ArzMarket_Updater.lua` — self-updating bootstrap.
- `release/update.json` — current release metadata and checksums.
- `release/ArzMarket_Neo.lua` — Android NeoMloader client.
- `data/items.json` — item ID/name mapping.
- `tests/client_smoke.lua` — mock test for early token capture, bot-key validation, authenticated API request and UI.
- `.github/workflows/lua-check.yml` — LuaJIT and release validation.
- `.github/workflows/decompile-original.yml` — isolated bytecode recovery workflow.
- `cache (2).zip` — preserved original package archive; do not overwrite.

## Publishing

1. Update `release/ArzMarket_Neo.lua`.
2. Recalculate `client_size` and `client_sha256` in `release/update.json`.
3. Keep the download URL on this repository's HTTPS raw content.
4. Require the LuaJIT/mock/checksum workflow to pass before treating a release as validated.
