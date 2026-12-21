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
        return '{"authKey":"' .. tostring(value.authKey) ..
            '","authToken":"' .. tostring(value.authToken) ..
            '","scriptVersion":"' .. tostring(value.scriptVersion) ..
            '","serverId":"' .. tostring(value.serverId) ..
            '","authClient":"' .. tostring(value.authClient) .. '"}'
    end,
    decode = function(raw)
        if raw == "MOCK_ITEMS" then return item_map end
        if raw == "MOCK_MARKET" then return { list = feed, queue = 0 } end
        if raw == "MOCK_MARKET_OBJECT" then return { list = { seller = feed[1] }, queue = 0 } end
        if raw == '{"list":[]}' then return { list = {}, queue = 0 } end
        error("unexpected mock JSON payload: " .. tostring(raw))
    end
}

local request_count = { items = 0, market = 0, last_url = "", last_body = "", last_headers = nil }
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
    InputText = function() return false end,
    InputInt = function() return false end
}

local mock_sampev = { INTERFACE = { INCOMING_PACKETS = {}, INCOMING_RPCS = {} } }
package.loaded["samp.events"] = mock_sampev
package.preload["samp.events"] = function() return mock_sampev end
package.preload["mimgui"] = function() return mock_imgui end
package.preload["requests"] = function() return mock_requests end
package.preload["cjson"] = function() return mock_json end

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
local packet_reads = { 17, #packet_text, 0 }
local packet_read_index = 0
local packet_id_skipped = false
local packet_payload_skip_seen = false
raknetBitStreamReadInt8 = function()
    assert(packet_id_skipped, "packet ID was not skipped before custom reader")
    packet_read_index = packet_read_index + 1
    return packet_reads[packet_read_index]
end
raknetBitStreamReadInt16 = function()
    assert(packet_id_skipped, "packet ID was not skipped before custom reader")
    packet_read_index = packet_read_index + 1
    return packet_reads[packet_read_index]
end
raknetBitStreamIgnoreBits = function(_, bits)
    if bits == 8 then
        packet_id_skipped = true
    elseif bits == 32 then
        assert(packet_id_skipped, "CEF payload offset was applied before packet ID skip")
        packet_payload_skip_seen = true
    end
end
raknetBitStreamReadString = function(_, length)
    assert(packet_id_skipped, "packet ID was not skipped")
    assert(packet_payload_skip_seen, "CEF payload header was not skipped")
    assert(length == #packet_text, "CEF packet length mismatch")
    return packet_text
end
raknetBitStreamDecodeString = function() error("compressed branch not expected in smoke test") end

thisScript = function()
    return { path = test_dir .. "/lib/ArzMarket_Neo.lua", filename = "ArzMarket_Neo.lua" }
end

local commands = {}
sampRegisterChatCommand = function(name, callback) commands[name] = callback end
isSampAvailable = function() return true end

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

assert(type(commands.crr) == "function", "/crr was not registered")
assert(type(commands.arzmarket) == "function", "/arzmarket alias was not registered")
assert(type(commands.arzrefresh) == "function", "/arzrefresh was not registered")
assert(type(frame_condition) == "function" and type(frame_draw) == "function", "mimgui OnFrame was not registered")

commands.crr()
assert(frame_condition() == true, "menu did not open")

-- Simulate packet 220 / event.api.setToken via NeoMloader's samp.events reader.
local packet_entry = mock_sampev.INTERFACE.INCOMING_PACKETS[220]
assert(type(packet_entry) == "table" and type(packet_entry[2]) == "function",
    "CEF token packet 220 handler was not registered")
local rpc_entry = mock_sampev.INTERFACE.INCOMING_RPCS[220]
assert(type(rpc_entry) == "table" and type(rpc_entry[2]) == "function",
    "CEF token RPC 220 handler was not registered")
-- Mirror samp.events.core.process_packet(): incoming packet readers start
-- after the packet ID byte has been skipped by an 8-bit offset.
local packet_bs = {}
raknetBitStreamIgnoreBits(packet_bs, 8)
local packet_args = packet_entry[2](packet_bs)
assert(type(packet_args) == "table" and type(packet_args[1]) == "string",
    "CEF token packet reader failed")
assert(packet_id_skipped and packet_payload_skip_seen,
    "incoming packet offset sequence did not match samp.events")
mock_sampev.onArzMarketTokenPacket(packet_args[1])
client.tick()

local diagnostic_log = table.concat(captured_logs, "\\n")
assert(diagnostic_log:find("packet_text safe sample:", 1, true),
    "sanitized packet_text sample was not logged")
assert(diagnostic_log:find('"token":"[REDACTED]"', 1, true),
    "token field was not redacted in packet_text sample")
assert(not diagnostic_log:find("SMOKE_GAME_TOKEN", 1, true),
    "game API token leaked into diagnostics")

assert(request_count.last_url == "https://api.arz.market/api/getMarketplace/-1",
    "client did not call the original marketplace endpoint")
assert(request_count.last_body:find('"authToken":"SMOKE_GAME_TOKEN"', 1, true),
    "game API token was not sent in original GET body")
assert(request_count.last_body:find('"serverId":"42"', 1, true),
    "game server ID was not sent in original GET body")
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
