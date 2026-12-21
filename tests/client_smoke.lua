-- Mock-runtime smoke test for the NeoMloader marketplace client.
-- Run with: luajit tests/client_smoke.lua

local ffi = require("ffi")
local test_dir = "/tmp/arzmarket-smoke"
os.execute("mkdir -p " .. test_dir .. "/lib")
os.remove(test_dir .. "/lib/ArzMarket_items.json")
os.remove(test_dir .. "/lib/ArzMarket_items.time")

local feed = {
    {
        serverId = 10,
        LavkaUid = 77,
        username = "SmokeTester",
        userStatus = 1,
        items_sell = { 101 },
        price_sell = { 150000 },
        count_sell = { 2 },
        items_buy = { "202(+5)" },
        price_buy = { 90000 },
        count_buy = { 1 }
    }
}

local item_map = {
    ["101"] = "Smoke Ruby",
    ["202"] = "Smoke Dragon Mask"
}

local mock_json = {
    encode = function(value)
        if value.token then
            return '{"token":"' .. tostring(value.token) .. '","server":"' .. tostring(value.server) .. '"}'
        end
        if value.key then
            return '{"key":"' .. tostring(value.key) .. '","user_temp_key":"' ..
                tostring(value.user_temp_key or "") .. '","user":"' .. tostring(value.user or "") ..
                '","end_time":"' .. tostring(value.end_time or "") .. '"}'
        end
        return '{"authKey":"' .. tostring(value.authKey) ..
            '","authToken":"' .. tostring(value.authToken) ..
            '","scriptVersion":"' .. tostring(value.scriptVersion) ..
            '","serverId":"' .. tostring(value.serverId) ..
            '","authClient":"' .. tostring(value.authClient) .. '"}'
    end,
    decode = function(raw)
        if raw == "MOCK_AUTH" then
            return { endTime = "31.12.2027", userName = "SmokePremium", userStatus = 0, UserTempKey = "SMOKE_TEMP_KEY" }
        end
        if raw == "MOCK_ITEMS" then return item_map end
        if raw == "MOCK_MARKET" then return { list = feed, queue = 0 } end
        if raw == "MOCK_MARKET_OBJECT" then return { list = { seller = feed[1] }, queue = 0 } end
        if raw == '{"list":[]}' then return { list = {}, queue = 0 } end
        error("unexpected mock JSON payload: " .. tostring(raw))
    end
}

local request_count = { items = 0, market = 0, auth = 0, auth_url = "", auth_headers = nil, last_url = "", last_body = "", last_headers = nil }
local market_payload = "MOCK_MARKET"
local mock_requests = {
    https_socket = {},
    get = function(url, args)
        if url:find("items.json", 1, true) then
            request_count.items = request_count.items + 1
            return { status_code = 200, text = "MOCK_ITEMS" }
        end
        if url:find("https://api.arz.market/api/getMarketplace/", 1, true) == 1 then
            request_count.market = request_count.market + 1
            request_count.last_url = url
            request_count.last_body = args and args.data or ""
            request_count.last_headers = args and args.headers or nil
            return { status_code = 200, text = market_payload }
        end
        error("unexpected HTTP URL: " .. tostring(url))
    end,
    post = function(url, args)
        request_count.auth = request_count.auth + 1
        request_count.auth_url = url
        request_count.auth_headers = args and args.headers or nil
        return { status_code = 201, text = "MOCK_AUTH" }
    end
}

local new = {
    bool = ffi.typeof("bool[1]"),
    int = ffi.typeof("int[1]"),
    char = setmetatable({}, {
        __index = function(_, length)
            return function(initial)
                local size = tonumber(length)
                local buffer = ffi.new("char[?]", size)
                if type(initial) == "string" and #initial > 0 then
                    ffi.copy(buffer, initial, math.min(#initial, size - 1))
                end
                return buffer
            end
        end
    })
}

local event_handlers = {}
local frame_condition, frame_draw
local drawn_text = {}
local click_target
local mock_imgui = {
    new = new,
    Col = { WindowBg = 0, Border = 1, ChildBg = 2, Button = 3, ButtonHovered = 4, ButtonActive = 5 },
    Cond = { FirstUseEver = 4 },
    ImVec2 = function(x, y) return { x = x, y = y } end,
    ImVec4 = function(x, y, z, w) return { x = x, y = y, z = z, w = w } end,
    GetIO = function() return { DisplaySize = { x = 740, y = 360 } } end,
    OnFrame = function(condition, draw)
        assert(type(event_handlers.onReceivePacket) == "function",
            "packet hook must be installed before UI construction")
        frame_condition = condition
        frame_draw = draw
        return {}
    end,
    SetNextWindowSize = function() end,
    PushStyleColor = function() end,
    PopStyleColor = function() end,
    Begin = function() return true end,
    End = function() end,
    Button = function(label)
        if click_target == label then
            click_target = nil
            return true
        end
        return false
    end,
    SameLine = function() end,
    Separator = function() end,
    TextUnformatted = function(value)
        drawn_text[#drawn_text + 1] = tostring(value)
    end,
    BeginChild = function() return true end,
    EndChild = function() end,
    InputText = function(label, buffer)
        if label == "Ключ Marketplace" then
            ffi.copy(buffer, "SMOKE_PREMIUM_KEY")
            return true
        end
        return false
    end,
    InputInt = function() return false end
}

local raklua_load_count = 0
package.preload["mimgui"] = function()
    assert(raklua_load_count == 1, "RakLua must load before the UI library")
    return mock_imgui
end
package.preload["requests"] = function() return mock_requests end
package.preload["cjson"] = function() return mock_json end
package.preload["RakLua"] = function()
    raklua_load_count = raklua_load_count + 1
    return { mock = true }
end
-- Ensure the test observes the client's explicit RakLua require instead of
-- inheriting a module cached by an embedding runner.
package.loaded["RakLua"] = nil

local original_print = print
local captured_logs = {}
print = function(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[#parts + 1] = tostring(select(i, ...))
    end
    captured_logs[#captured_logs + 1] = table.concat(parts, "\\t")
end

local packet_text = 'window.executeEvent("event.api.setToken", `{"token":"SMOKE_GAME_TOKEN","server":42}`)'
local packet_read_index = 1
local packet_values = { 220, 17, 42, #packet_text, 0 }
local packet_bs = {}
local cef_emulations = {}
raknetNewBitStream = function() return {} end
raknetBitStreamWriteInt8 = function(bs, value) bs[#bs + 1] = value end
raknetBitStreamWriteInt16 = function(bs, value) bs[#bs + 1] = value end
raknetBitStreamWriteInt32 = function(bs, value) bs[#bs + 1] = value end
raknetBitStreamWriteString = function(bs, value) bs[#bs + 1] = value end
raknetEmulPacketReceiveBitStream = function(id, bs)
    cef_emulations[#cef_emulations + 1] = { id = id, data = bs }
end
raknetDeleteBitStream = function() end
raknetBitStreamGetReadOffset = function() return (packet_read_index - 1) * 8 end
raknetBitStreamSetReadOffset = function(_, offset) packet_read_index = math.floor(offset / 8) + 1 end
raknetBitStreamIgnoreBits = function(_, bits)
    assert(bits == 8 or bits == 128, "Arizona parser skipped an unexpected BitStream region")
    packet_read_index = packet_read_index + math.floor(bits / 8)
end
raknetBitStreamReadInt8 = function()
    local value = packet_values[packet_read_index]
    packet_read_index = packet_read_index + 1
    return value
end
raknetBitStreamReadInt16 = function()
    local value = packet_values[packet_read_index]
    packet_read_index = packet_read_index + 1
    return value
end
raknetBitStreamReadInt32 = function()
    local value = packet_values[packet_read_index]
    packet_read_index = packet_read_index + 1
    return value
end
raknetBitStreamGetNumberOfBitsUsed = function() return #packet_text * 8 end
raknetBitStreamReadString = function(_, length)
    if length == 0 then
        packet_read_index = packet_read_index + 1
        return ""
    end
    assert(length == #packet_text, "Arizona packet text length mismatch")
    packet_read_index = packet_read_index + 1
    return packet_text
end
local compressed_packet_text = 'window.executeEvent("event.api.setToken", `{"token":"SMOKE_COMPRESSED_TOKEN","server":43}`)'
raknetBitStreamDecodeString = function(_, length)
    assert(length == #compressed_packet_text + 1, "Arizona compressed string length mismatch")
    packet_read_index = packet_read_index + 1
    return compressed_packet_text
end
addEventHandler = function(name, callback) event_handlers[name] = callback end

thisScript = function()
    return { path = test_dir .. "/lib/ArzMarket_Neo.lua", filename = "ArzMarket_Neo.lua" }
end

local commands = {}
local samp_api_ready = false
sampRegisterChatCommand = function(name, callback)
    assert(samp_api_ready, "chat command API must not be used before SA-MP readiness")
    commands[name] = callback
end
isSampAvailable = function() return samp_api_ready end

local wait_used = false
wait = function()
    if not wait_used then
        wait_used = true
        error("__SMOKE_THREAD_STOP__")
    end
end

lua_thread = {
    create = function(fn)
        local ok, err = pcall(fn)
        if not ok and not tostring(err):find("__SMOKE_THREAD_STOP__", 1, true) then
            error(err)
        end
        return {}
    end
}

local chunk, load_err = loadfile("release/ArzMarket_Neo.lua")
assert(chunk, "client Lua failed to parse: " .. tostring(load_err))
local client = chunk()
assert(type(client) == "table" and type(client.tick) == "function", "client tick entrypoint missing")
assert(raklua_load_count == 1, "client did not initialize the NeoMloader RakLua bridge")

assert(next(commands) == nil, "commands should wait until the game API is ready")
assert(type(frame_condition) == "function" and type(frame_draw) == "function", "mimgui OnFrame was not registered")

-- Simulate the one-shot Arizona CEF auth event before SA-MP chat commands exist.
assert(type(event_handlers.onReceivePacket) == "function",
    "Arizona onReceivePacket handler was not registered")
assert(type(event_handlers.onReceiveRpc) == "function",
    "Arizona onReceiveRpc observer was not registered")
assert(type(event_handlers.onSendPacket) == "function",
    "Arizona onSendPacket CEF observer was not registered")
event_handlers.onReceivePacket(220, packet_bs)
assert(packet_read_index == 1, "packet reader did not restore the shared BitStream offset")
samp_api_ready = true
client.tick()
assert(type(commands.crr) == "function", "/crr was not registered after SA-MP readiness")
assert(type(commands.arzmarket) == "function", "/arzmarket alias was not registered")
assert(type(commands.arzrefresh) == "function", "/arzrefresh was not registered")
assert(request_count.market == 0, "market API must wait for the marketplace key")
commands.crr()
assert(frame_condition() == true, "menu did not open")
commands.arzrefresh()
client.tick()
assert(request_count.market == 0, "market API must not be retried while game token exists but marketplace key is missing")

-- The original marketplace flow asks the user to get a key from the Telegram/VK bot.
click_target = "Аккаунт"
frame_draw()
click_target = "Открыть Telegram-бота"
frame_draw()
assert(#cef_emulations == 1 and cef_emulations[1].id == 220,
    "Telegram auth link was not opened through Arizona CEF")
assert(cef_emulations[1].data[#cef_emulations[1].data]:find("https://t.me/ArzMarketManager_bot", 1, true),
    "Telegram bot URL missing from CEF request")
click_target = "Открыть VK"
frame_draw()
assert(#cef_emulations == 2 and cef_emulations[2].id == 220,
    "VK auth link was not opened through Arizona CEF")
click_target = "Проверить ключ"
frame_draw()
assert(request_count.auth == 1, "marketplace key check endpoint was not called")
assert(request_count.auth_url == "https://api.arz.market/api/checkKey/SMOKE_PREMIUM_KEY",
    "marketplace auth endpoint URL mismatch")
assert(request_count.auth_headers["Content-Type"] == "application/json; charset=utf-8",
    "marketplace auth content type missing")
local premium_file = io.open(test_dir .. "/lib/ArzMarketPremium.json", "rb")
assert(premium_file, "marketplace auth was not persisted")
local premium_contents = premium_file:read("*a")
premium_file:close()
assert(premium_contents:find("SMOKE_PREMIUM_KEY", 1, true), "marketplace key was not persisted")
client.tick()
assert(request_count.market >= 1, "market API was not requested after successful key auth")

-- A second packet exercises Arizona's encoded-string branch and forces a
-- non-zero shared cursor. The client must rewind for parsing and restore it.
packet_text = compressed_packet_text
packet_values = { 220, 17, 43, #compressed_packet_text, 1 }
packet_read_index = 4
event_handlers.onReceivePacket(220, packet_bs)
assert(packet_read_index == 4, "compressed packet reader did not restore the shared BitStream offset")
client.tick()
local auth_file = io.open(test_dir .. "/lib/ArzMarketAuth.json", "rb")
assert(auth_file, "captured game auth was not persisted")
local auth_contents = auth_file:read("*a")
auth_file:close()
assert(auth_contents:find("SMOKE_COMPRESSED_TOKEN", 1, true), "compressed CEF token was not captured")
assert(auth_contents:find('"server":"43"', 1, true), "compressed CEF server ID was not captured")

-- Also accept runtimes that pass only the Arizona packet body (without byte 220).
local body_only_text = 'window.executeEvent("event.api.setToken", `{"token":"SMOKE_BODY_TOKEN","server":44}`)'
packet_text = body_only_text
packet_values = { 17, 44, #body_only_text, 0, body_only_text }
packet_read_index = 3
event_handlers.onReceivePacket(220, packet_bs)
assert(packet_read_index == 3, "body-only packet parser did not restore the shared BitStream offset")
client.tick()
local body_auth_file = io.open(test_dir .. "/lib/ArzMarketAuth.json", "rb")
assert(body_auth_file, "body-only game auth was not persisted")
local body_auth_contents = body_auth_file:read("*a")
body_auth_file:close()
assert(body_auth_contents:find("SMOKE_BODY_TOKEN", 1, true), "body-only packet token was not captured")
assert(body_auth_contents:find('"server":"44"', 1, true), "body-only packet server ID was not captured")

-- Arizona packet 220 / sub-ID 10 is onArizonaLoadJs. Its JavaScript and
-- auxiliary maybeEncoded string must also be inspected for the token bootstrap.
local load_js_text = 'window.executeEvent("event.api.setToken", `{"token":"SMOKE_JS_TOKEN","server":47}`)'
packet_text = load_js_text
packet_values = { 220, 10 }
for _ = 1, 16 do packet_values[#packet_values + 1] = 0 end
packet_values[#packet_values + 1] = #load_js_text
packet_values[#packet_values + 1] = 0
packet_values[#packet_values + 1] = 0
packet_values[#packet_values + 1] = 0
packet_values[#packet_values + 1] = 47
packet_read_index = 1
event_handlers.onReceivePacket(220, packet_bs)
assert(packet_read_index == 1, "LoadJs parser did not restore the shared BitStream offset")
client.tick()
local load_js_auth_file = io.open(test_dir .. "/lib/ArzMarketAuth.json", "rb")
assert(load_js_auth_file, "LoadJs game auth was not persisted")
local load_js_auth_contents = load_js_auth_file:read("*a")
load_js_auth_file:close()
assert(load_js_auth_contents:find("SMOKE_JS_TOKEN", 1, true), "LoadJs token was not captured")
assert(load_js_auth_contents:find('"server":"47"', 1, true), "LoadJs server ID was not captured")

-- Some builds may route Arizona's CEF display through incoming RPC 220.
local rpc_text = 'window.executeEvent("event.api.setToken", `{"token":"SMOKE_RPC_TOKEN","server":45}`)'
packet_text = rpc_text
packet_values = { 17, 45, #rpc_text, 0, rpc_text }
packet_read_index = 2
event_handlers.onReceiveRpc(220, packet_bs)
assert(packet_read_index == 2, "RPC 220 parser did not restore the shared BitStream offset")
client.tick()
local rpc_auth_file = io.open(test_dir .. "/lib/ArzMarketAuth.json", "rb")
assert(rpc_auth_file, "RPC game auth was not persisted")
local rpc_auth_contents = rpc_auth_file:read("*a")
rpc_auth_file:close()
assert(rpc_auth_contents:find("SMOKE_RPC_TOKEN", 1, true), "RPC 220 CEF token was not captured")

-- Arizona CEF can also return browser messages as outgoing packet 220 / sub-ID 18.
local market_calls_before_late_token = request_count.market
local outgoing_cef_text = 'event.api.setToken({"token":"SMOKE_OUTGOING_TOKEN","server":46})'
packet_text = outgoing_cef_text
packet_values = { 220, 18, #outgoing_cef_text, outgoing_cef_text }
packet_read_index = 3
event_handlers.onSendPacket(220, packet_bs)
assert(packet_read_index == 3, "outgoing CEF parser did not restore the shared BitStream offset")
client.tick() -- run the queued Marketplace refresh, as the real NeoMloader frame loop does
local outgoing_auth_file = io.open(test_dir .. "/lib/ArzMarketAuth.json", "rb")
assert(outgoing_auth_file, "outgoing CEF game auth was not persisted")
local outgoing_auth_contents = outgoing_auth_file:read("*a")
outgoing_auth_file:close()
assert(outgoing_auth_contents:find("SMOKE_OUTGOING_TOKEN", 1, true),
    "outgoing CEF token was not captured")
assert(request_count.market > market_calls_before_late_token,
    "marketplace was not refreshed when the game token arrived after marketplace authentication")

-- The mobile build may carry the CEF bootstrap in a different packet ID.
-- The raw-byte scanner must find the marker without relying on packet 220 framing.
local raw_packet_token = 'event.api.setToken({"token":"SMOKE_RAW_PACKET_TOKEN","server":48})'
packet_text = raw_packet_token
packet_read_index = 2
event_handlers.onReceivePacket(101, packet_bs)
assert(packet_read_index == 2, "raw packet scanner did not restore the shared BitStream offset")
client.tick()
local raw_auth_file = io.open(test_dir .. "/lib/ArzMarketAuth.json", "rb")
assert(raw_auth_file, "raw packet token was not persisted")
local raw_auth_contents = raw_auth_file:read("*a")
raw_auth_file:close()
assert(raw_auth_contents:find("SMOKE_RAW_PACKET_TOKEN", 1, true),
    "raw packet scanner failed to capture token from non-220 packet")
packet_values = { 220, 84 }
packet_read_index = 1
event_handlers.onReceivePacket(220, packet_bs)
assert(packet_read_index == 1, "non-CEF packet reader did not restore the shared BitStream offset")

local diagnostic_log = table.concat(captured_logs, "\\n")
assert(diagnostic_log:find("raw packet scan found CEF setToken marker", 1, true)
    or diagnostic_log:find("Raw packet scan found CEF setToken marker", 1, true),
    "raw packet marker scanner was not exercised")
assert(not diagnostic_log:find("SMOKE_RAW_PACKET_TOKEN", 1, true),
    "raw packet game API token leaked into diagnostics")
assert(diagnostic_log:find("Arizona onArizonaLoadJs получен", 1, true),
    "Arizona LoadJs event was not recognized")
assert(diagnostic_log:find("Arizona onArizonaDisplay получен (packet-id + sub-ID)", 1, true),
    "packet-ID layout was not recognized")
assert(diagnostic_log:find("Arizona onArizonaDisplay получен (body-only (sub-ID at offset zero))", 1, true),
    "body-only layout was not recognized")
assert(diagnostic_log:find("Дополнительный перехват включён: onSendPacket (CEF 220/18)", 1, true),
    "outgoing CEF observer was not installed")
assert(diagnostic_log:find("Исходящий CEF packet 220 / subId 18 обнаружен", 1, true),
    "outgoing CEF packet was not recognized")
assert(not diagnostic_log:find("SMOKE_OUTGOING_TOKEN", 1, true),
    "outgoing CEF token leaked into diagnostics")
assert(diagnostic_log:find("Дополнительный перехват включён: onReceiveRpc", 1, true),
    "RPC observer was not installed")
assert(diagnostic_log:find("Arizona CEF display найден через onReceiveRpc (subId 17)", 1, true),
    "RPC 220 CEF payload was not recognized")
assert(not diagnostic_log:find("SMOKE_RPC_TOKEN", 1, true),
    "RPC game API token leaked into diagnostics")
assert(diagnostic_log:find("packet_text safe sample:", 1, true),
    "sanitized packet_text sample was not logged")
assert(diagnostic_log:find('"token":"[REDACTED]"', 1, true),
    "token field was not redacted in packet_text sample")
assert(not diagnostic_log:find("SMOKE_GAME_TOKEN", 1, true),
    "game API token leaked into diagnostics")

assert(request_count.last_url == "https://api.arz.market/api/getMarketplace/-1",
    "client did not call the original marketplace endpoint")
assert(request_count.last_body:find('"authToken":"SMOKE_OUTGOING_TOKEN"', 1, true),
    "latest captured game API token was not sent in original GET body")
assert(request_count.last_body:find('"serverId":"46"', 1, true),
    "latest captured game server ID was not sent in original GET body")
assert(request_count.last_body:find('"authClient":"SMOKE_PREMIUM_KEY"', 1, true),
    "marketplace key was not sent in original GET body")
assert(request_count.last_headers["Content-Type"] == "application/json",
    "original API JSON content type is missing")

click_target = "Продажа"
drawn_text = {}
frame_draw()
local sale_text = table.concat(drawn_text, "\n")
assert(sale_text:find("Smoke Ruby", 1, true), "sale item name was not rendered")
assert(sale_text:find("Цена: 150000", 1, true), "sale price was not rendered")
assert(sale_text:find("Кол%-во: 2"), "sale quantity was not rendered")
assert(sale_text:find("SmokeTester", 1, true), "seller name was not rendered")

click_target = "Скупка"
drawn_text = {}
frame_draw()
local buy_text = table.concat(drawn_text, "\n")
assert(buy_text:find("Smoke Dragon Mask", 1, true), "buy item name was not rendered")
assert(buy_text:find("Цена: 90000", 1, true), "buy price was not rendered")

click_target = "Лавки"
drawn_text = {}
frame_draw()
local shop_text = table.concat(drawn_text, "\n")
assert(shop_text:find("Найдено лавок: 1", 1, true), "lavka count was not rendered")
assert(shop_text:find("SmokeTester", 1, true), "lavka owner was not rendered")

assert(request_count.items == 1, "item map should be fetched once, got " .. request_count.items)
assert(request_count.market >= 1, "market API was not requested")

-- Object-map response must still expose a valid shop and its listings.
market_payload = "MOCK_MARKET_OBJECT"
commands.arzrefresh()
client.tick()
click_target = "Лавки"
drawn_text = {}
frame_draw()
local object_map_text = table.concat(drawn_text, "\n")
assert(object_map_text:find("Найдено лавок: 1", 1, true), "object-map response was not normalized")
assert(object_map_text:find("SmokeTester", 1, true), "object-map lavka owner was not rendered")

-- A wrapped empty array is a valid empty feed, not an unknown schema.
market_payload = '{"list":[]}'
commands.arzrefresh()
client.tick()
click_target = "Главная"
drawn_text = {}
frame_draw()
local empty_text = table.concat(drawn_text, "\n")
assert(empty_text:find("Игроков в ответе: 0", 1, true), "empty wrapped response was not accepted")
assert(empty_text:find("Лавок: 0", 1, true), "empty original feed was not rendered")

commands.crr()
assert(frame_condition() == false, "menu did not close")

print = original_print
print("CLIENT_SMOKE_OK")
print("offers: sale=1 buy=1; lavkas=1; HTTP market calls=" .. request_count.market)
