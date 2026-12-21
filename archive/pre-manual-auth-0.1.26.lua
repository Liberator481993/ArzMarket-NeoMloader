--[[
  Arizona Market 3.57 — NeoMloader Android client
  First clean-room module: read-only live marketplace browser.
  No image textures / AddImageRounded calls. Network is isolated in lua_thread.
]]

local SCRIPT_VERSION = "0.1.26"
local RAW_BASE = "https://raw.githubusercontent.com/Liberator481993/ArzMarket-NeoMloader/main"
local MARKET_API = "https://api.arz.market/api/getMarketplace"
local ITEMS_URL = RAW_BASE .. "/data/items.json"

-- Load the low-level network bridge before UI and HTTP libraries so the
-- packet event dispatcher is available as early as possible during startup.
local RAKLUA_OK, RAKLUA_MODULE = pcall(require, "RakLua")
local RAKLUA_ERROR = RAKLUA_OK and "" or tostring(RAKLUA_MODULE)

local imgui = require("mimgui")
local ffi = require("ffi")
local requests = require("requests")
local json = require("cjson")

local APP = {
    open = imgui.new.bool(false),
    search = imgui.new.char[128](""),
    premium_key = imgui.new.char[256](""),
    marketplace_auth_ready = false,
    marketplace_auth_pending_check = false,
    marketplace_auth_checking = false,
    marketplace_auth_status = "Требуется ключ из Telegram/VK",
    marketplace_auth_user = "",
    marketplace_auth_end = "",
    marketplace_user_temp_key = "",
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
    last_buy_count = 0,
    last_api_http = "—",
    last_api_bytes = 0,
    last_api_root = "—",
    last_api_path = "—",
    last_api_records = 0,
    last_api_lavkas = 0,
    last_api_sample_keys = "—",
    auth_ready = false,
    game_api_token = "",
    game_server_id = "",
    packet_callback_count = 0,
    packet_id_samples = {},
    arizona_packet_count = 0,
    cef_display_count = 0,
    cef_load_js_count = 0,
    cef_load_html_count = 0,
    packet_text_seen = false,
    packet_hook_installed = false,
    packet_220_offset_api = false,
    packet_220_last_offset = "—",
    packet_220_last_bits = "—",
    packet_220_last_layout = "—",
    packet_220_last_subid = "—",
    packet_220_parse_errors = 0,
    arizona_subids = {},
    rpc_hook_installed = false,
    send_packet_hook_installed = false,
    send_packet_callback_count = 0,
    cef_outgoing_220_seen = 0,
    cef_outgoing_220_subids = {},
    cef_outgoing_parse_errors = 0,
    rpc_callback_count = 0,
    rpc_220_seen = 0,
    rpc_220_subids = {},
    rpc_220_parse_errors = 0,
    raw_packet_scan_count = 0,
    raw_packet_scan_bytes = 0,
    raw_packet_marker_hits = 0,
    waiting_reason = nil,
    commands_registered = false
}

local LOG_PATH = "/sdcard/Android/media/com.arizona21.game.web/neomloader/LogArz.txt"
local function log(message)
    local line = os.date("%Y-%m-%d %H:%M:%S") .. " [Client] " .. tostring(message)
    APP.logs[#APP.logs + 1] = os.date("%H:%M:%S") .. "  " .. tostring(message)
    if #APP.logs > 120 then table.remove(APP.logs, 1) end
    print("[ArzMarket] " .. tostring(message))
    pcall(function()
        local f = io.open(LOG_PATH, "a")
        if f then f:write(line .. "\n"); f:close() end
    end)
end

local function summarize_subid_map(map)
    local parts = {}
    for sub_id, count in pairs(map or {}) do
        parts[#parts + 1] = tostring(sub_id) .. "=" .. tostring(count)
    end
    table.sort(parts)
    return #parts > 0 and table.concat(parts, ", ") or "—"
end

local function summarize_arizona_subids()
    local entries = {}
    for sub_id, count in pairs(APP.arizona_subids or {}) do
        entries[#entries + 1] = { id = tonumber(sub_id) or -1, count = tonumber(count) or 0 }
    end
    table.sort(entries, function(a, b) return a.id < b.id end)
    local parts = {}
    for i = 1, math.min(#entries, 20) do
        parts[#parts + 1] = tostring(entries[i].id) .. "=" .. tostring(entries[i].count)
    end
    if #entries > 20 then parts[#parts + 1] = "... +" .. tostring(#entries - 20) end
    return #parts > 0 and table.concat(parts, ", ") or "—"
end

local function build_diagnostic_report()
    local lines = {
        "ARZMARKET NEOMLOADER DIAGNOSTICS",
        "Client: " .. SCRIPT_VERSION,
        "Time: " .. os.date("%Y-%m-%d %H:%M:%S"),
        "Status: " .. tostring(APP.status),
        "Ready: " .. tostring(APP.ready),
        "Marketplace key configured: " .. tostring(APP.marketplace_auth_ready),
        "Marketplace auth status: " .. tostring(APP.marketplace_auth_status),
        "Loading: " .. tostring(APP.loading),
        "Error: " .. tostring(APP.error),
        "Users: " .. tostring(APP.last_total_users),
        "Shops: " .. tostring(APP.last_shop_count),
        "Sell offers: " .. tostring(APP.last_sell_count),
        "Buy offers: " .. tostring(APP.last_buy_count),
        "API HTTP: " .. tostring(APP.last_api_http),
        "API bytes: " .. tostring(APP.last_api_bytes),
        "API root: " .. tostring(APP.last_api_root),
        "API data path: " .. tostring(APP.last_api_path),
        "API records: " .. tostring(APP.last_api_records),
        "Records with LavkaUid: " .. tostring(APP.last_api_lavkas),
        "API sample keys: " .. tostring(APP.last_api_sample_keys),
        "RakLua module: " .. (RAKLUA_OK and "loaded" or ("unavailable: " .. RAKLUA_ERROR)),
        "Packet hook installed: " .. tostring(APP.packet_hook_installed),
        "Chat commands registered: " .. tostring(APP.commands_registered),
        "onReceivePacket callbacks: " .. tostring(APP.packet_callback_count),
        "onReceivePacket sample IDs: " .. tostring(table.concat(APP.packet_id_samples, ", ")),
        "Arizona packet 220 seen: " .. tostring(APP.arizona_packet_count),
        "Packet 220 read-offset API: " .. tostring(APP.packet_220_offset_api),
        "Packet 220 last original offset: " .. tostring(APP.packet_220_last_offset),
        "Packet 220 last size (bits): " .. tostring(APP.packet_220_last_bits),
        "Packet 220 last layout: " .. tostring(APP.packet_220_last_layout),
        "Packet 220 last sub-ID: " .. tostring(APP.packet_220_last_subid),
        "Packet 220 parse errors: " .. tostring(APP.packet_220_parse_errors),
        "Arizona sub-ID counts: " .. summarize_arizona_subids(),
        "Arizona onArizonaDisplay: " .. tostring(APP.cef_display_count),
        "Arizona onArizonaLoadJs payloads: " .. tostring(APP.cef_load_js_count),
        "Arizona onArizonaLoadHtml payloads: " .. tostring(APP.cef_load_html_count),
        "RPC hook installed: " .. tostring(APP.rpc_hook_installed),
        "Outgoing packet hook installed: " .. tostring(APP.send_packet_hook_installed),
        "onSendPacket callbacks: " .. tostring(APP.send_packet_callback_count),
        "Outgoing CEF packet 220 seen: " .. tostring(APP.cef_outgoing_220_seen),
        "Outgoing CEF sub-ID counts: " .. summarize_subid_map(APP.cef_outgoing_220_subids),
        "Outgoing CEF parse errors: " .. tostring(APP.cef_outgoing_parse_errors),
        "onReceiveRpc callbacks: " .. tostring(APP.rpc_callback_count),
        "Arizona RPC 220 seen: " .. tostring(APP.rpc_220_seen),
        "Arizona RPC 220 sub-ID counts: " .. summarize_subid_map(APP.rpc_220_subids),
        "Arizona RPC 220 parse errors: " .. tostring(APP.rpc_220_parse_errors),
        "Raw packet scans: " .. tostring(APP.raw_packet_scan_count),
        "Raw packet scan bytes: " .. tostring(APP.raw_packet_scan_bytes),
        "Raw packet setToken marker hits: " .. tostring(APP.raw_packet_marker_hits),
        "Lua: " .. tostring(_VERSION),
        "",
        "EVENT LOG:"
    }
    for i = 1, #APP.logs do lines[#lines + 1] = APP.logs[i] end
    return table.concat(lines, "\n")
end

local function copy_diagnostic_report()
    local report = build_diagnostic_report()
    local f, err = io.open(LOG_PATH, "a")
    if not f then log("Не удалось открыть LogArz.txt: " .. tostring(err)); return end
    f:write("\n========== CLIENT DIAGNOSTIC REPORT ==========\n")
    f:write(report)
    f:write("\n========== END REPORT ==========\n")
    f:close()
    log("Диагностический отчёт добавлен в LogArz.txt")
end

local function lower(s)
    return (string.lower(s):gsub("\208([\129\144-\175])", function(ch)
        local b = ch:byte()
        if b == 129 then return "\209\145" end
        if b < 160 then return "\208" .. string.char(b + 32) end
        return "\209" .. string.char(b - 32)
    end))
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

local AUTH_PATH = join_path(BASE_DIR, "ArzMarketAuth.json")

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

local function http_get(url, timeout, request_body, allow_http_error)
    if url:sub(1, 8) == "https://" and not requests.https_socket then
        error("HTTPS transport unavailable; refusing insecure HTTP downgrade")
    end
    local headers = { ["Accept"] = "application/json" }
    local options = { timeout = timeout or 25, headers = headers }
    if request_body then
        headers["Content-Type"] = "application/json"
        options.data = request_body
    end
    local response = requests.get(url, options)
    if not response then error("пустой ответ HTTP") end
    local status = tonumber(response.status_code) or 0
    local body = type(response.text) == "string" and response.text or ""
    if not allow_http_error and (status < 200 or status >= 300) then
        error("HTTP " .. tostring(status))
    end
    if not allow_http_error and body == "" then error("пустое тело ответа") end
    return body, status
end

local function decode_json(raw, label)
    local ok, value = pcall(json.decode, raw)
    if not ok or type(value) ~= "table" then
        error((label or "JSON") .. ": ошибка разбора")
    end
    return value
end
local function save_game_auth(token, server)
    token = tostring(token or "")
    server = tostring(server or "")
    if token == "" or #token > 4096 or token:find("[%c]") then return false end
    if not server:match("^%d+$") then return false end
    local ok, encoded = pcall(json.encode, { token = token, server = server })
    if not ok or type(encoded) ~= "string" then return false end
    return write_file(AUTH_PATH, encoded) == true
end

local refresh_marketplace

local function capture_game_api_token(text)
    if type(text) ~= "string" or not text:find("event.api.setToken", 1, true) then return end
    local token = text:match('"token"%s*:%s*"([^"]+)"')
    local server = text:match('"server"%s*:%s*"?([%d]+)"?')
    if not token or not server then return end
    if token == APP.game_api_token and server == APP.game_server_id then return end
    APP.game_api_token = token
    APP.game_server_id = server
    local saved = save_game_auth(token, server)
    APP.auth_ready = true
    log(saved and
        ("Игровой API-токен получен и сохранён локально для сервера " .. server) or
        ("Игровой API-токен получен для сервера " .. server .. ", но локальное сохранение не удалось"))
    if not APP.loading then
        APP.error = ""
        if APP.marketplace_auth_ready and type(refresh_marketplace) == "function" then
            refresh_marketplace()
        else
            APP.status = "Игровая авторизация получена"
            APP.last_api_http = "ожидание ключа Marketplace"
            APP.error = "Игровой токен получен. Подтверди ключ Marketplace во вкладке Аккаунт."
        end
    end
end

local function load_game_auth()
    local raw = read_file(AUTH_PATH)
    if not raw then return end
    local ok, saved = pcall(json.decode, raw)
    if not ok or type(saved) ~= "table" then return end
    local token = tostring(saved.token or "")
    local server = tostring(saved.server or "")
    if token ~= "" and #token <= 4096 and not token:find("[%c]") and server:match("^%d+$") then
        APP.game_api_token = token
        APP.game_server_id = server
        APP.auth_ready = true
        log("Локальная игровая авторизация загружена для сервера " .. server)
    end
end

local PREMIUM_AUTH_PATH = join_path(BASE_DIR, "ArzMarketPremium.json")

local function set_char_buffer(buffer, value)
    value = tostring(value or "")
    local ok = pcall(function()
        ffi.fill(buffer, ffi.sizeof(buffer), 0)
        if value ~= "" then ffi.copy(buffer, value, math.min(#value, ffi.sizeof(buffer) - 1)) end
    end)
    return ok
end

local function save_marketplace_auth()
    local key = ffi.string(APP.premium_key)
    if key == "" then return false, "empty marketplace key" end
    local ok, encoded = pcall(json.encode, {
        key = key,
        user_temp_key = APP.marketplace_user_temp_key,
        user = APP.marketplace_auth_user,
        end_time = APP.marketplace_auth_end
    })
    if not ok or type(encoded) ~= "string" then return false, "cannot encode marketplace auth" end
    return write_file(PREMIUM_AUTH_PATH, encoded)
end

local function load_marketplace_auth()
    local raw = read_file(PREMIUM_AUTH_PATH)
    if not raw then return end
    local ok, saved = pcall(json.decode, raw)
    if not ok or type(saved) ~= "table" then return end
    local key = tostring(saved.key or "")
    if key == "" or #key > 255 or key:find("[%c]") then return end
    set_char_buffer(APP.premium_key, key)
    APP.marketplace_user_temp_key = tostring(saved.user_temp_key or "")
    APP.marketplace_auth_user = tostring(saved.user or "")
    APP.marketplace_auth_end = tostring(saved.end_time or "")
    APP.marketplace_auth_ready = false
    APP.marketplace_auth_pending_check = true
    APP.marketplace_auth_status = "Сохранённый ключ будет проверен автоматически"
    log("Локальный ключ Marketplace загружен (значение скрыто)")
end

local function verify_marketplace_key()
    if APP.marketplace_auth_checking then return end
    local key = ffi.string(APP.premium_key)
    if key == "" then
        APP.marketplace_auth_status = "Введи ключ, полученный у бота /start"
        return
    end
    if #key > 255 or key:find("[%c]") then
        APP.marketplace_auth_status = "Некорректный формат ключа"
        return
    end
    APP.marketplace_auth_checking = true
    APP.marketplace_auth_status = "Проверяю ключ..."
    local ok, result = pcall(function()
        if type(requests.post) ~= "function" then error("POST transport unavailable") end
        local headers = {
            ["Accept"] = "application/json",
            ["Content-Type"] = "application/json; charset=utf-8"
        }
        if APP.marketplace_user_temp_key ~= "" then
            headers["user-agent"] = APP.marketplace_user_temp_key
        end
        local response = requests.post("https://api.arz.market/api/checkKey/" .. key, {
            timeout = 25,
            headers = headers
        })
        if not response then error("пустой ответ сервера авторизации") end
        local status = tonumber(response.status_code) or 0
        local body = type(response.text) == "string" and response.text or ""
        if status ~= 201 then
            local message = "HTTP " .. tostring(status)
            local parsed_ok, data = pcall(json.decode, body)
            if parsed_ok and type(data) == "table" then
                message = tostring(data.message or data.error or message)
            end
            error(message)
        end
        local data = decode_json(body, "marketplace auth")
        if data.error then error(tostring(data.error)) end
        if data.endTime == nil then error("сервер не подтвердил ключ (нет endTime)") end
        APP.marketplace_auth_ready = true
        APP.marketplace_auth_user = tostring(data.userName or data.username or "")
        APP.marketplace_auth_end = tostring(data.endTime or "")
        if data.UserTempKey then APP.marketplace_user_temp_key = tostring(data.UserTempKey) end
        local saved, save_err = save_marketplace_auth()
        if not saved then
            log("Ключ проверен, но локальное сохранение не удалось: " .. tostring(save_err))
        end
        APP.marketplace_auth_status = "Авторизация успешна" ..
            (APP.marketplace_auth_user ~= "" and (": " .. APP.marketplace_auth_user) or "")
        log("Marketplace key verified; key value not logged")
        return true
    end)
    APP.marketplace_auth_checking = false
    if not ok then
        APP.marketplace_auth_ready = false
        APP.marketplace_auth_status = "Ошибка авторизации: " .. tostring(result)
        log("Marketplace key check failed: " .. tostring(result))
        return false
    end
    if APP.auth_ready then refresh_marketplace() end
    return true
end

local function open_cef_url(url)
    local allowed = url == "https://t.me/ArzMarketManager_bot?start=start"
        or url == "https://vk.com/im/convo/-237814015"
    if not allowed then return false end
    local required = {
        raknetNewBitStream, raknetBitStreamWriteInt8, raknetBitStreamWriteInt32,
        raknetBitStreamWriteInt16, raknetBitStreamWriteString,
        raknetEmulPacketReceiveBitStream, raknetDeleteBitStream
    }
    for _, fn in ipairs(required) do
        if type(fn) ~= "function" then return false end
    end
    local js = "window.cef.Open('" .. url .. "', 1);"
    local bs
    local ok = pcall(function()
        bs = raknetNewBitStream()
        raknetBitStreamWriteInt8(bs, 17)
        raknetBitStreamWriteInt32(bs, 0)
        raknetBitStreamWriteInt16(bs, #js)
        raknetBitStreamWriteInt8(bs, 0)
        raknetBitStreamWriteString(bs, js)
        raknetEmulPacketReceiveBitStream(220, bs)
    end)
    if bs then pcall(raknetDeleteBitStream, bs) end
    return ok
end

local function open_auth_link(url, label)
    if open_cef_url(url) then
        log("Открыта официальная ссылка авторизации: " .. tostring(label))
        return
    end
    if type(openUrl) == "function" then
        local opened = pcall(openUrl, url)
        if opened then return end
    end
    if type(sampAddChatMessage) == "function" then
        pcall(sampAddChatMessage, "{A970FF}[ArzMarket]{FFFFFF} " .. tostring(label) .. ": " .. url, -1)
    end
    log("Ссылка авторизации показана в чате: " .. tostring(label))
end

local function redact_packet_sample(payload)
    local safe = tostring(payload or "")
    local redacted = 0
    local sensitive_fields = {
        "token", "authToken", "authKey", "authClient",
        "password", "secret", "authorization", "cookie"
    }
    for _, key in ipairs(sensitive_fields) do
        local count
        safe, count = safe:gsub('("' .. key .. '"%s*:%s*")[^"]*(")', '%1[REDACTED]%2')
        redacted = redacted + count
    end
    local count
    safe, count = safe:gsub('(setToken%s*%(%s*")[^"]*(")', '%1[REDACTED]%2')
    redacted = redacted + count
    safe = safe:gsub("[%c]", " ")
    if redacted == 0 then return nil end
    if #safe > 360 then safe = safe:sub(1, 360) .. " [truncated]" end
    return safe
end

local function install_game_token_capture()
    if APP.packet_hook_installed then return true end
    if not RAKLUA_OK then
        log("Перехват пакетов недоступен: не загрузился NeoMloader RakLua bridge: " .. RAKLUA_ERROR)
        return false
    end
    if type(addEventHandler) ~= "function" then
        log("Перехват игрового API-токена недоступен: addEventHandler")
        return false
    end

    -- Arizona packet 220 carries CEF events 10 (LoadJs), 16 (LoadHtml)
    -- and 17 (Display). Read the documented maybeEncoded fields, not just
    -- Display: some client builds place the API bootstrap inside LoadJs.
    local function read_maybe_encoded(bs)
        local length = tonumber(raknetBitStreamReadInt16(bs)) or 0
        if length < 0 then length = length + 65536 end
        local encoded = (tonumber(raknetBitStreamReadInt8(bs)) or 0) % 256
        if length <= 0 or length > 65535 then return "" end
        if encoded == 0 then
            return raknetBitStreamReadString(bs, length) or ""
        end
        if type(raknetBitStreamDecodeString) ~= "function" then
            error("Arizona encoded-string decoder unavailable")
        end
        -- arizona-events' maybeEncoded format uses length + 1 when encoded.
        return raknetBitStreamDecodeString(bs, length + 1) or ""
    end

    -- Scan the raw bytes of every incoming packet for the exact CEF auth
    -- marker. Arizona Mobile builds may route the bootstrap through a different
    -- packet/sub-ID than the desktop protocol. Never log raw packet contents.
    local function scan_raw_packet_for_token(id, bs)
        if not bs or bs == 0 then return end
        local get_offset = raknetBitStreamGetReadOffset
        local set_offset = raknetBitStreamSetReadOffset
        local get_bits = raknetBitStreamGetNumberOfBitsUsed
        if type(get_offset) ~= "function" or type(set_offset) ~= "function"
            or type(get_bits) ~= "function" or type(raknetBitStreamReadString) ~= "function" then
            return
        end
        local ok_bits, bits = pcall(get_bits, bs)
        bits = ok_bits and tonumber(bits) or nil
        if not bits or bits < 8 or bits > 1048576 then return end
        local byte_count = math.floor((bits + 7) / 8)
        local ok_offset, offset = pcall(get_offset, bs)
        if not ok_offset or tonumber(offset) == nil then return end
        offset = tonumber(offset)
        if not pcall(set_offset, bs, 0) then return end
        local ok_read, raw = pcall(raknetBitStreamReadString, bs, byte_count)
        pcall(set_offset, bs, offset)
        if not ok_read or type(raw) ~= "string" or raw == "" then return end
        APP.raw_packet_scan_count = APP.raw_packet_scan_count + 1
        APP.raw_packet_scan_bytes = APP.raw_packet_scan_bytes + #raw
        if raw:find("event.api.setToken", 1, true) then
            APP.raw_packet_marker_hits = APP.raw_packet_marker_hits + 1
            log("Raw packet scan found CEF setToken marker: packet id=" ..
                tostring(id) .. ", bytes=" .. tostring(#raw))
            local safe_sample = redact_packet_sample(raw)
            if safe_sample then
                log("raw_packet safe sample: " .. safe_sample)
            else
                log("raw_packet safe sample suppressed: token value was not safely recognized")
            end
            capture_game_api_token(raw)
        end
    end

    -- Some runtimes expose the packet body without its outer ID; accept both layouts.
    local function on_receive_packet(id, bs)
        APP.packet_callback_count = APP.packet_callback_count + 1
        if #APP.packet_id_samples < 12 then
            local sample = tostring(id) .. "/" .. type(bs)
            APP.packet_id_samples[#APP.packet_id_samples + 1] = sample
            log("onReceivePacket callback: id=" .. tostring(id) .. ", bs=" .. type(bs))
        end
        scan_raw_packet_for_token(id, bs)
        if tonumber(id) ~= 220 then return end
        APP.arizona_packet_count = APP.arizona_packet_count + 1
        if not bs or bs == 0 then
            log("Arizona packet 220 callback без BitStream")
            return
        end

        local get_offset = raknetBitStreamGetReadOffset
        local set_offset = raknetBitStreamSetReadOffset
        local offset_api = type(get_offset) == "function" and type(set_offset) == "function"
        APP.packet_220_offset_api = offset_api
        local saved_offset
        if offset_api then
            local offset_ok, offset = pcall(get_offset, bs)
            if offset_ok and tonumber(offset) ~= nil then
                saved_offset = tonumber(offset)
                local rewind_ok = pcall(set_offset, bs, 0)
                if not rewind_ok then
                    APP.packet_220_parse_errors = APP.packet_220_parse_errors + 1
                    APP.packet_220_last_offset = tostring(saved_offset) .. " (rewind failed)"
                    log("Arizona packet 220: не удалось сбросить read offset")
                    return
                end
            else
                APP.packet_220_parse_errors = APP.packet_220_parse_errors + 1
                APP.packet_220_last_offset = "get offset failed"
                log("Arizona packet 220: не удалось получить read offset")
                return
            end
        else
            APP.packet_220_last_offset = "offset API unavailable; current cursor used"
            if not APP.packet_220_offset_warning then
                APP.packet_220_offset_warning = true
                log("BitStream cursor API unavailable; packet 220 parser cannot rewind safely")
            end
        end

        local used_bits = "—"
        if type(raknetBitStreamGetNumberOfBitsUsed) == "function" then
            local bits_ok, bits = pcall(raknetBitStreamGetNumberOfBitsUsed, bs)
            if bits_ok and tonumber(bits) then used_bits = tostring(tonumber(bits)) end
        end
        APP.packet_220_last_bits = used_bits
        APP.packet_220_last_offset = saved_offset ~= nil and tostring(saved_offset) or APP.packet_220_last_offset

        local read_ok, sub_id, payload, layout = pcall(function()
            if type(raknetBitStreamReadInt8) ~= "function" then
                error("BitStream Int8 reader unavailable")
            end
            local first = tonumber(raknetBitStreamReadInt8(bs))
            if first == nil then error("empty packet stream") end
            first = first % 256

            local sub
            local packet_layout
            if first == 220 then
                sub = tonumber(raknetBitStreamReadInt8(bs))
                packet_layout = "packet-id + sub-ID"
            else
                sub = first
                packet_layout = "body-only (sub-ID at offset zero)"
            end
            if sub == nil then error("missing Arizona sub-ID") end
            sub = sub % 256
            APP.packet_220_last_layout = packet_layout
            APP.packet_220_last_subid = tostring(sub)
            APP.arizona_subids[sub] = (APP.arizona_subids[sub] or 0) + 1

            if sub ~= 10 and sub ~= 16 and sub ~= 17 then
                if APP.arizona_subids[sub] == 1 and (APP.arizona_unique_subids or 0) < 12 then
                    APP.arizona_unique_subids = (APP.arizona_unique_subids or 0) + 1
                    log("Arizona packet 220 subId=" .. tostring(sub) .. " (" .. packet_layout .. ")")
                end
                return sub, nil, packet_layout
            end

            local text = ""
            if sub == 10 then
                -- onArizonaLoadJs: 16 opaque bytes, JS, auxiliary string, server ID.
                if type(raknetBitStreamIgnoreBits) == "function" then
                    raknetBitStreamIgnoreBits(bs, 128)
                else
                    for _ = 1, 16 do raknetBitStreamReadInt8(bs) end
                end
                local js = read_maybe_encoded(bs)
                local auxiliary = read_maybe_encoded(bs)
                local _server_id = tonumber(raknetBitStreamReadInt32(bs)) or 0
                text = tostring(js or "") .. "\n" .. tostring(auxiliary or "")
            elseif sub == 16 then
                -- onArizonaLoadHtml: server ID followed by a maybeEncoded URL.
                local _server_id = tonumber(raknetBitStreamReadInt32(bs)) or 0
                text = read_maybe_encoded(bs)
            else
                -- onArizonaDisplay: server ID followed by a maybeEncoded CEF event.
                local _server_id = tonumber(raknetBitStreamReadInt32(bs)) or 0
                text = read_maybe_encoded(bs)
            end
            return sub, type(text) == "string" and text or "", packet_layout
        end)

        if saved_offset ~= nil then
            local restored = pcall(set_offset, bs, saved_offset)
            if not restored then
                APP.packet_220_parse_errors = APP.packet_220_parse_errors + 1
                log("Arizona packet 220: не удалось восстановить read offset")
            end
        end
        if not read_ok then
            APP.packet_220_parse_errors = APP.packet_220_parse_errors + 1
            log("Arizona packet 220: ошибка чтения (подробности скрыты)")
            return
        end

        if sub_id == 17 then
            APP.cef_display_count = APP.cef_display_count + 1
            log("Arizona onArizonaDisplay получен (" .. tostring(layout) .. ")")
        elseif sub_id == 10 then
            APP.cef_load_js_count = APP.cef_load_js_count + 1
            if APP.cef_load_js_count == 1 then
                log("Arizona onArizonaLoadJs получен; проверяю JS и вспомогательный текст на безопасные маркеры")
            end
        elseif sub_id == 16 then
            APP.cef_load_html_count = APP.cef_load_html_count + 1
        end
        if (sub_id == 10 or sub_id == 16 or sub_id == 17)
            and type(payload) == "string" and payload ~= "" then
            local has_event = payload:find("event.api.setToken", 1, true) ~= nil
            if has_event and not APP.packet_text_seen then
                APP.packet_text_seen = true
                log("Arizona CEF setToken найден в subId " .. tostring(sub_id) ..
                    "; длина текста=" .. tostring(#payload))
                local safe_sample = redact_packet_sample(payload)
                if safe_sample then
                    log("packet_text safe sample: " .. safe_sample)
                else
                    log("packet_text safe sample suppressed: token value was not safely recognized")
                end
            end
            capture_game_api_token(payload)
        end
    end

    local ok, err = pcall(addEventHandler, "onReceivePacket", on_receive_packet)
    if not ok then
        log("Не удалось подключить onReceivePacket: " .. tostring(err))
        return false
    end

    -- CEF browser replies can travel back as outgoing packet 220 / sub-ID 18.
    -- Observe without consuming the packet and restore the shared BitStream cursor.
    local function on_send_packet(id, bs)
        APP.send_packet_callback_count = APP.send_packet_callback_count + 1
        if tonumber(id) ~= 220 or not bs or bs == 0 then return end
        local get_offset, set_offset = raknetBitStreamGetReadOffset, raknetBitStreamSetReadOffset
        if type(get_offset) ~= "function" or type(set_offset) ~= "function" then
            APP.cef_outgoing_parse_errors = APP.cef_outgoing_parse_errors + 1
            return
        end
        local got, offset = pcall(get_offset, bs)
        if not got or tonumber(offset) == nil then
            APP.cef_outgoing_parse_errors = APP.cef_outgoing_parse_errors + 1
            return
        end
        offset = tonumber(offset)
        if not pcall(set_offset, bs, 0) then
            APP.cef_outgoing_parse_errors = APP.cef_outgoing_parse_errors + 1
            return
        end
        local parsed, sub, payload = pcall(function()
            -- onSendPacket exposes the full RakNet packet; skip its packet ID.
            local _packet_id = raknetBitStreamReadInt8(bs)
            local value = tonumber(raknetBitStreamReadInt8(bs))
            if value == nil then error("missing CEF packet sub-ID") end
            value = value % 256
            APP.cef_outgoing_220_subids[value] = (APP.cef_outgoing_220_subids[value] or 0) + 1
            if value ~= 18 then return value, nil end
            local length = tonumber(raknetBitStreamReadInt16(bs)) or 0
            if length < 1 or length > 65535 then return value, nil end
            local text = raknetBitStreamReadString(bs, length) or ""
            return value, type(text) == "string" and text or ""
        end)
        if not pcall(set_offset, bs, offset) then APP.cef_outgoing_parse_errors = APP.cef_outgoing_parse_errors + 1 end
        if not parsed then
            APP.cef_outgoing_parse_errors = APP.cef_outgoing_parse_errors + 1
            return
        end
        if sub == 18 then
            APP.cef_outgoing_220_seen = APP.cef_outgoing_220_seen + 1
            log("Исходящий CEF packet 220 / subId 18 обнаружен; длина=" .. tostring(#(payload or "")))
            if type(payload) == "string" and payload ~= "" then capture_game_api_token(payload) end
        end
    end
    local send_ok, send_err = pcall(addEventHandler, "onSendPacket", on_send_packet)
    if not send_ok then
        log("Перехват исходящего CEF недоступен: " .. tostring(send_err))
    else
        APP.send_packet_hook_installed = true
        log("Дополнительный перехват включён: onSendPacket (CEF 220/18)")
    end

    -- Observe RPC 220 as an alternate CEF delivery channel on some game builds.
    -- This hook never blocks traffic and never logs token-bearing payload data.
    local function on_receive_rpc(id, bs)
        APP.rpc_callback_count = APP.rpc_callback_count + 1
        if tonumber(id) ~= 220 or not bs or bs == 0 then return end
        APP.rpc_220_seen = APP.rpc_220_seen + 1
        local get_offset, set_offset = raknetBitStreamGetReadOffset, raknetBitStreamSetReadOffset
        if type(get_offset) ~= "function" or type(set_offset) ~= "function" then
            APP.rpc_220_parse_errors = APP.rpc_220_parse_errors + 1
            return
        end
        local got, offset = pcall(get_offset, bs)
        if not got or tonumber(offset) == nil then
            APP.rpc_220_parse_errors = APP.rpc_220_parse_errors + 1
            return
        end
        offset = tonumber(offset)
        if not pcall(set_offset, bs, 0) then
            APP.rpc_220_parse_errors = APP.rpc_220_parse_errors + 1
            return
        end
        local parsed, sub, payload = pcall(function()
            local first = tonumber(raknetBitStreamReadInt8(bs))
            if first == nil then error("empty RPC 220") end
            first = first % 256
            if first == 220 then
                first = tonumber(raknetBitStreamReadInt8(bs))
                if first == nil then error("missing RPC sub-ID") end
                first = first % 256
            end
            APP.rpc_220_subids[first] = (APP.rpc_220_subids[first] or 0) + 1
            if first ~= 17 then return first, nil end
            local _server_id = tonumber(raknetBitStreamReadInt32(bs)) or 0
            local length = tonumber(raknetBitStreamReadInt16(bs)) or 0
            if length < 1 or length > 65535 then return first, nil end
            local encoded = (tonumber(raknetBitStreamReadInt8(bs)) or 0) % 256
            local value
            if encoded == 0 then
                value = raknetBitStreamReadString(bs, length) or ""
            else
                if type(raknetBitStreamDecodeString) ~= "function" then error("RPC decoder unavailable") end
                value = raknetBitStreamDecodeString(bs, length + encoded) or ""
            end
            return first, type(value) == "string" and value or ""
        end)
        if not pcall(set_offset, bs, offset) then APP.rpc_220_parse_errors = APP.rpc_220_parse_errors + 1 end
        if not parsed then
            APP.rpc_220_parse_errors = APP.rpc_220_parse_errors + 1
            return
        end
        if sub == 17 then
            APP.cef_display_count = APP.cef_display_count + 1
            log("Arizona CEF display найден через onReceiveRpc (subId 17)")
            if type(payload) == "string" and payload ~= "" then capture_game_api_token(payload) end
        end
    end
    local rpc_ok, rpc_err = pcall(addEventHandler, "onReceiveRpc", on_receive_rpc)
    if not rpc_ok then
        log("Дополнительный RPC-перехват недоступен: " .. tostring(rpc_err))
    else
        APP.rpc_hook_installed = true
        log("Дополнительный перехват включён: onReceiveRpc")
    end

    APP.packet_hook_installed = true
    log("Перехват игрового API-токена подключён: Arizona packet 220 / onArizonaDisplay (subId 17)")
    return true
end

-- Arm the packet listener as soon as the runtime/network helpers are defined,
-- before the rest of the UI is constructed.
load_game_auth()
load_marketplace_auth()
local EARLY_PACKET_HOOK_READY = install_game_token_capture()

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

local function is_market_user(value)
    if type(value) ~= "table" then return false end
    return value.LavkaUid ~= nil
        or value.items_sell ~= nil
        or value.items_buy ~= nil
        or (value.serverId ~= nil and value.username ~= nil)
end

local function key_summary(value)
    if type(value) ~= "table" then return type(value) end
    local keys = {}
    for key, child in pairs(value) do
        keys[#keys + 1] = tostring(key) .. ":" .. type(child)
    end
    table.sort(keys)
    local total = #keys
    while #keys > 18 do table.remove(keys) end
    if total > #keys then
        keys[#keys + 1] = "... +" .. tostring(total - #keys)
    end
    return table.concat(keys, ", ")
end

local function find_market_users(node, path, depth)
    if type(node) ~= "table" or depth > 6 then return nil end

    if is_market_user(node) then
        return { node }, path, "single-record"
    end

    local array_count = #node
    if array_count > 0 then
        local records = {}
        for i = 1, array_count do
            local value = node[i]
            if is_market_user(value) then
                records[#records + 1] = value
            elseif type(value) == "table" then
                local nested, nested_path, nested_mode =
                    find_market_users(value, path .. "[" .. tostring(i) .. "]", depth + 1)
                if nested then
                    for _, user in ipairs(nested) do records[#records + 1] = user end
                end
            end
        end
        if #records > 0 then return records, path, "array" end
    end

    local mapped = {}
    for key, value in pairs(node) do
        if type(key) ~= "number" and is_market_user(value) then
            mapped[#mapped + 1] = value
        end
    end
    if #mapped > 0 then return mapped, path, "object-map" end

    local wrapper_keys = {
        "data", "users", "marketplace", "result", "records",
        "items", "list", "payload", "response"
    }
    for _, key in ipairs(wrapper_keys) do
        if type(node[key]) == "table" then
            local users, found_path, mode =
                find_market_users(node[key], path .. "." .. key, depth + 1)
            if users then return users, found_path, mode end
        end
    end

    for key, value in pairs(node) do
        if type(value) == "table" then
            local users, found_path, mode =
                find_market_users(value, path .. "." .. tostring(key), depth + 1)
            if users then return users, found_path, mode end
        end
    end

    return nil
end

local function empty_array_response_path(raw)
    local trimmed = tostring(raw or ""):match("^%s*(.*)$") or ""
    if trimmed:sub(1, 1) == "[" and trimmed:match("^%[%s*%]") then
        return "$"
    end

    local wrapper_keys = {
        "data", "users", "marketplace", "result", "records",
        "items", "list", "payload", "response"
    }
    for _, key in ipairs(wrapper_keys) do
        if trimmed:match('"' .. key .. '"%s*:%s*%[%s*%]') then
            return "$." .. key
        end
    end
    return nil
end

local function normalize_users(decoded, raw)
    if type(decoded) ~= "table" then return nil end
    local users, path, mode = find_market_users(decoded, "$", 0)
    if users then return users, path, mode end

    local empty_path = empty_array_response_path(raw)
    if empty_path then return {}, empty_path, "empty-array" end
    return nil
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

    APP.data_version = (APP.data_version or 0) + 1
    APP.users = users
    APP.offers = offers
    APP.shops = shops
    APP.last_total_users = #users
    APP.last_api_lavkas = 0
    for _, user in ipairs(users) do
        local uid = type(user) == "table" and user.LavkaUid or nil
        if uid ~= nil and tostring(uid) ~= "0" and tostring(uid) ~= "" then
            APP.last_api_lavkas = APP.last_api_lavkas + 1
        end
    end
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

refresh_marketplace = function()
    if APP.loading then return end

    if not APP.auth_ready or APP.game_api_token == "" or APP.game_server_id == "" then
        APP.pending = false
        APP.loading = false
        APP.last_api_http = "ожидание токена"
        APP.status = "Ожидание авторизации игры"
        APP.error = "Зайди на сервер Arizona и дождись подключения игрового API."
        if APP.waiting_reason ~= "game-token" then
            log("Ожидаю event.api.setToken от игрового клиента")
        end
        APP.waiting_reason = "game-token"
        return
    end

    if not APP.marketplace_auth_ready or ffi.string(APP.premium_key) == "" then
        APP.pending = false
        APP.loading = false
        APP.last_api_http = "ожидание ключа Marketplace"
        APP.status = "Нужна авторизация Marketplace"
        APP.error = "Получи ключ через Telegram/VK, введи его во вкладке Аккаунт и нажми Проверить."
        if APP.waiting_reason ~= "marketplace-key" then
            log("Ожидаю ключ Marketplace из Telegram/VK")
        end
        APP.waiting_reason = "marketplace-key"
        return
    end

    APP.waiting_reason = nil
    APP.loading = true
    APP.error = ""
    APP.status = "Загрузка данных..."
    log("Запрос marketplace API")
    APP.pending = true
end

local function run_refresh()
    APP.pending = false
    local ok, result = pcall(function()
        load_items()
        if not APP.auth_ready or APP.game_api_token == "" or APP.game_server_id == "" then
            APP.last_api_http = "ожидание токена"
            APP.status = "Ожидание авторизации игры"
            APP.error = "Зайди на сервер Arizona и дождись подключения игрового API."
            log("Ожидаю event.api.setToken от игрового клиента")
            return
        end
        if not APP.marketplace_auth_ready or ffi.string(APP.premium_key) == "" then
            APP.last_api_http = "ожидание ключа Marketplace"
            APP.status = "Нужна авторизация Marketplace"
            APP.error = "Получи ключ через Telegram/VK, введи его во вкладке Аккаунт и нажми Проверить."
            log("Ожидаю ключ Marketplace из Telegram/VK")
            return
        end

        local selected_server = safe_number(APP.server[0], -1)
        if selected_server < -1 then selected_server = -1 end
        local url = MARKET_API .. "/" .. tostring(selected_server)
        local request_body = json.encode({
            authKey = "nil",
            authToken = APP.game_api_token,
            scriptVersion = "3.57",
            serverId = APP.game_server_id,
            authClient = ffi.string(APP.premium_key)
        })
        local raw, http_status = http_get(url, 35, request_body, true)
        APP.last_api_http = tostring(http_status or "unknown")
        APP.last_api_bytes = #raw

        if http_status == 400 or http_status == 401 or http_status == 412 then
            local message = "API отклонил запрос"
            local parsed_ok, error_data = pcall(json.decode, raw)
            if parsed_ok and type(error_data) == "table" then
                message = tostring(error_data.message or message)
            end
            if http_status == 401 then
                error("HTTP 401: игровая авторизация отклонена; переподключись к серверу")
            elseif http_status == 412 then
                error("HTTP 412: доступ к marketplace заблокирован сервером")
            else
                error("HTTP 400: " .. message)
            end
        end
        if http_status < 200 or http_status >= 300 then
            error("HTTP " .. tostring(http_status))
        end

        local decoded = decode_json(raw, "marketplace")
        APP.last_api_root = "table {" .. key_summary(decoded) .. "}"
        local users, data_path, data_mode = normalize_users(decoded, raw)
        if not users then
            APP.last_api_path = "формат не распознан"
            APP.last_api_sample_keys = key_summary(decoded)
            error("неизвестный формат ответа; ключи корня: " .. key_summary(decoded))
        end
        APP.last_api_path = tostring(data_path) .. " [" .. tostring(data_mode) .. "]"
        APP.last_api_records = #users
        APP.last_api_sample_keys = #users > 0 and key_summary(users[1]) or "—"
        log("API HTTP " .. APP.last_api_http .. ", bytes " .. tostring(APP.last_api_bytes) ..
            ", records " .. tostring(#users) .. ", path " .. APP.last_api_path)
        if #users == 0 then
            log("API вернул пустой список: активных записей в ответе нет")
        end
        build_marketplace(users)
        if #users > 0 and APP.last_api_lavkas == 0 then
            log("В записях пока не найдено поле LavkaUid; sample keys: " ..
                APP.last_api_sample_keys)
        end
    end)
    if not ok then
        APP.error = tostring(result)
        APP.status = "Ошибка загрузки"
        log("Marketplace: " .. APP.error)
    end
    APP.loading = false
end

local function filtered_offers(kind)
    local result = {}
    local query = lower(ffi.string(APP.search))
    local server = tonumber(APP.server[0]) or -1
    if server < -1 then server = -1 end
    APP.server[0] = server
    local key = table.concat({ kind, query, server, tostring(APP.sort_desc), APP.data_version or 0 }, "|")
    if APP.offer_key == key then return APP.offer_cache end

    for _, offer in ipairs(APP.offers) do
        local kind_ok = kind == "all" or offer.kind == kind
        local server_ok = server == -1 or offer.server == server
        offer.needle = offer.needle or lower(offer.name .. " " .. offer.username .. " " ..
            tostring(offer.item_id) .. " " .. tostring(offer.uid))
        local needle = offer.needle
        local search_ok = query == "" or needle:find(query, 1, true) ~= nil
        if kind_ok and server_ok and search_ok then
            result[#result + 1] = offer
        end
    end

    table.sort(result, function(a, b)
        if APP.sort_desc then return a.price > b.price end
        return a.price < b.price
    end)
    APP.offer_key, APP.offer_cache = key, result
    return result
end

local function filtered_shops()
    local result = {}
    local server = tonumber(APP.server[0]) or -1
    local query = lower(ffi.string(APP.search))
    local key = table.concat({ query, server, APP.data_version or 0 }, "|")
    if APP.shop_key == key then return APP.shop_cache end
    for _, shop in ipairs(APP.shops) do
        local server_ok = server == -1 or shop.server == server
        shop.needle = shop.needle or lower(shop.username .. " " .. shop.uid .. " " .. tostring(shop.server))
        local haystack = shop.needle
        if server_ok and (query == "" or haystack:find(query, 1, true)) then
            result[#result + 1] = shop
        end
    end
    APP.shop_key, APP.shop_cache = key, result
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
    if #list > 50 then imgui.TextUnformatted("Показаны первые 50, уточни поиск.") end
    if imgui.Button("Обновить") then refresh_marketplace() end
    imgui.Separator()
    imgui.BeginChild("##arz_shops", imgui.ImVec2(0, 0), false)
    if #list == 0 then
        imgui.TextUnformatted(APP.ready and "Лавок по фильтру нет." or "Сначала загрузи данные.")
    else
        for i = 1, math.min(50, #list) do
            local shop = list[i]
            imgui.TextUnformatted("#" .. shop.uid .. "  •  " .. shop.username)
            imgui.TextUnformatted("Сервер " .. tostring(shop.server) .. "  |  Продажа: " ..
                tostring(shop.sell_count) .. "  |  Скупка: " .. tostring(shop.buy_count))
            imgui.Separator()
        end
    end
    imgui.EndChild()
end

local function draw_account()
    imgui.TextUnformatted("АВТОРИЗАЦИЯ ARIZONA MARKET")
    imgui.Separator()
    imgui.TextUnformatted("1. Открой Telegram или VK и напиши боту команду /start.")
    imgui.TextUnformatted("2. Получи ключ доступа в личном кабинете бота.")
    imgui.TextUnformatted("3. Вставь ключ ниже и нажми Проверить.")
    if imgui.Button("Открыть Telegram-бота") then
        open_auth_link("https://t.me/ArzMarketManager_bot?start=start", "Telegram")
    end
    if imgui.Button("Открыть VK") then
        open_auth_link("https://vk.com/im/convo/-237814015", "VK")
    end
    imgui.Separator()
    imgui.InputText("Ключ Marketplace", APP.premium_key, ffi.sizeof(APP.premium_key))
    if imgui.Button(APP.marketplace_auth_checking and "Проверяю..." or "Проверить ключ") then
        verify_marketplace_key()
    end
    imgui.TextUnformatted("Статус: " .. APP.marketplace_auth_status)
    if APP.marketplace_auth_user ~= "" then
        imgui.TextUnformatted("Аккаунт: " .. APP.marketplace_auth_user)
    end
    if APP.marketplace_auth_end ~= "" then
        imgui.TextUnformatted("Действует до: " .. APP.marketplace_auth_end)
    end
    if APP.marketplace_auth_ready then
        imgui.TextUnformatted("Ключ сохранён локально. Его значение не попадает в LogArz.txt.")
    end
end

local function draw_settings()
    imgui.TextUnformatted("Фильтр сервера (−1 = все сервера, номер = выбранный сервер)")
    imgui.InputInt("ID сервера", APP.server)
    if APP.server[0] < -1 then APP.server[0] = -1 end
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
    imgui.TextUnformatted("API: HTTP " .. tostring(APP.last_api_http) ..
        " / " .. tostring(APP.last_api_bytes) .. " байт")
    imgui.TextUnformatted("Источник записей: " .. tostring(APP.last_api_path))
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
    imgui.TextUnformatted("Все логи сохраняются в LogArz.txt.")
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
    local sidebar_width = math.max(108, math.min(148, width * 0.23))
    imgui.SetNextWindowSize(imgui.ImVec2(width, height), imgui.Cond.FirstUseEver)

    imgui.PushStyleColor(imgui.Col.WindowBg, imgui.ImVec4(0.035, 0.043, 0.105, 0.985))
    imgui.PushStyleColor(imgui.Col.Border, imgui.ImVec4(0.39, 0.31, 0.78, 0.9))
    imgui.PushStyleColor(imgui.Col.ChildBg, imgui.ImVec4(0.055, 0.064, 0.145, 0.96))
    local visible = imgui.Begin("ARIZONA MARKET  /  NEOMLOADER", APP.open)
    if visible then
        imgui.BeginChild("##arz_sidebar", imgui.ImVec2(sidebar_width, 0), true)
        imgui.TextUnformatted("ARZMARKET")
        imgui.TextUnformatted("NEOMLOADER  •  3.57")
        imgui.Separator()

        local function nav_button(label, section)
            local active = APP.section == section
            if active then
                imgui.PushStyleColor(imgui.Col.Button, imgui.ImVec4(0.34, 0.23, 0.72, 0.95))
                imgui.PushStyleColor(imgui.Col.ButtonHovered, imgui.ImVec4(0.43, 0.31, 0.88, 1))
                imgui.PushStyleColor(imgui.Col.ButtonActive, imgui.ImVec4(0.27, 0.18, 0.62, 1))
            end
            if imgui.Button(label, imgui.ImVec2(-1, 31)) then
                APP.section = section
                APP.page = 1
            end
            if active then imgui.PopStyleColor(3) end
        end

        imgui.TextUnformatted("ОСНОВНОЕ")
        nav_button("Главная", "home")
        nav_button("Продажа", "sell")
        nav_button("Скупка", "buy")
        nav_button("Аккаунт", "account")
        nav_button("Настройки", "settings")
        nav_button("Логи", "logs")
        imgui.Separator()
        imgui.TextUnformatted("ФУНКЦИИ")
        nav_button("Лавки", "shops")
        imgui.EndChild()

        imgui.SameLine()
        imgui.BeginChild("##arz_main", imgui.ImVec2(0, 0), false)
        local title = ({
            home = "ОБЗОР",
            sell = "ПРОДАЖА",
            buy = "СКУПКА",
            shops = "МАРКЕТ-ПЛЕЙС",
            account = "АВТОРИЗАЦИЯ",
            settings = "НАСТРОЙКИ",
            logs = "СИСТЕМНЫЙ ЛОГ"
        })[APP.section] or "ARZMARKET"
        imgui.TextUnformatted("ARIZONA MARKET  /  " .. title)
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
        elseif APP.section == "account" then
            draw_account()
        elseif APP.section == "settings" then
            draw_settings()
        elseif APP.section == "logs" then
            draw_logs()
        end
        imgui.EndChild()
    end
    imgui.End()
    imgui.PopStyleColor(3)
end
imgui.OnFrame(
    function() return APP.open[0] end,
    function()
        local io = imgui.GetIO()
        draw_menu()
    end
)

-- Packet hook was installed before UI construction. Retry only if the bridge
-- was unavailable at that early point.
local packet_hook_ready = EARLY_PACKET_HOOK_READY
local next_hook_retry = os.time() + 2

local function toggle_menu()
    APP.open[0] = not APP.open[0]
    log("Menu open=" .. tostring(APP.open[0]))
    if APP.open[0] and not APP.ready then refresh_marketplace() end
end

local function register_commands()
    if APP.commands_registered then return true end
    if type(sampRegisterChatCommand) ~= "function" then return false end
    local definitions = {
        { "crr", toggle_menu },
        { "arzmarket", toggle_menu },
        { "arzrefresh", refresh_marketplace }
    }
    local all_ok = true
    for _, entry in ipairs(definitions) do
        local ok, err = pcall(sampRegisterChatCommand, entry[1], entry[2])
        log("Register /" .. entry[1] .. ": " .. (ok and "OK" or tostring(err)))
        if not ok then all_ok = false end
    end
    APP.commands_registered = all_ok
    return all_ok
end

-- Some loaders expose chat functions only after the game API is ready.
register_commands()

local next_auto = os.time() + 300
local next_lock_touch = 0
local lock_path = join_path(BASE_DIR, "ArzMarket_Neo.active")
local function touch_client_lock()
    if os.time() < next_lock_touch then return end
    next_lock_touch = os.time() + 2
    pcall(function()
        local f = io.open(lock_path, "wb")
        if f then f:write(tostring(os.time())); f:close() end
    end)
end
touch_client_lock()

return {
    tick = function()
        touch_client_lock()
        if not packet_hook_ready and os.time() >= next_hook_retry then
            next_hook_retry = os.time() + 5
            packet_hook_ready = install_game_token_capture()
        end
        if not APP.commands_registered then register_commands() end
        if APP.marketplace_auth_pending_check and not APP.marketplace_auth_checking then
            APP.marketplace_auth_pending_check = false
            verify_marketplace_key()
        end
        if os.time() >= next_auto then
            next_auto = os.time() + 300
            if APP.auth_ready and APP.marketplace_auth_ready and
                (APP.ready or APP.error ~= "") then
                refresh_marketplace()
            end
        end
        if APP.pending then run_refresh() end
    end
}
