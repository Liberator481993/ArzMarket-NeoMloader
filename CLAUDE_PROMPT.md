# Claude Code: diagnose Arizona Mobile CEF token capture in NeoMloader

Act as a senior Android game-loader / LuaJIT / RakNet / CEF-WebView reverse engineer. Read all bundle files, especially HANDOFF.md, source client, updater, manifest, tests, and device log. Audit actual code, not just this prompt.

## Primary objective
Identify the actual Android Arizona Mobile 17.9.8 route by which the game's CEF event `event.api.setToken` reaches NeoMloader Lua. The ArzMarket premium key is already verified; the missing credential is the separate game API token. Implement a reliable and safe capture path only when supported by evidence.

## Investigate
- Trace RakLua from module load through native registration to callbacks. Verify exact callback signatures, packet ID handling, BitStream ownership (copy/shared), cursor semantics, and hook timing.
- Verify NeoMloader-specific APIs from source/docs. Never assume desktop MoonLoader or MonetLoader APIs.
- Inspect packet 220 framing and the observed sub-IDs. The device saw inbound 62, 84, 108, 159, 223; not 10/16/17. Outgoing 220 sub-IDs 159, 1, 63, 66; no outgoing 220/18. RPC 220 was not seen. Treat unmapped IDs as unknown.
- Investigate alternate channels: CEF/WebView Java bridge, native callback, Lua event dispatcher, other RPC IDs, packet IDs other than 220, Android-only Arizona APIs, and CEF startup timing.
- Critically audit scan_raw_packet_for_token. Is raknetBitStreamReadString valid on arbitrary streams/bit lengths? Is payload byte-aligned? Can content be encoded/compressed/encrypted or fragmented? Is offset restored on every error? Is scanning bounded and safe on game thread?
- Check exact event spelling/serialization. Desktop recovered code is evidence for one implementation, not proof Android uses identical transport.
- Determine whether token is exposed through a legitimate script-facing API. Do not bypass authentication; capture only the session token already delivered to the local game client.

## Safety
Never print, log, transmit or request the actual token, premium key, UserTempKey, cookies, auth JSON, or raw packet text. Log metadata only: packet/RPC ID, lengths, bit lengths, cursor, flags, and boolean marker presence. Redact samples before output. No unbounded scans, blocking calls, insecure HTTP, TLS bypass, or cursor corruption.

## Deliverables
1. Evidence table: candidate path, evidence, confidence, falsifiable test.
2. Explanation of actual token delivery route, or precise statement of what evidence is still missing.
3. Minimal patch with exact file/line references.
4. Deterministic LuaJIT tests for callback/parser behavior and cursor restoration.
5. Fix version/manifest/byte-size/SHA256 mismatches. Recompute from exact UTF-8 bytes of the exact committed files; don't trust the numbers in HANDOFF.md.
6. Validate updater sequence: update first, launch current client once, no duplicate bootstraps.
7. One reproducible ZIP and one minimal device test. Report exact commits, CI status and release link.

Do not claim success based only on mocked tests. Distinguish source-level proof from real device proof. Do not ask the user to edit Lua or move multiple files. Preserve cache (2).zip and do not publish proprietary recovered/decompiled original client code. Use existing GitHub repositories with clean, reviewable commits.