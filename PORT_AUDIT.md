# Arizona Market 3.57 — NeoMloader port audit

## Archive inspected
- Input: `cache (2).zip` from this repository's `main` branch.
- ZIP size: 15,390,414 bytes.
- ZIP central directory: 641 entries.
- Main client: `moonloader/#ArzMarket[3_57].lua` (797,076 bytes uncompressed).
- Loader: `moonloader/ArzMarket_Loader.lua` (15,890 bytes uncompressed).
- Item data: `moonloader/ArzMarket/items.json` (415,593 bytes uncompressed).
- UI assets include three fonts and `moonloader/logo.png`.
- Archive also bundles many desktop MoonLoader libraries and Windows DLLs; it is a full MoonLoader package/cache, not a clean Android source-only package.

## Porting implications
- The main client artifact is the previously identified LuaJIT bytecode build, not a readable Lua source file. The archive's file inventory confirms the artifact and size, but does not provide a readable source listing.
- The archive includes desktop-only native dependencies (many .dll files) and MoonLoader-specific runtime files. These cannot simply be copied into NeoMloader on Android.
- A direct bytecode swap is not a valid NeoMloader port. The client must be rebuilt from readable Lua source or reconstructed against the service API.
- Previously observed NeoMloader UI failure is a texture API type mismatch: `AddImageRounded` receives a uint64_t where the Android mimgui build expects `ImTextureRef_c`. A `pcall` guard only hides the failure; the texture binding/call signature must be adapted.

## Current status
- Archive presence and ZIP directory structure verified.
- Full extraction and source-level inspection are not yet completed in this environment.
- No working Android port or auto-updater is claimed by this audit.
- Next technical gate: obtain readable Lua source (or reconstruct a clean client from documented/public API behavior), then implement Android-safe UI, filesystem, HTTP, and runtime adapters.