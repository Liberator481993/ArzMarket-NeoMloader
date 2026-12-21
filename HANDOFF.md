# ArzMarket 3.57 → NeoMloader: Claude handoff

## Goal
Find the real Android Arizona Mobile route by which the game's CEF event `event.api.setToken` reaches NeoMloader Lua. The ArzMarket premium key is already verified; the missing credential is the separate game API token. Build a safe, evidence-based capture method. This is not yet a full 1:1 port.

## Runtime
- Arizona Mobile 17.9.8 / build 1798, Android arm64-v8a.
- NeoMloader v1.0.85 build 185.
- Script directory: `/sdcard/Android/media/com.arizona21.game.web/neomloader`.
- Lua runtime in device report: Lua 5.1.
- NeoMloader only. Do not assume MonetLoader or desktop MoonLoader APIs.
- User can run one test and copy plain-text `LogArz.txt`. Do not use Android clipboard APIs; previous clipboard-based logging froze/crashed the game.
- Never ask for `ArzMarketAuth.json` or `ArzMarketPremium.json`; they contain secrets.

## Repositories
- Source: https://github.com/Liberator481993/ArzMarket-NeoMloader
- Builds: https://github.com/Liberator481993/-ArzMarket-Builds
- Inspect the bundled exact source files; don't trust summaries without checking code.

## Original ArzMarket 3.57 behavior recovered for analysis
- Original distributed client was ~797 KB LuaJIT bytecode; decompiled for analysis. Do not redistribute proprietary recovered client/decompilation.
- Original Lua hooked `onReceivePacket`, packet ID 220. It skipped outer 8-bit packet ID, read a one-byte Arizona sub-ID, and treated sub-ID 17 as CEF display.
- Sub-ID 17 layout: 32-bit server ID, uint16 string length, uint8 encoded flag, then string; encoded path used `raknetBitStreamDecodeString(bs, length + encoded)`.
- It looked for `window.executeEvent('event', ...)` containing `event.api.setToken`, extracted JSON `token` and `server`, then saved them.
- Original CEF injection helper wrote sub-ID 17, int32 0, int16 JS length, int8 encoded=0, JS text, then called `raknetEmulPacketReceiveBitStream(220, bs)`. This suggests a custom packet 220 CEF bridge, but does not prove current Android builds use identical event routing.
- Other known/documented event types: sub-ID 10 LoadJs, 16 LoadHtml, 17 Display. Independent corroboration: https://github.com/wojciech941/arizona-events
- Token is distinct from the ArzMarket premium key.

## Marketplace auth
- Premium key validation: POST `https://api.arz.market/api/checkKey/<key>`, expected HTTP 201.
- Official key route: Telegram `https://t.me/ArzMarketManager_bot` or VK `https://vk.com/im/convo/-237814015`, via /start.
- Original market request: GET `https://api.arz.market/api/getMarketplace/<server>` with JSON body including `authKey`, `authToken`, `scriptVersion` (3.57), `serverId`, `authClient` (premium key).
- Never send credentials to Claude, external debug endpoints, logs, or third parties.

## NeoMloader facts already identified
- Libraries observed: RakLua, mimgui, requests, cjson, memory, samp/events, android, etc. Verify exact signatures from source/docs.
- Client loads RakLua early and hooks onReceivePacket, onSendPacket and onReceiveRpc.
- Must establish exact RakLua native dispatch/callback signatures, stream ownership, bit cursor semantics and timing. Do not guess.

## Device log (full copy: evidence/LogArz-device.txt)
At 2026-12-21 21:08:43:
- Marketplace key configured and verified successfully.
- Packet hooks installed; onReceivePacket callbacks=205, onSendPacket=175, onReceiveRpc=258.
- Incoming packet 220 seen=46; observed sub-ID counts: 62=3, 84=22, 108=2, 159=14, 223=5.
- No inbound 10, 16, 17; no decoded LoadJs/LoadHtml/Display.
- Outgoing packet 220 CEF count=0; observed outgoing sub-IDs: 159=14, 1=2, 63=1, 66=4.
- RPC 220 count=0.
- No game token and no marketplace request; status waiting for game token.
- This log predates confirmed deployment of the all-packet raw scanner. Do not infer the scanner's current device result from this older log.
- The observed sub-ID values are UNKNOWN unless primary source evidence maps them. Do not invent meanings.

## Important repository consistency warning
A source snapshot inspected for this handoff appeared inconsistent:
- release/update.json declares client 0.1.27, size 69402, SHA256 b74b05e0e6d8efbe2ad0d89fde8c47158fb2b4e6d4d385182fff49ffea42e912; updater 1.3.4, size 17992.
- Actual release/ArzMarket_Neo.lua begins SCRIPT_VERSION 0.1.26 and GitHub fetch returned 66233 characters/bytes; blob SHA 7e4f3f7e54a04dd756a94ea11716f8062a4670f8. It does contain scan_raw_packet_for_token.
- Actual ArzMarket_Updater.lua contains UPDATER_VERSION 1.3.4; GitHub fetch returned 17852 characters/bytes while manifest says 17992.
- Recompute UTF-8 byte lengths and SHA-256 from exact downloaded committed bytes; do not rely on this note or old JS string lengths. Fix manifest/source mismatch and verify CI on the exact same commit before recommending installation.
- Earlier smoke validation passed for a previous commit, not necessarily the current inconsistent snapshot. Mock tests do not prove device behavior.

## Claude tasks
1. Audit every route by which event.api.setToken can reach Lua: RakNet packet, RPC, CEF/WebView bridge, Java/native callback, game event bus, other documented path.
2. Trace RakLua from require/load to native registration and callback dispatch. Establish exact function signatures, packet ID handling, stream copy/shared semantics, cursor behavior, and whether payload bytes are readable.
3. Audit scan_raw_packet_for_token: arbitrary BitStream string reads, bit alignment, compressed/encrypted payloads, fragmented marker possibility, cursor restore on exceptions, bounds and game-thread cost. Never log raw credentials.
4. Research Android NeoMloader CEF/WebView bridge and Arizona Mobile event handling from primary sources/docs. Cite exact API names and signatures.
5. Explain observed sub-IDs only when evidence supports a mapping; otherwise call them unknown.
6. Propose smallest high-signal safe diagnostic patch: metadata and boolean markers only, no token, premium key, cookies, auth JSON, full packet dumps or raw payload text.
7. Add deterministic LuaJIT tests for parser/callback paths; ensure BitStream offset is restored even on parse errors.
8. Correct manifest/client/updater versions, byte sizes and SHA-256; add CI checks; ensure updater installs before launching once and avoids duplicate bootstraps.
9. Separate what source analysis proves from what requires one real device observation.

## Hard constraints
- Never ask for game token, premium key, auth JSON, cookies, or unredacted packets.
- Never disable TLS verification or downgrade HTTPS.
- No MonetLoader/desktop assumptions.
- No speculative API invention, broad packet dump, blocking render thread, or game-crashing diagnostic.
- Preserve original archive `cache (2).zip`; never overwrite it.
- Do not claim token capture, live API, or full port works until demonstrated.
- Work in existing repos with reviewable commits. Final goal: one verified ZIP and one minimal device test.
