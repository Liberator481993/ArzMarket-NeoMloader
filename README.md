# Arizona Market 3.57 — NeoMloader

Android port project for Arizona Mobile / NeoMloader.

## Automatic updates

The intended install model is **install once, update automatically**:

1. Install `ArzMarket_Updater.lua` into the NeoMloader scripts folder.
2. Leave that bootstrap file there.
3. On startup it checks `release/update.json` on this repository.
4. When a release is enabled, it downloads the client, syntax-checks it, backs up the previous copy, and installs the new version.
5. Updates are activated on the next script/game restart; no manual file replacement is intended.

The release manifest is currently disabled. This is deliberate: there is not yet a verified working Android client to distribute. The updater is infrastructure, not proof that the port is complete.

## Release layout

- `ArzMarket_Updater.lua` — persistent bootstrap / updater.
- `release/update.json` — version and client URL.
- `release/ArzMarket_Neo.lua` — future Android client artifact.

To publish a release, first commit a tested `release/ArzMarket_Neo.lua`, then update the manifest version and set `enabled` to `true`.

## Compatibility notes

- Target: Arizona Mobile 17.9.8 (1798), Android arm64, NeoMloader.
- This is not a MonetLoader or desktop MoonLoader build.
- The original package contains LuaJIT bytecode and desktop dependencies. It cannot be copied over as an Android port.
- The previous Android UI crash around `AddImageRounded` must be fixed at the texture API boundary, not hidden with `pcall`.

## Safety

The updater uses HTTPS, rejects empty downloads, syntax-checks the downloaded Lua before activation, and keeps a `.backup` copy of the previous client. It does not claim cryptographic signature verification; add a hash/signature check before treating releases as security-sensitive.
