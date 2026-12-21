--[[
  Arizona Market 3.57 — NeoMloader Android client
  First clean-room module: read-only live marketplace browser.
  No image textures / AddImageRounded calls. Network is isolated in lua_thread.
]]

local SCRIPT_VERSION = "0.1.3"
local RAW_BASE = "https://raw.githubusercontent.com/Liberator481993/ArzMarket-NeoMloader/main"
local MARKET_API = "https://api.arz.market/api/getSelectedMarketplace/-1"
local ITEMS_URL = RAW_BASE .. "/data/items.json"

local imgui = require("mimgui")
local ffi = require("ffi")
local requests = require("requests")
local json = require("cjson")

local APP = {
    open = imgui.new.bool(false),
    search = imgui.new.char[128](""),
    server = imgui.new.int(-1),
    page = 1,
    section = "home",
    sort_desc = true,
    loading = false,
    ready = false,
    users = {},
    offers = {},
    shops = {},
    items = {},
    logs = {},
    status = "Ожидание запуска",
    error = "",
    updated = "—",
    last_refresh = 0,
    last_total_users = 0,
    last_shop_count = 0,
    last_sell_count = 0,
    last_buy_count = 0
}

local function log(message)
    local line = os.date("%H:%M:%S") .. "  " .. tostring(message)
    APP.logs[#APP.logs + 1] = line
    if #APP.logs > 120 then table.remove(APP.logs, 1) end
    print("[ArzMarket] " .. tostring(message))
    pcall(function()
        local f = io.open("/sdcard/Android/media/com.arizona21.game.web/neomloader/ArzMarket_client.log", "a")
        if f then f:write(os.date("%Y-%m-%d %H:%M:%S") .. " [Client] " .. tostring(message) .. "\\n"); f:close() end
    end)
end

local function build_diagnostic_report()
    local lines = {
        "ARZMARKET NEOMLOADER DIAGNOSTICS",
        "Client: " .. SCRIPT_VERSION,
        "Time: " .. os.date("%Y-%m-%d %H:%M:%S"),
        "Status: " .. tostring(APP.status),
        "Ready: " .. tostring(APP.ready),
        "Loading: " .. tostring(APP.loading),
        "Error: " .. tostring(APP.error),
        "Users: " .. tostring(APP.last_total_users),
        "Shops: " .. tostring(APP.last_shop_count),
        "Sell offers: " .. tostring(APP.last_sell_count),
        "Buy offers: " .. tostring(APP.last_buy_count),
        "Lua: " .. tostring(_VERSION),
        "",
        "EVENT LOG:"
    }
    for i = 1, #APP.logs do lines[#lines + 1] = APP.logs[i] end
    return table.concat(lines, "\\n")
end

local function copy_diagnostic_report()
    local report = build_diagnostic_report()
    local copied, err = false, "clipboard API unavailable"
    if type(setClipboardText) == "function" then copied, err = pcall(setClipboardText, report)
    elseif type(setclipboard) == "function" then copied, err = pcall(setclipboard, report) end
    if copied then log("Диагностика скопирована в буфер обмена. Вставь её сюда.")
    else log("Копирование не сработало: " .. tostring(err)) end
end

local function safe_number(value, fallback)
    local n = tonumber(value)
    if n == nil then return fallback or 0 end
    return n
end

local function script_directory()
    local ok, script = pcall(thisScript)
    if ok and script then
        local path = script.path or script.filename
        if type(path) == "string" then
            local dir = path:match("^(.*)[/\\][^/\\]+$")
            if dir and dir ~= "" then return dir end
        end
    end

    local info = debug.getinfo(1, "S")
    local path = info and info.source or ""
    if path:sub(1, 1) == "@" then path = path:sub(2) end
    local dir = path:match("^(.*)[/\\][^/\\]+$")
    if dir and dir ~= "" then return dir end

    if type(getWorkingDirectory) == "function" then
        local good, cwd = pcall(getWorkingDirectory)
        if good and type(cwd) == "string" and cwd ~= "" then return cwd end
    end
    return "/sdcard/Android/media/com.arizona21.game.web/neomloader"
end

local BASE_DIR = script_directory()

local function join_path(a, b)
    if a:sub(-1) == "/" or a:sub(-1) == "\\" then return a .. b end
    return a .. "/" .. b
end

local function read_file(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local value = f:read("*a")
    f:close()
    return value
end

local function write_file(path, value)
    local f, err = io.open(path, "wb")
    if not f then return false, err end
    local ok, write_err = pcall(function() f:write(value) end)
    f:close()
    if not ok then return false, write_err end
    return true
end

local function http_get(url, timeout)
    if url:sub(1, 8) == "https://" and not requests.https_socket then
        error("HTTPS transport unavailable; refusing insecure HTTP downgrade")
    end
    local response = requests.get(url, {
        timeout = timeout or 25,
        headers = { ["Accept"] = "application/json" }
    })
    if not response then error("пустой ответ HTTP") end
    local status = tonumber(response.status_code) or 0
    if status < 200 or status >= 300 then
        error("HTTP " .. tostring(status))
    end
    if type(response.text) ~= "string" or response.text == "" then
        error("пустое тело ответа")
    end
    return response.text
end

local function decode_json(raw, label)
    local ok, value = pcall(json.decode, raw)
    if not ok or type(value) ~= "table" then
        error((label or "JSON") .. ": ошибка разбора")
    end
    return value
end

local function load_items()
    local cache_path = join_path(BASE_DIR, "ArzMarket_items.json")
    local stamp_path = join_path(BASE_DIR, "ArzMarket_items.time")
    local raw = read_file(cache_path)
    local cached_ok = false

    if raw then
        local ok, data = pcall(json.decode, raw)
        if ok and type(data) == "table" then
            APP.items = data
            cached_ok = true
            local item_count = 0
            for _ in pairs(data) do item_count = item_count + 1 end
            local stamp = tonumber(read_file(stamp_path)) or 0
            if os.time() - stamp < 86400 then
                log("База предметов: " .. tostring(item_count) .. " записей (кэш)")
                return true
            end
        end
    end

    local ok, downloaded = pcall(http_get, ITEMS_URL, 35)
    if not ok then
        if cached_ok then
            log("Не удалось обновить базу предметов, оставлен кэш: " .. tostring(downloaded))
            return true
        end
        APP.items = {}
        log("База предметов недоступна: " .. tostring(downloaded))
        return false
    end

    local good, data = pcall(decode_json, downloaded, "items.json")
    if not good then
        if cached_ok then
            log("Новая база предметов повреждена, оставлен кэш")
            return true
        end
        APP.items = {}
        log("Ошибка базы предметов: " .. tostring(data))
        return false
    end

    APP.items = data
    write_file(cache_path, downloaded)
    write_file(stamp_path, tostring(os.time()))
    local count = 0
    for _ in pairs(data) do count = count + 1 end
    log("Обновлена база предметов: " .. tostring(count))
    return true
end

local function parse_item_id(value)
    if value == nil then return nil end
    if type(value) == "number" then return math.floor(value) end
    local s = tostring(value)
    local number = s:match("^%s*(%d+)")
    return number and tonumber(number) or nil
end

local function item_name(item_id)
    local name = APP.items[tostring(item_id)]
    if type(name) == "string" and name ~= "" and name ~= "DELETED" then
        return name
    end
    return "Предмет ID " .. tostring(item_id)
end

local function item_arrays(user, kind)
    if kind == "sell" then
        return user.items_sell or {}, user.price_sell or {}, user.count_sell or {}
    end
    return user.items_buy or {}, user.price_buy or {}, user.count_buy or {}
end

local function add_offers_from_user(user, kind, output)
    local item_ids, prices, counts = item_arrays(user, kind)
    if type(item_ids) ~= "table" or type(prices) ~= "table" or type(counts) ~= "table" then return end

    local length = math.min(#item_ids, #prices, #counts)
    for i = 1, length do
        local id = parse_item_id(item_ids[i])
        local price = safe_number(prices[i], -1)
        local count = safe_number(counts[i], 0)
        if id and price >= 0 and count > 0 then
            output[#output + 1] = {
                kind = kind,
                item_id = id,
                name = item_name(id),
                price = price,
                count = count,
                username = tostring(user.username or "Unknown"),
                uid = tostring(user.LavkaUid or ""),
                server = safe_number(user.serverId, -1),
                active = user.userStatus == true or safe_number(user.userStatus, 0) > 0
            }
        end
    end
end

local function normalize_users(decoded)
    if type(decoded) ~= "table" then return nil end
    if type(decoded.data) == "table" then decoded = decoded.data end
    if type(decoded.users) == "table" then decoded = decoded.users end
    if type(decoded.marketplace) == "table" then decoded = decoded.marketplace end
    if type(decoded) ~= "table" then return nil end
    return decoded
end

local function build_marketplace(users)
    local offers = {}
    local shops_by_key = {}

    for _, user in ipairs(users) do
        if type(user) == "table" then
            local uid = user.LavkaUid
            if uid ~= nil and tostring(uid) ~= "0" and tostring(uid) ~= "" then
                add_offers_from_user(user, "sell", offers)
                add_offers_from_user(user, "buy", offers)

                local server = safe_number(user.serverId, -1)
                local key = tostring(server) .. ":" .. tostring(uid)
                local shop = shops_by_key[key]
                if not shop then
                    shop = {
                        uid = tostring(uid),
                        server = server,
                        username = tostring(user.username or "Unknown"),
                        active = user.userStatus == true or safe_number(user.userStatus, 0) > 0,
                        sell_count = 0,
                        buy_count = 0
                    }
                    shops_by_key[key] = shop
                end
                shop.sell_count = shop.sell_count + #(user.items_sell or {})
                shop.buy_count = shop.buy_count + #(user.items_buy or {})
            end
        end
    end

    local shops = {}
    for _, shop in pairs(shops_by_key) do
        shop.total = shop.sell_count + shop.buy_count
        shops[#shops + 1] = shop
    end

    table.sort(offers, function(a, b)
        if APP.sort_desc then return a.price > b.price end
        return a.price < b.price
    end)
    table.sort(shops, function(a, b) return a.total > b.total end)

    APP.users = users
    APP.offers = offers
    APP.shops = shops
    APP.last_total_users = #users
    APP.last_shop_count = #shops
    APP.last_sell_count = 0
    APP.last_buy_count = 0
    for _, offer in ipairs(offers) do
        if offer.kind == "sell" then APP.last_sell_count = APP.last_sell_count + 1
        else APP.last_buy_count = APP.last_buy_count + 1 end
    end

    APP.ready = true
    APP.updated = os.date("%d.%m.%Y %H:%M:%S")
    APP.last_refresh = os.time()
    APP.status = "Данные загружены"
    APP.error = ""
    log("API: лавок " .. tostring(#shops) .. ", продаж " .. tostring(APP.last_sell_count) ..
        ", скупок " .. tostring(APP.last_buy_count))
end

local function refresh_marketplace()
    if APP.loading then return end
    APP.loading = true
    APP.error = ""
    APP.status = "Загрузка данных..."
    log("Запрос marketplace API")

    if type(lua_thread) ~= "table" or type(lua_thread.create) ~= "function" then
        APP.loading = false
        APP.status = "Ошибка потока"
        APP.error = "lua_thread.create недоступен"
        log(APP.error)
        return
    end

    lua_thread.create(function()
        local ok, result = pcall(function()
            load_items()
            local raw = http_get(MARKET_API, 35)
            local decoded = decode_json(raw, "marketplace")
            local users = normalize_users(decoded)
            if not users then error("неизвестный формат ответа") end
            build_marketplace(users)
        end)

        if not ok then
            APP.error = tostring(result)
            APP.status = "Ошибка загрузки"
            log("Marketplace: " .. APP.error)
        end
        APP.loading = false
    end)
end

local function filtered_offers(kind)
    local result = {}
    local query = string.lower(ffi.string(APP.search))
    local server = tonumber(APP.server[0]) or -1
    if server < -1 then server = -1 end
    if server > 32 then server = 32 end
    APP.server[0] = server

    for _, offer in ipairs(APP.offers) do
        local kind_ok = kind == "all" or offer.kind == kind
        local server_ok = server == -1 or offer.server == server
        local needle = string.lower(offer.name .. " " .. offer.username .. " " ..
            tostring(offer.item_id) .. " " .. tostring(offer.uid))
        local search_ok = query == "" or needle:find(query, 1, true) ~= nil
        if kind_ok and server_ok and search_ok then
            result[#result + 1] = offer
        end
    end

    table.sort(result, function(a, b)
        if APP.sort_desc then return a.price > b.price end
        return a.price < b.price
    end)
    return result
end

local function filtered_shops()
    local result = {}
    local server = tonumber(APP.server[0]) or -1
    local query = string.lower(ffi.string(APP.search))
    for _, shop in ipairs(APP.shops) do
        local server_ok = server == -1 or shop.server == server
        local haystack = string.lower(shop.username .. " " .. shop.uid .. " " .. tostring(shop.server))
        if server_ok and (query == "" or haystack:find(query, 1, true)) then
            result[#result + 1] = shop
        end
    end
    return result
end

local function draw_offer_list(kind)
    local list = filtered_offers(kind)
    local page_size = 12
    local pages = math.max(1, math.ceil(#list / page_size))
    if APP.page > pages then APP.page = pages end
    if APP.page < 1 then APP.page = 1 end

    imgui.TextUnformatted("Найдено объявлений: " .. tostring(#list))
    if imgui.Button(APP.sort_desc and "Сначала дорогие" or "Сначала дешёвые") then
        APP.sort_desc = not APP.sort_desc
        APP.page = 1
    end
    imgui.SameLine()
    if imgui.Button("Обновить") then refresh_marketplace() end
    imgui.Separator()

    imgui.BeginChild("##arz_offers", imgui.ImVec2(0, -34), false)
    local first = (APP.page - 1) * page_size + 1
    local last = math.min(#list, first + page_size - 1)
    if #list == 0 then
        imgui.TextUnformatted(APP.ready and "По этому фильтру ничего не найдено." or "Сначала загрузи данные.")
    else
        for i = first, last do
            local offer = list[i]
            local side = offer.kind == "sell" and "ПРОДАЁТ" or "СКУПАЕТ"
            local active = offer.active and "онлайн" or "не в сети"
            imgui.TextUnformatted(side .. "  •  " .. offer.name)
            imgui.TextUnformatted("Цена: " .. tostring(offer.price) .. "  |  Кол-во: " ..
                tostring(offer.count) .. "  |  Сервер: " .. tostring(offer.server))
            imgui.TextUnformatted("Игрок: " .. offer.username .. "  |  Лавка: #" .. offer.uid .. "  |  " .. active)
            imgui.Separator()
        end
    end
    imgui.EndChild()

    if imgui.Button("Назад") then APP.page = math.max(1, APP.page - 1) end
    imgui.SameLine()
    imgui.TextUnformatted("Страница " .. tostring(APP.page) .. " / " .. tostring(pages))
    imgui.SameLine()
    if imgui.Button("Далее") then APP.page = math.min(pages, APP.page + 1) end
end

local function draw_shops()
    local list = filtered_shops()
    imgui.TextUnformatted("Найдено лавок: " .. tostring(#list))
    if imgui.Button("Обновить") then refresh_marketplace() end
    imgui.Separator()
    imgui.BeginChild("##arz_shops", imgui.ImVec2(0, 0), false)
    if #list == 0 then
        imgui.TextUnformatted(APP.ready and "Лавок по фильтру нет." or "Сначала загрузи данные.")
    else
        for _, shop in ipairs(list) do
            imgui.TextUnformatted("#" .. shop.uid .. "  •  " .. shop.username)
            imgui.TextUnformatted("Сервер " .. tostring(shop.server) .. "  |  Продажа: " ..
                tostring(shop.sell_count) .. "  |  Скупка: " .. tostring(shop.buy_count))
            imgui.Separator()
        end
    end
    imgui.EndChild()
end

local function draw_settings()
    imgui.TextUnformatted("Фильтр сервера (−1 = все сервера, 0–32 = выбранный сервер)")
    imgui.InputInt("ID сервера", APP.server)
    if APP.server[0] < -1 then APP.server[0] = -1 end
    if APP.server[0] > 32 then APP.server[0] = 32 end
    imgui.Separator()
    imgui.TextUnformatted("Обновление данных")
    if imgui.Button("Загрузить / обновить marketplace") then refresh_marketplace() end
    imgui.TextUnformatted("Автообновление данных: примерно раз в 5 минут")
    imgui.TextUnformatted("Клиент: " .. SCRIPT_VERSION)
    imgui.TextUnformatted("Проверка обновлений клиента выполняется отдельным загрузчиком.")
    imgui.TextUnformatted("Покупка и продажа пока отключены: игровые вызовы не подтверждены.")
end

local function draw_home()
    imgui.TextUnformatted("ARIZONA MARKET 3.57  •  ANDROID / NEOMLOADER")
    imgui.Separator()
    imgui.TextUnformatted("Состояние: " .. APP.status)
    if APP.loading then imgui.TextUnformatted("Идёт запрос к серверу...") end
    if APP.error ~= "" then imgui.TextUnformatted("Ошибка: " .. APP.error) end
    imgui.TextUnformatted("Последнее обновление: " .. APP.updated)
    imgui.Separator()
    imgui.TextUnformatted("Игроков в ответе: " .. tostring(APP.last_total_users))
    imgui.TextUnformatted("Лавок: " .. tostring(APP.last_shop_count))
    imgui.TextUnformatted("Объявлений продажи: " .. tostring(APP.last_sell_count))
    imgui.TextUnformatted("Объявлений скупки: " .. tostring(APP.last_buy_count))
    imgui.Separator()
    if imgui.Button("Обновить рынок") then refresh_marketplace() end
    imgui.SameLine()
    if imgui.Button("Открыть продажи") then APP.section = "sell"; APP.page = 1 end
    imgui.SameLine()
    if imgui.Button("Открыть скупку") then APP.section = "buy"; APP.page = 1 end
end

local function draw_logs()
    imgui.TextUnformatted("Последние события клиента")
    if imgui.Button("СКОПИРОВАТЬ ЛОГ") then copy_diagnostic_report() end
    imgui.SameLine()
    if imgui.Button("Очистить лог") then APP.logs = {} end
    imgui.TextUnformatted("Для лога загрузчика используй /arzlogcopy.")
    imgui.Separator()
    imgui.BeginChild("##arz_logs", imgui.ImVec2(0, 0), false)
    for i = #APP.logs, 1, -1 do imgui.TextUnformatted(APP.logs[i]) end
    imgui.EndChild()
end

local function draw_menu()
    local io = imgui.GetIO()
    local sw = tonumber(io.DisplaySize.x) or 800
    local sh = tonumber(io.DisplaySize.y) or 600
    local width = math.max(320, math.min(880, sw - 14))
    local height = math.max(250, math.min(660, sh - 14))
    imgui.SetNextWindowSize(imgui.ImVec2(width, height), imgui.Cond.FirstUseEver)

    local visible = imgui.Begin("ARIZONA MARKET  /  NEOMLOADER", APP.open)
    if visible then
        if imgui.Button("Главная") then APP.section = "home"; APP.page = 1 end
        imgui.SameLine()
        if imgui.Button("Продажа") then APP.section = "sell"; APP.page = 1 end
        imgui.SameLine()
        if imgui.Button("Скупка") then APP.section = "buy"; APP.page = 1 end
        imgui.SameLine()
        if imgui.Button("Лавки") then APP.section = "shops"; APP.page = 1 end
        imgui.SameLine()
        if imgui.Button("Настр.") then APP.section = "settings"; APP.page = 1 end
        imgui.SameLine()
        if imgui.Button("Логи") then APP.section = "logs"; APP.page = 1 end

        imgui.Separator()
        if APP.section == "home" then
            draw_home()
        elseif APP.section == "sell" or APP.section == "buy" then
            imgui.TextUnformatted(APP.section == "sell" and "ОБЪЯВЛЕНИЯ: ПРОДАЖА" or "ОБЪЯВЛЕНИЯ: СКУПКА")
            imgui.InputText("Поиск по предмету / игроку / ID", APP.search, ffi.sizeof(APP.search))
            imgui.InputInt("Сервер (−1 = все)", APP.server)
            if APP.section == "sell" then draw_offer_list("sell") else draw_offer_list("buy") end
        elseif APP.section == "shops" then
            imgui.TextUnformatted("СПИСОК ЛАВОК")
            imgui.InputText("Поиск игрока / UID", APP.search, ffi.sizeof(APP.search))
            imgui.InputInt("Сервер (−1 = все)", APP.server)
            draw_shops()
        elseif APP.section == "settings" then
            draw_settings()
        elseif APP.section == "logs" then
            draw_logs()
        end
    end
    imgui.End()
end

imgui.OnFrame(
    function() return APP.open[0] end,
    function()
        local io = imgui.GetIO()
        draw_menu()
    end
)

local function start_runtime()
    log("Entrypoint reached; lua_thread type=" .. type(lua_thread) ..
        ", sampRegisterChatCommand type=" .. type(sampRegisterChatCommand) ..
        ", isSampAvailable type=" .. type(isSampAvailable))
    if type(lua_thread) ~= "table" or type(lua_thread.create) ~= "function" then
        log("Критическая ошибка: lua_thread.create недоступен")
        return
    end

    lua_thread.create(function()
        log("Runtime thread started; waiting for SA-MP.")
        while type(isSampAvailable) == "function" and not isSampAvailable() do
            wait(250)
        end
        log("SA-MP wait finished; registration API type=" .. type(sampRegisterChatCommand))

        if type(sampRegisterChatCommand) ~= "function" then
            log("sampRegisterChatCommand недоступен")
            return
        end

        local function toggle_menu()
            APP.open[0] = not APP.open[0]
            if APP.open[0] and not APP.ready then refresh_marketplace() end
        end
        local reg_ok, reg_err = pcall(sampRegisterChatCommand, "crr", toggle_menu)
        if not reg_ok then log("Register /crr failed: " .. tostring(reg_err)); return end
        local alias_ok, alias_err = pcall(sampRegisterChatCommand, "arzmarket", toggle_menu)
        if not alias_ok then log("Register /arzmarket failed: " .. tostring(alias_err)) end
        local refresh_ok, refresh_err = pcall(sampRegisterChatCommand, "arzrefresh", function()
            refresh_marketplace()
        end)
        if not refresh_ok then log("Register /arzrefresh failed: " .. tostring(refresh_err)) end

        log("Клиент " .. SCRIPT_VERSION .. " запущен. Команды: /crr, /arzmarket, /arzrefresh")
        refresh_marketplace()

        while true do
            wait(300000)
            if not APP.loading then refresh_marketplace() end
        end
    end)
end

start_runtime()
