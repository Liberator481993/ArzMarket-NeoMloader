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
    decode = function(raw)
        if raw == "MOCK_ITEMS" then return item_map end
        if raw == "MOCK_MARKET" then return { data = feed } end
        if raw == "MOCK_MARKET_OBJECT" then return { result = { seller = feed[1] } } end
        if raw == '{"data":[]}' then return { data = {} } end
        error("unexpected mock JSON payload: " .. tostring(raw))
    end
}

local request_count = { items = 0, market = 0 }
local market_payload = "MOCK_MARKET"
local mock_requests = {
    https_socket = {},
    get = function(url, args)
        if url:find("items.json", 1, true) then
            request_count.items = request_count.items + 1
            return { status_code = 200, text = "MOCK_ITEMS" }
        end
        if url == "https://api.arz.market/api/getSelectedMarketplace/-1" then
            request_count.market = request_count.market + 1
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
    Cond = { FirstUseEver = 4 },
    ImVec2 = function(x, y) return { x = x, y = y } end,
    GetIO = function() return { DisplaySize = { x = 740, y = 360 } } end,
    OnFrame = function(condition, draw)
        frame_condition = condition
        frame_draw = draw
        return {}
    end,
    SetNextWindowSize = function() end,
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

package.preload["mimgui"] = function() return mock_imgui end
package.preload["requests"] = function() return mock_requests end
package.preload["cjson"] = function() return mock_json end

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
client.tick()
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
local object_map_text = table.concat(drawn_text, "\\n")
assert(object_map_text:find("Найдено лавок: 1", 1, true), "object-map response was not normalized")
assert(object_map_text:find("SmokeTester", 1, true), "object-map lavka owner was not rendered")

-- A wrapped empty array is a valid empty feed, not an unknown schema.
market_payload = '{"data":[]}'
commands.arzrefresh()
client.tick()
click_target = "Главная"
drawn_text = {}
frame_draw()
local empty_text = table.concat(drawn_text, "\\n")
assert(empty_text:find("Игроков в ответе: 0", 1, true), "empty wrapped response was not accepted")
assert(empty_text:find("$.data [empty-array]", 1, true), "empty-array path was not reported")

commands.crr()
assert(frame_condition() == false, "menu did not close")

print("CLIENT_SMOKE_OK")
print("offers: sale=1 buy=1; lavkas=1; HTTP market calls=" .. request_count.market)
