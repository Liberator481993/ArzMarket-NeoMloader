# Arizona Market 3.57 — NeoMloader

Android-focused clean-room client for Arizona Mobile / NeoMloader. This is not MonetLoader or desktop MoonLoader.

## First install: one file only

Download ArzMarket_Updater.lua from the raw link below and put that one file into:

/sdcard/Android/media/com.arizona21.game.web/neomloader/

[Download ArzMarket_Updater.lua](https://raw.githubusercontent.com/Liberator481993/ArzMarket-NeoMloader/main/ArzMarket_Updater.lua)

Then start Arizona Mobile with NeoMloader. The updater fetches the published client and item map itself. You do not need to copy the client or items.json manually.

## Using the current beta

- /crr — open or close the market menu.
- /arzmarket — alternate menu command.
- /arzrefresh — refresh marketplace data.

The current 0.1.1 beta is a read-only live marketplace browser:
- separate Sale and Buy lists;
- item names from the Arizona item ID map;
- price, quantity, player, server, lavka UID and status;
- lavka directory;
- search and server filters;
- price sorting;
- automatic marketplace refresh (about every 5 minutes);
- item-name map refresh (about every 24 hours).

Purchase / sale execution, premium authentication, and private marketplace account flows are not enabled. Their original runtime calls and authentication flow have not yet been confirmed for NeoMloader. The client does not ask for or collect passwords, Telegram codes, or VK credentials.

## Automatic client updates

Keep ArzMarket_Updater.lua in the scripts folder. It checks release/update.json on startup and every 6 hours. The bootstrap can update itself as well as the client, so future loader fixes do not require a manual file replacement. When a new release is published, it:
1. downloads the client only from this repository's HTTPS raw URL;
2. checks the byte size and SHA-256 checksum from the manifest;
3. asks LuaJIT to parse the downloaded Lua before installation;
4. keeps the previous client as ArzMarket_Neo.lua.backup;
5. replaces ArzMarket_Neo.lua and records its version.

The new client and any updated bootstrap start on the next updater/game restart. The updater does not hot-swap a currently running Lua script because that is not safe across all NeoMloader builds.

## Project files

- ArzMarket_Updater.lua — self-updating bootstrap; install once and keep installed.
- release/update.json — release switch, version, URL, byte size and SHA-256.
- release/ArzMarket_Neo.lua — Android client.
- data/items.json — original public item-name map, mirrored into a local cache by the client.
- .github/workflows/lua-check.yml — LuaJIT syntax and release-integrity checks.

## Compatibility and status

Target environment: Arizona Mobile 17.9.8 (1798), Android arm64, NeoMloader.

The original 3.57 package contains LuaJIT bytecode and desktop-only dependencies. The previous Android prototype also crashed at AddImageRounded because its texture parameter type did not match the Android mimgui binding. The new client deliberately avoids texture/image calls.

GitHub Actions has passed LuaJIT syntax checks for the updater and client, and verified the release size and SHA-256 values. This is not a substitute for testing inside the user's exact NeoMloader runtime; the first in-game run is still the compatibility check.

Marketplace feed format was implemented using the publicly observable api.arz.market/api/getSelectedMarketplace/-1 feed fields and an independently published parser in GloryWater/arizona-lavka. That third-party project is a technical reference, not an official Arizona Market API specification.

## Publishing a new client release

1. Replace release/ArzMarket_Neo.lua with the tested client.
2. Update version, client_size, and client_sha256 in release/update.json.
3. Keep enabled: true.
4. Push to main. The LuaJIT / checksum workflow validates the release.

Do not publish an untested client as a stable release.
