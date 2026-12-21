-- ArzMarket CEF compatibility probe for NeoMloader
-- Diagnostic only: never reads, prints, stores, or forwards token values.
local LOG_PATH = "/sdcard/Android/media/com.arizona21.game.web/neomloader/LogArz.txt"
local seen = {}
local count = 0

local function log(message)
    local line = os.date("%Y-%m-%d %H:%M:%S") .. " [CEF-PROBE] " .. tostring(message)
    pcall(function()
        local f = io.open(LOG_PATH, "a")
        if f then f:write(line .. "\n"); f:close() end
    end)
    print("[ArzMarket CEF Probe] " .. tostring(message))
end

log("START; Lua=" .. tostring(_VERSION))

local ok, acef = pcall(require, "arizona-events")
if not ok or type(acef) ~= "table" then
    log("MODULE_UNAVAILABLE: arizona-events; no CEF event hook installed")
    return
end

if type(acef.decode) ~= "function" then
    log("MODULE_INVALID: acef.decode missing; no CEF event hook installed")
    return
end

acef.onArizonaDisplay = function(packet)
    if type(packet) ~= "table" then return end
    local decoded_ok, decoded = pcall(acef.decode, packet)
    if not decoded_ok or decoded ~= true then return end

    local event_name = packet.event
    if type(event_name) ~= "string" or event_name == "" then return end

    count = count + 1
    if seen[event_name] then return end
    seen[event_name] = true

    if event_name == "event.api.setToken" then
        log("AUTH_EVENT_SEEN: event.api.setToken; payload intentionally withheld")
    else
        log("CEF_EVENT_SEEN: " .. event_name)
    end
end

log("HOOK_INSTALLED: acef.onArizonaDisplay; waiting for CEF events")
