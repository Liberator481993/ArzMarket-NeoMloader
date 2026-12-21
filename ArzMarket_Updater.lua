--[[
  Arizona Market / NeoMloader automatic updater
  Updater version: 1.3.1
  Bootstrap file: install once, then leave it in the NeoMloader scripts folder.
  It checks update.json on GitHub and validates both the client and this bootstrap.
  Assets are downloaded from this repository only and verified before replacement.
]]

-- Prevent duplicate updater copies from launching multiple clients in one Lua VM.
if rawget(_G, "__ARZMARKET_UPDATER_ACTIVE") then
    print("[ArzMarket Updater] Duplicate bootstrap skipped (already active).")
    return
end
_G.__ARZMARKET_UPDATER_ACTIVE = true

local UPDATER_VERSION = "1.3.4"
local REPO_RAW = "https://raw.githubusercontent.com/Liberator481993/ArzMarket-NeoMloader/main"
local MANIFEST_URL = REPO_RAW .. "/release/update.json"
local CLIENT_NAME = "lib/ArzMarket_Neo.lua"
local CHECK_INTERVAL_MS = 6 * 60 * 60 * 1000

local UPDATE_LOG = {}
local LOG_PATH = "/sdcard/Android/media/com.arizona21.game.web/neomloader/LogArz.txt"
local function log(s)
    local line = os.date("%Y-%m-%d %H:%M:%S") .. " [Updater] " .. tostring(s)
    UPDATE_LOG[#UPDATE_LOG + 1] = line
    if #UPDATE_LOG > 100 then table.remove(UPDATE_LOG, 1) end
    pcall(function()
        local f = io.open(LOG_PATH, "a")
        if f then f:write(line .. "\n"); f:close() end
    end)
    print("[ArzMarket Updater] " .. tostring(s))
end

local function copy_update_log()
    local f = io.open(LOG_PATH, "a")
    if f then f:write(os.date("%Y-%m-%d %H:%M:%S") .. " [Diagnostics] LogArz.txt requested\n"); f:close() end
    if type(sampAddChatMessage) == "function" then
        pcall(sampAddChatMessage, "{A970FF}[ArzMarket]{FFFFFF} Лог сохранён в LogArz.txt", -1)
    else print("[ArzMarket] Log saved to LogArz.txt") end
end

local function register_log_command()
    local tries = 0
    while type(sampRegisterChatCommand) ~= "function" and tries < 40 do
        wait(500)
        tries = tries + 1
    end
    if type(sampRegisterChatCommand) == "function" then
        pcall(sampRegisterChatCommand, "arzlogcopy", copy_update_log)
        log("Команда /arzlogcopy зарегистрирована (лог загрузчика).")
    else log("sampRegisterChatCommand недоступен: команда копирования не зарегистрирована.") end
end

local function get_dir()
    local ok, script = pcall(thisScript)
    if ok and script then
        local path = script.path or script.filename
        if type(path) == "string" then
            local dir = path:match("^(.*)[/\\][^/\\]+$")
            if dir and dir ~= "" then return dir end
        end
    end

    local info = debug.getinfo(1, "S")
    local source = info and info.source or ""
    if source:sub(1, 1) == "@" then source = source:sub(2) end
    local dir = source:match("^(.*)[/\\][^/\\]+$")
    if dir and dir ~= "" then return dir end

    if type(getWorkingDirectory) == "function" then
        local good, cwd = pcall(getWorkingDirectory)
        if good and type(cwd) == "string" and cwd ~= "" then return cwd end
    end
    return "."
end

local function join(a, b)
    local sep = package.config and package.config:sub(1,1) or "/"
    if a:sub(-1) == "/" or a:sub(-1) == "\\" then return a .. b end
    return a .. sep .. b
end

local function read_all(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("*a")
    f:close()
    return data
end

local function write_all(path, data)
    local f, err = io.open(path, "wb")
    if not f then return false, err end
    f:write(data)
    f:close()
    return true
end

local function http_get(url)
    local ok, requests = pcall(require, "requests")
    if not ok or not requests or type(requests.get) ~= "function" then
        return nil, "NeoMloader requests module unavailable"
    end
    if url:sub(1, 8) == "https://" and not requests.https_socket then
        return nil, "HTTPS transport unavailable; refusing insecure HTTP downgrade"
    end
    local good, response = pcall(requests.get, url, {
        timeout = 25,
        headers = { ["Accept"] = "application/json, text/plain, */*" }
    })
    if not good or not response then return nil, tostring(response) end
    local status = tonumber(response.status_code) or 0
    if status ~= 200 then
        return nil, "HTTP " .. tostring(status)
    end
    local body = response.text
    if type(body) ~= "string" or #body == 0 then
        return nil, "empty HTTP response"
    end
    return body
end

local function decode_json(raw)
    local ok, json = pcall(require, "cjson")
    if not ok or not json or type(json.decode) ~= "function" then
        return nil, "NeoMloader cjson module unavailable"
    end
    local good, value = pcall(json.decode, raw)
    if not good or type(value) ~= "table" then
        return nil, "invalid update manifest"
    end
    return value
end

local function ensure_client_directory(dir)
    local target_dir = join(dir, "lib")
    local ok, lfs = pcall(require, "lfs")
    if not ok or not lfs or type(lfs.attributes) ~= "function" or type(lfs.mkdir) ~= "function" then
        return nil, "NeoMloader lfs module unavailable; cannot safely create lib directory"
    end

    local attrs = lfs.attributes(target_dir)
    if attrs and attrs.mode == "directory" then
        return target_dir
    end

    local made, err = lfs.mkdir(target_dir)
    if made then return target_dir end
    attrs = lfs.attributes(target_dir)
    if attrs and attrs.mode == "directory" then return target_dir end
    return nil, "cannot create client directory: " .. tostring(err)
end

local function disable_legacy_clients(dir)
    local old_names = { "ArzMarket_NeoMloader.lua", "ArzMarket_Neo.lua", "#ArzMarket[3_57].lua", "ArzMarket_Loader.lua" }
    for _, name in ipairs(old_names) do
        local old_path = join(dir, name)
        if read_all(old_path) then
            local disabled_path = old_path .. ".disabled"
            if read_all(disabled_path) then
                disabled_path = old_path .. ".disabled." .. tostring(os.time())
            end
            local moved, err = os.rename(old_path, disabled_path)
            if moved then
                log("Legacy client disabled: " .. name)
            else
                log("Could not disable legacy client " .. name .. ": " .. tostring(err))
            end
        end
    end
end

local function install_client(dir, manifest)
    if type(manifest.client_url) ~= "string" or manifest.client_url:sub(1, 8) ~= "https://" then
        return false, "manifest client_url must be HTTPS"
    end

    local allowed_prefix = "https://raw.githubusercontent.com/Liberator481993/ArzMarket-NeoMloader/main/"
    if manifest.client_url:sub(1, #allowed_prefix) ~= allowed_prefix then
        return false, "client_url is outside the trusted GitHub release repository"
    end

    local body, err = http_get(manifest.client_url)
    if not body then return false, "client download failed: " .. tostring(err) end
    if #body < 100 then return false, "downloaded client is unexpectedly small" end
    if tonumber(manifest.client_size) and #body ~= tonumber(manifest.client_size) then
        return false, "download size mismatch"
    end
    if type(manifest.client_sha256) ~= "string" or #manifest.client_sha256 ~= 64
        or not manifest.client_sha256:match("^%x+$") then
        return false, "manifest has no valid SHA-256 checksum"
    end
    local hash_ok, actual_hash = pcall(function()
        local sha = require("sha256")
        return sha.hex(body)
    end)
    if not hash_ok or type(actual_hash) ~= "string" then
        return false, "SHA-256 library unavailable: " .. tostring(actual_hash)
    end
    if string.lower(actual_hash) ~= string.lower(manifest.client_sha256) then
        return false, "client SHA-256 mismatch"
    end

    local client_dir, dir_err = ensure_client_directory(dir)
    if not client_dir then return false, tostring(dir_err) end
    local target = join(client_dir, "ArzMarket_Neo.lua")
    local temp = target .. ".download"
    local backup = target .. ".backup"
    local ok, write_err = write_all(temp, body)
    if not ok then return false, "cannot write update: " .. tostring(write_err) end

    -- Compile-check before replacing the installed client.
    local chunk, compile_err = loadfile(temp)
    if not chunk then
        os.remove(temp)
        return false, "downloaded Lua failed syntax check: " .. tostring(compile_err)
    end

    local previous = read_all(target)
    if previous then
        write_all(backup, previous)
    end

    os.remove(target)
    local renamed, rename_err = os.rename(temp, target)
    if not renamed then
        if previous then write_all(target, previous) end
        os.remove(temp)
        return false, "cannot activate update: " .. tostring(rename_err)
    end
    return true, target
end

local function run_client(dir)
    local path = join(dir, CLIENT_NAME)
    local lock_path = join(join(dir, "lib"), "ArzMarket_Neo.active")
    local active_since = tonumber((read_all(lock_path) or ""):match("%d+"))
    if active_since and os.time() - active_since >= 0 and os.time() - active_since < 15 then
        log("Client launch skipped: another ArzMarket client is active.")
        return nil
    end
    log("Client launch check: " .. path)
    local data = read_all(path)
    if not data then
        log("CLIENT MISSING: " .. path)
        return
    end
    log("Client file found; bytes=" .. tostring(#data))
    local chunk, err = loadfile(path)
    if not chunk then
        log("CLIENT COMPILE ERROR: " .. tostring(err))
        return
    end
    -- Claim the shared file lock before executing in this script VM.
    write_all(lock_path, tostring(os.time()))
    -- The client returns { tick = function } which main() drives.
    local ok, client = pcall(chunk)
    if not ok then
        os.remove(lock_path)
        log("CLIENT START ERROR: " .. tostring(client))
        return
    end
    log("Client entrypoint executed.")
    return client
end

local function install_updater(dir, manifest)
    if type(manifest.updater_url) ~= "string" then
        return true
    end

    local allowed_prefix = "https://raw.githubusercontent.com/Liberator481993/ArzMarket-NeoMloader/main/"
    if manifest.updater_url:sub(1, #allowed_prefix) ~= allowed_prefix then
        return false, "updater_url is outside the trusted GitHub release repository"
    end
    if type(manifest.updater_sha256) ~= "string" or #manifest.updater_sha256 ~= 64
        or not manifest.updater_sha256:match("^%x+$") then
        return false, "manifest has no valid updater SHA-256 checksum"
    end

    local target = join(dir, "ArzMarket_Updater.lua")
    local current_chunk = loadfile(target)
    local current_hash_ok, current_hash = pcall(function()
        local sha = require("sha256")
        return sha.file(target)
    end)
    if current_chunk and current_hash_ok and type(current_hash) == "string"
        and string.lower(current_hash) == string.lower(manifest.updater_sha256) then
        return true
    end

    local body, err = http_get(manifest.updater_url)
    if not body then return false, "updater download failed: " .. tostring(err) end
    if tonumber(manifest.updater_size) and #body ~= tonumber(manifest.updater_size) then
        return false, "updater download size mismatch"
    end

    local hash_ok, actual_hash = pcall(function()
        local sha = require("sha256")
        return sha.hex(body)
    end)
    if not hash_ok or type(actual_hash) ~= "string" then
        return false, "updater SHA-256 library unavailable: " .. tostring(actual_hash)
    end
    if string.lower(actual_hash) ~= string.lower(manifest.updater_sha256) then
        return false, "updater SHA-256 mismatch"
    end

    local temp = target .. ".download"
    local backup = target .. ".backup"
    local write_ok, write_err = write_all(temp, body)
    if not write_ok then return false, "cannot stage updater: " .. tostring(write_err) end

    local chunk, compile_err = loadfile(temp)
    if not chunk then
        os.remove(temp)
        return false, "downloaded updater failed Lua syntax check: " .. tostring(compile_err)
    end

    local previous = read_all(target)
    if previous then write_all(backup, previous) end
    os.remove(target)
    local renamed, rename_err = os.rename(temp, target)
    if not renamed then
        if previous then write_all(target, previous) end
        os.remove(temp)
        return false, "cannot activate updater: " .. tostring(rename_err)
    end

    log("Updater replacement staged; new bootstrap starts after game/script restart.")
    return true
end

local function announce_update(version)
    local message = "{A970FF}[ArzMarket]{FFFFFF} Обновление скачано и установлено: v" .. tostring(version)
    if type(sampAddChatMessage) == "function" then
        local ok = pcall(sampAddChatMessage, message, -1)
        if ok then
            log("Update success message sent to game chat: " .. tostring(version))
        else
            log("Update installed; chat notification failed (sampAddChatMessage error).")
        end
    else
        log("Update installed; chat notification unavailable (sampAddChatMessage missing).")
    end
end

local function announce_updater_version(dir)
    local marker_path = join(dir, "ArzMarket_Updater.announced")
    local previous = read_all(marker_path)
    previous = previous and previous:gsub("%s+", "") or ""
    if previous == UPDATER_VERSION then return end

    if type(sampAddChatMessage) ~= "function" then
        log("Updater version notification unavailable (sampAddChatMessage missing).")
        return
    end

    local message = "{A970FF}[ArzMarket]{FFFFFF} Загрузчик обновлён: v" .. UPDATER_VERSION
    local ok, err = pcall(sampAddChatMessage, message, -1)
    if not ok then
        log("Updater version notification failed: " .. tostring(err))
        return
    end

    write_all(marker_path, UPDATER_VERSION .. "\n")
    log("Updater version announcement sent: " .. UPDATER_VERSION)
end

local function check_update(dir)
    local raw, err = http_get(MANIFEST_URL)
    if not raw then
        log("Update check skipped: " .. tostring(err))
        return false
    end
    local manifest, json_err = decode_json(raw)
    if not manifest then
        log("Manifest error: " .. tostring(json_err))
        return false
    end
    if manifest.enabled ~= true then
        log("Updater online; release is not published yet.")
        return false
    end
    if type(manifest.version) ~= "string" or type(manifest.client_url) ~= "string" then
        log("Manifest is missing version/client_url.")
        return false
    end

    local dir = dir or get_dir()
    local updater_ok, updater_err = install_updater(dir, manifest)
    if not updater_ok then
        log("Updater self-update skipped: " .. tostring(updater_err))
    end
    local version_path = join(dir, "ArzMarket_Neo.version")
    local installed = read_all(version_path)
    installed = installed and installed:gsub("%s+", "") or ""

    local client_path = join(dir, CLIENT_NAME)
    local current_chunk = loadfile(client_path)
    local checksum_ok, installed_hash = pcall(function()
        local sha = require("sha256")
        return sha.file(client_path)
    end)
    local same_hash = checksum_ok and type(installed_hash) == "string"
        and string.lower(installed_hash) == string.lower(manifest.client_sha256 or "")
    if installed == manifest.version and current_chunk and same_hash then
        log("Already up to date: " .. manifest.version)
        return true
    end

    log("Downloading version " .. manifest.version .. "...")
    local ok, result = install_client(dir, manifest)
    if not ok then
        log("Update failed: " .. tostring(result))
        return false
    end
    write_all(version_path, manifest.version)
    log("Installed " .. manifest.version .. ".")
    announce_update(manifest.version)
    return true
end

function main()
    log("BOOTSTRAP START v" .. UPDATER_VERSION)
    wait(1500)
    register_log_command()
    local dir = get_dir()
    log("Script directory: " .. tostring(dir))
    announce_updater_version(dir)
    disable_legacy_clients(dir)
    -- Update the client before launching it so this startup runs the newest build.
    -- The update check happens before waiting for SA-MP readiness, keeping the
    -- packet hook early while avoiding a one-restart delay after every release.
    check_update(dir)
    log("Launching installed client immediately after update check.")
    local client = run_client(dir)
    if type(client) ~= "table" then
        log("Client did not start on first attempt; retrying installed client.")
        client = run_client(dir)
    end
    log("Updater finished update check.")
    log("Waiting for isSampAvailable (max 60s); early packet hook is already active when client started.")
    local waited = 0
    while type(isSampAvailable) == "function" and not isSampAvailable() and waited < 240 do
        wait(250)
        waited = waited + 1
        if type(client) == "table" and client.tick then
            local ok, err = pcall(client.tick)
            if not ok then log("CLIENT TICK ERROR during game wait: " .. tostring(err)); client = nil end
        end
    end
    log(waited < 240 and "Game API ready." or "isSampAvailable timeout; continuing with early client.")
    local next_check = os.time() + CHECK_INTERVAL_MS / 1000
    while true do
        wait(250)
        if type(client) == "table" and client.tick then
            local ok, err = pcall(client.tick)
            if not ok then log("CLIENT TICK ERROR: " .. tostring(err)); client = nil end
        end
        -- A new client is loaded on the next game/script restart.
        if os.time() >= next_check then
            next_check = os.time() + CHECK_INTERVAL_MS / 1000
            check_update(dir)
        end
    end
end
