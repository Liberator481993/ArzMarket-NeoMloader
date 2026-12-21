-- Mock-runtime smoke test for the NeoMloader marketplace client.
-- Run with: luajit tests/client_smoke.lua

local ffi = require("ffi")
local test_dir = "/tmp/arzmarket-manual-smoke"
os.execute("mkdir -p " .. test_dir .. "/lib")
os.remove(test_dir .. "/lib/ArzMarketAuth.json")
os.remove(test_dir .. "/lib/ArzMarketPremium.json")
os.remove(test_dir .. "/lib/ArzMarket_items.json")
os.remove(test_dir .. "/lib/ArzMarket_items.time")

local feed = {
    serverId = 42, LavkaUid = 77, username = "SmokeTester", userStatus = 1,
    items_sell = { 101 }, price_sell = { 150000 }, count_sell = { 2 },
    items_buy = { "202(+5)" }, price_buy = { 90000 }, count_buy = { 1 }
}
local item_map = { ["101"] = "Smoke Ruby", ["202"] = "Smoke Dragon Mask" }
local function quote(v) return '"' .. tostring(v) .. '"' end
local mock_json = {
    encode = function(v)
        if v.token then return '{"token":' .. quote(v.token) .. ',"server":' .. quote(v.server) .. '}' end
        if v.key then return '{"key":' .. quote(v.key) .. ',"user_temp_key":' .. quote(v.user_temp_key or '') ..
            ',"user":' .. quote(v.user or '') .. ',"end_time":' .. quote(v.end_time or '') .. '}' end
        return '{"authKey":' .. quote(v.authKey) .. ',"authToken":' .. quote(v.authToken) ..
            ',"scriptVersion":' .. quote(v.scriptVersion) .. ',"serverId":' .. quote(v.serverId) ..
            ',"authClient":' .. quote(v.authClient) .. '}'
    end,
    decode = function(raw)
        if raw == "MOCK_AUTH" then
            return { endTime = "31.12.2027", userName = "SmokePremium", UserTempKey = "SMOKE_TEMP_KEY" }
        end
        if raw == "MOCK_ITEMS" then return item_map end
        if raw == "MOCK_MARKET" then return { list = feed, queue = 0 } end
        error("unexpected mock JSON payload: " .. tostring(raw))
    end
}
local calls = { market = 0, auth = 0, last_body = "", last_headers = nil }
local mock_requests = {
    https_socket = {},
    get = function(url, args)
        if url:find("items.json", 1, true) then return { status_code = 200, text = "MOCK_ITEMS" } end
        if url:find("https://api.arz.market/api/getMarketplace/", 1, true) == 1 then
            calls.market = calls.market + 1
            calls.last_body = args and args.data or ""
            calls.last_headers = args and args.headers or nil
            return { status_code = 200, text = "MOCK_MARKET" }
        end
        error("unexpected GET URL: " .. tostring(url))
    end,
    post = function(url, args)
        calls.auth = calls.auth + 1
        assert(url == "https://api.arz.market/api/checkKey/SMOKE_PREMIUM_KEY", "wrong key-check URL")
        assert(args.headers["Content-Type"] == "application/json; charset=utf-8", "missing auth content type")
        return { status_code = 201, text = "MOCK_AUTH" }
    end
}
local new = {
    bool = ffi.typeof("bool[1]"),
    int = ffi.typeof("int[1]"),
    char = setmetatable({}, { __index = function(_, n)
        return function(initial)
            local size = tonumber(n)
            local b = ffi.new("char[?]", size)
            if type(initial) == "string" and #initial > 0 then ffi.copy(b, initial, math.min(#initial, size - 1)) end
            return b
        end
    end })
}
local frame_condition, frame_draw, click_target
local drawn_text = {}
local mock_imgui = {
    new = new,
    Col = { WindowBg = 0, Border = 1, ChildBg = 2, Button = 3, ButtonHovered = 4, ButtonActive = 5 },
    Cond = { FirstUseEver = 4 },
    ImVec2 = function(x,y) return {x=x,y=y} end,
    ImVec4 = function(x,y,z,w) return {x=x,y=y,z=z,w=w} end,
    GetIO = function() return { DisplaySize = {x=740,y=360} } end,
    OnFrame = function(c,d) frame_condition,frame_draw=c,d end,
    SetNextWindowSize = function() end, PushStyleColor = function() end, PopStyleColor = function() end,
    Begin = function() return true end, End = function() end, SameLine = function() end,
    Separator = function() end, BeginChild = function() return true end, EndChild = function() end,
    TextUnformatted = function(v) drawn_text[#drawn_text+1]=tostring(v) end,
    Button = function(label) if click_target==label then click_target=nil; return true end return false end,
    InputText = function(label, buffer)
        local values = {
            ["Игровой API-токен"]="SMOKE_MANUAL_GAME_TOKEN",
            ["ID сервера"]="42",
            ["Ключ Marketplace"]="SMOKE_PREMIUM_KEY"
        }
        if values[label] then ffi.fill(buffer, ffi.sizeof(buffer), 0); ffi.copy(buffer, values[label]) end
        return false
    end,
    InputInt = function() return false end
}
package.preload["mimgui"] = function() return mock_imgui end
package.preload["requests"] = function() return mock_requests end
package.preload["cjson"] = function() return mock_json end
package.preload["RakLua"] = function() return {} end
local packet_handlers = {}
addEventHandler = function(name, callback)
    assert(type(callback) == "function")
    packet_handlers[name] = callback
end
raknetBitStreamGetReadOffset = function(bs) return bs.offset end
raknetBitStreamSetReadOffset = function(bs, offset) bs.offset = offset; return true end
raknetBitStreamIgnoreBits = function(bs, bits) bs.offset = bs.offset + bits / 8 end
raknetBitStreamReadInt8 = function(bs)
    local value = bs.data:byte(bs.offset + 1)
    if value == nil then error("read past end") end
    bs.offset = bs.offset + 1
    return value
end
raknetBitStreamReadInt16 = function(bs)
    local a = raknetBitStreamReadInt8(bs)
    local b = raknetBitStreamReadInt8(bs)
    return a + b * 256
end
raknetBitStreamReadString = function(bs, length)
    local value = bs.data:sub(bs.offset + 1, bs.offset + length)
    bs.offset = bs.offset + length
    return value
end
raknetBitStreamDecodeString = function(bs, length)
    return raknetBitStreamReadString(bs, length)
end
-- Mock NeoMloader RakLua registration and BitStream API for deterministic capture tests.
thisScript = function() return { path = test_dir .. "/lib/ArzMarket_Neo.lua" } end
local commands, game_ready = {}, false
sampRegisterChatCommand = function(name, fn) assert(game_ready); commands[name]=fn end
local logs = {}
local old_print = print
print = function(...) local p={}; for i=1,select("#",...) do p[#p+1]=tostring(select(i,...)) end; logs[#logs+1]=table.concat(p," ") end

local chunk,err=loadfile("release/ArzMarket_Neo.lua")
assert(chunk,"client parse failed: "..tostring(err))
local client=chunk()
assert(type(client)=="table" and type(client.tick)=="function","missing tick")
assert(type(packet_handlers.onReceivePacket)=="function","RakLua packet hook was not installed")
local non_target_packet = { data = string.char(220,17), offset = 0 }
packet_handlers.onReceivePacket(221, non_target_packet)
assert(non_target_packet.offset==0,"non-target packet was read")
local ignored_packet = { data = string.char(220,161), offset = 0 }
packet_handlers.onReceivePacket(220, ignored_packet)
assert(ignored_packet.offset==0,"non-CEF packet BitStream offset was not restored")
local captured_payload = 'window.executeEvent("event.api.setToken", `{"token":"SMOKE_CAPTURED_TOKEN","server":42}`)';
local packet_data = string.char(159,17,0,0,0,0,#captured_payload % 256,math.floor(#captured_payload / 256),0) .. captured_payload
local packet_stream = { data = packet_data, offset = 0 }
packet_handlers.onReceivePacket(220, packet_stream)
assert(packet_stream.offset==0,"packet BitStream read offset was not restored")
assert(ignored_packet.offset==0,"ignored packet changed its BitStream offset")
local captured_auth=io.open(test_dir.."/lib/ArzMarketAuth.json","rb")
assert(captured_auth,"CEF token event did not persist local auth")
local captured_text=captured_auth:read("*a"); captured_auth:close()
assert(captured_text:find("SMOKE_CAPTURED_TOKEN",1,true),"CEF token was not saved")
assert(captured_text:find('"server":"42"',1,true),"CEF server ID was not saved")
assert(next(commands)==nil,"chat commands registered too early")
assert(type(frame_condition)=="function" and type(frame_draw)=="function","mimgui frame missing")
game_ready=true
client.tick()
assert(type(commands.crr)=="function" and type(commands.arzrefresh)=="function","chat commands missing")
commands.crr()
click_target="Аккаунт"
frame_draw()
click_target="Сохранить игровой токен"
frame_draw()
local auth=io.open(test_dir.."/lib/ArzMarketAuth.json","rb")
assert(auth,"manual auth file was not saved")
local auth_text=auth:read("*a"); auth:close()
assert(auth_text:find("SMOKE_MANUAL_GAME_TOKEN",1,true),"manual token not saved")
assert(auth_text:find('"server":"42"',1,true),"server ID not saved")

click_target="Проверить ключ"
frame_draw()
assert(calls.auth==1,"marketplace key check was not called")
client.tick()
assert(calls.market>=1,"marketplace API was not called after manual auth")
assert(calls.last_body:find('"authToken":"SMOKE_MANUAL_GAME_TOKEN"',1,true),"manual token missing from authToken")
assert(calls.last_body:find('"serverId":"42"',1,true),"manual server ID missing from request")
assert(calls.last_body:find('"authClient":"SMOKE_PREMIUM_KEY"',1,true),"marketplace key missing from request")
assert(calls.last_headers["Content-Type"]=="application/json","marketplace JSON header missing")
local joined=table.concat(logs,"\n")
assert(not joined:find("SMOKE_MANUAL_GAME_TOKEN",1,true),"game token leaked into logs")
assert(not joined:find("SMOKE_CAPTURED_TOKEN",1,true),"captured game token leaked into logs")
assert(not joined:find("SMOKE_PREMIUM_KEY",1,true),"marketplace key leaked into logs")

click_target="Удалить токен"
frame_draw()
assert(io.open(test_dir.."/lib/ArzMarketAuth.json","rb")==nil,"clear-token did not remove local auth")
assert(not joined:find("SMOKE_MANUAL_GAME_TOKEN",1,true),"token leaked into diagnostics")
print=old_print
print("CLIENT_SMOKE_OK")
print("automatic packet capture + manual fallback: saved, passed into API request, omitted from logs, and cleared")
