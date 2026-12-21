# Arizona Market 3.57 — NeoMloader port audit

## Original package inspected

- `cache (2).zip` on the repository main branch: 15,390,414 bytes; 641 ZIP entries.
- Main client `moonloader/#ArzMarket[3_57].lua`: 797,076 bytes uncompressed; previously verified as LuaJIT bytecode (`1B 4C 4A`), not directly loadable by the target NeoMloader runtime.
- Loader `moonloader/ArzMarket_Loader.lua`: 15,890 bytes uncompressed.
- Item map `moonloader/ArzMarket/items.json`: 415,593 bytes in the original archive.
- The package includes desktop MoonLoader libraries and Windows DLLs; they cannot simply be copied into Android NeoMloader.

## Android runtime findings

- Target: Arizona Mobile 17.9.8 (1798), arm64-v8a, NeoMloader.
- `mimgui`, `samp.events`, `requests`, `cjson`, `inicfg`, `encoding`, `socket`, `effil`, `lfs` and FFI were detected in the user's runtime probe.
- `mimgui_blur`, `zzlib`, `fAwesome6_market`, `tabler_icons` and `Particles` were not detected in that probe.
- Windows FFI symbols such as `RegOpenKeyExA` and `GetCommandLineA` are not available on the Android/Linux arm64 target.
- The previous prototype failed at `AddImageRounded`: it passed a `uint64_t` where this Android mimgui build expected `ImTextureRef_c`. The new beta avoids texture/image calls instead of suppressing the error.

## First NeoMloader beta

- Release: `0.1.2` (`release/update.json`).
- Client: `release/ArzMarket_Neo.lua`.
- Currently implemented: read-only live marketplace feed, Sale and Buy offer lists, item-name mapping, search, server filter, price sorting, lavka directory, logs and manual refresh.
- Feed endpoint: `https://api.arz.market/api/getSelectedMarketplace/-1`.
- Observed record fields used by an independently published parser: `serverId`, `LavkaUid`, `username`, `userStatus`, `items_sell`, `price_sell`, `count_sell`, `items_buy`, `price_buy`, `count_buy`.
- Item mapping mirrored from the upstream public `FREYM1337/forumnick/items.json` file: `data/items.json` (9,199 keys in the downloaded JSON).
- Purchase, sale execution, premium auth, Telegram/VK login and other private account actions are not implemented. Their exact original request/protocol flow has not been verified for NeoMloader.

## Automatic updates

- `ArzMarket_Updater.lua` is intended to be installed once and kept in the NeoMloader scripts folder.
- On startup and every six hours it checks `release/update.json`.
- It restricts client downloads to this repository's HTTPS raw URL, verifies manifest byte size and SHA-256 using the NeoMloader `sha256` library, parses the staged Lua with `loadfile`, backs up the old client and then replaces it.
- Client data mapping refreshes at most once per 24 hours; market data refreshes about every five minutes.
- Updated client is loaded on the next updater/game restart; no live hot-swap is attempted.

## Validation and remaining work

- GitHub Actions run `50754555444` completed all validation steps successfully for release `0.1.2` and updater `1.2.1`: LuaJIT parsed both Lua files, the mocked UI test passed for sale/buy/lavka rendering, and Python verified both byte sizes and SHA-256 values against the manifest.
- This CI check does not exercise the game process, live API connection, mimgui touch behavior, or file permissions on the user's phone.
- First in-game runtime validation remains outstanding.
- The original 3.57 binary is not directly portable. Further parity requires source-level recovery or careful reconstruction of each feature; transaction and auth behavior must not be guessed.

