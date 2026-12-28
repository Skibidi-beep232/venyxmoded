-- Venyx Modded — loadersource.lua (True Lazy-Loading 5-File Loader)
-- Only fetches core.lua on startup!
-- virtual.lua, extra.lua, and service.lua are downloaded on demand the first time a script calls them.
--
-- Usage (GitHub):
--   local Venyx = loadstring(game:HttpGet("https://raw.githubusercontent.com/Skibidi-beep232/venyxmoded/refs/heads/main/loadersource.lua"))()

local BASE_URL = "https://raw.githubusercontent.com/Skibidi-beep232/venyxmoded/refs/heads/main/"
local CACHE_VERSION = "3.4.3"
local CACHE_DIR = "VenyxFastBootLab"

local function ensureCacheDir()
    if makefolder and isfolder and not isfolder(CACHE_DIR) then
        pcall(makefolder, CACHE_DIR)
    end
end

local function compileModule(code, label)
    if type(code) ~= "string" or #code < 20 then
        return nil, label .. " empty"
    end
    local fn, err = loadstring(code)
    if not fn then
        return nil, label .. " compile error: " .. tostring(err)
    end
    local ok, res = pcall(fn)
    if not ok then
        return nil, label .. " runtime error: " .. tostring(res)
    end
    return res, nil
end

local function fetchModule(fileName)
    ensureCacheDir()
    local cachePath = CACHE_DIR .. "/" .. CACHE_VERSION .. "_" .. fileName
    local lastGoodPath = CACHE_DIR .. "/last_good_" .. fileName

    local url = BASE_URL .. fileName .. "?t=" .. tostring(os.time())
    local okHttp, body = pcall(function()
        return game:HttpGet(url)
    end)
    if okHttp and type(body) == "string" and #body > 20 then
        local mod, err = compileModule(body, fileName .. " (remote)")
        if mod ~= nil then
            if writefile then
                pcall(writefile, cachePath, body)
                pcall(writefile, lastGoodPath, body)
            end
            return mod
        else
            warn("[Venyx Loader] " .. tostring(err))
        end
    end

    if isfile and readfile then
        for _, path in ipairs({ cachePath, lastGoodPath }) do
            if isfile(path) then
                local okRead, cached = pcall(readfile, path)
                if okRead then
                    local mod, err = compileModule(cached, path)
                    if mod ~= nil then return mod end
                    warn("[Venyx Loader] " .. tostring(err))
                end
            end
        end
    end

    error("[Venyx Loader] Failed to load module: " .. tostring(fileName))
end

local function loadVenyx(mode)
    local Venyx = fetchModule("core.lua")
    local ctx = Venyx._ctx
    local loaded = {}

    local function ensureModule(fileName)
        if loaded[fileName] then return true end
        local installer = fetchModule(fileName)
        if type(installer) == "function" then
            installer(Venyx, ctx)
        end
        if type(Venyx._applyGuards) == "function" then
            Venyx._applyGuards()
        end
        loaded[fileName] = true
        return true
    end

    -- 1. Lazy hook for virtual.lua (loaded only when virtualized = true is used)
    local virtStub
    virtStub = function(...)
        ensureModule("virtual.lua")
        if type(Venyx._installVirtual) == "function" and Venyx._installVirtual ~= virtStub then
            return Venyx._installVirtual(...)
        end
    end
    Venyx._installVirtual = virtStub

    -- 2. Lazy stubs for extra.lua (extended Section controls + uppercase Add* aliases)
    local EXTRA_METHODS = {
        "addColorPicker", "AddColorPicker",
        "addConsole", "AddConsole",
        "addVirtualList", "AddVirtualList",
        "addProgressBar", "AddProgressBar",
        "addRangeSlider", "AddRangeSlider",
        "addSegmentedControl", "AddSegmentedControl",
        "addStepper", "AddStepper",
        "addXYPad", "AddXYPad",
        "addRadioGroup", "AddRadioGroup",
        "addNumberInput", "AddNumberInput",
        "addStat", "AddStat",
        "addBadge", "AddBadge",
        "addPlayerPicker", "AddPlayerPicker",
        "addHoldButton", "AddHoldButton",
    }

    local Section = ctx and ctx.Section
    if Section then
        for _, name in ipairs(EXTRA_METHODS) do
            if type(Section[name]) ~= "function" then
                local stub
                stub = function(self, ...)
                    ensureModule("extra.lua")
                    if type(Section[name]) == "function" and Section[name] ~= stub then
                        return Section[name](self, ...)
                    end
                end
                Section[name] = stub
            end
        end
    end

    -- 3. Lazy stubs for service.lua (UI dialogs, config, perf, theme, settings, home tab)
    local SERVICE_METHODS = {
        "EnableMobileSupport", "toggle", "Notify", "Confirm",
        "SetState", "GetState", "OnStateChanged",
        "ExportConfig", "ImportConfig", "SaveConfig", "SaveConfigDebounced", "LoadConfig",
        "Destroy", "SetLowGpu", "SetReducedMotion", "SetPerformanceMode", "GetPerformanceMode",
        "GetErrors", "ClearErrors", "BeginBatch", "EndBatch", "SetAutoSleep",
        "BuildChunked", "PrewarmLazyPages", "PreloadAssetsAsync", "MeasureText",
        "ChangeTheme", "RegisterTranslations", "SetTranslator", "SetLocale", "Translate",
        "ToggleMinimise", "ToggleMaximise", "CloseSettings", "OpenSettings",
        "FilterCurrentPage", "CreateTag", "SetProfile", "Toast", "Popup",
        "GetConfigPath", "ListConfigs", "DeleteConfig", "ResetDefaults",
        "SetStatusBar", "GetPerfStats", "ShowLoadingScreen", "addHomeTab", "CreateHomeTab",
    }

    local UI = ctx and ctx.UI
    if UI then
        for _, name in ipairs(SERVICE_METHODS) do
            if type(UI[name]) ~= "function" then
                local stub
                stub = function(self, ...)
                    ensureModule("service.lua")
                    if type(UI[name]) == "function" and UI[name] ~= stub then
                        return UI[name](self, ...)
                    end
                end
                UI[name] = stub
            end
        end
    end

    if mode == "full" then
        ensureModule("service.lua")
        ensureModule("virtual.lua")
        ensureModule("extra.lua")
    end

    return Venyx
end

return loadVenyx()
