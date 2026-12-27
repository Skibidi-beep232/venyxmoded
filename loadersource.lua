-- Venyx Modded — loadersource.lua (5-File Modular Loader)
-- Repo layout: core.lua, virtual.lua, extra.lua, service.lua, loadersource.lua
-- Usage:
--   local Venyx = loadstring(game:HttpGet(BASE_URL .. "loadersource.lua"))()()          -- Full (all 5 modules)
--   local Venyx = loadstring(game:HttpGet(BASE_URL .. "loadersource.lua"))()("light")   -- Core only (lightweight)

local BASE_URL = "https://raw.githubusercontent.com/Skibidi-beep232/venyxmoded/refs/heads/main/"
local CACHE_VERSION = "3.4.0"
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

    -- 1. Try fresh remote fetch with cache-buster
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

    -- 2. Fallback: versioned cache -> last good cache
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

    if mode ~= "light" and mode ~= "core" then
        local modules = { "service.lua", "virtual.lua", "extra.lua" }
        for _, fileName in ipairs(modules) do
            local installer = fetchModule(fileName)
            if type(installer) == "function" then
                installer(Venyx, ctx)
            end
        end
    end

    -- Wrap all add* and Add* methods registered across every loaded module
    if type(Venyx._applyGuards) == "function" then
        Venyx._applyGuards()
    end

    return Venyx
end

-- Return loader function so callers can do: loadVenyx() or loadVenyx("light")
-- When invoked via loadstring(...)() without arguments, callers typically expect Venyx directly;
-- uncomment the line below if you prefer instant full load with no extra () call:
return loadVenyx()
