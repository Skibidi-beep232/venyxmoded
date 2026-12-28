-- Venyx Modded (Single-File Merged Build)
-- Merged from latest: core.lua + service.lua + virtual.lua + extra.lua
-- Fixed: virtual dropdown popup UIScale math + diagnostic warnings.

--[[
    Venyx Modded UI Library 3.1.0 - FastBoot & Memory Edition

    -- [OPT-ARCHITECTURE] GUIDE FOR FUTURE AI / DEVELOPERS:
    --   Tags used throughout this file:
    --     [OPT:MEMORY]  -> Weak tables, O(1) connection hash sets, leak-free cleanup
    --     [OPT:CPU]     -> Cached TweenInfo, fast safeFire (no table.pack), no pcall in makeText
    --     [OPT:GC]      -> Zero-allocation Dropdown filtering, reusable venyxPop overlay (no Clone)
    --     [OPT:GPU]     -> Set Visible=false when collapsed, avoid unnecessary startup tweens
    --     [OPT:INPUT]   -> Lazy InputChanged/InputEnded bound ONLY during active drag (0 idle cost)
    --     [OPT:FIX]     -> Non-jumping Textbox focus anchor, Keybind cleanup, dead-code removal
    --     [OPT:AI-NOTE] -> Guardrails so future edits do NOT regress memory/FPS optimizations
    --
    --   [OPT:AI-NOTE] Rules to preserve when adding features:
    --     1. NEVER use table.remove linear scans on ui._connections; keep it as a hash set.
    --     2. NEVER store Instances strongly in _themeObjects; keep weak-key table (__mode = "k").
    --     3. NEVER bind UserInputService.InputChanged/InputEnded globally per control; bind lazily on drag (main window drag uses a single guarded listener).
    --     4. NEVER call Instance:Clone() + ClearAllChildren() inside click/hover animations.
    --     5. NEVER destroy & recreate Dropdown option Instances on every search keystroke.
    --     6. Keep self._main.Visible = false whenever collapsed so hidden UI stops GPU draw calls.
    --     7. Coalesce Section:Resize() and Page:Resize() via dirty flags (1 layout pass per frame).
    --     8. Keep hidden pages & collapsed UI asleep (defer Resize & theme work until shown).
    --     9. Use per-key weak-keyed _themeBuckets so setTheme() touches ONLY affected instances.
    --    10. Keep Dropdown lazy (>32 items) and reuse rows via _rebindOption on Refresh/Update.
    --    11. Keep lazy tabs (_lazyBuilder) + _pendingConfig + headless _state decoupled from Instances.
    --    12. Use TextMetrics memoization (cap 1024) and LRU AssetResolver deduplication (no blocking I/O).
    --    13. For Textbox & Keybind pills: AnchorPoint=(1,0.5) MUST pair with Position=(1,-10,0.5,0).
    --        Never use (1,-110,0.5,-8) (that was a legacy offset bug that shifts pills left & to top).

    PURPOSE:
      Paste this complete file into Pastefy (or host it as a raw .lua file).
      The file returns the Venyx API table and does NOT create a demo window.

    EXECUTOR USAGE:
      local Venyx = loadstring(game:HttpGet("YOUR_RAW_SOURCE_URL"))()
      local UI = Venyx.new("My Hub")

    API STYLE:
      local Page = UI:addPage("Main")
      local Section = Page:addSection("Controls")
      Section:addButton("Click", function() print("Clicked") end)

    This is an independently authored Venyx-inspired UI library. It does not
    download, include, or execute the original Venyx source code. It provides
    a familiar API style and a dark visual theme, but is not an official release.

    GUI parenting:
      - Explicit options.Parent is used when supplied.
      - Executor gethui()/get_hidden_gui() is preferred when available.
      - CoreGui is the next fallback outside Studio.
      - LocalPlayer.PlayerGui is the final fallback.

    IMPORTANT:
      Client-side UI libraries run locally. Executor-specific APIs are optional
      and are only used for GUI parenting and file persistence where available.
]]

local Venyx = {}
Venyx.__index = Venyx
Venyx.Version = "3.1.0"
Venyx.Name = "Venyx Modded"
Venyx.Build = "FastBoot-310-Virtualized"
Venyx.SourceBytes = 0

local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")
local TextService = game:GetService("TextService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local StatsService = game:GetService("Stats")

local UI = {}
UI.__index = UI
local Page = {}
Page.__index = Page
local Section = {}
Section.__index = Section

-- [DESIGN] Venyx Obsidian-Blue Default Palette:
-- Deep matte Venyx blacks with subtle cool undertone + refined modern blue accent (#3B82F6).
-- [DESIGN] Unified semantic status & neutral UI tokens (replaces scattered RGB literals).
local SEMANTIC = {
    Success = Color3.fromRGB(68, 214, 118),
    Warn = Color3.fromRGB(245, 176, 65),
    Danger = Color3.fromRGB(235, 87, 87),
    Info = Color3.fromRGB(88, 166, 255),
    Idle = Color3.fromRGB(145, 152, 165),
    Placeholder = Color3.fromRGB(136, 144, 158),
    RingIdle = Color3.fromRGB(96, 104, 118),
    BannerBlue = Color3.fromRGB(36, 74, 138),
    Hairline = Color3.fromRGB(255, 255, 255),
}

local function applyHairlineStroke(target, transparency, color)
    local stroke = Instance.new("UIStroke")
    stroke.Color = color or SEMANTIC.Hairline
    stroke.Thickness = 1
    stroke.Transparency = transparency ~= nil and transparency or 0.9
    stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
    stroke.Parent = target
    return stroke
end

local tween -- forward declaration so bindSubtleHover captures the local tween
local function bindSubtleHover(ui, target, handle)
    if not ui or not target or not handle or not handle._track then return end
    local prop = (target:IsA("ImageButton") or target:IsA("ImageLabel")) and "ImageColor3" or "BackgroundColor3"
    handle:_track(target.MouseEnter:Connect(function()
        if not handle._destroyed and target.Parent then
            tween(target, 0.12, { [prop] = ui.Theme.LightContrast }, nil, nil, ui)
        end
    end))
    handle:_track(target.MouseLeave:Connect(function()
        if not handle._destroyed and target.Parent then
            tween(target, 0.14, { [prop] = ui.Theme.DarkContrast }, nil, nil, ui)
        end
    end))
end

local DEFAULT_THEME = {
    Background = Color3.fromRGB(12, 14, 18),
    Glow = Color3.fromRGB(2, 4, 10),
    Accent = Color3.fromRGB(7, 8, 11),
    LightContrast = Color3.fromRGB(19, 23, 30),
    DarkContrast = Color3.fromRGB(9, 11, 15),
    TextColor = Color3.fromRGB(238, 243, 252),
    ModernAccent = Color3.fromRGB(59, 130, 246),
}

-- [OPT:UX] Built-in Venyx theme presets (applied via O(K) _themeBuckets).
local THEME_PRESETS = {
    default = DEFAULT_THEME,
    classic = {
        Background = Color3.fromRGB(24, 24, 24),
        Glow = Color3.fromRGB(0, 0, 0),
        Accent = Color3.fromRGB(10, 10, 10),
        LightContrast = Color3.fromRGB(20, 20, 20),
        DarkContrast = Color3.fromRGB(14, 14, 14),
        TextColor = Color3.fromRGB(255, 255, 255),
        ModernAccent = Color3.fromRGB(104, 166, 185),
    },
    cobalt = {
        Background = Color3.fromRGB(18, 22, 32),
        Glow = Color3.fromRGB(8, 16, 36),
        Accent = Color3.fromRGB(12, 16, 26),
        LightContrast = Color3.fromRGB(28, 34, 48),
        DarkContrast = Color3.fromRGB(15, 19, 28),
        TextColor = Color3.fromRGB(238, 244, 255),
        ModernAccent = Color3.fromRGB(88, 156, 255),
    },
    ember = {
        Background = Color3.fromRGB(28, 20, 18),
        Glow = Color3.fromRGB(36, 10, 6),
        Accent = Color3.fromRGB(18, 12, 10),
        LightContrast = Color3.fromRGB(40, 28, 24),
        DarkContrast = Color3.fromRGB(22, 15, 13),
        TextColor = Color3.fromRGB(255, 242, 235),
        ModernAccent = Color3.fromRGB(240, 118, 68),
    },
    amethyst = {
        Background = Color3.fromRGB(24, 18, 32),
        Glow = Color3.fromRGB(24, 8, 40),
        Accent = Color3.fromRGB(16, 11, 24),
        LightContrast = Color3.fromRGB(36, 26, 48),
        DarkContrast = Color3.fromRGB(20, 14, 28),
        TextColor = Color3.fromRGB(246, 238, 255),
        ModernAccent = Color3.fromRGB(178, 122, 255),
    },
    frost = {
        Background = Color3.fromRGB(20, 28, 32),
        Glow = Color3.fromRGB(10, 28, 34),
        Accent = Color3.fromRGB(13, 19, 23),
        LightContrast = Color3.fromRGB(30, 42, 48),
        DarkContrast = Color3.fromRGB(16, 22, 26),
        TextColor = Color3.fromRGB(236, 250, 255),
        ModernAccent = Color3.fromRGB(102, 214, 232),
    },
    rose = {
        Background = Color3.fromRGB(30, 19, 24),
        Glow = Color3.fromRGB(38, 8, 20),
        Accent = Color3.fromRGB(20, 11, 16),
        LightContrast = Color3.fromRGB(42, 27, 34),
        DarkContrast = Color3.fromRGB(24, 14, 19),
        TextColor = Color3.fromRGB(255, 238, 245),
        ModernAccent = Color3.fromRGB(240, 110, 158),
    },
}

-- [OPT:UX][OPT:FASTBOOT] Extensible icon registry with optional Lucide Icons (spritesheet ImageRect) support.
local LUCIDE_PROVIDER = nil
local LUCIDE_DEFAULT_SIZE = 48
local NAMED_ICONS = { home = nil, settings = nil, combat = nil, info = nil }

local function setLucideProvider(moduleOrFn, defaultSize)
    if type(moduleOrFn) == "table" and type(moduleOrFn.GetAsset) == "function" then
        LUCIDE_PROVIDER = moduleOrFn
    elseif type(moduleOrFn) == "function" then
        LUCIDE_PROVIDER = { GetAsset = moduleOrFn }
    else
        LUCIDE_PROVIDER = nil
    end
    if tonumber(defaultSize) then LUCIDE_DEFAULT_SIZE = tonumber(defaultSize) end
    return LUCIDE_PROVIDER ~= nil
end

local function loadLucideFromUrl(url, defaultSize)
    if type(url) ~= "string" or url == "" then return false, "Invalid Lucide URL" end
    local okHttp, body = pcall(function() return game:HttpGet(url) end)
    if not okHttp or type(body) ~= "string" or #body == 0 then
        return false, "Failed to download Lucide module"
    end
    local fn, compileErr = loadstring(body)
    if type(fn) ~= "function" then return false, "Lucide compile error: " .. tostring(compileErr) end
    local okRun, mod = pcall(fn)
    if not okRun then return false, "Lucide runtime error: " .. tostring(mod) end
    local okSet = setLucideProvider(mod, defaultSize)
    return okSet, okSet and mod or "Lucide module missing GetAsset()"
end

local function registerNamedIcon(name, assetOrSpec)
    if type(name) == "string" and name ~= "" and assetOrSpec ~= nil then
        NAMED_ICONS[name:lower()] = assetOrSpec
    end
end

local function resolveNamedIcon(value)
    if type(value) == "string" then
        local found = NAMED_ICONS[value:lower()]
        if found ~= nil then return found end
    end
    return value
end

local CLASSIC_ASSETS = {
    Main = "rbxassetid://4641149554",
    Glow = "rbxassetid://5028857084",
    Pages = "rbxassetid://5012534273",
    TopBar = "rbxassetid://4595286933",
    Module = "rbxassetid://5028857472",
    SliderCircle = "rbxassetid://4608020054",
}
local CLASSIC_SLICE = Rect.new(2, 2, 298, 298)
local CLASSIC_PANEL_SLICE = Rect.new(4, 4, 296, 296)

local VALID_THEME_KEYS = {
    Background = true,
    Glow = true,
    Accent = true,
    LightContrast = true,
    DarkContrast = true,
    TextColor = true,
    ModernAccent = true,
}

-- [OPT:CPU][OPT:SCALE] Rate-limited callback runner without table.pack allocation.
-- Prevents console/CPU lockups if a user callback throws repeatedly during drags.
local _lastWarnTime = 0
local _suppressedWarns = 0
local function safeFire(callback, ...)
    if type(callback) ~= "function" then return end
    local ok, err = pcall(callback, ...)
    if not ok then
        local now = os.clock()
        if now - _lastWarnTime >= 0.5 then
            local suffix = _suppressedWarns > 0 and (" (+" .. tostring(_suppressedWarns) .. " suppressed)") or ""
            warn("[Venyx Modded] Callback error: " .. tostring(err) .. suffix)
            _lastWarnTime = now
            _suppressedWarns = 0
        else
            _suppressedWarns += 1
        end
    end
end

-- [OPT:MEMORY][OPT:CPU] O(N) compaction helpers (avoids repeated table.remove shifts).
local function disconnectMany(list)
    if type(list) ~= "table" then return end
    for i = 1, #list do
        local conn = list[i]
        list[i] = nil
        if conn and type(conn.Disconnect) == "function" then pcall(conn.Disconnect, conn) end
    end
end

local function destroySubtrees(list)
    if type(list) ~= "table" then return end
    for i = 1, #list do
        local obj = list[i]
        list[i] = nil
        if obj and typeof(obj) == "Instance" and obj.Parent then pcall(obj.Destroy, obj) end
    end
end

-- [OPT:GC][OPT:SCALE] Generic bounded ObjectPool for reusable UI rows/elements.
local function createObjectPool(factory, resetFn, maxSize)
    local pool = {}
    local cap = tonumber(maxSize) or 64
    return {
        acquire = function(...)
            local obj = table.remove(pool)
            if obj then
                if resetFn then resetFn(obj, ...) end
                return obj
            end
            return factory(...)
        end,
        release = function(obj)
            if obj == nil then return end
            if #pool < cap then
                pool[#pool + 1] = obj
            elseif typeof(obj) == "Instance" then
                pcall(obj.Destroy, obj)
            end
        end,
        clear = function()
            for i = #pool, 1, -1 do
                local obj = pool[i]
                pool[i] = nil
                if typeof(obj) == "Instance" then pcall(obj.Destroy, obj) end
            end
        end,
        size = function() return #pool end,
    }
end

-- [OPT:CPU][OPT:SCALE] TextMetrics memoization cache (bounded at 1024 entries).
local TEXT_METRICS_CAP = 1024
local TEXT_METRICS_CACHE = {}
local TEXT_METRICS_ORDER = {}
local TEXT_METRICS_HEAD = 1

local function measureTextBounds(text, fontSize, fontEnum, maxWidth)
    local s = tostring(text or "")
    local sz = tonumber(fontSize) or 12
    local fn = fontEnum or Enum.Font.Gotham
    local mw = tonumber(maxWidth) or 10000
    local key = tostring(fn.Name) .. "|" .. tostring(sz) .. "|" .. tostring(mw) .. "|" .. s
    local cached = TEXT_METRICS_CACHE[key]
    if cached then return cached end
    local ok, size = pcall(function()
        return TextService:GetTextSize(s, sz, fn, Vector2.new(mw, 10000))
    end)
    local result = ok and size or Vector2.new(#s * sz * 0.55, sz + 2)
    TEXT_METRICS_CACHE[key] = result
    TEXT_METRICS_ORDER[#TEXT_METRICS_ORDER + 1] = key
    if #TEXT_METRICS_ORDER - TEXT_METRICS_HEAD + 1 > TEXT_METRICS_CAP then
        local oldest = TEXT_METRICS_ORDER[TEXT_METRICS_HEAD]
        TEXT_METRICS_ORDER[TEXT_METRICS_HEAD] = nil
        TEXT_METRICS_HEAD += 1
        if oldest then TEXT_METRICS_CACHE[oldest] = nil end
        if TEXT_METRICS_HEAD > 256 then
            local nextOrder = {}
            for i = TEXT_METRICS_HEAD, #TEXT_METRICS_ORDER do
                nextOrder[#nextOrder + 1] = TEXT_METRICS_ORDER[i]
            end
            TEXT_METRICS_ORDER = nextOrder
            TEXT_METRICS_HEAD = 1
        end
    end
    return result
end

-- [OPT:IO][OPT:MEMORY] Cache-first AssetResolver with deduplicated HTTP requests,
-- bounded LRU cache (16 entries), weak pending icon map, and optional getcustomasset disk cache.
local ASSET_LRU_MAX = 16
local ASSET_CONTENT_CACHE = {}
local ASSET_LRU_ORDER = {}
local ASSET_PENDING_REQUESTS = {}
local ASSET_PENDING_ICONS = setmetatable({}, { __mode = "k" })
local ASSET_CACHE_FOLDER = "VenyxAssets"
local ASSET_CACHE_HITS = 0
local ASSET_CACHE_MISSES = 0
local INSTANCE_UI_MAP = setmetatable({}, { __mode = "k" }) -- [OPT:FASTBOOT] Weak Instance -> UI owner map

local function touchAssetLru(key)
    for i = #ASSET_LRU_ORDER, 1, -1 do
        if ASSET_LRU_ORDER[i] == key then
            table.remove(ASSET_LRU_ORDER, i)
            break
        end
    end
    ASSET_LRU_ORDER[#ASSET_LRU_ORDER + 1] = key
    while #ASSET_LRU_ORDER > ASSET_LRU_MAX do
        local evict = table.remove(ASSET_LRU_ORDER, 1)
        if evict then ASSET_CONTENT_CACHE[evict] = nil end
    end
end

local function ensureAssetFolder()
    if type(isfolder) == "function" and type(makefolder) == "function" then
        local ok, exists = pcall(isfolder, ASSET_CACHE_FOLDER)
        if ok and not exists then pcall(makefolder, ASSET_CACHE_FOLDER) end
    end
end

local function resolveAssetAsync(cacheKey, urlOrId, targetInstance, propertyName, onSettled)
    if targetInstance and propertyName then ASSET_PENDING_ICONS[targetInstance] = cacheKey end
    local cached = ASSET_CONTENT_CACHE[cacheKey]
    if cached then
        ASSET_CACHE_HITS += 1
        touchAssetLru(cacheKey)
        if targetInstance and targetInstance.Parent and ASSET_PENDING_ICONS[targetInstance] == cacheKey then
            pcall(function() targetInstance[propertyName] = cached end)
            ASSET_PENDING_ICONS[targetInstance] = nil
        end
        if type(onSettled) == "function" then onSettled(cached, nil) end
        return cached
    end
    if type(urlOrId) ~= "string" then
        if type(onSettled) == "function" then onSettled(nil, "invalid_url") end
        return nil
    end
    if urlOrId:match("^rbxassetid://") or urlOrId:match("^rbxthumb://") then
        ASSET_CACHE_HITS += 1
        ASSET_CONTENT_CACHE[cacheKey] = urlOrId
        touchAssetLru(cacheKey)
        if targetInstance and targetInstance.Parent and ASSET_PENDING_ICONS[targetInstance] == cacheKey then
            pcall(function() targetInstance[propertyName] = urlOrId end)
            ASSET_PENDING_ICONS[targetInstance] = nil
        end
        if type(onSettled) == "function" then onSettled(urlOrId, nil) end
        return urlOrId
    end
    -- Executor local disk cache via getcustomasset
    local customAsset = getcustomasset or getsynasset
    local diskPath = ASSET_CACHE_FOLDER .. "/" .. tostring(cacheKey):gsub("[^%w_%-%.]", "_")
    if type(customAsset) == "function" and type(isfile) == "function" then
        local okExists, exists = pcall(isfile, diskPath)
        if okExists and exists then
            local okAsset, assetUri = pcall(customAsset, diskPath)
            if okAsset and assetUri then
                ASSET_CACHE_HITS += 1
                ASSET_CONTENT_CACHE[cacheKey] = assetUri
                touchAssetLru(cacheKey)
                if targetInstance and targetInstance.Parent and ASSET_PENDING_ICONS[targetInstance] == cacheKey then
                    pcall(function() targetInstance[propertyName] = assetUri end)
                    ASSET_PENDING_ICONS[targetInstance] = nil
                end
                if type(onSettled) == "function" then onSettled(assetUri, nil) end
                return assetUri
            end
        end
    end
    -- Deduplicate concurrent HTTP downloads via pending waiter list
    if ASSET_PENDING_REQUESTS[cacheKey] then
        ASSET_CACHE_HITS += 1
        local waiters = ASSET_PENDING_REQUESTS[cacheKey]
        waiters[#waiters + 1] = {
            inst = targetInstance,
            prop = propertyName,
            cb = onSettled,
        }
        return nil
    end
    ASSET_CACHE_MISSES += 1
    ASSET_PENDING_REQUESTS[cacheKey] = {}
    task.spawn(function()
        local resolved = nil
        local err = nil
        local okHttp, body = pcall(function() return game:HttpGet(urlOrId) end)
        if okHttp and type(body) == "string" and #body > 0 then
            if type(customAsset) == "function" and type(writefile) == "function" then
                ensureAssetFolder()
                if pcall(writefile, diskPath, body) then
                    local okAsset, uri = pcall(customAsset, diskPath)
                    if okAsset and uri then
                        resolved = uri
                    else
                        err = "customasset_failed"
                    end
                else
                    err = "writefile_failed"
                end
            else
                err = "no_customasset_api"
            end
        else
            err = "http_failed"
        end
        local waiters = ASSET_PENDING_REQUESTS[cacheKey]
        ASSET_PENDING_REQUESTS[cacheKey] = nil
        if resolved then
            ASSET_CONTENT_CACHE[cacheKey] = resolved
            touchAssetLru(cacheKey)
            if targetInstance and targetInstance.Parent and ASSET_PENDING_ICONS[targetInstance] == cacheKey then
                pcall(function() targetInstance[propertyName] = resolved end)
                ASSET_PENDING_ICONS[targetInstance] = nil
            end
        end
        if type(onSettled) == "function" then onSettled(resolved, err) end
        if waiters then
            for i = 1, #waiters do
                local w = waiters[i]
                if resolved and w.inst and w.inst.Parent and ASSET_PENDING_ICONS[w.inst] == cacheKey then
                    pcall(function() w.inst[w.prop] = resolved end)
                    ASSET_PENDING_ICONS[w.inst] = nil
                end
                if type(w.cb) == "function" then w.cb(resolved, err) end
            end
        end
    end)
    return nil
end

-- [OPT:IO][OPT:SCALE] Lazy-load external helper modules with timeout & memory cache.
local LAZY_MODULE_CACHE = {}
local function loadModuleLazy(url, timeoutSeconds)
    if type(url) ~= "string" or url == "" then return nil, "Invalid URL" end
    if LAZY_MODULE_CACHE[url] ~= nil then return LAZY_MODULE_CACHE[url] end
    local limit = tonumber(timeoutSeconds) or 5
    local done, okRes, val = false, false, nil
    task.spawn(function()
        local ok, result = pcall(function()
            local srcText = game:HttpGet(url)
            local chunk, compileErr = loadstring(srcText)
            if not chunk then error(compileErr) end
            return chunk()
        end)
        okRes, val = ok, result
        done = true
    end)
    local start = os.clock()
    while not done and (os.clock() - start) < limit do
        task.wait()
    end
    if not done then return nil, "Timeout" end
    if not okRes then return nil, tostring(val) end
    LAZY_MODULE_CACHE[url] = val
    return val
end

-- [OPT:AI-NOTE] Public exports MUST stay BELOW the local declarations above,
-- otherwise Luau evaluates them as nil globals at load time.
Venyx.measureText = measureTextBounds
Venyx.createPool = createObjectPool
Venyx.loadModule = loadModuleLazy
Venyx.Themes = THEME_PRESETS
Venyx.registerIcon = registerNamedIcon
Venyx.resolveIcon = resolveNamedIcon
Venyx.setLucide = setLucideProvider
Venyx.loadLucide = loadLucideFromUrl

local function safeCall(callback, ...)
    if type(callback) ~= "function" then return true end
    local result = table.pack(pcall(callback, ...))
    if not result[1] then
        warn("[Venyx Modded] Callback error: " .. tostring(result[2]))
        return false, result[2]
    end
    return true, table.unpack(result, 2, result.n)
end

local function create(className, parent, properties)
    local object = Instance.new(className)
    for property, value in pairs(properties or {}) do
        object[property] = value
    end
    if parent then object.Parent = parent end
    return object
end

-- Resolve a GUI parent without requiring Roblox Studio/ModuleScript setup.
-- gethui/get_hidden_gui are optional executor APIs; every access is protected.
local function collectGuiParents(explicitParent)
    local parents = {}
    local seen = {}

    local function add(parent)
        if typeof(parent) == "Instance" and not seen[parent] then
            seen[parent] = true
            table.insert(parents, parent)
        end
    end

    add(explicitParent)

    local okHidden, hiddenParent = pcall(function()
        if type(gethui) == "function" then return gethui() end
        if type(get_hidden_gui) == "function" then return get_hidden_gui() end
        return nil
    end)
    if okHidden then add(hiddenParent) end

    local okCore, coreGui = pcall(function()
        return game:GetService("CoreGui")
    end)
    local player = Players.LocalPlayer
    local playerGui
    if player then
        pcall(function()
            playerGui = player:WaitForChild("PlayerGui", 5)
        end)
    end

    if RunService:IsStudio() then
        add(playerGui)
        if okCore then add(coreGui) end
    else
        if okCore then add(coreGui) end
        add(playerGui)
    end

    return parents
end

local function createScreenGui(parentOverride, properties)
    local gui = Instance.new("ScreenGui")
    for property, value in pairs(properties or {}) do
        local ok, err = pcall(function()
            gui[property] = value
        end)
        if not ok then
            gui:Destroy()
            error("Could not set ScreenGui property " .. tostring(property) .. ": " .. tostring(err))
        end
    end

    local failures = {}
    for _, parent in ipairs(collectGuiParents(parentOverride)) do
        local ok, err = pcall(function()
            gui.Parent = parent
        end)
        if ok then return gui end
        table.insert(failures, tostring(err))
    end

    gui:Destroy()
    error("Venyx could not parent its ScreenGui. Tried gethui/CoreGui/PlayerGui. " .. table.concat(failures, " | "))
end

-- [OPT:CPU] Cache TweenInfo objects to avoid allocating a new struct on every hover/click/drag.
local TWEEN_INFO_CACHE = {}
local function getTweenInfo(duration, style, direction)
    local d = duration or 0.18
    local s = style or Enum.EasingStyle.Quad
    local dir = direction or Enum.EasingDirection.Out
    local key = tostring(d) .. "|" .. s.Name .. "|" .. dir.Name
    local info = TWEEN_INFO_CACHE[key]
    if not info then
        info = TweenInfo.new(d, s, dir)
        TWEEN_INFO_CACHE[key] = info
    end
    return info
end

-- [OPT:FASTBOOT][OPT:MEMORY][OPT:GPU] Per-UI tween tracking & reduced-motion (no shared globals!).
local function registerTweenOwner(object, ui)
    if object and ui then INSTANCE_UI_MAP[object] = ui end
end

local function resolveTweenOwner(object, explicitUi)
    if explicitUi then return explicitUi end
    local cur = object
    local hops = 0
    while cur and hops < 8 do
        local owner = INSTANCE_UI_MAP[cur]
        if owner then return owner end
        cur = cur.Parent
        hops += 1
    end
    return nil
end

tween = function(object, duration, properties, style, direction, explicitUi)
    if not object or not object.Parent then return nil end
    local owner = resolveTweenOwner(object, explicitUi)
    local reduced = owner and owner._reducedMotion == true or false
    local perfMode = owner and owner._performanceMode or "Normal"
    local effDuration = duration
    if perfMode == "Performance" and effDuration and effDuration > 0 then effDuration = effDuration * 0.5 end
    if reduced or (effDuration and effDuration <= 0) then
        for property, value in pairs(properties) do
            pcall(function()
                object[property] = value
            end)
        end
        return nil
    end
    local okCreate, animation = pcall(function()
        return TweenService:Create(object, getTweenInfo(effDuration, style, direction), properties)
    end)
    if not okCreate or not animation then
        local now = os.clock()
        if now - _lastWarnTime >= 0.5 then
            warn("[Venyx] Tween skipped on " .. tostring(object.Name) .. ": " .. tostring(animation))
            _lastWarnTime = now
        end
        return nil
    end
    if owner and owner._tweens then owner._tweens[animation] = true end
    pcall(function() animation:Play() end)
    return animation
end

-- Venyx-style sliced module surface used by the original Button and Toggle.
-- The visual behavior is implemented independently while retaining the
-- original library's image-slice dimensions, colors and interaction timing.
local VENYX_MODULE_IMAGE = "rbxassetid://5028857472"
local VENYX_MODULE_SLICE = Rect.new(2, 2, 298, 298)

local function createVenyxModule(parent, name, height, imageColor)
    return create("ImageButton", parent, {
        Name = name,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, height or 30),
        ZIndex = 2,
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = imageColor,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
    })
end

-- The original Venyx button uses a centered, expanding image copy as its
-- click response. Keep the same 10px shrink and 0.2s expansion timing.
-- [OPT:GC] Reusable pop overlay instead of Instance:Clone() + ClearAllChildren() + Destroy()
-- Eliminates GC spikes and layout churn on every button click.
local function venyxPop(object, shrink)
    if not object or not object.Parent then return end

    local offset = shrink or 10
    local pop = object:FindFirstChild("VenyxPop")
    if not pop then
        pop = create("ImageLabel", object, {
            Name = "VenyxPop",
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Image = object.Image,
            ImageColor3 = object.ImageColor3,
            ScaleType = object.ScaleType,
            SliceCenter = object.SliceCenter,
            ZIndex = object.ZIndex,
            Visible = false,
        })
    else
        pop.ImageColor3 = object.ImageColor3
    end

    local targetSize = object.Size
    pop.Size = UDim2.new(targetSize.X.Scale, targetSize.X.Offset - offset, targetSize.Y.Scale, targetSize.Y.Offset - offset)
    pop.Visible = true
    object.ImageTransparency = 1
    tween(pop, 0.2, { Size = targetSize })

    task.delay(0.2, function()
        if object and object.Parent then object.ImageTransparency = 0 end
        if pop and pop.Parent then pop.Visible = false end
    end)
end

local function normalizeTitle(value, fallback)
    if type(value) == "table" then return tostring(value.title or fallback or "Untitled"), value end
    return tostring(value or fallback or "Untitled"), {}
end

local function trimNumber(value)
    return tonumber(string.format("%.6f", value)) or value
end

-- Format slider values with a Luau-compatible format string.
-- Luau's string.format does not support C's dynamic precision token (%.*f).
local function formatSliderValue(value, precision)
    local number = tonumber(value) or 0
    local digits = math.floor(math.clamp(tonumber(precision) or 0, 0, 6))
    local formatString = "%" .. "." .. tostring(digits) .. "f"
    local ok, formatted = pcall(string.format, formatString, number)
    if ok then return formatted end
    return tostring(number)
end

-- Roblox ImageLabel/ImageButton assets must resolve to Roblox content IDs.
-- Numbers and numeric strings are accepted; arbitrary web URLs are not.
local function normalizeImageAsset(value)
    if type(value) == "number" then
        if value > 0 then return "rbxassetid://" .. tostring(math.floor(value)) end
        return nil
    end
    if type(value) ~= "string" then return nil end
    value = value:match("^%s*(.-)%s*$") or ""
    if value == "" then return nil end
    if value:match("^rbxassetid://") or value:match("^rbxthumb://") or value:match("^rbxasset://") then
        return value
    end
    if value:match("^%d+$") then return "rbxassetid://" .. value end
    return nil
end

-- [OPT:UX] Resolve any icon input into { Image, ImageRectOffset?, ImageRectSize? }:
--   - "rbxassetid://..." / numeric ID
--   - Named icon in NAMED_ICONS (registered via Venyx.registerIcon)
--   - "lucide:<name>" (via Venyx.setLucide / Venyx.loadLucide)
--   - Spritesheet table { Image/Url, ImageRectOffset, ImageRectSize }
local function resolveIconAsset(value, sizeOverride)
    if value == nil then return nil end
    if type(value) == "string" then
        local resolved = resolveNamedIcon(value)
        if resolved ~= value then return resolveIconAsset(resolved, sizeOverride) end
        local lucideName = value:match("^lucide:([%w_%-]+)$")
        if lucideName and LUCIDE_PROVIDER then
            local ok, asset = pcall(LUCIDE_PROVIDER.GetAsset, LUCIDE_PROVIDER, lucideName, sizeOverride or LUCIDE_DEFAULT_SIZE)
            if ok and type(asset) == "table" then
                local img = normalizeImageAsset(asset.Url or asset.Image or asset.Id)
                if img then
                    return {
                        Image = img,
                        ImageRectOffset = asset.ImageRectOffset,
                        ImageRectSize = asset.ImageRectSize,
                    }
                end
            end
        end
        local direct = normalizeImageAsset(value)
        if direct then return { Image = direct } end
        return nil
    elseif type(value) == "number" then
        local direct = normalizeImageAsset(value)
        return direct and { Image = direct } or nil
    elseif type(value) == "table" then
        local img = normalizeImageAsset(value.Image or value.Url or value.Id or value.image or value.url)
        if img then
            return {
                Image = img,
                ImageRectOffset = value.ImageRectOffset or value.offset,
                ImageRectSize = value.ImageRectSize or value.rectSize or value.size,
            }
        end
    end
    return nil
end

local function applyIconProps(imageLabel, spec)
    if not imageLabel or not spec then return end
    imageLabel.Image = spec.Image or ""
    if typeof(spec.ImageRectOffset) == "Vector2" then
        imageLabel.ImageRectOffset = spec.ImageRectOffset
    else
        imageLabel.ImageRectOffset = Vector2.zero
    end
    if typeof(spec.ImageRectSize) == "Vector2" then
        imageLabel.ImageRectSize = spec.ImageRectSize
    else
        imageLabel.ImageRectSize = Vector2.zero
    end
end

Venyx.getIcon = resolveIconAsset

-- [OPT:CPU] Removed per-label pcall closure allocation in makeText().
local function makeText(parent, text, size, color, font, alignment)
    local zIndex = (parent and parent:IsA("GuiObject")) and (parent.ZIndex + 1) or 2
    return create("TextLabel", parent, {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Font = font or Enum.Font.Gotham,
        Text = tostring(text or ""),
        TextColor3 = color or Color3.fromRGB(255, 255, 255),
        TextSize = size or 12,
        TextXAlignment = alignment or Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = zIndex,
    })
end

local function makeHandle(section, title, root, valueType, explicitFlag)
    local ui = section.page.library
    ui._controlIndex = ui._controlIndex + 1
    local clean = tostring(title or "Control"):gsub("[^%w_%-]", "_")
    local hasExplicit = type(explicitFlag) == "string" and explicitFlag ~= ""
    local key
    if hasExplicit then
        key = explicitFlag
    else
        local pName = tostring(section.page and section.page.title or "Page"):gsub("[^%w_%-]", "_")
        local sName = tostring(section.title or "Section"):gsub("[^%w_%-]", "_")
        section._keyCounts = section._keyCounts or {}
        local base = pName .. "::" .. sName .. "::" .. clean
        local n = (section._keyCounts[base] or 0) + 1
        section._keyCounts[base] = n
        key = n == 1 and base or (base .. "_" .. tostring(n))
    end
    local handle = {
        Instance = root,
        Options = {},
        ConfigKey = key,
        _section = section,
        _type = valueType or "Value",
        _connections = {}, -- [OPT:MEMORY] Hash set { [RBXScriptConnection] = true }
        _destroyed = false,
    }
    ui._controls[key] = handle
    handle.Options.title = tostring(title or "Control")
    handle._pinned = false
    handle._baseLayoutOrder = #section._handles + 1
    if root and root:IsA("GuiObject") then root.LayoutOrder = handle._baseLayoutOrder end
    table.insert(section._handles, handle)

    function handle:IsPinned()
        return self._pinned == true
    end

    function handle:SetPinned(pinned)
        local nextPin = pinned == true
        if self._pinned == nextPin then return self end
        self._pinned = nextPin
        if root and root:IsA("GuiObject") then
            if nextPin then
                ui._pinOrderCounter = (ui._pinOrderCounter or 0) + 1
                root.LayoutOrder = -1000 + ui._pinOrderCounter
                local marker = root:FindFirstChild("VenyxPinMarker")
                if not marker then
                    marker = create("Frame", root, {
                        Name = "VenyxPinMarker",
                        BackgroundColor3 = ui.Theme.ModernAccent,
                        BorderSizePixel = 0,
                        Position = UDim2.new(0, 1, 0, 4),
                        Size = UDim2.new(0, 2, 1, -8),
                        ZIndex = (root.ZIndex or 2) + 4,
                    })
                    create("UICorner", marker, { CornerRadius = UDim.new(1, 0) })
                    ui:_bindTheme(marker, "BackgroundColor3", "ModernAccent")
                end
                marker.Visible = true
            else
                root.LayoutOrder = self._baseLayoutOrder or 1
                local marker = root:FindFirstChild("VenyxPinMarker")
                if marker then marker.Visible = false end
            end
        end
        if self._section and self._section.Resize then self._section:Resize() end
        return self
    end

    function handle:TogglePin()
        return self:SetPinned(not self._pinned)
    end

    function handle:Pin()
        return self:SetPinned(true)
    end

    function handle:Unpin()
        return self:SetPinned(false)
    end

    -- [OPT:MEMORY] O(1) hash-set tracking eliminates O(N^2) reverse linear scan on disconnect.
    function handle:_track(connection)
        if connection then
            self._connections[connection] = true
            ui._connections[connection] = true
        end
        return connection
    end

    function handle:_disconnect()
        for connection in pairs(self._connections) do
            pcall(function()
                connection:Disconnect()
            end)
            ui._connections[connection] = nil
        end
        table.clear(self._connections)
    end

    function handle:OnChange(fn)
        if type(fn) ~= "function" then return self end
        local prev = self._callback
        if type(prev) == "function" then
            self._callback = function(...)
                prev(...)
                return fn(...)
            end
        else
            self._callback = fn
        end
        return self
    end

    function handle:AddCleanup(item)
        if item == nil then return self end
        if self._destroyed then
            if type(item) == "function" then
                pcall(item)
            elseif typeof(item) == "RBXScriptConnection" then
                pcall(function() item:Disconnect() end)
            elseif typeof(item) == "Instance" then
                pcall(function() if item.Parent then item:Destroy() end end)
            elseif type(item) == "table" then
                if type(item.Disconnect) == "function" then pcall(item.Disconnect, item)
                elseif type(item.Destroy) == "function" then pcall(item.Destroy, item)
                elseif type(item.Cancel) == "function" then pcall(item.Cancel, item) end
            end
            return self
        end
        self._cleanups = self._cleanups or {}
        self._cleanups[#self._cleanups + 1] = item
        return self
    end

    function handle:Destroy()
        if self._destroyed then return end
        self._destroyed = true
        if self._cleanups then
            for i = #self._cleanups, 1, -1 do
                local item = self._cleanups[i]
                self._cleanups[i] = nil
                if type(item) == "function" then
                    pcall(item)
                elseif typeof(item) == "RBXScriptConnection" then
                    pcall(function() item:Disconnect() end)
                elseif typeof(item) == "Instance" then
                    pcall(function() if item.Parent then item:Destroy() end end)
                elseif type(item) == "table" then
                    if type(item.Disconnect) == "function" then pcall(item.Disconnect, item)
                    elseif type(item.Destroy) == "function" then pcall(item.Destroy, item)
                    elseif type(item.Cancel) == "function" then pcall(item.Cancel, item) end
                end
            end
        end
        if self._gearClose then
            if ui._activeGearClose == self._gearClose then ui._activeGearClose = nil end
            pcall(self._gearClose)
            self._gearClose = nil
        end
        if self._gearSection and self._gearSection._handles then
            for i = #self._gearSection._handles, 1, -1 do
                local subH = self._gearSection._handles[i]
                if subH and subH.Destroy then pcall(subH.Destroy, subH) end
            end
            self._gearSection._destroyed = true
            self._gearSection = nil
        end
        if self._gearDrawer then
            if ui._overlays then ui._overlays[self._gearDrawer] = nil end
            if self._gearDrawer.Parent then self._gearDrawer:Destroy() end
            self._gearDrawer = nil
        end
        self:_disconnect()
        if ui._controls[self.ConfigKey] == self then ui._controls[self.ConfigKey] = nil end
        for index = #self._section._handles, 1, -1 do
            if self._section._handles[index] == self then
                table.remove(self._section._handles, index)
                break
            end
        end
        for index = #self._section.modules, 1, -1 do
            if self._section.modules[index] == self.Instance then
                table.remove(self._section.modules, index)
                break
            end
        end
        if self.Instance and self.Instance.Parent then self.Instance:Destroy() end
        task.defer(function() if self._section and not self._section._destroyed then self._section:Resize() end end)
    end

    -- [OPT:UX] Element reordering within its parent section (updates LayoutOrder in O(N) only when called).
    local function syncSectionOrder()
        local list = section and section._handles
        if not list then return end
        for idx = 1, #list do
            local h = list[idx]
            if h and h.Instance then h.Instance.LayoutOrder = idx end
        end
    end

    function handle:MoveTo(targetIndex)
        local list = section and section._handles
        if not list or #list <= 1 then return self end
        local curIdx = nil
        for i = 1, #list do
            if list[i] == self then curIdx = i; break end
        end
        if not curIdx then return self end
        local clamped = math.max(1, math.min(#list, math.floor(tonumber(targetIndex) or curIdx)))
        if clamped ~= curIdx then
            table.remove(list, curIdx)
            table.insert(list, clamped, self)
            syncSectionOrder()
        end
        return self
    end

    function handle:MoveToTop() return self:MoveTo(1) end
    function handle:MoveToBottom()
        local list = section and section._handles
        return self:MoveTo(list and #list or 1)
    end
    function handle:MoveUp()
        local list = section and section._handles
        if not list then return self end
        for i = 1, #list do
            if list[i] == self then return self:MoveTo(i - 1) end
        end
        return self
    end
    function handle:MoveDown()
        local list = section and section._handles
        if not list then return self end
        for i = 1, #list do
            if list[i] == self then return self:MoveTo(i + 1) end
        end
        return self
    end

    -- [OPT:UX][OPT:SCALE] Expandable inline Gear sub-settings attached to ANY control row
    -- (e.g., toggle:AddGear(function(sub) sub:addToggle(...); sub:addDropdown(...) end)).
    -- Lazy-built on first click so unused controls pay ZERO Instance/RAM cost.
    local function getAccessoryRightOffset(target, slotKind)
        local base = (target._type == "Boolean") and -58 or -118
        if target._type == "Button" then base = -10 end
        if slotKind == "info" and target._gearBtn then
            return base - 22
        elseif slotKind == "gear" and target._infoBtn then
            return base - 22
        end
        return base
    end

    -- [OPT:UX] Floating Gear Popover (overlaps adjacent UI cleanly with smooth fade+slide).
    function handle:AddGear(builderFn)
        if type(builderFn) ~= "function" or not self.Instance then return self end
        if self._gearBtn then return self end

        local rightPad = getAccessoryRightOffset(self, "gear")
        local gearBtn = create("ImageButton", self.Instance, {
            Name = "ExpandGear",
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, rightPad, 0.5, 0),
            Size = UDim2.new(0, 18, 0, 18),
            BackgroundColor3 = ui.Theme.LightContrast,
            BackgroundTransparency = 0.45,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Image = "",
            ZIndex = 6,
        })
        create("UICorner", gearBtn, { CornerRadius = UDim.new(0, 4) })
        ui:_bindTheme(gearBtn, "BackgroundColor3", "LightContrast")
        local gIcon = create("ImageLabel", gearBtn, {
            Name = "Icon",
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            Size = UDim2.new(0, 11, 0, 11),
            BackgroundTransparency = 1,
            Image = resolveNamedIcon("settings"),
            ImageColor3 = ui.Theme.TextColor,
            ScaleType = Enum.ScaleType.Fit,
            ZIndex = 7,
        })
        ui:_bindTheme(gIcon, "ImageColor3", "TextColor")

        local subOpen = false
        local popover = nil
        local subBuilt = false
        local outsideConn = nil
        local animToken = 0
        self._gearBtn = gearBtn

        local function closePopover()
            if not subOpen then return end
            subOpen = false
            animToken += 1
            local tok = animToken
            if outsideConn then
                ui:_disconnectTracked(outsideConn)
                outsideConn = nil
            end
            tween(gIcon, 0.2, { Rotation = 0, ImageColor3 = ui.Theme.TextColor }, nil, nil, ui)
            if popover and popover.Parent then
                tween(popover, 0.16, { BackgroundTransparency = 1 }, nil, nil, ui)
                task.delay(0.17, function()
                    if tok == animToken and not subOpen and popover and popover.Parent then
                        popover.Visible = false
                    end
                end)
            end
        end
        self._gearClose = closePopover

        local function positionPopover()
            if not popover or not popover.Parent or not gearBtn.Parent then return end
            local absPos = gearBtn.AbsolutePosition
            local absSize = gearBtn.AbsoluteSize
            local cam = Workspace.CurrentCamera
            local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
            local popW = 216
            local popH = math.max(40, popover.AbsoluteSize.Y)
            local targetX = absPos.X + absSize.X + 8
            if targetX + popW > vp.X - 10 then targetX = math.max(10, absPos.X - popW - 8) end
            local targetY = math.clamp(absPos.Y - 6, 10, math.max(10, vp.Y - popH - 10))
            popover.Position = UDim2.new(0, targetX, 0, targetY)
        end

        self:_track(gearBtn.Activated:Connect(function()
            if subOpen then
                closePopover()
                return
            end
            if ui._activeGearClose and ui._activeGearClose ~= closePopover then pcall(ui._activeGearClose) end
            subOpen = true
            ui._activeGearClose = closePopover
            animToken += 1

            if not subBuilt then
                subBuilt = true
                popover = create("Frame", ui._gui, {
                    Name = (self.Instance.Name or "Control") .. "_GearPopover",
                    BackgroundColor3 = ui.Theme.Background,
                    BackgroundTransparency = 0.04,
                    BorderSizePixel = 0,
                    Size = UDim2.new(0, 216, 0, 0),
                    AutomaticSize = Enum.AutomaticSize.Y,
                    Visible = false,
                    ZIndex = 45,
                })
                create("UICorner", popover, { CornerRadius = UDim.new(0, 6) })
                applyHairlineStroke(popover, 0.88, SEMANTIC.Hairline)
                create("UIPadding", popover, {
                    PaddingTop = UDim.new(0, 6),
                    PaddingBottom = UDim.new(0, 6),
                    PaddingLeft = UDim.new(0, 8),
                    PaddingRight = UDim.new(0, 8),
                })
                local subLayout = create("UIListLayout", popover, {
                    SortOrder = Enum.SortOrder.LayoutOrder,
                    Padding = UDim.new(0, 4),
                })
                ui:_bindTheme(popover, "BackgroundColor3", "Background")

                local subSection = setmetatable({
                    page = section.page,
                    title = tostring(title) .. " Settings",
                    container = popover,
                    layout = subLayout,
                    outer = popover,
                    modules = {},
                    _handles = {},
                    _destroyed = false,
                    _isGearDrawer = true,
                }, Section)
                function subSection:Resize() end

                ui._overlays = ui._overlays or {}
                ui._overlays[popover] = true
                self._gearDrawer = popover
                self._gearSection = subSection
                safeCall(builderFn, subSection)
            end

            popover.Visible = true
            popover.BackgroundTransparency = 0.5
            positionPopover()
            tween(gIcon, 0.22, { Rotation = 90, ImageColor3 = ui.Theme.ModernAccent }, nil, nil, ui)
            tween(popover, 0.18, { BackgroundTransparency = 0.04 }, nil, nil, ui)

            if outsideConn then ui:_disconnectTracked(outsideConn) end
            outsideConn = ui:_connect(UserInputService.InputBegan, function(inp)
                if not subOpen or not popover or not popover.Parent then return end
                if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                    local mp = inp.Position
                    local pPos, pSize = popover.AbsolutePosition, popover.AbsoluteSize
                    local gPos, gSize = gearBtn.AbsolutePosition, gearBtn.AbsoluteSize
                    local inPop = mp.X >= pPos.X and mp.X <= pPos.X + pSize.X and mp.Y >= pPos.Y and mp.Y <= pPos.Y + pSize.Y
                    local inGear = mp.X >= gPos.X and mp.X <= gPos.X + gSize.X and mp.Y >= gPos.Y and mp.Y <= gPos.Y + gSize.Y
                    if not inPop and not inGear then closePopover() end
                end
            end)
        end))
        return self
    end
    handle.addGear = handle.AddGear

    -- [OPT:UX] Per-component Info Tooltip ("i" badge; aligned to title text, tooltip centered beside badge).
    function handle:AddInfo(infoText)
        if not infoText or tostring(infoText) == "" or not self.Instance then return self end
        if self._infoBtn then return self end
        local textStr = tostring(infoText)
        local titleLbl = self._titleLabel or self.Instance:FindFirstChild("Title")
        local badgeParent = (titleLbl and titleLbl:IsA("TextLabel") and titleLbl.Parent) or self.Instance

        local infoBtn = create("TextButton", badgeParent, {
            Name = "InfoBadge",
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(1, getAccessoryRightOffset(self, "info"), 0.5, 0),
            Size = UDim2.new(0, 14, 0, 14),
            BackgroundColor3 = ui.Theme.LightContrast,
            BackgroundTransparency = 0.15,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Font = Enum.Font.GothamBold,
            Text = "i",
            TextColor3 = ui.Theme.TextColor,
            TextSize = 9,
            ZIndex = math.max(6, (titleLbl and titleLbl.ZIndex or 3) + 2),
        })
        create("UICorner", infoBtn, { CornerRadius = UDim.new(1, 0) })
        ui:_bindTheme(infoBtn, "BackgroundColor3", "LightContrast")
        ui:_bindTheme(infoBtn, "TextColor3", "TextColor")
        self._infoBtn = infoBtn

        local function positionBadge()
            if not infoBtn.Parent then return end
            if self._gearBtn then
                self._gearBtn.Position = UDim2.new(1, getAccessoryRightOffset(self, "gear"), 0.5, 0)
            end
            if not (titleLbl and titleLbl:IsA("TextLabel")) then
                infoBtn.AnchorPoint = Vector2.new(1, 0.5)
                infoBtn.Position = UDim2.new(1, getAccessoryRightOffset(self, "info"), 0.5, 0)
                return
            end
            local okSz, sz = pcall(function()
                return TextService:GetTextSize(
                    titleLbl.Text,
                    titleLbl.TextSize,
                    titleLbl.Font,
                    Vector2.new(260, 40)
                )
            end)
            local textW = (okSz and sz) and sz.X or (#titleLbl.Text * 6.5)
            local tPos = titleLbl.Position
            local tSize = titleLbl.Size
            local tAnchor = titleLbl.AnchorPoint

            -- Always compute the exact vertical center of the title label regardless of Scale/Offset combo
            local parentH = (badgeParent.AbsoluteSize and badgeParent.AbsoluteSize.Y > 0) and badgeParent.AbsoluteSize.Y or 30
            local yScale = tPos.Y.Scale
            local yOff = tPos.Y.Offset
            if tSize.Y.Scale > 0 then
                yScale = yScale + (0.5 - tAnchor.Y) * tSize.Y.Scale
                yOff = yOff + (0.5 - tAnchor.Y) * tSize.Y.Offset
            elseif tSize.Y.Offset > 0 then
                yOff = yOff + (0.5 - tAnchor.Y) * tSize.Y.Offset
            end
            -- Guard against top-anchored tall containers where title spans height
            local centerPx = yScale * parentH + yOff
            if centerPx < 8 then centerPx = 14 end

            -- Centered text (e.g. Button / HoldButton) places badge cleanly inside right edge, vertically centered
            if titleLbl.TextXAlignment == Enum.TextXAlignment.Center then
                infoBtn.AnchorPoint = Vector2.new(1, 0.5)
                infoBtn.Position = UDim2.new(1, -10, 0.5, 0)
                return
            end

            -- Left-aligned text places badge snugly 6px after the end of the text
            local xScale = tPos.X.Scale
            local xOff = tPos.X.Offset + math.ceil(textW) + 6
            local parentW = (badgeParent.AbsoluteSize and badgeParent.AbsoluteSize.X > 0) and badgeParent.AbsoluteSize.X or 280
            local maxRight = math.max(40, parentW - 24)
            local estX = xScale * parentW + xOff
            if estX > maxRight then
                xScale = 0
                xOff = maxRight - 14
            end
            infoBtn.AnchorPoint = Vector2.new(0, 0.5)
            infoBtn.Position = UDim2.new(xScale, math.floor(xOff + 0.5), 0, math.floor(centerPx + 0.5))
        end

        positionBadge()
        if titleLbl and titleLbl:IsA("TextLabel") then
            self:_track(titleLbl:GetPropertyChangedSignal("Text"):Connect(positionBadge))
        end
        if badgeParent:IsA("GuiObject") then
            self:_track(badgeParent:GetPropertyChangedSignal("AbsoluteSize"):Connect(positionBadge))
        end

        local tip, tipStroke, tipLbl
        local tipOpen = false
        local tok = 0
        local padX, padY = 9, 6
        local maxContentW = 210

        local function hideTip()
            if not tipOpen then return end
            tipOpen = false
            tok += 1
            local myTok = tok
            if ui._activeTooltip == hideTip then ui._activeTooltip = nil end
            if tip and tip.Parent then
                tween(tip, 0.12, { BackgroundTransparency = 1 }, nil, nil, ui)
                if tipLbl then tween(tipLbl, 0.1, { TextTransparency = 1 }, nil, nil, ui) end
                if tipStroke then tween(tipStroke, 0.1, { Transparency = 1 }, nil, nil, ui) end
                task.delay(0.13, function()
                    if myTok == tok and not tipOpen and tip and tip.Parent then tip.Visible = false end
                end)
            end
        end

        local function showTip()
            if tipOpen or ui._destroyed then return end
            if ui._activeTooltip and ui._activeTooltip ~= hideTip then pcall(ui._activeTooltip) end
            ui._activeTooltip = hideTip
            tipOpen = true
            tok += 1

            local okText, textSz = pcall(function()
                return TextService:GetTextSize(textStr, 11, Enum.Font.Gotham, Vector2.new(maxContentW, 300))
            end)
            local contentW = math.clamp((okText and textSz) and math.ceil(textSz.X) or 160, 40, maxContentW)
            local contentH = math.max(14, (okText and textSz) and math.ceil(textSz.Y) or 16)
            local tipW = contentW + padX * 2
            local tipH = contentH + padY * 2

            if not tip then
                tip = create("Frame", ui._gui, {
                    Name = "VenyxInfoTooltip",
                    BackgroundColor3 = ui.Theme.Background,
                    BackgroundTransparency = 1,
                    BorderSizePixel = 0,
                    Size = UDim2.new(0, tipW, 0, tipH),
                    Visible = false,
                    ZIndex = 48,
                })
                create("UICorner", tip, { CornerRadius = UDim.new(0, 5) })
                tipStroke = applyHairlineStroke(tip, 1, SEMANTIC.Hairline)
                tipLbl = makeText(tip, textStr, 11, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
                tipLbl.Position = UDim2.new(0, padX, 0, padY)
                tipLbl.Size = UDim2.new(0, contentW, 0, contentH)
                tipLbl.TextWrapped = true
                tipLbl.TextYAlignment = Enum.TextYAlignment.Center
                tipLbl.TextTransparency = 1
                tipLbl.ZIndex = 49
                ui:_bindTheme(tip, "BackgroundColor3", "Background")
                -- Keep tooltip border neutral (no blue accent outline)
                ui:_bindTheme(tipLbl, "TextColor3", "TextColor")
                ui._overlays = ui._overlays or {}
                ui._overlays[tip] = true
            else
                tip.Size = UDim2.new(0, tipW, 0, tipH)
                tipLbl.Size = UDim2.new(0, contentW, 0, contentH)
                tipLbl.Text = textStr
            end

            -- Position right outside the RIGHT edge of the main menu window, vertically centered to the component frame.
            -- Falls back to the LEFT edge only if the right side would clip off-screen.
            local compObj = (self.Instance and self.Instance:IsA("GuiObject")) and self.Instance or infoBtn
            local compPos = compObj.AbsolutePosition
            local compSize = compObj.AbsoluteSize
            local menuObj = (ui._main and ui._main:IsA("GuiObject")) and ui._main or compObj
            local menuPos = menuObj.AbsolutePosition
            local menuSize = menuObj.AbsoluteSize
            local cam = Workspace.CurrentCamera
            local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
            local gap = 8
            local x = menuPos.X + menuSize.X + gap
            if x + tipW + 8 > vp.X then
                local leftX = menuPos.X - tipW - gap
                if leftX >= 8 then
                    x = leftX
                else
                    x = math.max(8, vp.X - tipW - 8)
                end
            end
            local compCenterY = compPos.Y + compSize.Y * 0.5
            local y = math.clamp(compCenterY - tipH * 0.5, 8, math.max(8, vp.Y - tipH - 8))
            tip.Position = UDim2.new(0, math.floor(x + 0.5), 0, math.floor(y + 0.5))
            tip.BackgroundTransparency = 0.65
            tipLbl.TextTransparency = 0.6
            tipStroke.Transparency = 0.8
            tip.Visible = true
            tween(tip, 0.14, { BackgroundTransparency = 0.04 }, nil, nil, ui)
            tween(tipLbl, 0.14, { TextTransparency = 0 }, nil, nil, ui)
            tween(tipStroke, 0.14, { Transparency = 0.9 }, nil, nil, ui)
        end

        self:_track(infoBtn.MouseEnter:Connect(showTip))
        self:_track(infoBtn.MouseLeave:Connect(hideTip))
        self:_track(infoBtn.Activated:Connect(function()
            if tipOpen then hideTip() else showTip() end
        end))
        local origDestroy = self.Destroy
        function self:Destroy()
            if tipOpen then hideTip() end
            if tip and tip.Parent then
                if ui._overlays then ui._overlays[tip] = nil end
                tip:Destroy()
            end
            origDestroy(self)
        end
        return self
    end
    handle.addInfo = handle.AddInfo

    function handle:Update(options)
        options = options or {}
        if options.title and self._setTitle then self:_setTitle(options.title) end
        if options.value ~= nil and self.Set then
            self:Set(options.value)
        elseif options.default ~= nil and self.Set then
            self:Set(options.default)
        end
        if options.callback ~= nil then self._callback = options.callback end
        return self
    end

    return handle
end

-- [OPT:MEMORY] O(1) connection hash set on UI.
function UI:_connect(signal, callback)
    if not signal or type(signal.Connect) ~= "function" or type(callback) ~= "function" then
        return nil
    end
    local ok, connection = pcall(function()
        return signal:Connect(function(...)
            safeFire(callback, ...)
        end)
    end)
    if not ok or not connection then
        return nil
    end
    self._connections[connection] = true
    return connection
end

-- [OPT:MEMORY][OPT:SCALE] Per-key weak-keyed _themeBuckets: { [themeKey] = { [Instance] = property } }.
-- Updating one theme color touches ONLY instances bound to that key (O(K) instead of O(N)).
-- Also maintains _themeObjects count via weak keys for GetPerfStats().
function UI:_bindTheme(object, property, themeKey)
    if not object or not themeKey then return end
    INSTANCE_UI_MAP[object] = self
    local color = self.Theme[themeKey]
    if color then
        pcall(function()
            object[property] = color
        end)
    end
    local bindings = self._themeObjects[object]
    if not bindings then
        bindings = {}
        self._themeObjects[object] = bindings
    end
    local prevKey = bindings[property]
    if prevKey and prevKey ~= themeKey then
        local prevBucket = self._themeBuckets[prevKey]
        if prevBucket and prevBucket[object] == property then prevBucket[object] = nil end
    end
    bindings[property] = themeKey

    local bucket = self._themeBuckets[themeKey]
    if not bucket then
        bucket = setmetatable({}, { __mode = "k" })
        self._themeBuckets[themeKey] = bucket
    end
    bucket[object] = property
end

function UI:_tween(object, duration, properties, style, direction)
    return tween(object, duration, properties, style, direction, self)
end

function UI:_applyThemeBucket(themeKey, color)
    local bucket = self._themeBuckets[themeKey]
    if not bucket then return end
    for object, property in pairs(bucket) do
        if not object or not object.Parent then
            bucket[object] = nil
        else
            pcall(function()
                object[property] = color
            end)
        end
    end
end

function UI:setTheme(themeKey, color)
    if type(themeKey) == "table" then
        color = themeKey.color3 or themeKey.color
        themeKey = themeKey.theme
    end
    if not VALID_THEME_KEYS[themeKey] then
        warn("[Venyx Modded] Unknown theme key: " .. tostring(themeKey))
        return false
    end
    if typeof(color) ~= "Color3" then
        warn("[Venyx Modded] Theme value must be a Color3")
        return false
    end

    self.Theme[themeKey] = color
    -- [OPT:SCALE] If UI is hidden & AutoSleep is on, defer theme repaint until UI reopens.
    if self._collapsed and self._autoSleep then
        self._dirtyThemeKeys[themeKey] = true
        return true
    end
    self:_applyThemeBucket(themeKey, color)
    return true
end

function UI:resetTheme()
    for key, color in pairs(DEFAULT_THEME) do
        self:setTheme(key, color)
    end
end

-- Optional asset slots for a restrained modern layer over the Classic Venyx UI.
-- GridTexture must be uploaded to Roblox first and passed as an asset ID.
function UI:_refreshGridTexture()
    if self._gridTexture and self._gridTexture.Parent then self._gridTexture:Destroy() end
    self._gridTexture = nil

    local settings = self._assetSettings or {}
    local image = normalizeImageAsset(settings.GridTexture)
    if not image or not self._navRoot or not self._navRoot.Parent then return false end

    local transparency = math.clamp(tonumber(settings.GridTransparency) or 0.945, 0.80, 0.99)
    local tileSize = math.clamp(math.floor(tonumber(settings.GridTileSize) or 32), 12, 128)
    local texture = create("ImageLabel", self._navRoot, {
        Name = "VenyxModernGridTexture",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.fromScale(0, 0),
        Size = UDim2.fromScale(1, 1),
        Image = image,
        ImageColor3 = self.Theme.ModernAccent,
        ImageTransparency = transparency,
        ScaleType = Enum.ScaleType.Tile,
        TileSize = UDim2.fromOffset(tileSize, tileSize),
        ZIndex = 3,
    })
    self:_bindTheme(texture, "ImageColor3", "ModernAccent")
    self._gridTexture = texture
    return true
end

function UI:_refreshHeaderDecoration()
    if self._headerDecoration and self._headerDecoration.Parent then self._headerDecoration:Destroy() end
    self._headerDecoration = nil

    local settings = self._assetSettings or {}
    local image = normalizeImageAsset(settings.HeaderDecoration)
    local topbar = self._topbar
    if not image or not topbar or not topbar.Parent then
        if self._titleLabel and self._titleLabel.Parent then
            self._titleLabel.Size = UDim2.new(1, -24, 1, 0)
        end
        return false
    end

    local transparency = math.clamp(tonumber(settings.HeaderTransparency) or 0.94, 0.82, 0.99)
    local decoration = create("ImageLabel", topbar, {
        Name = "VenyxHeaderDecoration",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -12, 0.5, 0),
        Size = UDim2.new(0, 104, 0, 34),
        Image = image,
        ImageColor3 = self.Theme.ModernAccent,
        ImageTransparency = transparency,
        ScaleType = Enum.ScaleType.Stretch,
        Active = false,
        Selectable = false,
        ZIndex = 6,
    })
    self:_bindTheme(decoration, "ImageColor3", "ModernAccent")
    self._headerDecoration = decoration

    if self._titleLabel and self._titleLabel.Parent then self._titleLabel.Size = UDim2.new(1, -128, 1, 0) end
    return true
end

function UI:_setButtonIcon(handle, value)
    if not handle or handle._destroyed or not handle.Instance or not handle.Instance.Parent then
        return false
    end

    local iconSpec = resolveIconAsset(value)
    local button = handle.Instance
    local label = handle._titleLabel or button:FindFirstChild("Title")

    if not iconSpec then
        if handle._iconImage and handle._iconImage.Parent then handle._iconImage:Destroy() end
        handle._iconImage = nil
        if label and label:IsA("TextLabel") then
            label.Position = UDim2.new(0, 0, 0, 0)
            label.Size = UDim2.new(1, 0, 1, 0)
            label.TextXAlignment = Enum.TextXAlignment.Center
        end
        return true
    end

    if handle._iconImage and handle._iconImage.Parent then
        applyIconProps(handle._iconImage, iconSpec)
    else
        handle._iconImage = create("ImageLabel", button, {
            Name = "Icon",
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Position = UDim2.new(0, 10, 0.5, -7),
            Size = UDim2.new(0, 14, 0, 14),
            Image = iconSpec.Image,
            ImageColor3 = self.Theme.ModernAccent,
            ImageTransparency = 0.08,
            ZIndex = 4,
        })
        applyIconProps(handle._iconImage, iconSpec)
        self:_bindTheme(handle._iconImage, "ImageColor3", "ModernAccent")
    end

    if label and label:IsA("TextLabel") then
        label.Position = UDim2.new(0, 30, 0, 0)
        label.Size = UDim2.new(1, -38, 1, 0)
        label.TextXAlignment = Enum.TextXAlignment.Left
    end
    return true
end

function UI:_setPageIcon(_page, _value)
    return false -- Icons disabled for text-only UI
end

function UI:setAssets(options)
    if type(options) ~= "table" then return false end
    self._assetSettings = self._assetSettings or {}

    if options.GridTexture ~= nil then self._assetSettings.GridTexture = options.GridTexture end
    if options.GridTransparency ~= nil then
        self._assetSettings.GridTransparency = options.GridTransparency
    end
    if options.GridTileSize ~= nil then self._assetSettings.GridTileSize = options.GridTileSize end
    if options.HeaderDecoration ~= nil then
        self._assetSettings.HeaderDecoration = options.HeaderDecoration
    end
    if options.HeaderTransparency ~= nil then
        self._assetSettings.HeaderTransparency = options.HeaderTransparency
    end
    if options.PageIcons ~= nil and type(options.PageIcons) == "table" then
        self._assetSettings.PageIcons = options.PageIcons
    end
    if options.ButtonIcons ~= nil and type(options.ButtonIcons) == "table" then
        self._assetSettings.ButtonIcons = options.ButtonIcons
    end

    self:_refreshGridTexture()
    self:_refreshHeaderDecoration()

    for _, page in ipairs(self.pages) do
        if not page._explicitIcon then
            local pageIcon = self._assetSettings.PageIcons and self._assetSettings.PageIcons[page.title]
            if pageIcon ~= nil then self:_setPageIcon(page, pageIcon) end
        end
    end

    for _, handle in pairs(self._controls) do
        if handle and handle._type == "Button" and not handle._iconExplicit then
            local buttonIcon = self._assetSettings.ButtonIcons and self._assetSettings.ButtonIcons[handle.Options.title]
            self:_setButtonIcon(handle, buttonIcon)
        end
    end
    return self
end

UI.SetAssets = UI.setAssets

function UI:_makePanel(parent, name, height)
    local row = create("ImageLabel", parent, {
        Name = name or "VenyxRow",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, height or 30),
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = self.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        ZIndex = 2,
    })
    self:_bindTheme(row, "ImageColor3", "DarkContrast")
    return row
end

function UI:_registerControlValue(handle, getter, setter)
    handle.Get = getter
    handle.Set = setter
    return handle
end

function UI:addPage(titleOrOptions, icon)
    local title, options = normalizeTitle(titleOrOptions, "Page")
    if type(titleOrOptions) ~= "table" then options.icon = icon end

    local explicitIcon = options.icon ~= nil
    local pageIcon = options.icon
    if pageIcon == nil and self._assetSettings and self._assetSettings.PageIcons then
        pageIcon = self._assetSettings.PageIcons[title]
    end

    local pageBuilder = type(options.builder) == "function" and options.builder or nil
    local isLazy = pageBuilder ~= nil and options.eager ~= true
    local page = setmetatable({
        library = self,
        title = title,
        icon = pageIcon,
        _explicitIcon = explicitIcon,
        sections = {},
        _destroyed = false,
        _lazyBuilder = isLazy and pageBuilder or nil,
        _built = not isLazy,
    }, Page)

    function page:_ensureBuilt()
        if self._destroyed or self._built or type(self._lazyBuilder) ~= "function" then return false end
        local builder = self._lazyBuilder
        self._lazyBuilder = nil
        self._built = true
        local ui = self.library
        if ui then ui:BeginBatch() end
        local ok, err = pcall(builder, self)
        if ui then ui:EndBatch() end
        if not ok then
            warn("[Venyx FastBoot] Lazy page build failed (" .. tostring(self.title) .. "): " .. tostring(err))
        end
        -- Apply any pending config values targeting flags registered on this newly built page
        if ui and ui._pendingConfig and next(ui._pendingConfig) then
            for flag, value in pairs(ui._pendingConfig) do
                local ctrl = ui._controls[flag]
                if ctrl and ctrl.Set then
                    pcall(ctrl.Set, ctrl, value)
                    ui._pendingConfig[flag] = nil
                end
            end
        end
        return ok
    end

    local nav = create("TextButton", self._nav, {
        Name = "Page_" .. title,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Size = UDim2.new(1, 0, 0, 26),
        Text = "",
        ZIndex = 4,
        LayoutOrder = #self.pages + 1,
    })
    self:_connect(nav.MouseButton2Click, function()
        if not page._parentPage and page.TogglePin then page:TogglePin() end
    end)
    local navTitle = makeText(nav, title, 12, self.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
    navTitle.Name = "Title"
    navTitle.AnchorPoint = Vector2.new(0, 0.5)
    navTitle.Position = UDim2.new(0, 14, 0.5, 0)
    navTitle.Size = UDim2.new(1, -20, 1, 0)
    navTitle.TextTruncate = Enum.TextTruncate.AtEnd
    navTitle.TextTransparency = 0.65
    navTitle.ZIndex = 5
    self:_bindTheme(navTitle, "TextColor3", "TextColor")

    -- Tab pinning removed
    page._pinStarBtn = nil

    -- A single, narrow accent marker adds a modern state cue without changing
    -- the original 26px navigation row or its ImageSlice-based visual language.
    local indicator = create("Frame", nav, {
        Name = "ActiveIndicator",
        BackgroundColor3 = self.Theme.ModernAccent,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 5, 0.5, -7),
        Size = UDim2.new(0, 2, 0, 14),
        ZIndex = 6,
    })
    self:_bindTheme(indicator, "BackgroundColor3", "ModernAccent")

    -- Icons disabled for clean text-only sidebar (pageIcon accepted for API compatibility)
    local image = nil

    local content = create("ScrollingFrame", self._main, {
        Name = "Page_" .. title,
        Active = true,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 134, 0, 56),
        Size = UDim2.new(1, -142, 1, -66),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollBarThickness = 3,
        ScrollBarImageColor3 = self.Theme.DarkContrast,
        Visible = false,
        ZIndex = 2,
    })
    self:_bindTheme(content, "ScrollBarImageColor3", "DarkContrast")
    local list = create("UIListLayout", content, { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 10) })

    page.button = nav
    page.titleLabel = navTitle
    page.iconImage = image
    page.indicator = indicator
    page.container = content
    page.layout = list
    table.insert(self.pages, page)

    self:_connect(nav.Activated, function()
        self:SelectPage(page)
    end)
    self:_connect(list:GetPropertyChangedSignal("AbsoluteContentSize"), function()
        page:Resize()
    end)
    -- Removed duplicate page:_ensureBuilt() & spurious _built = true override (kept L1724 version with _pendingConfig).
    function page:setLazyBuilder(fn)
        if type(fn) ~= "function" then return self end
        self._lazyBuilder = fn
        self._built = false
        if self.library and self.library.focusedPage == self then
            self:_ensureBuilt()
        elseif self.library and self.library._schedulePrewarm then
            self.library:_schedulePrewarm()
        end
        return self
    end
    function page:_buildLazy()
        return self:_ensureBuilt()
    end
    function page:BuildNow()
        return self:_ensureBuilt()
    end

    if pageBuilder then
        if isLazy then
            page:setLazyBuilder(pageBuilder)
        else
            self:BeginBatch()
            safeCall(pageBuilder, page)
            self:EndBatch()
        end
    end

    -- [OPT:UX][OPT:SCALE] Add an indented collapsible Sub-Tab under this parent tab in the sidebar.
    function page:addSubTab(subTitleOrOptions, subIcon)
        local subTitle, subOpts = normalizeTitle(subTitleOrOptions, "Sub Tab")
        if type(subTitleOrOptions) ~= "table" then subOpts.icon = subIcon end
        self._subTabs = self._subTabs or {}
        if self._subExpanded == nil then self._subExpanded = true end
        subOpts.title = subTitle
        subOpts.icon = subOpts.icon
        local subPage = self.library:addPage(subOpts)
        subPage._parentPage = self
        subPage.button.LayoutOrder = (self.button.LayoutOrder or 1)
        subPage.titleLabel.Position = UDim2.new(0, 24, 0.5, 0)
        subPage.titleLabel.Size = UDim2.new(1, -30, 1, 0)
        subPage.titleLabel.TextSize = 11
        subPage.button.Size = UDim2.new(1, 0, 0, 22)
        subPage.button.Visible = self._subExpanded

        -- Compact child toggle chevron on parent tab button (created once)
        if not self._subChevron then
            local chev = create("ImageLabel", self.button, {
                Name = "SubChevron",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -8, 0.5, 0),
                Size = UDim2.new(0, 10, 0, 10),
                BackgroundTransparency = 1,
                Image = "rbxassetid://5012539403",
                ImageColor3 = self.library.Theme.TextColor,
                ImageTransparency = 0.25,
                Rotation = self._subExpanded and 0 or -90,
                ZIndex = 6,
            })
            self.library:_bindTheme(chev, "ImageColor3", "TextColor")
            self._subChevron = chev

            local chevBtn = create("TextButton", self.button, {
                Name = "SubChevronHitbox",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -2, 0.5, 0),
                Size = UDim2.new(0, 22, 1, 0),
                BackgroundTransparency = 1,
                Text = "",
                AutoButtonColor = false,
                ZIndex = 7,
            })
            self.library:_connect(chevBtn.Activated, function()
                self:ToggleSubTabs()
            end)
        end

        local parentTitle = self.button and self.button:FindFirstChild("Title")
        if parentTitle and parentTitle:IsA("TextLabel") then parentTitle.Size = UDim2.new(1, -34, 1, 0) end

        table.insert(self._subTabs, subPage)
        if self.library._repackNav then self.library:_repackNav() end
        return subPage
    end

    function page:IsPinned()
        return false
    end

    function page:SetPinned(_pinned)
        -- Tab pinning disabled
        self._pinned = false
        return self
    end

    function page:TogglePin()
        return self
    end
    page.addSubPage = page.addSubTab

    function page:ToggleSubTabs(forceState)
        if not self._subTabs then return false end
        if forceState ~= nil then
            self._subExpanded = forceState == true
        else
            self._subExpanded = not self._subExpanded
        end
        local expanded = self._subExpanded
        if self._subChevron then tween(self._subChevron, 0.18, { Rotation = expanded and 0 or -90 }) end
        self._subAnimToken = (self._subAnimToken or 0) + 1
        local tok = self._subAnimToken
        for _, sp in ipairs(self._subTabs) do
            local btn = sp.button
            if btn and btn.Parent then
                btn.ClipsDescendants = true
                if expanded then
                    btn.Size = UDim2.new(1, 0, 0, 0)
                    btn.Visible = true
                    if sp.titleLabel then
                        sp.titleLabel.TextTransparency = 1
                        tween(sp.titleLabel, 0.2, { TextTransparency = (self.library.focusedPage == sp) and 0 or 0.65 })
                    end
                    tween(btn, 0.2, { Size = UDim2.new(1, 0, 0, 22) })
                else
                    if sp.titleLabel then tween(sp.titleLabel, 0.14, { TextTransparency = 1 }) end
                    tween(btn, 0.16, { Size = UDim2.new(1, 0, 0, 0) })
                    task.delay(0.17, function()
                        if tok == self._subAnimToken and not self._subExpanded and btn and btn.Parent then
                            btn.Visible = false
                        end
                    end)
                end
            end
        end
        return self._subExpanded
    end

    if #self.pages == 1 then self:SelectPage(page) end
    if isLazy and self._autoPrewarm and self._schedulePrewarm then self:_schedulePrewarm() end
    return page
end

function UI:_repackNav()
    local order = 0
    -- Pass 1: pinned top-level tabs
    for _, p in ipairs(self.pages) do
        if not p._parentPage and p._pinned then
            order += 1
            if p.button then p.button.LayoutOrder = order end
            if p._subTabs then
                for _, sp in ipairs(p._subTabs) do
                    order += 1
                    if sp.button then sp.button.LayoutOrder = order end
                end
            end
        end
    end
    -- Pass 2: normal top-level tabs
    for _, p in ipairs(self.pages) do
        if not p._parentPage and not p._pinned then
            order += 1
            if p.button then p.button.LayoutOrder = order end
            if p._subTabs then
                for _, sp in ipairs(p._subTabs) do
                    order += 1
                    if sp.button then sp.button.LayoutOrder = order end
                end
            end
        end
    end
    return self
end

function UI:SelectPage(pageOrTitle)
    local selected = pageOrTitle
    if type(pageOrTitle) == "table" and pageOrTitle.page then
        selected = pageOrTitle.page
    elseif type(pageOrTitle) ~= "table" then
        selected = nil
        for _, candidate in ipairs(self.pages) do
            if candidate.title == tostring(pageOrTitle) then
                selected = candidate
                break
            end
        end
    end
    if not selected or selected.library ~= self or selected._destroyed then return false end
    if self._settingsOverlayOpen then self:CloseSettings() end
    if self.focusedPage == selected then return true end
    if selected._ensureBuilt then selected:_ensureBuilt() end

    self._pageSelectionToken = (self._pageSelectionToken or 0) + 1
    local token = self._pageSelectionToken
    local previous = self.focusedPage
    self.focusedPage = selected

    -- Original source2 navigation state: active title is semibold/opaque,
    -- inactive title returns to Gotham with 0.65 transparency.
    for _, page in ipairs(self.pages) do
        local active = page == selected
        page.titleLabel.TextTransparency = active and 0 or 0.65
        page.titleLabel.Font = active and Enum.Font.GothamSemibold or Enum.Font.Gotham
        if page.iconImage then page.iconImage.ImageTransparency = active and 0 or 0.64 end
        if page.indicator then
            tween(page.indicator, 0.12, {
                BackgroundTransparency = active and 0.12 or 1,
            })
        end
    end

    -- [OPT:FASTBOOT] Instant simultaneous page & section switch (zero task.wait blocking!)
    if previous and previous ~= selected then
        previous.lastPosition = previous.container.CanvasPosition.Y
        previous.container.Visible = false
    end

    -- Ensure lazy page is built immediately if user opened it before prewarm finished
    if not selected._built and selected._ensureBuilt then selected:_ensureBuilt() end

    selected.container.Visible = true
    if selected.lastPosition then
        selected.container.CanvasPosition = Vector2.new(0, selected.lastPosition)
    end

    -- Reveal ALL sections simultaneously in parallel with smooth fade-in (zero task.wait blocking!)
    for _, newSection in ipairs(selected.sections) do
        if token ~= self._pageSelectionToken or self._destroyed then return false end
        if newSection.outer and newSection.outer.Parent then
            newSection.outer.ImageTransparency = 0.55
            tween(newSection.outer, 0.2, { ImageTransparency = 0 }, nil, nil, self)
            if newSection.titleLabel then
                newSection.titleLabel.TextTransparency = 0.55
                tween(newSection.titleLabel, 0.2, { TextTransparency = 0 }, nil, nil, self)
            end
            newSection:_flushResize()
        end
    end
    selected:_flushResize()
    if not self._firstPageTime then
        self._firstPageTime = os.clock() - (self._initStartClock or os.clock())
    end
    return true
end

UI.selectPage = UI.SelectPage

function Page:addSection(titleOrOptions)
    local title, options = normalizeTitle(titleOrOptions, "Section")
    local collapsible = options.collapsible == true
    local startCollapsed = collapsible and (options.collapsed == true)
    local section = setmetatable({
        page = self,
        title = title,
        modules = {},
        _handles = {},
        _destroyed = false,
        _collapsible = collapsible,
        _collapsed = startCollapsed,
    }, Section)

    local outer = create("ImageLabel", self.container, {
        Name = "Section_" .. title,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, -10, 0, 28),
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = self.library.Theme.LightContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_PANEL_SLICE,
        ClipsDescendants = true,
        ZIndex = 2,
    })
    self.library:_bindTheme(outer, "ImageColor3", "LightContrast")

    local content = create("Frame", outer, {
        Name = "Container",
        Active = true,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 8, 0, 8),
        Size = UDim2.new(1, -16, 0, 0),
        ZIndex = 1,
    })
    local heading = makeText(content, title, 12, self.library.Theme.TextColor, Enum.Font.GothamSemibold)
    heading.Name = "Title"
    heading.Size = UDim2.new(1, 0, 0, 20)
    heading.LayoutOrder = 0
    heading.TextTransparency = 1
    heading.ZIndex = 2
    self.library:_bindTheme(heading, "TextColor3", "TextColor")

    local layout = create("UIListLayout", content, { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) })

    -- [OPT:UX] Optional collapsible header toggle (Classic Venyx look, minimal chevron indicator).
    if collapsible then
        local toggleBtn = create("TextButton", heading, {
            Name = "CollapseHitbox",
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, 20),
            Position = UDim2.new(0, 0, 0, 0),
            Text = "",
            AutoButtonColor = false,
            ZIndex = 4,
        })
        local chevron = makeText(heading, startCollapsed and "+" or "–", 12, self.library.Theme.TextColor, Enum.Font.GothamBold, Enum.TextXAlignment.Right)
        chevron.Name = "Chevron"
        chevron.Size = UDim2.new(0, 18, 1, 0)
        chevron.Position = UDim2.new(1, -18, 0, 0)
        chevron.ZIndex = 3
        self.library:_bindTheme(chevron, "TextColor3", "TextColor")
        section._chevron = chevron
        self.library:_connect(toggleBtn.Activated, function()
            section:SetCollapsed(not section._collapsed)
        end)
    end

    function section:SetCollapsed(collapsed)
        if not self._collapsible then return self end
        self._collapsed = collapsed == true
        self._collapseAnimToken = (self._collapseAnimToken or 0) + 1
        local tok = self._collapseAnimToken
        if self._chevron then
            self._chevron.Text = self._collapsed and "+" or "–"
            tween(self._chevron, 0.18, { Rotation = self._collapsed and 90 or 0 }, nil, nil, self.page and self.page.library)
        end
        local ui = self.page and self.page.library
        if not self._collapsed then
            for _, child in ipairs(self.container:GetChildren()) do
                if child:IsA("GuiObject") and child ~= self.titleLabel then child.Visible = true end
            end
            local targetH = self.layout and self.layout.AbsoluteContentSize.Y or 20
            tween(self.container, 0.22, { Size = UDim2.new(1, -16, 0, targetH) }, nil, nil, ui)
            tween(self.outer, 0.22, { Size = UDim2.new(1, -10, 0, math.max(28, targetH + 16)) }, nil, nil, ui)
            if self.page then self.page:Resize() end
        else
            tween(self.container, 0.2, { Size = UDim2.new(1, -16, 0, 20) }, nil, nil, ui)
            tween(self.outer, 0.2, { Size = UDim2.new(1, -10, 0, 36) }, nil, nil, ui)
            task.delay(0.21, function()
                if tok == self._collapseAnimToken and self._collapsed and not self._destroyed then
                    for _, child in ipairs(self.container:GetChildren()) do
                        if child:IsA("GuiObject") and child ~= self.titleLabel then child.Visible = false end
                    end
                    if self.page then self.page:Resize() end
                end
            end)
        end
        return self
    end

    function section:ToggleCollapsed()
        return self:SetCollapsed(not self._collapsed)
    end

    section.container = content
    section.outer = outer
    section.titleLabel = heading
    section.layout = layout
    table.insert(self.sections, section)

    if self.library.focusedPage == self then
        outer.ImageTransparency = 0
        tween(heading, 0.1, { TextTransparency = 0 })
    else
        outer.ImageTransparency = 1
    end

    -- [OPT:FASTBOOT][OPT:VIRTUAL] Virtualized Control Renderer (5,000+ controls, O(log N) binary search, row recycling)
    local autoThresh = tonumber(options.virtualizeThreshold or self.library._autoVirtualizeThreshold) or 30
    -- Keep original real UI unless virtualized = true is explicitly requested
    local autoVirtualAllowed = (options.virtualized == true) and (autoThresh > 0)
    local forceVirtual = (options.virtualized == true)
    section._autoVirtualThreshold = autoThresh
    section._autoVirtualAllowed = autoVirtualAllowed

    local function enableVirtualizedMode()
        if type(Venyx._installVirtual) ~= "function" then
            warn("[Venyx] virtual.lua module not loaded; falling back to standard controls.")
            return
        end
        return Venyx._installVirtual(section, self.library, content, outer, title, options)
    end

    if forceVirtual then
        enableVirtualizedMode()
    else
        section._enableVirtualized = enableVirtualizedMode
    end

    -- [AUTO-CULLING > 30] Automatically hide off-screen REAL UI controls without touching VRow.
    -- Keeps 100% original UI (Dropdown, ColorPicker, HoldButton...) intact while reducing draw calls.
    local CULL_THRESHOLD = 30
    local CULL_OVERSCAN = 180
    local cullQueued = false
    local function refreshRealCulling()
        cullQueued = false
        if section._destroyed or section._isVirtualized or section._collapsed then return end
        local handles = section._handles
        if not handles or #handles <= CULL_THRESHOLD then return end
        local scroll = self.container
        if not scroll or not scroll:IsA("ScrollingFrame") or not scroll.Visible then return end
        local viewTop = scroll.AbsolutePosition.Y - CULL_OVERSCAN
        local viewBottom = scroll.AbsolutePosition.Y + scroll.AbsoluteSize.Y + CULL_OVERSCAN
        for i = 1, #handles do
            local h = handles[i]
            local inst = h and h.Instance
            if inst and inst.Parent then
                if h._searchHidden then
                    if inst.Visible then inst.Visible = false end
                else
                    local y = inst.AbsolutePosition.Y
                    local bottom = y + inst.AbsoluteSize.Y
                    local inView = (bottom >= viewTop) and (y <= viewBottom)
                    if inst.Visible ~= inView then inst.Visible = inView end
                end
            end
        end
    end
    local function queueRealCulling()
        if cullQueued or section._destroyed or section._isVirtualized then return end
        if not section._handles or #section._handles <= CULL_THRESHOLD then return end
        cullQueued = true
        task.defer(refreshRealCulling)
    end
    section._refreshRealCulling = refreshRealCulling
    section._queueRealCulling = queueRealCulling
    if self.container and self.container:IsA("ScrollingFrame") then
        self.library:_connect(self.container:GetPropertyChangedSignal("CanvasPosition"), queueRealCulling)
        self.library:_connect(self.container:GetPropertyChangedSignal("AbsoluteSize"), queueRealCulling)
    end

    section:Resize()
    self.library:_connect(layout:GetPropertyChangedSignal("AbsoluteContentSize"), function()
        if not section._destroyed then
            section:Resize()
            queueRealCulling()
        end
    end)
    return section
end

Page.AddSection = Page.addSection

-- [OPT:CPU] Removed redundant task.defer(Resize) here; layout AbsoluteContentSize signal handles it.
local function resolveControlFlag(optionsOrFlag)
    if type(optionsOrFlag) == "table" then
        return optionsOrFlag.flag or optionsOrFlag.Flag
    elseif type(optionsOrFlag) == "string" then
        return optionsOrFlag
    end
    return nil
end

function Section:_makeHandle(title, root, kind, optionsOrFlag)
    local explicitFlag = resolveControlFlag(optionsOrFlag)
    local handle = makeHandle(self, title, root, kind, explicitFlag)
    table.insert(self.modules, root)
    handle._setTitle = function(_, newTitle)
        local titleObject = root:FindFirstChild("Title")
        if titleObject and titleObject:IsA("TextLabel") then titleObject.Text = tostring(newTitle) end
    end
    return handle
end

function Section:addLabel(text)
    local ui = self.page.library
    local row = ui:_makePanel(self.container, "Label", 28)
    local label = makeText(row, tostring(text or ""), 12, ui.Theme.TextColor)
    label.Name = "Title"
    label.Position = UDim2.new(0, 10, 0, 0)
    label.Size = UDim2.new(1, -20, 1, 0)
    ui:_bindTheme(label, "TextColor3", "TextColor")
    local handle = self:_makeHandle(text or "Label", row, "Label")
    function handle:Set(value)
        label.Text = tostring(value or "")
    end
    function handle:Get()
        return label.Text
    end
    function handle:_setTitle(value)
        label.Text = tostring(value)
    end
    return handle
end

function Section:addParagraph(titleOrOptions, description)
    local title, options = normalizeTitle(titleOrOptions, "Paragraph")
    description = description or options.description or ""
    local ui = self.page.library
    local row = ui:_makePanel(self.container, "Paragraph", 52)
    local heading = makeText(row, title, 12, ui.Theme.TextColor, Enum.Font.GothamSemibold)
    heading.Name = "Title"
    heading.Position = UDim2.new(0, 10, 0, 6)
    heading.Size = UDim2.new(1, -20, 0, 16)
    local body = makeText(row, description, 11, ui.Theme.TextColor, Enum.Font.Gotham)
    body.Name = "Description"
    body.TextTransparency = 0.22
    body.TextWrapped = true
    body.TextYAlignment = Enum.TextYAlignment.Top
    body.Position = UDim2.new(0, 10, 0, 24)
    body.Size = UDim2.new(1, -20, 0, 18)
    ui:_bindTheme(heading, "TextColor3", "TextColor")
    ui:_bindTheme(body, "TextColor3", "TextColor")

    local function fit()
        local width = math.max(100, row.AbsoluteSize.X - 20)
        local bounds = TextService:GetTextSize(body.Text, body.TextSize, body.Font, Vector2.new(width, 1000))
        body.Size = UDim2.new(1, -20, 0, math.max(18, bounds.Y))
        row.Size = UDim2.new(1, 0, 0, math.max(52, bounds.Y + 34))
    end
    ui:_connect(row:GetPropertyChangedSignal("AbsoluteSize"), fit)
    fit()

    local handle = self:_makeHandle(title, row, "Paragraph")
    function handle:Set(value)
        body.Text = tostring(value or "")
        fit()
    end
    function handle:Get()
        return body.Text
    end
    function handle:SetTitle(value)
        heading.Text = tostring(value or "")
    end
    return handle
end

function Section:addSeparator()
    local ui = self.page.library
    local line = create("Frame", self.container, {
        Name = "Separator",
        BackgroundColor3 = ui.Theme.LightContrast,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 1),
    })
    ui:_bindTheme(line, "BackgroundColor3", "LightContrast")
    local handle = self:_makeHandle("Separator", line, "Separator")
    return handle
end

function Section:addButton(titleOrOptions, callback)
    local title, options = normalizeTitle(titleOrOptions, "Button")
    callback = callback or options.callback
    local ui = self.page.library

    -- Original Venyx module surface: a 30px ImageButton using the sliced
    -- DarkContrast image rather than a rounded Frame/TextButton combination.
    local button = createVenyxModule(self.container, "Button", 30, ui.Theme.DarkContrast)
    ui:_bindTheme(button, "ImageColor3", "DarkContrast")

    local label = makeText(button, title, 12, ui.Theme.TextColor, Enum.Font.Gotham)
    label.Name = "Title"
    label.Size = UDim2.new(1, 0, 1, 0)
    label.ZIndex = 3
    label.TextTransparency = 0.1
    label.TextXAlignment = Enum.TextXAlignment.Center
    ui:_bindTheme(label, "TextColor3", "TextColor")

    local buttonIconValue = options.icon
    local iconExplicit = options.icon ~= nil
    if buttonIconValue == nil and ui._assetSettings and ui._assetSettings.ButtonIcons then
        buttonIconValue = ui._assetSettings.ButtonIcons[title]
    end

    local handle = self:_makeHandle(title, button, "Button")
    handle._callback = callback
    handle._titleLabel = label
    handle._iconExplicit = iconExplicit
    if options.cooldown ~= nil then handle.Options.cooldown = tonumber(options.cooldown) or 0 end
    if buttonIconValue ~= nil then ui:_setButtonIcon(handle, buttonIconValue) end
    local debounce = false

    function handle:Press()
        if debounce or self._destroyed or not button.Parent then return false end

        debounce = true
        venyxPop(button, 10)

        -- [OPT:UX][OPT:GPU] Lazy bright-green outline flash on click (created on first press).
        local flashStroke = button:FindFirstChild("PressGlowStroke")
        if not flashStroke then
            flashStroke = create("UIStroke", button, {
                Name = "PressGlowStroke",
                Color = ui.Theme.ModernAccent,
                Thickness = 1.5,
                Transparency = 1,
                ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            })
        end
        flashStroke.Color = ui.Theme.ModernAccent
        flashStroke.Transparency = 0
        tween(flashStroke, 0.35, { Transparency = 1 })

        label.TextSize = 0
        tween(label, 0.2, { TextSize = 14 })

        if type(self._callback) == "function" then safeCall(self._callback) end

        local cooldown = (type(self.Options) == "table" and tonumber(self.Options.cooldown)) or 0
        task.delay(0.2, function()
            if button.Parent then tween(label, 0.2, { TextSize = 12 }) end
            if cooldown <= 0.2 then debounce = false end
        end)
        if cooldown > 0.2 then
            task.delay(cooldown, function()
                debounce = false
            end)
        end

        return true
    end

    function handle:Update(nextOptions)
        nextOptions = nextOptions or {}
        if nextOptions.title ~= nil then
            label.Text = tostring(nextOptions.title)
            self.Options.title = tostring(nextOptions.title)
            if not self._iconExplicit then
                local mappedIcon = ui._assetSettings and ui._assetSettings.ButtonIcons
                    and ui._assetSettings.ButtonIcons[self.Options.title]
                ui:_setButtonIcon(self, mappedIcon)
            end
        end
        if nextOptions.callback ~= nil then self._callback = nextOptions.callback end
        return self
    end

    bindSubtleHover(ui, button, handle)
    handle:_track(button.MouseButton1Click:Connect(function()
        handle:Press()
    end))

    return handle
end

function Section:addToggle(titleOrOptions, defaultValue, callback)
    local title, options = normalizeTitle(titleOrOptions, "Toggle")
    if type(titleOrOptions) == "table" then
        defaultValue = options.toggled
        if defaultValue == nil then defaultValue = options.default end
        callback = options.callback
    end

    local ui = self.page.library
    local value = defaultValue == true
    local row = createVenyxModule(self.container, "Toggle", 30, ui.Theme.DarkContrast)
    ui:_bindTheme(row, "ImageColor3", "DarkContrast")

    local label = makeText(row, title, 12, ui.Theme.TextColor, Enum.Font.Gotham)
    label.Name = "Title"
    label.AnchorPoint = Vector2.new(0, 0.5)
    label.Position = UDim2.new(0, 10, 0.5, 1)
    label.Size = UDim2.new(0.5, 0, 1, 0)
    label.ZIndex = 3
    label.TextTransparency = 0.1
    label.TextXAlignment = Enum.TextXAlignment.Left
    ui:_bindTheme(label, "TextColor3", "TextColor")

    -- The original toggle is an image-sliced 40x16 track with an image-sliced
    -- white indicator, not a rounded modern switch or a color-changing pill.
    local track = create("ImageLabel", row, {
        Name = "Button",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(1, -50, 0.5, -8),
        Size = UDim2.new(0, 40, 0, 16),
        ZIndex = 2,
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = ui.Theme.LightContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
    })
    ui:_bindTheme(track, "ImageColor3", "LightContrast")

    local knob = create("ImageLabel", track, {
        Name = "Frame",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        -- Start in the original "In" position; the initial state update below
        -- moves it to "Out" when the default value is true.
        Position = UDim2.new(0, 2, 0.5, -6),
        Size = UDim2.new(1, -22, 1, -4),
        ZIndex = 2,
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = value and ui.Theme.ModernAccent or ui.Theme.TextColor,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
    })

    local handle = self:_makeHandle(title, row, "Boolean", options)
    handle._callback = callback
    handle._defaultValue = value
    local renderToken = 0

    local function render(nextValue)
        renderToken = renderToken + 1
        local thisToken = renderToken
        local destination = nextValue and UDim2.new(0, 20, 0.5, -6)
            or UDim2.new(0, 2, 0.5, -6)

        -- [OPT:UX] Toggle knob smoothly animates to green when ON and back to Theme.TextColor when OFF.
        local targetKnobColor = nextValue and ui.Theme.ModernAccent or ui.Theme.TextColor
        tween(knob, 0.2, {
            Size = UDim2.new(1, -22, 1, -9),
            Position = destination + UDim2.new(0, 0, 0, 2.5),
            ImageColor3 = targetKnobColor,
        })

        task.delay(0.1, function()
            if thisToken ~= renderToken or not knob.Parent then return end
            tween(knob, 0.1, {
                Size = UDim2.new(1, -22, 1, -4),
                Position = destination,
                ImageColor3 = targetKnobColor,
            })
        end)
    end

    local function updateFromCallback(nextTitle, nextValue)
        if nextTitle ~= nil then label.Text = tostring(nextTitle) end
        if nextValue ~= nil then
            value = nextValue == true
            render(value)
        end
    end

    function handle:Get()
        return value
    end

    function handle:Set(nextValue, silent)
        value = nextValue == true
        render(value)
        if not silent then safeCall(self._callback, value) end
        return value
    end

    function handle:updateToggle(nextTitle, nextValue)
        updateFromCallback(nextTitle, nextValue)
        return self
    end

    function handle:Update(nextOptions)
        nextOptions = nextOptions or {}
        if nextOptions.title ~= nil then
            label.Text = tostring(nextOptions.title)
            self.Options.title = tostring(nextOptions.title)
        end
        if nextOptions.callback ~= nil then self._callback = nextOptions.callback end
        if nextOptions.toggled ~= nil then
            self:Set(nextOptions.toggled)
        elseif nextOptions.value ~= nil then
            self:Set(nextOptions.value)
        end
        return self
    end

    -- [OPT:GPU] Snap knob to initial state directly without spawning 2 unnecessary startup tweens.
    knob.Position = value and UDim2.new(0, 20, 0.5, -6) or UDim2.new(0, 2, 0.5, -6)
    knob.ImageColor3 = value and ui.Theme.ModernAccent or ui.Theme.TextColor

    handle:_track(row.MouseButton1Click:Connect(function()
        handle:Set(not value)
    end))

    return handle
end

-- Convenience control that directly toggles this UI's responsive/touch support.
-- Signature: section:addMobileSupportToggle(title, defaultValue, callback)
-- Or: section:addMobileSupportToggle({ title = "Mobile Support", default = true, callback = fn })
function Section:addMobileSupportToggle(titleOrOptions, defaultValue, callback)
    local title, options = normalizeTitle(titleOrOptions, "Mobile Support")
    local ui = self.page.library

    if type(titleOrOptions) == "table" then
        defaultValue = options.default
        if defaultValue == nil then defaultValue = options.toggled end
        callback = options.callback
    end

    if defaultValue == nil then defaultValue = ui._mobileEnabled == true end

    options.title = title
    options.default = defaultValue
    options.toggled = defaultValue
    options.callback = function(enabled)
        ui:EnableMobileSupport(enabled)
        safeCall(callback, enabled)
    end
    local handle = self:addToggle(options)

    ui:EnableMobileSupport(defaultValue == true)
    return handle
end

Section.AddMobileSupportToggle = Section.addMobileSupportToggle

function Section:addTextbox(titleOrOptions, defaultValue, callback)
    local title, options = normalizeTitle(titleOrOptions, "Text Box")
    if type(titleOrOptions) == "table" then
        defaultValue = options.default or ""
        callback = options.callback
    end
    local ui = self.page.library
    local value = tostring(defaultValue or "")
    local row = ui:_makePanel(self.container, "Textbox", 30)
    local label = makeText(row, title, 11, ui.Theme.TextColor)
    label.Name = "Title"
    label.Position = UDim2.new(0, 10, 0, 0)
    label.Size = UDim2.new(0.48, -10, 1, 0)
    ui:_bindTheme(label, "TextColor3", "TextColor")
    -- [OPT:FIX][OPT:AI-NOTE] Textbox right-pill geometry:
    --   Row height = 30px, pill height = 16px.
    --   With AnchorPoint = (1, 0.5), the pill's RIGHT-CENTER is placed at Position:
    --     X = (1, -10) -> 10px padding from right edge (matches addToggle track).
    --     Y = (0.5, 0) -> exact vertical center (top = 7px, bottom = 23px).
    --   DO NOT use (1, -110, 0.5, -8) with AnchorPoint (1, 0.5):
    --     -110 shifts the box 100px into the middle of the row, and -8 pushes it to Y = 0 (top edge).
    --   ClipsDescendants = true keeps long text inside the rounded pill without overflowing.
    label.TextTruncate = Enum.TextTruncate.AtEnd
    local boxSurface = create("ImageLabel", row, {
        Name = "InputSurface",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.new(0, 100, 0, 16),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = ui.Theme.LightContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        ZIndex = 4,
    })
    ui:_bindTheme(boxSurface, "ImageColor3", "LightContrast")
    local box = create("TextBox", boxSurface, {
        Name = "Input",
        Position = UDim2.new(0, 4, 0, 0),
        Size = UDim2.new(1, -8, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClearTextOnFocus = false,
        Font = Enum.Font.Gotham,
        Text = value,
        PlaceholderText = "Enter text...",
        TextColor3 = ui.Theme.TextColor,
        PlaceholderColor3 = SEMANTIC.Placeholder,
        TextSize = 10,
        TextWrapped = false,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextXAlignment = Enum.TextXAlignment.Center,
        ZIndex = 5,
    })
    ui:_bindTheme(box, "TextColor3", "TextColor")
    local handle = self:_makeHandle(title, row, "String", options)
    handle._callback = callback
    handle._defaultValue = value
    handle._suppressTextCallback = false
    function handle:Get() return box.Text end
    function handle:Set(nextValue, silent)
        self._suppressTextCallback = true
        box.Text = tostring(nextValue or "")
        value = box.Text
        self._suppressTextCallback = false
        if not silent then safeCall(self._callback, box.Text) end
        return box.Text
    end
    function handle:Update(nextOptions)
        nextOptions = nextOptions or {}
        if nextOptions.title then label.Text = tostring(nextOptions.title) end
        if nextOptions.callback then self._callback = nextOptions.callback end
        if nextOptions.default ~= nil then self:Set(nextOptions.default, true) end
        return self
    end
    handle:_track(box.Focused:Connect(function()
        -- [OPT:FIX] Keep Position fixed; only animate width to prevent left-jump.
        tween(boxSurface, 0.2, {
            Size = UDim2.new(0, 200, 0, 16),
        })
        box.TextXAlignment = Enum.TextXAlignment.Left
    end))
    handle:_track(box:GetPropertyChangedSignal("Text"):Connect(function()
        value = box.Text
        if box:IsFocused() and not handle._suppressTextCallback then safeFire(handle._callback, box.Text) end
    end))
    handle:_track(box.FocusLost:Connect(function(enterPressed)
        value = box.Text
        box.TextXAlignment = Enum.TextXAlignment.Center
        tween(boxSurface, 0.2, {
            Size = UDim2.new(0, 100, 0, 16),
        })
        safeFire(handle._callback, value, true)
    end))
    return handle
end

function Section:addKeybind(titleOrOptions, key, callback, changedCallback)
    local title, options = normalizeTitle(titleOrOptions, "Keybind")
    local gameProcessedEvent = false
    local holdMode = false
    local holdThreshold = 0.2
    if type(titleOrOptions) == "table" then
        key = options.key or Enum.KeyCode.Unknown
        callback = options.callback
        changedCallback = options.changedCallback
        gameProcessedEvent = options.gameProcessedEvent == true
        holdMode = options.hold == true
        holdThreshold = math.max(0.05, tonumber(options.holdThreshold) or 0.2)
    end
    local ui = self.page.library
    local currentKey = typeof(key) == "EnumItem" and key or Enum.KeyCode.Unknown
    local row = ui:_makePanel(self.container, "Keybind", 30)
    local label = makeText(row, title, 11, ui.Theme.TextColor)
    label.Name = "Title"
    label.Position = UDim2.new(0, 10, 0, 0)
    label.Size = UDim2.new(1, -120, 1, 0)
    ui:_bindTheme(label, "TextColor3", "TextColor")
    -- [OPT:FIX][OPT:AI-NOTE] Keybind right-pill geometry (same rule as Textbox):
    --   Both keySurface and keyButton share AnchorPoint = (1, 0.5) and Position = (1, -10, 0.5, 0)
    --   so the pill stays right-aligned and vertically centered inside the 30px row.
    --   DO NOT use (1, -110, 0.5, -8) here (shifts left and hugs top edge).
    label.TextTruncate = Enum.TextTruncate.AtEnd
    local keyButton = create("TextButton", row, {
        Name = "Key",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.new(0, 100, 0, 16),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Font = Enum.Font.GothamSemibold,
        Text = currentKey == Enum.KeyCode.Unknown and "None" or currentKey.Name,
        TextColor3 = ui.Theme.TextColor,
        TextSize = 10,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 5,
    })
    local keySurface = create("ImageLabel", row, {
        Name = "KeySurface",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.new(0, 100, 0, 16),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = ui.Theme.LightContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        ZIndex = 4,
    })
    ui:_bindTheme(keySurface, "ImageColor3", "LightContrast")
    ui:_bindTheme(keyButton, "TextColor3", "TextColor")

    local handle = self:_makeHandle(title, row, "KeyCode", options)
    handle._callback = callback
    handle._defaultValue = currentKey
    handle._changedCallback = changedCallback
    handle._gameProcessedEvent = gameProcessedEvent
    handle._holdMode = holdMode
    handle._holdThreshold = holdThreshold
    handle._holding = false
    handle._holdToken = 0
    function handle:Get() return currentKey end
    -- [OPT:CPU] Maintain O(1) keybind lookup map keyed by Enum.KeyCode.
    local function unbindKeyMap(oldKey)
        if oldKey and oldKey ~= Enum.KeyCode.Unknown and ui._keybindMap then
            local bucket = ui._keybindMap[oldKey]
            if bucket then
                bucket[handle] = nil
                if next(bucket) == nil then ui._keybindMap[oldKey] = nil end
            end
        end
    end
    local function bindKeyMap(newKey)
        if newKey and newKey ~= Enum.KeyCode.Unknown and ui._keybindMap then
            local bucket = ui._keybindMap[newKey]
            if not bucket then
                bucket = {}
                ui._keybindMap[newKey] = bucket
            end
            bucket[handle] = true
        end
    end

    function handle:Set(nextKey, silent)
        local valid = typeof(nextKey) == "EnumItem"
            and (nextKey.EnumType == Enum.KeyCode or nextKey.EnumType == Enum.UserInputType)
        if not valid then nextKey = Enum.KeyCode.Unknown end
        unbindKeyMap(currentKey)
        currentKey = nextKey
        bindKeyMap(currentKey)
        keyButton.Text = currentKey == Enum.KeyCode.Unknown and "None" or currentKey.Name
        if not silent then safeFire(self._changedCallback, currentKey) end
    end
    function handle:Update(nextOptions)
        nextOptions = nextOptions or {}
        if nextOptions.title then label.Text = tostring(nextOptions.title) end
        if nextOptions.callback then self._callback = nextOptions.callback end
        if nextOptions.changedCallback then self._changedCallback = nextOptions.changedCallback end
        if nextOptions.gameProcessedEvent ~= nil then
            self._gameProcessedEvent = nextOptions.gameProcessedEvent == true
        end
        if nextOptions.key then self:Set(nextOptions.key, true) end
        return self
    end
    handle:_track(keyButton.Activated:Connect(function()
        ui._waitingKeybind = handle
        keyButton.Text = "Press key..."
    end))
    -- [OPT:MEMORY] Remove destroyed keybinds from both ui._keybinds and O(1) ui._keybindMap.
    local origKeybindDestroy = handle.Destroy
    function handle:Destroy()
        unbindKeyMap(currentKey)
        for index = #ui._keybinds, 1, -1 do
            if ui._keybinds[index] == self then
                table.remove(ui._keybinds, index)
                break
            end
        end
        origKeybindDestroy(self)
    end
    bindKeyMap(currentKey)
    table.insert(ui._keybinds, handle)
    return handle
end

local function colorToHex(color)
    return string.format("#%02X%02X%02X",
        math.floor(color.R * 255 + 0.5),
        math.floor(color.G * 255 + 0.5),
        math.floor(color.B * 255 + 0.5))
end

local function hexToColor(text)
    local hex = tostring(text or ""):gsub("#", "")
    if #hex ~= 6 or not hex:match("^%x%x%x%x%x%x$") then return nil end
    return Color3.fromRGB(
        tonumber(hex:sub(1, 2), 16),
        tonumber(hex:sub(3, 4), 16),
        tonumber(hex:sub(5, 6), 16))
end

function Section:addSlider(titleOrOptions, defaultValue, minValue, maxValue, callback)
    local title, options = normalizeTitle(titleOrOptions, "Slider")
    if type(titleOrOptions) == "table" then
        minValue = options.min
        maxValue = options.max
        defaultValue = options.value
        if defaultValue == nil then defaultValue = options.default end
        callback = options.callback
    end
    local minimum = tonumber(minValue) or 0
    local maximum = tonumber(maxValue) or 100
    if maximum <= minimum then maximum = minimum + 1 end
    -- Luau string.format does not support the C-style dynamic precision form %.*f.
    -- Keep precision as an integer and build a normal format string instead.
    local precision = math.floor(math.max(0, math.min(6, tonumber(options.precision) or 0)))
    local step = math.max(tonumber(options.step) or (10 ^ -precision), 0.000001)
    local ui = self.page.library
    local value = math.clamp(tonumber(defaultValue) or minimum, minimum, maximum)

    local slider = createVenyxModule(self.container, "Slider", 50, ui.Theme.DarkContrast)
    ui:_bindTheme(slider, "ImageColor3", "DarkContrast")
    local label = makeText(slider, title, 12, ui.Theme.TextColor, Enum.Font.Gotham)
    label.Name = "Title"
    label.Position = UDim2.new(0, 10, 0, 6)
    label.Size = UDim2.new(0.5, 0, 0, 16)
    label.TextTransparency = 0.1
    label.ZIndex = 3
    ui:_bindTheme(label, "TextColor3", "TextColor")

    local valueBox = create("TextBox", slider, {
        Name = "TextBox",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(1, -40, 0, 6),
        Size = UDim2.new(0, 30, 0, 16),
        ZIndex = 3,
        ClearTextOnFocus = false,
        Font = Enum.Font.GothamSemibold,
        Text = tostring(value),
        TextColor3 = ui.Theme.TextColor,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Right,
    })
    ui:_bindTheme(valueBox, "TextColor3", "TextColor")

    local track = create("ImageLabel", slider, {
        Name = "Bar",
        Active = true,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 10, 0, 28),
        Size = UDim2.new(1, -20, 0, 16),
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = ui.Theme.LightContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        ZIndex = 3,
    })
    ui:_bindTheme(track, "ImageColor3", "LightContrast")
    local fill = create("ImageLabel", track, {
        Name = "Fill",
        BackgroundTransparency = 1,
        Size = UDim2.new(0, 0, 0, 4),
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 0, 0.5, 0),
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = ui.Theme.TextColor,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        ZIndex = 4,
    })
    ui:_bindTheme(fill, "ImageColor3", "TextColor")
    local circle = create("ImageLabel", fill, {
        Name = "Circle",
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundTransparency = 1,
        Image = CLASSIC_ASSETS.SliderCircle,
        ImageColor3 = ui.Theme.TextColor,
        ImageTransparency = 1,
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.new(0, 10, 0, 10),
        ZIndex = 5,
    })
    ui:_bindTheme(circle, "ImageColor3", "TextColor")

    local handle = self:_makeHandle(title, slider, "Number", options)
    handle._callback = callback
    handle._defaultValue = value
    local dragging = false
    local dragType
    local activeTouch
    local function normalize(nextValue)
        local clamped = math.clamp(tonumber(nextValue) or minimum, minimum, maximum)
        local snapped = minimum + math.floor(((clamped - minimum) / step) + 0.5) * step
        return math.clamp(trimNumber(snapped), minimum, maximum)
    end
    local function render(silent, animated)
        local ratio = math.clamp((value - minimum) / (maximum - minimum), 0, 1)
        valueBox.Text = formatSliderValue(value, precision)
        local duration = animated == false and 0 or 0.1
        tween(fill, duration, { Size = UDim2.new(ratio, 0, 0, 4) })
        tween(circle, duration, { ImageTransparency = dragging and 0 or 1 })
        if not silent then safeCall(handle._callback, value) end
    end
    local function setFromX(x)
        local width = math.max(track.AbsoluteSize.X, 1)
        local ratio = math.clamp((x - track.AbsolutePosition.X) / width, 0, 1)
        value = normalize(minimum + ((maximum - minimum) * ratio))
        render(false, true)
    end
    -- [OPT:INPUT] Lazy drag listeners: InputChanged/InputEnded are connected ONLY while dragging.
    -- Eliminates idle mousemove callbacks across all sliders.
    local sliderChangedConn, sliderEndedConn
    local function stopSliderDrag()
        dragging, dragType, activeTouch = false, nil, nil
        if sliderChangedConn then sliderChangedConn:Disconnect(); sliderChangedConn = nil end
        if sliderEndedConn then sliderEndedConn:Disconnect(); sliderEndedConn = nil end
    end

    local function startSliderDrag(nextType, touchObj, x)
        stopSliderDrag()
        dragging, dragType, activeTouch = true, nextType, touchObj
        setFromX(x)
        tween(circle, 0.1, { ImageTransparency = 0 })
        sliderChangedConn = UserInputService.InputChanged:Connect(function(changed)
            if not dragging then return end
            if dragType == "Mouse" and changed.UserInputType == Enum.UserInputType.MouseMovement then
                setFromX(changed.Position.X)
            elseif dragType == "Touch" and changed.UserInputType == Enum.UserInputType.Touch
                and changed == activeTouch then
                setFromX(changed.Position.X)
            end
        end)
        sliderEndedConn = UserInputService.InputEnded:Connect(function(ended)
            local isEnd = (dragType == "Mouse" and ended.UserInputType == Enum.UserInputType.MouseButton1)
                or (dragType == "Touch" and ended.UserInputType == Enum.UserInputType.Touch and ended == activeTouch)
            if isEnd then
                stopSliderDrag()
                task.delay(0.5, function()
                    if circle.Parent and not dragging then tween(circle, 0.2, { ImageTransparency = 1 }) end
                end)
            end
        end)
    end

    handle:_track(track.InputBegan:Connect(function(inputObject)
        if inputObject.UserInputType == Enum.UserInputType.MouseButton1 then
            startSliderDrag("Mouse", nil, inputObject.Position.X)
        elseif inputObject.UserInputType == Enum.UserInputType.Touch then
            startSliderDrag("Touch", inputObject, inputObject.Position.X)
        end
    end))
    local origSliderDestroy = handle.Destroy
    function handle:Destroy()
        stopSliderDrag()
        origSliderDestroy(self)
    end
    handle:_track(valueBox.FocusLost:Connect(function()
        local parsed = tonumber(valueBox.Text)
        if parsed then
            value = normalize(parsed)
            render(false, true)
        else
            render(true, false)
        end
    end))
    function handle:Get() return value end
    function handle:Set(nextValue, silent)
        value = normalize(nextValue)
        render(silent == true, true)
        return value
    end
    function handle:Update(nextOptions)
        nextOptions = nextOptions or {}
        if nextOptions.title then label.Text = tostring(nextOptions.title) end
        if nextOptions.callback ~= nil then self._callback = nextOptions.callback end
        if nextOptions.value ~= nil then self:Set(nextOptions.value) end
        return self
    end
    render(true, false)
    return handle
end

Section.addAnimatedSlider = Section.addSlider

local function parseDropdownArgs(titleOrOptions, list, defaultValue, callback, multiple)
    local title, options = normalizeTitle(titleOrOptions, multiple and "Multi Dropdown" or "Dropdown")
    if type(titleOrOptions) == "table" then
        list = options.list or options.backuplist or {}
        defaultValue = options.default
        callback = options.callback
        multiple = options.multi == true or multiple
    end
    return title, list or {}, defaultValue, callback, multiple
end

function Section:_addDropdown(titleOrOptions, list, defaultValue, callback, multiple, searchable)
    local title, items, default, onChanged, multi = parseDropdownArgs(titleOrOptions, list, defaultValue, callback, multiple)
    multiple = multi
    local ui = self.page.library
    local selected = {}
    if multiple then
        if type(default) == "table" then
            for _, value in ipairs(default) do selected[tostring(value)] = value end
        end
    elseif default ~= nil then
        selected[tostring(default)] = default
    end

    local row = create("Frame", self.container, {
        Name = multiple and "MultiDropdown" or "Dropdown",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 30),
        ClipsDescendants = true,
        ZIndex = 2,
    })
    local header = create("ImageButton", row, {
        Name = "Search",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 30),
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = ui.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        AutoButtonColor = false,
        ZIndex = 3,
    })
    ui:_bindTheme(header, "ImageColor3", "DarkContrast")
    local titleBox = create("TextLabel", header, {
        Name = "TextBox",
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 10, 0, 0),
        Size = UDim2.new(1, -42, 1, 0),
        Font = Enum.Font.Gotham,
        Text = title,
        TextColor3 = ui.Theme.TextColor,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        ZIndex = 4,
    })
    ui:_bindTheme(titleBox, "TextColor3", "TextColor")
    local arrow = create("ImageLabel", header, {
        Name = "Arrow",
        BackgroundTransparency = 1,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.new(0, 10, 0, 10),
        Image = "rbxassetid://5012539403",
        ImageColor3 = ui.Theme.TextColor,
        ZIndex = 4,
    })
    ui:_bindTheme(arrow, "ImageColor3", "TextColor")

    local searchSurface = create("ImageLabel", row, {
        Name = "SearchSurface",
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 34),
        Size = UDim2.new(1, 0, 0, 28),
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = ui.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        Visible = false,
        ZIndex = 3,
    })
    ui:_bindTheme(searchSurface, "ImageColor3", "DarkContrast")
    local search = create("TextBox", searchSurface, {
        Name = "Filter",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 10, 0, 0),
        Size = UDim2.new(1, -20, 1, 0),
        ClearTextOnFocus = false,
        Font = Enum.Font.Gotham,
        Text = "",
        PlaceholderText = searchable and "Search..." or "Select an option...",
        TextColor3 = ui.Theme.TextColor,
        PlaceholderColor3 = SEMANTIC.Placeholder,
        TextSize = 11,
        ZIndex = 4,
    })
    ui:_bindTheme(search, "TextColor3", "TextColor")

    local optionsFrame = create("ScrollingFrame", row, {
        Name = "List",
        Active = true,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 0, 0, 66),
        Size = UDim2.new(1, 0, 0, 90),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollBarThickness = 0,
        Visible = false,
        ZIndex = 3,
    })
    local optionLayout = create("UIListLayout", optionsFrame, {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 4),
    })
    -- [OPT:SCALE][OPT:GC] Lazy Dropdown (> 32 items): skips creating option rows until first open,
    -- and reuses existing rows via _rebindOption on Refresh/Update (zero churn).
    local DROPDOWN_LAZY_THRESHOLD = 32
    local optionsBuilt = false
    local opened = false
    local generation = 0
    local optionConnections = {}
    local visibleOptionCount = 0
    local handle = self:_makeHandle(title, row, multiple and "Table" or "String", type(titleOrOptions) == "table" and titleOrOptions or nil)
    handle._callback = onChanged

    local function selectedArray()
        local result = {}
        for _, option in ipairs(items) do
            local value = selected[tostring(option)]
            if value ~= nil then table.insert(result, value) end
        end
        return result
    end
    local function selectionText()
        if multiple then
            local values = selectedArray()
            if #values == 0 then return "None" end
            local result = {}
            for index = 1, math.min(#values, 3) do
                table.insert(result, tostring(values[index]))
            end
            if #values > 3 then table.insert(result, "+" .. tostring(#values - 3)) end
            return table.concat(result, ", ")
        end
        for _, option in ipairs(items) do
            if selected[tostring(option)] ~= nil then return tostring(option) end
        end
        return "None"
    end
    local function updateHeader()
        titleBox.Text = title .. "  |  " .. selectionText()
        tween(arrow, 0.3, { Rotation = opened and 180 or 0 })
    end
    local function fireChanged()
        if multiple then safeCall(handle._callback, selectedArray())
        else safeCall(handle._callback, handle:Get()) end
    end
    local redraw
    local ensureOptionsBuilt
    local function setOpen(nextOpen)
        opened = nextOpen == true
        generation = generation + 1
        local current = generation
        updateHeader()
        if opened then
            if ensureOptionsBuilt then ensureOptionsBuilt() end
            searchSurface.Visible = searchable
            if not searchable then
                searchSurface.Visible = true
                search.PlaceholderText = "Choose an option..."
            end
            optionsFrame.Visible = true
            row.Size = UDim2.new(1, 0, 0, 30)
            searchSurface.Position = UDim2.new(0, 0, 0, 39)
            optionsFrame.Position = UDim2.new(0, 0, 0, 69)
            redraw()
            local visibleRows = math.min(visibleOptionCount, 3)
            tween(row, 0.3, { Size = UDim2.new(1, 0, 0, 66 + visibleRows * 34) })
            tween(searchSurface, 0.3, { Position = UDim2.new(0, 0, 0, 34) })
            tween(optionsFrame, 0.3, { Position = UDim2.new(0, 0, 0, 66) })
        else
            search:ReleaseFocus()
            tween(row, 0.3, { Size = UDim2.new(1, 0, 0, 30) })
            task.delay(0.31, function()
                if generation == current and not opened and row.Parent then
                    searchSurface.Visible = false
                    optionsFrame.Visible = false
                end
            end)
        end
    end
    -- [OPT:GC] Build dropdown option rows once; search filtering only toggles Visible (0 Instance churn).
    local optionEntries = {}
    local emptyLabel = makeText(optionsFrame, "No results", 11, ui.Theme.TextColor)
    emptyLabel.Size = UDim2.new(1, -12, 0, 24)
    emptyLabel.Position = UDim2.new(0, 8, 0, 0)
    emptyLabel.LayoutOrder = 999999
    emptyLabel.Visible = false
    ui:_bindTheme(emptyLabel, "TextColor3", "TextColor")

    local function clearOptions()
        disconnectMany(optionConnections)
        for _, entry in ipairs(optionEntries) do
            if entry.button and entry.button.Parent then entry.button:Destroy() end
        end
        table.clear(optionEntries)
        optionsBuilt = false
    end

    local function refreshOptionVisuals()
        for _, entry in ipairs(optionEntries) do
            if entry.active then
                local isSelected = selected[entry.textValue] ~= nil
                local prefix = multiple and (isSelected and "[x] " or "[ ] ") or (isSelected and "• " or "")
                entry.label.Text = prefix .. entry.textValue
                local themeKey = isSelected and "LightContrast" or "DarkContrast"
                if entry.themeKey ~= themeKey then
                    entry.themeKey = themeKey
                    entry.button.ImageColor3 = ui.Theme[themeKey]
                    ui:_bindTheme(entry.button, "ImageColor3", themeKey)
                end
            end
        end
    end

    local function rebindOption(entry, index, option)
        local textValue = tostring(option)
        local isSelected = selected[textValue] ~= nil
        local prefix = multiple and (isSelected and "[x] " or "[ ] ") or (isSelected and "• " or "")
        local themeKey = isSelected and "LightContrast" or "DarkContrast"
        entry.option = option
        entry.textValue = textValue
        entry.lowerText = textValue:lower()
        entry.active = true
        entry.button.LayoutOrder = index
        entry.button.Visible = true
        entry.label.Text = prefix .. textValue
        if entry.themeKey ~= themeKey then
            entry.themeKey = themeKey
            entry.button.ImageColor3 = ui.Theme[themeKey]
            ui:_bindTheme(entry.button, "ImageColor3", themeKey)
        end
    end

    local function rebuildOptions()
        local itemCount = #items
        for index = 1, itemCount do
            local option = items[index]
            local entry = optionEntries[index]
            if entry then
                rebindOption(entry, index, option)
            else
                local textValue = tostring(option)
                local isSelected = selected[textValue] ~= nil
                local prefix = multiple and (isSelected and "[x] " or "[ ] ") or (isSelected and "• " or "")
                local themeKey = isSelected and "LightContrast" or "DarkContrast"
                local optionButton = create("ImageButton", optionsFrame, {
                    Name = "Option_" .. tostring(index),
                    BackgroundTransparency = 1,
                    BorderSizePixel = 0,
                    Size = UDim2.new(1, 0, 0, 30),
                    Image = CLASSIC_ASSETS.Module,
                    ImageColor3 = ui.Theme[themeKey],
                    ScaleType = Enum.ScaleType.Slice,
                    SliceCenter = CLASSIC_SLICE,
                    AutoButtonColor = false,
                    LayoutOrder = index,
                    ZIndex = 4,
                })
                ui:_bindTheme(optionButton, "ImageColor3", themeKey)
                local optionText = makeText(optionButton, prefix .. textValue, 11, ui.Theme.TextColor)
                optionText.Position = UDim2.new(0, 10, 0, 0)
                optionText.Size = UDim2.new(1, -20, 1, 0)
                optionText.ZIndex = 5
                ui:_bindTheme(optionText, "TextColor3", "TextColor")
                local newEntry = {
                    button = optionButton,
                    label = optionText,
                    textValue = textValue,
                    lowerText = textValue:lower(),
                    option = option,
                    themeKey = themeKey,
                    active = true,
                }
                optionEntries[index] = newEntry
                table.insert(optionConnections, optionButton.Activated:Connect(function()
                    if not newEntry.active then return end
                    local curText = newEntry.textValue
                    local curOpt = newEntry.option
                    if multiple then
                        if selected[curText] ~= nil then selected[curText] = nil else selected[curText] = curOpt end
                        updateHeader()
                        refreshOptionVisuals()
                        fireChanged()
                    else
                        selected = { [curText] = curOpt }
                        updateHeader()
                        refreshOptionVisuals()
                        setOpen(false)
                        fireChanged()
                    end
                end))
            end
        end
        -- Hide surplus pooled rows without destroying Instances.
        for index = itemCount + 1, #optionEntries do
            local entry = optionEntries[index]
            entry.active = false
            entry.button.Visible = false
        end
        optionsBuilt = true
    end

    ensureOptionsBuilt = function()
        if not optionsBuilt then rebuildOptions() end
    end

    if #items <= DROPDOWN_LAZY_THRESHOLD then rebuildOptions() end

    redraw = function()
        local query = searchable and search.Text:lower() or ""
        local count = 0
        for _, entry in ipairs(optionEntries) do
            if entry.active then
                local matches = (query == "") or (entry.lowerText:find(query, 1, true) ~= nil)
                entry.button.Visible = matches
                if matches then count = count + 1 end
            else
                entry.button.Visible = false
            end
        end
        emptyLabel.Visible = (count == 0)
        visibleOptionCount = count
        optionsFrame.CanvasSize = UDim2.new(0, 0, 0, count * 34 + 4)
        optionsFrame.Size = UDim2.new(1, 0, 0, math.max(24, math.min(count, 3) * 34))
        if opened then tween(row, 0.3, { Size = UDim2.new(1, 0, 0, 66 + math.min(count, 3) * 34) }) end
    end
    handle:_track(header.Activated:Connect(function()
        setOpen(not opened)
    end))
    local searchDebounceToken = 0
    handle:_track(search:GetPropertyChangedSignal("Text"):Connect(function()
        if not opened then return end
        searchDebounceToken += 1
        local tok = searchDebounceToken
        task.delay(0.06, function()
            if tok == searchDebounceToken and opened and not handle._destroyed then
                redraw()
            end
        end)
    end))
    function handle:Get()
        if multiple then return selectedArray() end
        for _, option in ipairs(items) do
            if selected[tostring(option)] ~= nil then return option end
        end
        return nil
    end
    function handle:Set(value, silent)
        selected = {}
        if multiple then
            if type(value) == "table" then
                for _, item in ipairs(value) do selected[tostring(item)] = item end
            end
        elseif value ~= nil then
            selected[tostring(value)] = value
        end
        updateHeader()
        refreshOptionVisuals()
        if opened then redraw() end
        if not silent then fireChanged() end
    end
    function handle:Update(nextOptions)
        nextOptions = nextOptions or {}
        if nextOptions.title then title = tostring(nextOptions.title) end
        if nextOptions.callback ~= nil then self._callback = nextOptions.callback end
        if nextOptions.list then
            items = nextOptions.list
            if opened or optionsBuilt or #items <= DROPDOWN_LAZY_THRESHOLD then rebuildOptions() end
        end
        if nextOptions.default ~= nil then self:Set(nextOptions.default, true) end
        updateHeader()
        if opened then redraw() end
        return self
    end
    function handle:Open() setOpen(true) end
    function handle:Close() setOpen(false) end
    local originalDropdownDestroy = handle.Destroy
    function handle:Destroy()
        disconnectMany(optionConnections)
        originalDropdownDestroy(self)
    end
    updateHeader()
    return handle
end

function Section:addDropdown(titleOrOptions, list, defaultValue, callback)
    return self:_addDropdown(titleOrOptions, list, defaultValue, callback, false, true)
end

function Section:addSearchDropdown(title, list, defaultValue, callback)
    return self:_addDropdown(title, list, defaultValue, callback, false, true)
end

function Section:addMultiDropdown(title, list, defaultValues, callback)
    return self:_addDropdown(title, list, defaultValues, callback, true, true)
end

-- [OPT:GC][OPT:SCALE] Circular Ring-Buffer Console (reuses maxLines TextLabels, 0 Instance churn).
function Section:_flushResize()
    self._resizeQueued = false
    if self._destroyed or not self.outer or not self.outer.Parent or not self.layout then return end
    local page = self.page
    local ui = page and page.library
    if ui and ((ui._batchDepth and ui._batchDepth > 0) or (ui._collapsed and ui._autoSleep) or (ui.focusedPage and ui.focusedPage ~= page and not page._isOverlay)) then
        self._dirtyResize = true
        return
    end
    self._dirtyResize = false
    local contentHeight = self._collapsed and 20 or self.layout.AbsoluteContentSize.Y
    self.container.Size = UDim2.new(1, -16, 0, contentHeight)
    self.outer.Size = UDim2.new(1, -10, 0, math.max(28, contentHeight + 16))
    if page then page:Resize() end
end

function Section:Resize(immediate)
    if immediate then
        self:_flushResize()
        return
    end
    if self._resizeQueued then return end
    self._resizeQueued = true
    task.defer(function()
        if not self._destroyed then self:_flushResize() end
    end)
end

function Section:getModule(info)
    for _, handle in ipairs(self._handles) do
        if handle == info or handle.Instance == info or handle.ConfigKey == info
            or handle.Options.title == info or (handle.Instance and handle.Instance.Name == info) then
            return handle
        end
    end
    for _, module in ipairs(self.modules) do
        if module == info or module.Name == info then
            for _, handle in ipairs(self._handles) do
                if handle.Instance == module then return handle end
            end
        end
    end
    error("No module found under " .. tostring(info))
end

-- Compatibility helpers mirroring source2's public section update methods.
-- They accept a returned control handle, its Instance, ConfigKey or title.
function Section:_resolveModule(moduleOrInfo)
    if type(moduleOrInfo) == "table" and moduleOrInfo.Instance and moduleOrInfo.Update then
        return moduleOrInfo
    end
    return self:getModule(moduleOrInfo)
end

function Section:updateButton(moduleOrInfo, newOpts, ...)
    local handle = self:_resolveModule(moduleOrInfo)
    if handle and handle.Update then
        if newOpts ~= nil then
            handle:Update(newOpts, ...)
        else
            handle:Update(handle.Options)
        end
    end
    return handle
end

function Section:updateToggle(moduleOrInfo, newOpts, ...)
    local handle = self:_resolveModule(moduleOrInfo)
    if handle and handle.Update then
        if newOpts ~= nil then
            handle:Update(newOpts, ...)
        else
            handle:Update(handle.Options)
        end
    end
    return handle
end

function Section:updateTextbox(moduleOrInfo, newOpts, ...)
    local handle = self:_resolveModule(moduleOrInfo)
    if handle and handle.Update then
        if newOpts ~= nil then
            handle:Update(newOpts, ...)
        else
            handle:Update(handle.Options)
        end
    end
    return handle
end

function Section:updateKeybind(moduleOrInfo, newOpts, ...)
    local handle = self:_resolveModule(moduleOrInfo)
    if handle and handle.Update then
        if newOpts ~= nil then
            handle:Update(newOpts, ...)
        else
            handle:Update(handle.Options)
        end
    end
    return handle
end

function Section:updateColorPicker(moduleOrInfo, newOpts, ...)
    local handle = self:_resolveModule(moduleOrInfo)
    if handle and handle.Update then
        if newOpts ~= nil then
            handle:Update(newOpts, ...)
        else
            handle:Update(handle.Options)
        end
    end
    return handle
end

function Section:updateSlider(moduleOrInfo, newOpts, ...)
    local handle = self:_resolveModule(moduleOrInfo)
    if handle and handle.Update then
        if newOpts ~= nil then
            handle:Update(newOpts, ...)
        else
            handle:Update(handle.Options)
        end
    end
    return handle
end

function Section:updateDropdown(moduleOrInfo, newOpts, ...)
    local handle = self:_resolveModule(moduleOrInfo)
    if handle and handle.Update then
        if newOpts ~= nil then
            handle:Update(newOpts, ...)
        else
            handle:Update(handle.Options)
        end
    end
    return handle
end

-- [OPT:SCALE][OPT:CPU] Coalesced & Sleep-Aware Page CanvasSize update.
function Page:_flushResize()
    self._resizeQueued = false
    if self._destroyed or not self.container or not self.container.Parent or not self.layout then return end
    local ui = self.library
    if ui and ((ui._batchDepth and ui._batchDepth > 0) or (ui._collapsed and ui._autoSleep) or (ui.focusedPage and ui.focusedPage ~= self)) then
        self._dirtyResize = true
        return
    end
    self._dirtyResize = false
    self.container.CanvasSize = UDim2.new(0, 0, 0, self.layout.AbsoluteContentSize.Y + 10)
end

function Page:Resize(immediate)
    if immediate then
        self:_flushResize()
        return
    end
    if self._resizeQueued then return end
    self._resizeQueued = true
    task.defer(function()
        if not self._destroyed then self:_flushResize() end
    end)
end

-- [OPT:MEMORY] O(1) disconnect using hash set.
function Venyx.new(options)
    if type(options) == "string" then options = { title = options } end
    options = options or {}
    local player = Players.LocalPlayer
    assert(player, "Venyx.new must be called from a client/client executor context")

    -- [OPT:MEMORY] Re-execute Teardown: cleanly destroys any previous Venyx Modded instance.
    local teardownEnabled = options.teardown ~= false
    local globalEnv = type(getgenv) == "function" and getgenv() or _G
    if teardownEnabled and typeof(globalEnv._venyxTeardownEvent) == "Instance" then
        pcall(function() globalEnv._venyxTeardownEvent:Fire() end)
    end
    local initStartClock = os.clock()
    local title = tostring(options.title or "Venyx")
    local perfMode = tostring(options.performanceMode or "Normal")
    local perfLower = perfMode:lower()
    local resolvedMode = perfLower == "ultra" and "Ultra" or ((perfLower == "performance" or perfLower == "perf") and "Performance" or "Normal")
    local self = setmetatable({
        Version = Venyx.Version,
        Theme = table.clone(DEFAULT_THEME),
        pages = {},
        focusedPage = nil,
        _controls = {},
        _controlIndex = 0,
        _initStartClock = initStartClock,
        _initTime = nil,
        _firstPaintTime = nil,
        _firstPageTime = nil,
        _fullBuildTime = 0,
        _sourceBytes = tonumber(options.sourceBytes or Venyx.SourceBytes) or 0,
        _performanceMode = resolvedMode,
        _frameBudgetMs = resolvedMode == "Ultra" and 8 or (resolvedMode == "Performance" and 6 or 4),
        _defaultVirtualized = false, -- Keep 100% original UI; virtualized must be explicitly set per section
        _autoVirtualizeThreshold = tonumber(options.autoVirtualizeThreshold) or 30,
        _virtualOverscan = resolvedMode == "Ultra" and 2 or (resolvedMode == "Performance" and 3 or 4),
        _chunkTasks = {},
        _overlays = {},
        _virtualSections = {},
        _errors = {},
        _connections = {}, -- [OPT:MEMORY] Hash set { [RBXScriptConnection] = true }
        _themeObjects = setmetatable({}, { __mode = "k" }), -- [OPT:MEMORY] Weak-keyed instance map
        _themeBuckets = {}, -- [OPT:SCALE] Per-key weak buckets for O(K) setTheme()
        _dirtyThemeKeys = {}, -- [OPT:SCALE] Deferred theme repaints while UI is sleeping
        _autoSleep = options.autoSleep ~= false, -- [OPT:SCALE] Skip layout/theme work while hidden
        _autoPrewarm = (options.autoPrewarm == true), -- [OPT:FASTBOOT] Prewarm lazy pages after initial script load
        _prewarmScheduled = false,
        _prewarmRunning = false,
        _prewarmHandle = nil,
        _batchDepth = 0, -- [OPT:SCALE] Supports BeginBatch()/EndBatch() for massive hubs
        _state = {}, -- [OPT:SCALE] Headless state store decoupled from UI Instances
        _stateListeners = {},
        _pendingConfig = {}, -- [OPT:SCALE] Config queue for unloaded lazy tabs
        _keybinds = {},
        _keybindMap = {}, -- [OPT:CPU] O(1) map { [Enum.KeyCode] = { [handle] = true } }
        _waitingKeybind = nil,
        _tweens = setmetatable({}, { __mode = "k" }), -- [OPT:FASTBOOT][OPT:MEMORY] Per-UI weak-keyed active tweens
        _notifications = {}, -- [OPT:MEMORY] Active stacked notifications inside _notificationHost
        _lowGpu = options.lowGpu == true, -- [OPT:GPU] Disables Glow ImageSlices when enabled
        _locale = tostring(options.locale or "en"),
        _translations = type(options.translations) == "table" and options.translations or {},
        _translator = type(options.translator) == "function" and options.translator or nil,
        _minimised = false,
        _maximised = false,
        _configFolder = options.configuration and options.configuration.folder or "VenyxConfigs",
        _configFileName = options.configuration and options.configuration.fileName or nil,
        _autoSave = options.configuration and options.configuration.autoSave == true or false,
        _autoLoad = options.configuration and options.configuration.autoLoad == true or false,
        _reducedMotion = options.reducedMotion == true, -- [OPT:GPU] Snaps tweens instantly when enabled
        _saveDebounceToken = 0,
        _lastSavedJson = nil,
        _destroyed = false,
        _mobileEnabled = options.mobileSupport == nil and UserInputService.TouchEnabled or options.mobileSupport == true,
        _toggleKey = options.toggleKey ~= false and (options.toggleKey or Enum.KeyCode.RightShift) or nil,
        _expandedPosition = options.position or UDim2.new(0.25, 0, 0.052435593, 0),
        _collapsed = false,
        _assetSettings = {
            GridTexture = options.assets and options.assets.GridTexture or nil,
            GridTransparency = options.assets and options.assets.GridTransparency or 0.965,
            GridTileSize = options.assets and options.assets.GridTileSize or 36,
            HeaderDecoration = options.assets and options.assets.HeaderDecoration or nil,
            HeaderTransparency = options.assets and options.assets.HeaderTransparency or 0.94,
            PageIcons = options.assets and options.assets.PageIcons or {},
            ButtonIcons = options.assets and options.assets.ButtonIcons or {},
        },
    }, UI)

    local gui = createScreenGui(options.Parent or options.parent, {
        Name = options.name or title,
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = options.displayOrder or 50,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    })
    self._gui = gui
    if teardownEnabled then
        local td = Instance.new("BindableEvent")
        td.Name = "VenyxModdedTeardown"
        globalEnv._venyxTeardownEvent = td
        self._teardownConn = td.Event:Connect(function()
            self:Destroy()
            if globalEnv._venyxTeardownEvent == td then globalEnv._venyxTeardownEvent = nil end
            pcall(function() td:Destroy() end)
        end)
    end

    local main = create("ImageLabel", gui, {
        Name = "Main",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = self._expandedPosition,
        Size = UDim2.new(0, 511, 0, 428),
        Image = CLASSIC_ASSETS.Main,
        ImageColor3 = self.Theme.Background,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_PANEL_SLICE,
        ClipsDescendants = false,
        ZIndex = 1,
    })
    self:_bindTheme(main, "ImageColor3", "Background")
    self._main = main
    self._scale = create("UIScale", main, { Scale = 1 })

    create("ImageLabel", main, {
        Name = "Glow",
        BackgroundTransparency = 1,
        Position = UDim2.new(0, -15, 0, -15),
        Size = UDim2.new(1, 30, 1, 30),
        ZIndex = 0,
        Image = CLASSIC_ASSETS.Glow,
        ImageColor3 = self.Theme.Glow,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = Rect.new(24, 24, 276, 276),
    })
    local glow = main.Glow
    self._mainGlow = glow
    if self._performanceMode == "Ultra" then
        self._lowGpu = true
        self._reducedMotion = true
    elseif self._performanceMode == "Performance" then
        self._lowGpu = true
    end
    if self._lowGpu then glow.Visible = false end
    self:_bindTheme(glow, "ImageColor3", "Glow")
    -- [OPT:FASTBOOT] FirstPaintTime measured right when Window + TopBar + Glow are created
    self._firstPaintTime = os.clock() - self._initStartClock
    self._initTime = self._firstPaintTime

    local pagesRoot = create("ImageLabel", main, {
        Name = "Pages",
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        Position = UDim2.new(0, 0, 0, 48),
        Size = UDim2.new(0, 126, 1, -48),
        ZIndex = 3,
        Image = CLASSIC_ASSETS.Pages,
        ImageColor3 = self.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_PANEL_SLICE,
    })
    self:_bindTheme(pagesRoot, "ImageColor3", "DarkContrast")
    self._navRoot = pagesRoot
    -- Optional low-contrast texture layer from a Roblox-uploaded UI Resources asset.
    self:_refreshGridTexture()
    -- [OPT:UX] Compact Sidebar Search bar (filters active tab controls in real time, zero GC).
    local searchBoxBg = create("ImageLabel", pagesRoot, {
        Name = "SidebarSearch",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 6, 0, 8),
        Size = UDim2.new(1, -12, 0, 22),
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = self.Theme.LightContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        ZIndex = 5,
    })
    self:_bindTheme(searchBoxBg, "ImageColor3", "LightContrast")
    local sidebarSearch = create("TextBox", searchBoxBg, {
        Name = "SearchInput",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 8, 0, 0),
        Size = UDim2.new(1, -16, 1, 0),
        ClearTextOnFocus = false,
        Font = Enum.Font.Gotham,
        PlaceholderText = "Search...",
        PlaceholderColor3 = SEMANTIC.Placeholder,
        Text = "",
        TextColor3 = self.Theme.TextColor,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 6,
    })
    self:_bindTheme(sidebarSearch, "TextColor3", "TextColor")
    self._sidebarSearch = sidebarSearch
    self._searchDebounceToken = 0
    self:_connect(sidebarSearch:GetPropertyChangedSignal("Text"), function()
        self._searchDebounceToken += 1
        local tok = self._searchDebounceToken
        task.delay(0.08, function()
            if tok == self._searchDebounceToken and not self._destroyed then
                self:FilterCurrentPage(sidebarSearch.Text)
            end
        end)
    end)

    local nav = create("ScrollingFrame", pagesRoot, {
        Name = "Pages_Container",
        Active = true,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 0, 0, 36),
        Size = UDim2.new(1, 0, 1, -46),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = self.Theme.LightContrast,
        ScrollingEnabled = true,
        ZIndex = 4,
    })
    local navLayout = create("UIListLayout", nav, { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) })
    local function syncNavCanvas()
        nav.CanvasSize = UDim2.new(0, 0, 0, navLayout.AbsoluteContentSize.Y + 12)
    end
    self:_connect(navLayout:GetPropertyChangedSignal("AbsoluteContentSize"), syncNavCanvas)
    self:_bindTheme(nav, "ScrollBarImageColor3", "LightContrast")
    self._nav = nav

    local topbar = create("ImageLabel", main, {
        Name = "TopBar",
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        Size = UDim2.new(1, 0, 0, 48),
        ZIndex = 5,
        Image = CLASSIC_ASSETS.TopBar,
        ImageColor3 = self.Theme.Accent,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_PANEL_SLICE,
    })
    self:_bindTheme(topbar, "ImageColor3", "Accent")
    self._topbar = topbar
    local titleLabel = makeText(topbar, title, 14, self.Theme.TextColor, Enum.Font.GothamBold, Enum.TextXAlignment.Left)
    titleLabel.Name = "Title"
    titleLabel.Position = UDim2.new(0, 12, 0, 7)
    titleLabel.Size = UDim2.new(1, -98, 0, 18)
    titleLabel.TextYAlignment = Enum.TextYAlignment.Top
    titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
    titleLabel.ZIndex = 7
    self:_bindTheme(titleLabel, "TextColor3", "TextColor")
    self._titleLabel = titleLabel

    -- [OPT:UX] Small subtitle & author caption cleanly separated beneath the TopBar title.
    local subtitleStr = options.subtitle ~= nil and tostring(options.subtitle) or ("FastBoot " .. tostring(Venyx.Version))
    local authorStr = options.author ~= nil and tostring(options.author) or "by Venyx Modded"
    local metaText = subtitleStr
    if authorStr ~= "" then metaText = (metaText ~= "" and (metaText .. "  •  ") or "") .. authorStr end
    local subLabel = makeText(topbar, metaText, 10, self.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
    subLabel.Name = "Subtitle"
    subLabel.Position = UDim2.new(0, 12, 0, 27)
    subLabel.Size = UDim2.new(1, -98, 0, 15)
    subLabel.TextYAlignment = Enum.TextYAlignment.Top
    subLabel.TextTransparency = 0.25
    subLabel.TextTruncate = Enum.TextTruncate.AtEnd
    subLabel.ZIndex = 7
    self:_bindTheme(subLabel, "TextColor3", "TextColor")
    self._subtitleLabel = subLabel
    self:_refreshHeaderDecoration()

    -- [OPT:UX] Classic Venyx TopBar controls: Settings (⚙), Minimise (–), Maximise (□), Close/Hide (×).
    local function makeTopBtn(name, glyph, rightOffset, textSize)
        local btn = create("TextButton", topbar, {
            Name = name,
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, rightOffset, 0.5, 0),
            Size = UDim2.new(0, 22, 0, 22),
            BackgroundColor3 = self.Theme.LightContrast,
            BackgroundTransparency = 0.35,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Font = Enum.Font.GothamBold,
            Text = glyph,
            TextColor3 = self.Theme.TextColor,
            TextSize = textSize or 12,
            ZIndex = 9,
        })
        create("UICorner", btn, { CornerRadius = UDim.new(0, 4) })
        self:_bindTheme(btn, "BackgroundColor3", "LightContrast")
        self:_bindTheme(btn, "TextColor3", "TextColor")
        return btn
    end

    -- [OPT:UX] Crisp ImageButton gear icon (replaces raw Unicode glyph that can render poorly).
    -- Redesigned minimalist pure-Frame window controls (no global Settings button, no font glyphs)
    local function attachWinHover(btn, isClose)
        self:_connect(btn.MouseEnter, function()
            tween(btn, 0.12, {
                BackgroundColor3 = isClose and SEMANTIC.Danger or self.Theme.LightContrast,
                BackgroundTransparency = isClose and 0.15 or 0.1,
            }, nil, nil, self)
        end)
        self:_connect(btn.MouseLeave, function()
            tween(btn, 0.14, {
                BackgroundColor3 = self.Theme.LightContrast,
                BackgroundTransparency = 0.55,
            }, nil, nil, self)
        end)
    end

    local minBtn = makeTopBtn("MinimiseBtn", "", -60, 12)
    minBtn.BackgroundTransparency = 0.55
    local minBar = create("Frame", minBtn, {
        Name = "MinBar",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 1),
        Size = UDim2.new(0, 10, 0, 1.5),
        BackgroundColor3 = self.Theme.TextColor,
        BackgroundTransparency = 0.12,
        BorderSizePixel = 0,
        ZIndex = 10,
    })
    create("UICorner", minBar, { CornerRadius = UDim.new(1, 0) })
    self:_bindTheme(minBar, "BackgroundColor3", "TextColor")
    attachWinHover(minBtn, false)

    local maxBtn = makeTopBtn("MaximiseBtn", "", -34, 12)
    maxBtn.BackgroundTransparency = 0.55
    local maxBox = create("Frame", maxBtn, {
        Name = "MaxBox",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.new(0, 9, 0, 9),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 10,
    })
    create("UICorner", maxBox, { CornerRadius = UDim.new(0, 2) })
    local maxStroke = create("UIStroke", maxBox, { Thickness = 1.25, Color = self.Theme.TextColor, Transparency = 0.15 })
    self:_bindTheme(maxStroke, "Color", "TextColor")
    attachWinHover(maxBtn, false)

    local closeBtn = makeTopBtn("CloseBtn", "", -8, 12)
    closeBtn.BackgroundTransparency = 0.55
    for _, rot in ipairs({ 45, -45 }) do
        local xBar = create("Frame", closeBtn, {
            Name = rot > 0 and "CloseBarA" or "CloseBarB",
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.fromScale(0.5, 0.5),
            Size = UDim2.new(0, 10, 0, 1.5),
            BackgroundColor3 = self.Theme.TextColor,
            BackgroundTransparency = 0.1,
            BorderSizePixel = 0,
            Rotation = rot,
            ZIndex = 10,
        })
        create("UICorner", xBar, { CornerRadius = UDim.new(1, 0) })
        self:_bindTheme(xBar, "BackgroundColor3", "TextColor")
    end
    attachWinHover(closeBtn, true)

    self._settingsIcon = nil
    self._maxBtn = maxBtn

    self:_connect(minBtn.Activated, function() self:ToggleMinimise() end)
    self:_connect(maxBtn.Activated, function() self:ToggleMaximise() end)
    self:_connect(closeBtn.Activated, function() self:toggle(false) end)

    local signatureLine = create("Frame", topbar, {
        Name = "ModernSignatureLine",
        BackgroundColor3 = self.Theme.ModernAccent,
        BackgroundTransparency = 0.34,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 12, 1, -1),
        Size = UDim2.new(0, 26, 0, 1),
        ZIndex = 8,
    })
    self:_bindTheme(signatureLine, "BackgroundColor3", "ModernAccent")
    self._signatureLine = signatureLine

    local dragArea = create("TextButton", topbar, {
        Name = "DragArea",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.fromScale(1, 1),
        Text = "",
        AutoButtonColor = false,
        ZIndex = 6,
    })
    titleLabel.ZIndex = 7

    -- [OPT:GC] Sized to stack up to 6 notifications cleanly (6 * 60 + 5 * 7 = 395px).
    local notifications = create("Frame", gui, {
        Name = "Notifications",
        AnchorPoint = Vector2.new(1, 1),
        Position = UDim2.new(1, -14, 1, -14),
        Size = UDim2.new(0, 300, 0, 410),
        BackgroundTransparency = 1,
        ZIndex = 20,
    })
    self._notificationHost = notifications
    create("UIListLayout", notifications, {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 7),
        VerticalAlignment = Enum.VerticalAlignment.Bottom,
    })

    local reopenButton = create("ImageButton", gui, {
        Name = "ReopenVenyx",
        AnchorPoint = Vector2.new(1, 1),
        Position = UDim2.new(1, -16, 1, -16),
        Size = UDim2.new(0, 38, 0, 30),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = self.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        Visible = false,
        ZIndex = 30,
    })
    local reopenText = makeText(reopenButton, "V", 13, self.Theme.TextColor, Enum.Font.GothamBold, Enum.TextXAlignment.Center)
    reopenText.Size = UDim2.fromScale(1, 1)
    reopenText.TextYAlignment = Enum.TextYAlignment.Center
    reopenText.ZIndex = 31
    self:_bindTheme(reopenButton, "ImageColor3", "DarkContrast")
    self:_bindTheme(reopenText, "TextColor3", "TextColor")
    self._reopenButton = reopenButton
    self._reopenLabel = reopenText
    self:_connect(reopenButton.Activated, function() self:toggle(true) end)

    local dragging = false
    local dragType, activeTouch, dragStart, startPosition
    self:_connect(dragArea.InputBegan, function(inputObject)
        if inputObject.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging = true
            dragType = "Mouse"
            dragStart = inputObject.Position
            startPosition = main.Position
        elseif inputObject.UserInputType == Enum.UserInputType.Touch and self._mobileEnabled then
            dragging = true
            dragType = "Touch"
            activeTouch = inputObject
            dragStart = inputObject.Position
            startPosition = main.Position
        end
    end)
    self:_connect(UserInputService.InputChanged, function(inputObject)
        if not dragging then return end
        local valid = (dragType == "Mouse" and inputObject.UserInputType == Enum.UserInputType.MouseMovement)
            or (dragType == "Touch" and inputObject.UserInputType == Enum.UserInputType.Touch and inputObject == activeTouch)
        if valid then
            local delta = inputObject.Position - dragStart
            main.Position = UDim2.new(
                startPosition.X.Scale, startPosition.X.Offset + delta.X,
                startPosition.Y.Scale, startPosition.Y.Offset + delta.Y
            )
        end
    end)
    self:_connect(UserInputService.InputEnded, function(inputObject)
        if dragType == "Mouse" and inputObject.UserInputType == Enum.UserInputType.MouseButton1 then
            dragging, dragType = false, nil
        elseif dragType == "Touch" and inputObject.UserInputType == Enum.UserInputType.Touch and inputObject == activeTouch then
            dragging, dragType, activeTouch = false, nil, nil
        end
    end)

    -- [OPT:CPU][OPT:UX] O(1) keybind dispatch supporting Keyboard, MouseButton1-3, and Hold mode.
    local function dispatchKeybindDown(bindEnum, processed)
        local bucket = self._keybindMap[bindEnum]
        if not bucket then return end
        for handle in pairs(bucket) do
            if handle and not handle._destroyed and (processed == (handle._gameProcessedEvent == true)) then
                if handle._holdMode then
                    handle._holdToken = (handle._holdToken or 0) + 1
                    local tok = handle._holdToken
                    handle._holding = false
                    task.delay(handle._holdThreshold or 0.2, function()
                        if not handle._destroyed and handle._holdToken == tok then
                            handle._holding = true
                            safeFire(handle._callback, true)
                        end
                    end)
                else
                    safeFire(handle._callback, bindEnum)
                end
            end
        end
    end

    local function dispatchKeybindUp(bindEnum)
        local bucket = self._keybindMap[bindEnum]
        if not bucket then return end
        for handle in pairs(bucket) do
            if handle and not handle._destroyed and handle._holdMode then
                handle._holdToken = (handle._holdToken or 0) + 1
                if handle._holding then
                    handle._holding = false
                    safeFire(handle._callback, false)
                end
            end
        end
    end

    self:_connect(UserInputService.InputBegan, function(inputObject, processed)
        if self._waitingKeybind then
            local waiting = self._waitingKeybind
            if inputObject.UserInputType == Enum.UserInputType.Keyboard then
                self._waitingKeybind = nil
                if inputObject.KeyCode == Enum.KeyCode.Escape then
                    waiting:Set(Enum.KeyCode.Unknown)
                else
                    waiting:Set(inputObject.KeyCode)
                end
                return
            elseif inputObject.UserInputType == Enum.UserInputType.MouseButton1
                or inputObject.UserInputType == Enum.UserInputType.MouseButton2
                or inputObject.UserInputType == Enum.UserInputType.MouseButton3 then
                self._waitingKeybind = nil
                waiting:Set(inputObject.UserInputType)
                return
            end
        end
        if UserInputService:GetFocusedTextBox() then return end
        if inputObject.UserInputType == Enum.UserInputType.Keyboard then
            if not processed and self._toggleKey and inputObject.KeyCode == self._toggleKey then
                self:toggle()
                return
            end
            dispatchKeybindDown(inputObject.KeyCode, processed)
        elseif inputObject.UserInputType == Enum.UserInputType.MouseButton1
            or inputObject.UserInputType == Enum.UserInputType.MouseButton2
            or inputObject.UserInputType == Enum.UserInputType.MouseButton3 then
            dispatchKeybindDown(inputObject.UserInputType, processed)
        end
    end)

    self:_connect(UserInputService.InputEnded, function(inputObject)
        if inputObject.UserInputType == Enum.UserInputType.Keyboard then
            dispatchKeybindUp(inputObject.KeyCode)
        elseif inputObject.UserInputType == Enum.UserInputType.MouseButton1
            or inputObject.UserInputType == Enum.UserInputType.MouseButton2
            or inputObject.UserInputType == Enum.UserInputType.MouseButton3 then
            dispatchKeybindUp(inputObject.UserInputType)
        end
    end)

    if options.theme then self:ChangeTheme(options.theme) end
    if options.profile ~= nil then self:SetProfile(options.profile) end
    -- [OPT:FIX] ReopenVenyx is an ImageButton; set text on child TextLabel (_reopenLabel), never on ImageButton.
    if options.showName and self._reopenLabel then
        local labelStr = options.showIconOnly and "" or tostring(options.showName)
        self._reopenLabel.Text = labelStr
        self._reopenLabel.TextXAlignment = Enum.TextXAlignment.Center
        if self._reopenButton and not options.showIconOnly and #labelStr > 2 then
            local w = math.max(38, math.min(140, #labelStr * 8 + 20))
            self._reopenButton.Size = UDim2.new(0, w, 0, 30)
        end
    end
    if self._autoLoad and self._configFileName then
        local _, cfgPath = self:GetConfigPath(self._configFileName, self._configFolder)
        task.defer(function()
            if not self._destroyed then self:LoadConfig(cfgPath) end
        end)
    end
    self._statusBarName = options.showName or options.statusBarName or title
    -- Floating FPS/Ping StatusBar disabled
    self:EnableMobileSupport(self._mobileEnabled)
    if options.loadingScreen then
        local lsOpts = type(options.loadingScreen) == "table" and options.loadingScreen or {}
        if self._main then self._main.Visible = false end
        self._loadingScreenHandle = self:ShowLoadingScreen(lsOpts)
    end
    return self
end

-- [OPT:UX] Sleek Classic-Venyx Loading Screen with smooth fade/scale & progress bar.
function UI:reorderPageButtons()
    for index, page in ipairs(self.pages) do
        if page.button then page.button.LayoutOrder = index end
    end
end
function Page:setOrderPos(newPosition)
    newPosition = math.floor(tonumber(newPosition) or 1)
    local pages = self.library.pages
    if newPosition < 1 or newPosition > #pages then return false end
    local currentIndex
    for index, page in ipairs(pages) do
        if page == self then currentIndex = index break end
    end
    if not currentIndex then return false end
    table.remove(pages, currentIndex)
    table.insert(pages, newPosition, self)
    self.library:reorderPageButtons()
    return true
end

function UI:setTitle(title)
    title = tostring(title or "Venyx")
    self._titleLabel.Text = title
    if self._gui then self._gui.Name = title end
    return self
end

function UI:GetTheme()
    return table.clone(self.Theme)
end

-- [FAULT-ISOLATION] Keep UI running even if an individual component/method errors at runtime.
local function createNoopHandle(methodName, errMsg)
    local handle = { _isNoop = true, _error = tostring(errMsg), _destroyed = true }
    local mt
    mt = {
        __index = function(_, key)
            if key == "Get" or key == "GetValue" then
                return function() return nil end
            end
            return function() return handle end
        end,
    }
    setmetatable(handle, mt)
    local now = os.clock()
    if now - _lastWarnTime >= 0.5 then
        warn("[Venyx] Skipped broken " .. tostring(methodName) .. ": " .. tostring(errMsg))
        _lastWarnTime = now
    end
    return handle
end

local GUARDED_ADD_FNS = setmetatable({}, { __mode = "k" })
local function guardTableAddMethods(tbl, label)
    if type(tbl) ~= "table" then return end
    for key, fn in pairs(tbl) do
        if type(key) == "string" and key:sub(1, 3):lower() == "add" and type(fn) == "function" and not GUARDED_ADD_FNS[fn] then
            local wrapped
            wrapped = function(self, ...)
                if label == "Section" and self and not self._isVirtualized and self._autoVirtualAllowed and type(self._enableVirtualized) == "function" then
                    local curCount = (self._handles and #self._handles) or 0
                    if curCount >= (self._autoVirtualThreshold or 30) then
                        pcall(self._enableVirtualized)
                        if self._isVirtualized and type(self[key]) == "function" then
                            local okV, resV = pcall(self[key], self, ...)
                            if not okV then
                                return createNoopHandle(label .. ":" .. key, resV)
                            end
                            return resV
                        end
                    end
                end
                local ok, res = pcall(fn, self, ...)
                if not ok then
                    local ownerUi = (label == "Section" and self and self.page and self.page.library) or (label == "Page" and self and self.library) or nil
                    if ownerUi and ownerUi._recordError then ownerUi:_recordError(label .. ":" .. key, res) end
                    return createNoopHandle(label .. ":" .. key, res)
                end
                return res
            end
            GUARDED_ADD_FNS[wrapped] = true
            tbl[key] = wrapped
        end
    end
end

guardTableAddMethods(Section, "Section")
guardTableAddMethods(Page, "Page")


-- [MODULAR 5-FILE SPLIT] Export shared helpers/constants for virtual.lua, extra.lua, service.lua
Venyx._ctx = {
    UI = UI,
    Page = Page,
    Section = Section,
        Players = Players,
        UserInputService = UserInputService,
        SEMANTIC = SEMANTIC,
        applyHairlineStroke = applyHairlineStroke,
        tween = tween,
        safeCall = safeCall,
        create = create,
        VENYX_MODULE_IMAGE = VENYX_MODULE_IMAGE,
        VENYX_MODULE_SLICE = VENYX_MODULE_SLICE,
        normalizeTitle = normalizeTitle,
        makeText = makeText,
        Workspace = Workspace,
        bindSubtleHover = bindSubtleHover,
        CLASSIC_ASSETS = CLASSIC_ASSETS,
        CLASSIC_SLICE = CLASSIC_SLICE,
        safeFire = safeFire,
        measureTextBounds = measureTextBounds,
        createVenyxModule = createVenyxModule,
        TextService = TextService,
        HttpService = HttpService,
        RunService = RunService,
        THEME_PRESETS = THEME_PRESETS,
        CLASSIC_PANEL_SLICE = CLASSIC_PANEL_SLICE,
        VALID_THEME_KEYS = VALID_THEME_KEYS,
        TEXT_METRICS_ORDER = TEXT_METRICS_ORDER,
        TEXT_METRICS_HEAD = TEXT_METRICS_HEAD,
        ASSET_LRU_ORDER = ASSET_LRU_ORDER,
        ASSET_CACHE_HITS = ASSET_CACHE_HITS,
        ASSET_CACHE_MISSES = ASSET_CACHE_MISSES,
        getAssetStats = function() return ASSET_CACHE_HITS, ASSET_CACHE_MISSES end,
        resolveAssetAsync = resolveAssetAsync,
}

function Venyx._applyGuards()
    guardTableAddMethods(Section, "Section")
    guardTableAddMethods(Page, "Page")
end

-- [FRIENDLY API] Short, intuitive aliases & callable constructor (100% backward compatible).
setmetatable(Venyx, {
    __call = function(_, options)
        return Venyx.new(options)
    end,
})

UI.Tab = UI.addPage
UI.Toggle = function(self, ...) return self:toggle(...) end
UI.Save = function(self, ...) return self:SaveConfig(...) end
UI.Load = function(self, ...) return self:LoadConfig(...) end
UI.Errors = function(self) return self:GetErrors() end

Page.Section = Page.addSection
function Page:Lazy(fn)
    if type(self.setLazyBuilder) == "function" then
        return self:setLazyBuilder(fn)
    end
    return self
end

Section.Button = function(self, ...) return self:addButton(...) end
Section.Toggle = function(self, ...) return self:addToggle(...) end
Section.Slider = function(self, ...) return self:addSlider(...) end
Section.Dropdown = function(self, ...) return self:addDropdown(...) end
Section.Input = function(self, ...) return self:addTextbox(...) end
Section.Color = function(self, ...) return self:addColorPicker(...) end
Section.Keybind = function(self, ...) return self:addKeybind(...) end
Section.Label = function(self, ...) return self:addLabel(...) end
Section.Paragraph = function(self, ...) return self:addParagraph(...) end
Section.Divider = function(self, ...) return self:addSeparator(...) end
Section.Player = function(self, ...) return self:addPlayerPicker(...) end


-- [MERGED MODULE] service.lua
do
    local _installService = (function()
-- Venyx Modded (Modular) — service.lua
-- UI services: Notify, Toast, Popup, Confirm, Config Export/Import/Save/Load,
-- Destroy, Performance Modes, Errors, Batch, BuildChunked, Prewarm, Theme/Locale,
-- Settings Overlay, FilterCurrentPage, LoadingScreen, HomeTab, GetPerfStats.
return function(Venyx, ctx)
    ctx = ctx or Venyx._ctx
    local UI = ctx.UI
    local Page = ctx.Page
    local Section = ctx.Section
    local Players = ctx.Players
    local UserInputService = ctx.UserInputService
    local TextService = ctx.TextService
    local HttpService = ctx.HttpService
    local Workspace = ctx.Workspace
    local RunService = ctx.RunService
    local SEMANTIC = ctx.SEMANTIC
    local applyHairlineStroke = ctx.applyHairlineStroke
    local tween = ctx.tween
    local THEME_PRESETS = ctx.THEME_PRESETS
    local CLASSIC_ASSETS = ctx.CLASSIC_ASSETS
    local CLASSIC_SLICE = ctx.CLASSIC_SLICE
    local CLASSIC_PANEL_SLICE = ctx.CLASSIC_PANEL_SLICE
    local VALID_THEME_KEYS = ctx.VALID_THEME_KEYS
    local safeFire = ctx.safeFire
    local TEXT_METRICS_ORDER = ctx.TEXT_METRICS_ORDER
    local TEXT_METRICS_HEAD = ctx.TEXT_METRICS_HEAD
    local measureTextBounds = ctx.measureTextBounds
    local ASSET_LRU_ORDER = ctx.ASSET_LRU_ORDER
    local ASSET_CACHE_HITS = ctx.ASSET_CACHE_HITS
    local ASSET_CACHE_MISSES = ctx.ASSET_CACHE_MISSES
    local resolveAssetAsync = ctx.resolveAssetAsync
    local safeCall = ctx.safeCall
    local create = ctx.create
    local VENYX_MODULE_IMAGE = ctx.VENYX_MODULE_IMAGE
    local VENYX_MODULE_SLICE = ctx.VENYX_MODULE_SLICE
    local makeText = ctx.makeText

function UI:_disconnectTracked(connection)
    if not connection then return end
    pcall(function() connection:Disconnect() end)
    self._connections[connection] = nil
end

function UI:EnableMobileSupport(enabled)
    if self._destroyed then return false end
    self._mobileEnabled = enabled == true

    local function updateScale()
        if not self._main or not self._main.Parent or not self._scale then return end
        local camera = Workspace.CurrentCamera
        if not camera then return end
        if not self._mobileEnabled then
            self._scale.Scale = 1
            self._main.AnchorPoint = Vector2.new(0, 0)
            if not self._collapsed then self._main.Position = self._expandedPosition end
            return
        end
        local viewport = camera.ViewportSize
        local padX = viewport.X < 420 and 8 or 20
        local padY = viewport.Y < 360 and 8 or 20
        local scaleX = math.max(0.1, viewport.X - padX) / 511
        local scaleY = math.max(0.1, viewport.Y - padY) / 428
        self._scale.Scale = math.clamp(math.min(1, scaleX, scaleY), 0.45, 1)
        if viewport.X < 620 or viewport.Y < 500 then
            self._main.AnchorPoint = Vector2.new(0.5, 0.5)
            if not self._collapsed then self._main.Position = UDim2.fromScale(0.5, 0.5) end
        else
            self._main.AnchorPoint = Vector2.new(0, 0)
            if not self._collapsed then self._main.Position = self._expandedPosition end
        end
    end

    self:_disconnectTracked(self._viewportConnection)
    self._viewportConnection = nil
    self:_disconnectTracked(self._cameraConnection)
    self._cameraConnection = nil

    if self._mobileEnabled then
        local function bindCamera()
            self:_disconnectTracked(self._viewportConnection)
            self._viewportConnection = nil
            local camera = Workspace.CurrentCamera
            if camera then
                self._viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
                self._connections[self._viewportConnection] = true
            end
            updateScale()
        end
        self._cameraConnection = Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindCamera)
        self._connections[self._cameraConnection] = true
        bindCamera()
    else
        updateScale()
    end
    return true
end

function UI:toggle(visible)
    if self._destroyed or not self._main then return false end
    if self._toggling then return self._collapsed end
    self._toggling = true
    if visible == nil then visible = self._collapsed end
    if (visible == true and not self._collapsed) or (visible == false and self._collapsed) then
        self._toggling = false
        return not self._collapsed
    end

    if visible then
        self._collapsed = false
        self._main.Visible = true
        self._reopenButton.Visible = false
        self._main.ClipsDescendants = false
        -- [OPT:SCALE] Wake-up flush: apply any theme/layout changes queued while UI was sleeping.
        if next(self._dirtyThemeKeys) ~= nil then
            for themeKey in pairs(self._dirtyThemeKeys) do
                self:_applyThemeBucket(themeKey, self.Theme[themeKey])
            end
            table.clear(self._dirtyThemeKeys)
        end
        if self.focusedPage then
            for _, sec in ipairs(self.focusedPage.sections) do
                if sec._dirtyResize then sec:_flushResize() end
            end
            if self.focusedPage._dirtyResize then self.focusedPage:_flushResize() end
        end
        tween(self._main, 0.2, {
            Size = UDim2.new(0, 511, 0, 428),
            Position = self._collapsedPosition or self._expandedPosition,
        })
        task.wait(0.2)
        tween(self._topbar, 0.2, { Size = UDim2.new(1, 0, 0, 48) })
        self._collapsedPosition = nil
    else
        self._collapsedPosition = self._main.Position
        self._main.ClipsDescendants = true
        tween(self._topbar, 0.2, { Size = UDim2.new(1, 0, 1, 0) })
        task.wait(0.2)
        tween(self._main, 0.2, {
            Size = UDim2.new(0, 511, 0, 0),
            Position = self._collapsedPosition + UDim2.new(0, 0, 0, 428),
        })
        task.wait(0.2)
        self._collapsed = true
        -- [OPT:GPU] Hide collapsed window so Roblox stops drawing/laying out hidden UI tree.
        self._main.Visible = false
        self._reopenButton.Visible = true
    end
    self._toggling = false
    return not self._collapsed
end

UI.Toggle = UI.toggle

-- [OPT:GC][OPT:GPU][OPT:MEMORY] Uses self._notificationHost with max 6 stacked notifications,
-- disconnects button signals on close, skips Glow when _lowGpu is enabled, and clears references.
function UI:Notify(options, text, duration)
    if self._destroyed then return nil end
    if type(options) ~= "table" then options = { title = options, text = text, duration = duration } end
    options = options or {}
    local title = tostring(options.title or "Notification")
    local message = tostring(options.text or options.description or "")
    local callback = options.callback
    local life = tonumber(options.duration)
    if life == nil then life = 4 end

    local host = self._notificationHost or self._gui
    local activeList = self._notifications
    local MAX_STACK = 6
    while #activeList >= MAX_STACK do
        local oldest = table.remove(activeList, 1)
        if oldest and oldest.close then pcall(oldest.close, false, false) end
    end

    local textBounds = TextService:GetTextSize(message, 12, Enum.Font.Gotham, Vector2.new(260, 40))
    local targetWidth = math.clamp(textBounds.X + 64, 220, 300)
    local notification = create("ImageLabel", host, {
        Name = "Notification",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(0, targetWidth, 0, 0),
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = self.Theme.Background,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_PANEL_SLICE,
        ZIndex = 70,
        ClipsDescendants = true,
    })
    self:_bindTheme(notification, "ImageColor3", "Background")

    if not self._lowGpu then
        local glow = create("ImageLabel", notification, {
            Name = "Glow",
            BackgroundTransparency = 1,
            Position = UDim2.new(0, -15, 0, -15),
            Size = UDim2.new(1, 30, 1, 30),
            Image = CLASSIC_ASSETS.Glow,
            ImageColor3 = self.Theme.Glow,
            ScaleType = Enum.ScaleType.Slice,
            SliceCenter = Rect.new(24, 24, 276, 276),
            ZIndex = 69,
        })
        self:_bindTheme(glow, "ImageColor3", "Glow")
    end

    local heading = makeText(notification, title, 13, self.Theme.TextColor, Enum.Font.GothamSemibold)
    heading.Position = UDim2.new(0, 10, 0, 8)
    heading.Size = UDim2.new(1, -40, 0, 16)
    heading.ZIndex = 73
    local body = makeText(notification, message, 11, self.Theme.TextColor, Enum.Font.Gotham)
    body.Position = UDim2.new(0, 10, 0, 28)
    body.Size = UDim2.new(1, -40, 0, 24)
    body.TextWrapped = true
    body.TextYAlignment = Enum.TextYAlignment.Top
    body.ZIndex = 73
    self:_bindTheme(heading, "TextColor3", "TextColor")
    self:_bindTheme(body, "TextColor3", "TextColor")

    local accept = create("ImageButton", notification, {
        Name = "Accept",
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -26, 0, 8),
        Size = UDim2.new(0, 16, 0, 16),
        Image = "rbxassetid://5012538259",
        ImageColor3 = self.Theme.TextColor,
        ZIndex = 74,
    })
    local decline = create("ImageButton", notification, {
        Name = "Decline",
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -26, 1, -24),
        Size = UDim2.new(0, 16, 0, 16),
        Image = "rbxassetid://5012538583",
        ImageColor3 = self.Theme.TextColor,
        ZIndex = 74,
    })
    self:_bindTheme(accept, "ImageColor3", "TextColor")
    self:_bindTheme(decline, "ImageColor3", "TextColor")

    local entry = { instance = notification }
    table.insert(activeList, entry)

    local active = true
    local acceptConn, declineConn
    local function close(result, callCallback)
        if not active then return end
        active = false
        if acceptConn then acceptConn:Disconnect(); acceptConn = nil end
        if declineConn then declineConn:Disconnect(); declineConn = nil end
        for index = #activeList, 1, -1 do
            if activeList[index] == entry then
                table.remove(activeList, index)
                break
            end
        end
        if callCallback then safeFire(callback, result) end
        if notification.Parent then
            tween(notification, 0.16, { Size = UDim2.new(0, targetWidth, 0, 0) })
            task.delay(0.18, function()
                if notification.Parent then notification:Destroy() end
            end)
        end
    end

    entry.close = close
    acceptConn = accept.Activated:Connect(function() close(true, true) end)
    declineConn = decline.Activated:Connect(function() close(false, true) end)
    self._activeNotification = function() close(false, false) end

    tween(notification, 0.18, { Size = UDim2.new(0, targetWidth, 0, 60) })
    if life and life > 0 then
        task.delay(life, function()
            if active then close(nil, false) end
        end)
    end
    return notification
end

function UI:Confirm(title, message, callback)
    self._overlays = self._overlays or {}
    local overlay = create("Frame", self._gui, {
        Name = "VenyxConfirmOverlay",
        Active = true,
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1),
        ZIndex = 50,
    })
    local panel = create("ImageLabel", overlay, {
        Name = "Panel",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.new(0, 320, 0, 158),
        BackgroundTransparency = 1,
        Image = CLASSIC_ASSETS.Main,
        ImageColor3 = self.Theme.Background,
        ImageTransparency = 1,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_PANEL_SLICE,
        ZIndex = 51,
    })
    local panelScale = create("UIScale", panel, { Scale = 0.92 })
    tween(overlay, 0.16, { BackgroundTransparency = 0.4 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, self)
    tween(panel, 0.18, { ImageTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, self)
    tween(panelScale, 0.22, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, self)
    self:_bindTheme(panel, "ImageColor3", "Background")
    local heading = makeText(panel, title or "Confirm", 14, self.Theme.TextColor, Enum.Font.GothamBold)
    heading.Position = UDim2.new(0, 14, 0, 12)
    heading.Size = UDim2.new(1, -28, 0, 22)
    heading.ZIndex = 52
    local body = makeText(panel, message or "Are you sure?", 11, self.Theme.TextColor)
    body.Position = UDim2.new(0, 14, 0, 40)
    body.Size = UDim2.new(1, -28, 0, 56)
    body.TextWrapped = true
    body.TextYAlignment = Enum.TextYAlignment.Top
    body.ZIndex = 52
    self:_bindTheme(heading, "TextColor3", "TextColor")
    self:_bindTheme(body, "TextColor3", "TextColor")

    local choiceConns = {}
    local function disconnectChoiceConns()
        for i = #choiceConns, 1, -1 do
            local c = choiceConns[i]
            choiceConns[i] = nil
            if c then self:_disconnectTracked(c) end
        end
    end

    local function makeChoice(text, x, accepted)
        local button = create("ImageButton", panel, {
            Name = text,
            Position = UDim2.new(0, x, 1, -40),
            Size = UDim2.new(0, 136, 0, 27),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Image = CLASSIC_ASSETS.Module,
            ImageColor3 = self.Theme.DarkContrast,
            ScaleType = Enum.ScaleType.Slice,
            SliceCenter = CLASSIC_SLICE,
            ZIndex = 52,
        })
        local caption = makeText(button, text, 11, self.Theme.TextColor, Enum.Font.GothamSemibold, Enum.TextXAlignment.Center)
        caption.Size = UDim2.fromScale(1, 1)
        caption.TextYAlignment = Enum.TextYAlignment.Center
        caption.ZIndex = 53
        self:_bindTheme(button, "ImageColor3", "DarkContrast")
        self:_bindTheme(caption, "TextColor3", "TextColor")
        local conn
        conn = self:_connect(button.Activated, function()
            if overlay:GetAttribute("_closing") then return end
            overlay:SetAttribute("_closing", true)
            disconnectChoiceConns()
            if self._overlays then self._overlays[overlay] = nil end
            tween(overlay, 0.12, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In, self)
            tween(panel, 0.12, { ImageTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In, self)
            tween(panelScale, 0.12, { Scale = 0.94 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In, self)
            safeCall(callback, accepted)
            task.delay(0.14, function()
                if overlay and overlay.Parent then overlay:Destroy() end
            end)
        end)
        choiceConns[#choiceConns + 1] = conn
        return conn
    end
    self._overlays[overlay] = true
    makeChoice("Confirm", 14, true)
    makeChoice("Cancel", 170, false)
    return overlay
end

local function serializable(value)
    if typeof(value) == "Color3" then
        return { __venyxType = "Color3", r = value.R, g = value.G, b = value.B }
    elseif typeof(value) == "EnumItem" then
        return { __venyxType = "EnumItem", enum = tostring(value.EnumType), name = value.Name }
    elseif type(value) == "table" then
        local copy = {}
        for key, item in pairs(value) do copy[key] = serializable(item) end
        return copy
    end
    return value
end

local function restoreSerializable(value)
    if type(value) ~= "table" then return value end
    if value.__venyxType == "Color3" then
        return Color3.new(value.r or 1, value.g or 1, value.b or 1)
    elseif value.__venyxType == "EnumItem" and type(value.name) == "string" then
        local enumKind = tostring(value.enum or "")
        if enumKind == "KeyCode" or enumKind == "Enum.KeyCode" then
            local ok, item = pcall(function() return Enum.KeyCode[value.name] end)
            if ok and item then return item end
        elseif enumKind == "UserInputType" or enumKind == "Enum.UserInputType" then
            local ok, item = pcall(function() return Enum.UserInputType[value.name] end)
            if ok and item then return item end
        end
        return nil
    end
    local copy = {}
    for key, item in pairs(value) do copy[key] = restoreSerializable(item) end
    return copy
end

-- [OPT:SCALE] Headless State store decoupled from UI Instances (safe for lazy tabs).
function UI:_scheduleAutoSave()
    if not self._autoSave or self._destroyed or self._importingConfig then return end
    local _, cfgPath = self:GetConfigPath(self._configFileName or "VenyxConfig", self._configFolder)
    self:SaveConfigDebounced(cfgPath, 0.4)
end

-- [A3/A4] Single unified path when user changes any control value (updates _state, notifies listeners, schedules autoSave).
function UI:_onControlUserChanged(key, value)
    if self._destroyed or self._importingConfig then return end
    local k = tostring(key or "")
    if k ~= "" then
        self._state[k] = value
        local listeners = self._stateListeners[k]
        if listeners then
            for cb in pairs(listeners) do safeFire(cb, value) end
        end
    end
    self:_scheduleAutoSave()
end

function UI:SetState(flag, value, silent)
    local key = tostring(flag or "")
    if key == "" then return self end
    self._state[key] = value
    self._inSetState = self._inSetState or {}
    if not self._inSetState[key] then
        self._inSetState[key] = true
        local handle = self._controls[key]
        if handle and not handle._destroyed and type(handle.Set) == "function" then
            pcall(function() handle:Set(value, true) end)
        end
        self._inSetState[key] = nil
    end
    if not silent then
        local listeners = self._stateListeners[key]
        if listeners then
            for cb in pairs(listeners) do
                safeFire(cb, value)
            end
        end
        self:_scheduleAutoSave()
    end
    return self
end

function UI:GetState(flag, fallback)
    local key = tostring(flag or "")
    local val = self._state[key]
    if val ~= nil then return val end
    local handle = self._controls[key]
    if handle and not handle._destroyed and type(handle.Get) == "function" then
        local ok, got = pcall(function() return handle:Get() end)
        if ok and got ~= nil then return got end
    end
    return fallback
end

function UI:OnStateChanged(flag, callback)
    local key = tostring(flag or "")
    if key == "" or type(callback) ~= "function" then return function() end end
    local bucket = self._stateListeners[key]
    if not bucket then
        bucket = {}
        self._stateListeners[key] = bucket
    end
    bucket[callback] = true
    return function()
        bucket[callback] = nil
    end
end

local NON_CONFIG_TYPES = {
    Label = true, Paragraph = true, Separator = true, Button = true,
    Stat = true, Badge = true, Console = true, VirtualList = true, HoldButton = true,
}
local function isConfigurableHandle(handle)
    return handle and not handle._destroyed
        and not handle._isSettingsControl
        and not NON_CONFIG_TYPES[handle._type]
end

function UI:ExportConfig()
    local output = { Library = "VenyxModded", Version = self.Version or Venyx.Version, Controls = {}, Sections = {}, PinnedTabs = {}, PinnedControls = {} }
    for _, p in ipairs(self.pages) do
        if not p._parentPage and p._pinned then
            output.PinnedTabs[#output.PinnedTabs + 1] = tostring(p.title)
        end
    end
    for key, handle in pairs(self._controls) do
        if handle and not handle._destroyed and handle._pinned then
            output.PinnedControls[#output.PinnedControls + 1] = tostring(key)
        end
    end
    for _, page in ipairs(self.pages) do
        for _, sec in ipairs(page.sections) do
            if sec._collapsible then
                output.Sections[tostring(page.title) .. "::" .. tostring(sec.title)] = sec._collapsed == true
            end
        end
    end
    -- Preserve pending config for unbuilt lazy tabs.
    for key, value in pairs(self._pendingConfig) do
        output.Controls[key] = serializable(value)
    end
    for key, handle in pairs(self._controls) do
        if isConfigurableHandle(handle) and type(handle.Get) == "function" then
            local ok, value = pcall(function() return handle:Get() end)
            if ok then output.Controls[key] = serializable(value) end
        end
    end
    return output
end

function UI:ImportConfig(config)
    if type(config) ~= "table" or type(config.Controls) ~= "table" then
        return false, "Invalid config format"
    end
    local prevImporting = self._importingConfig
    self._importingConfig = true
    local count = 0
    local okImport, errImport = pcall(function()
        for key, value in pairs(config.Controls) do
            local restored = restoreSerializable(value)
            if restored ~= nil or value == nil then
                local handle = self._controls[key]
                if handle then
                    if isConfigurableHandle(handle) and type(handle.Set) == "function" then
                        local defVal = handle._defaultValue
                        local typeOk = (defVal == nil) or (type(defVal) == "table") or (typeof(restored) == typeof(defVal))
                        if typeOk then
                            local ok = pcall(function() handle:Set(restored, false) end)
                            if ok then
                                self._state[key] = restored
                                self._pendingConfig[key] = nil
                                count = count + 1
                            end
                        end
                    end
                else
                    -- [OPT:SCALE] Queue unloaded lazy-tab flags in _pendingConfig & _state.
                    self._pendingConfig[key] = restored
                    self._state[key] = restored
                end
            end
        end
    end)
    if not okImport then
        self._importingConfig = prevImporting
        return false, tostring(errImport)
    end
    if type(config.Sections) == "table" then
        for _, page in ipairs(self.pages) do
            for _, sec in ipairs(page.sections) do
                local sk = tostring(page.title) .. "::" .. tostring(sec.title)
                if sec._collapsible and config.Sections[sk] ~= nil then
                    sec:SetCollapsed(config.Sections[sk] == true)
                end
            end
        end
    end
    if type(config.PinnedTabs) == "table" then
        local pinSet = {}
        for _, name in ipairs(config.PinnedTabs) do pinSet[tostring(name)] = true end
        for _, p in ipairs(self.pages) do
            if not p._parentPage and p.SetPinned then p:SetPinned(pinSet[tostring(p.title)] == true) end
        end
    end
    if type(config.PinnedControls) == "table" then
        local ctrlSet = {}
        for _, key in ipairs(config.PinnedControls) do ctrlSet[tostring(key)] = true end
        for key, handle in pairs(self._controls) do
            if handle and not handle._destroyed and handle.SetPinned then
                handle:SetPinned(ctrlSet[tostring(key)] == true)
            end
        end
    end
    self._importingConfig = prevImporting
    return true, count
end

-- [OPT:CPU][OPT:IO] Skips redundant disk writes when serialized JSON is unchanged.
function UI:SaveConfig(fileName, force)
    local writer = writefile
    if type(writer) ~= "function" then return false, "writefile is not available in this environment" end
    local okEncode, encoded = pcall(function()
        return HttpService:JSONEncode(self:ExportConfig())
    end)
    if not okEncode then return false, tostring(encoded) end
    if not force and encoded == self._lastSavedJson then return true, "unchanged" end
    local targetPath = fileName
    if targetPath == nil or targetPath == "" then
        local _, cfgPath = self:GetConfigPath(self._configFileName or "VenyxConfig", self._configFolder)
        targetPath = cfgPath
    end
    targetPath = tostring(targetPath)
    if type(makefolder) == "function" then
        local normalized = targetPath:gsub("\\", "/")
        local folderPath = normalized:match("^(.*)/[^/]+$")
        if folderPath and folderPath ~= "" then
            local acc = ""
            for part in folderPath:gmatch("[^/]+") do
                acc = acc == "" and part or (acc .. "/" .. part)
                local exists = false
                if type(isfolder) == "function" then
                    local okCheck, resCheck = pcall(isfolder, acc)
                    exists = okCheck and resCheck == true
                end
                if not exists then pcall(makefolder, acc) end
            end
        end
    end
    local okWrite, result = pcall(writer, targetPath, encoded)
    if not okWrite then return false, tostring(result) end
    self._lastSavedJson = encoded
    return true
end

-- [OPT:CPU][OPT:IO] Debounced SaveConfig so rapid Slider/ColorPicker drags write only once.
function UI:SaveConfigDebounced(fileName, delaySeconds)
    self._saveDebounceToken = (self._saveDebounceToken or 0) + 1
    local token = self._saveDebounceToken
    local waitTime = tonumber(delaySeconds) or 0.4
    task.delay(waitTime, function()
        if self._destroyed or token ~= self._saveDebounceToken then return end
        self:SaveConfig(fileName)
    end)
    return true
end

function UI:LoadConfig(fileName)
    local reader = readfile
    if type(reader) ~= "function" then return false, "readfile is not available in this environment" end
    local targetPath = fileName
    if targetPath == nil or targetPath == "" then
        local _, cfgPath = self:GetConfigPath(self._configFileName or "VenyxConfig", self._configFolder)
        targetPath = cfgPath
    end
    local okRead, content = pcall(reader, tostring(targetPath))
    if not okRead then return false, tostring(content) end
    local okDecode, config = pcall(function() return HttpService:JSONDecode(content) end)
    if not okDecode then return false, tostring(config) end
    return self:ImportConfig(config)
end

function UI:Destroy()
    if self._destroyed then return end
    self._destroyed = true
    if self._controls then
        local snapshot = {}
        for _, handle in pairs(self._controls) do
            snapshot[#snapshot + 1] = handle
        end
        for i = 1, #snapshot do
            local h = snapshot[i]
            if h and not h._destroyed and type(h.Destroy) == "function" then
                pcall(h.Destroy, h)
            end
        end
    end
    if self._activeNotification then
        pcall(self._activeNotification)
        self._activeNotification = nil
    end
    self._prewarmRunning = false
    self._prewarmScheduled = false
    self._prewarmHandle = nil
    if self._chunkTasks then
        for taskHandle in pairs(self._chunkTasks) do
            pcall(function() taskHandle:Cancel() end)
        end
        table.clear(self._chunkTasks)
    end
    if self._overlays then
        for ov in pairs(self._overlays) do
            pcall(function() if ov and ov.Parent then ov:Destroy() end end)
        end
        table.clear(self._overlays)
    end
    -- [OPT:MEMORY] Disconnect every tracked connection in hash set and release all registries.
    for connection in pairs(self._connections) do
        pcall(function() connection:Disconnect() end)
    end
    table.clear(self._connections)
    for animation in pairs(self._tweens) do
        pcall(function() animation:Cancel() end)
    end
    table.clear(self._tweens)
    self._saveDebounceToken = (self._saveDebounceToken or 0) + 1
    for index = #self._notifications, 1, -1 do
        local entry = self._notifications[index]
        if entry and entry.close then pcall(entry.close, false, false) end
    end
    table.clear(self._notifications)
    table.clear(self._keybinds)
    table.clear(self._keybindMap)
    table.clear(self._themeObjects)
    table.clear(self._themeBuckets)
    table.clear(self._dirtyThemeKeys)
    table.clear(self._state)
    table.clear(self._stateListeners)
    table.clear(self._pendingConfig)
    if self._errors then table.clear(self._errors) end
    if self._statusBarConn then
        pcall(function() self._statusBarConn:Disconnect() end)
        self._statusBarConn = nil
    end
    if self._viewportConnection then
        pcall(function() self._viewportConnection:Disconnect() end)
        self._viewportConnection = nil
    end
    if self._cameraConnection then
        pcall(function() self._cameraConnection:Disconnect() end)
        self._cameraConnection = nil
    end
    self._activeGearClose = nil
    if self._teardownConn then
        pcall(function() self._teardownConn:Disconnect() end)
        self._teardownConn = nil
    end
    if self._gui and self._gui.Parent then self._gui:Destroy() end
    self._controls = {}
    self.pages = {}
end

-- [OPT:GPU] Runtime Low GPU toggle (hides Glow ImageSlice layers for weaker devices).
function UI:SetLowGpu(enabled)
    self._lowGpu = enabled == true
    if self._mainGlow and self._mainGlow.Parent then self._mainGlow.Visible = not self._lowGpu end
    return self._lowGpu
end

-- [OPT:FASTBOOT][OPT:GPU] Per-UI Reduced Motion toggle (does NOT leak to other UI instances).
function UI:SetReducedMotion(enabled)
    self._reducedMotion = enabled == true
    return self._reducedMotion
end

-- [OPT:FASTBOOT] Adaptive Performance Mode: "Normal" | "Performance" | "Ultra"
function UI:SetPerformanceMode(mode)
    local m = tostring(mode or "Normal")
    local lower = m:lower()
    if lower == "ultra" then
        self._performanceMode = "Ultra"
        self:SetLowGpu(true)
        self:SetReducedMotion(true)
        self._frameBudgetMs = 8
        self._virtualOverscan = 2
    elseif lower == "performance" or lower == "perf" then
        self._performanceMode = "Performance"
        self:SetLowGpu(true)
        self:SetReducedMotion(false)
        self._frameBudgetMs = 6
        self._virtualOverscan = 3
    else
        self._performanceMode = "Normal"
        self:SetLowGpu(false)
        self:SetReducedMotion(false)
        self._frameBudgetMs = 4
        self._virtualOverscan = 4
    end
    return self._performanceMode
end

function UI:GetPerformanceMode()
    return self._performanceMode or "Normal"
end

function UI:_recordError(sourceLabel, err)
    if not self._errors then self._errors = {} end
    self._errors[#self._errors + 1] = {
        time = os.clock(),
        source = tostring(sourceLabel or "UI"),
        message = tostring(err or "Unknown error"),
    }
    if #self._errors > 50 then
        table.remove(self._errors, 1)
    end
end

function UI:GetErrors()
    return self._errors and table.clone(self._errors) or {}
end

function UI:ClearErrors()
    if self._errors then table.clear(self._errors) end
    return self
end

-- [OPT:SCALE] Batch control creation for massive hubs (100-1000+ controls).
-- Wrap heavy setup in UI:BeginBatch() ... UI:EndBatch() to do ONE Resize pass at the end.
function UI:BeginBatch()
    self._batchDepth = (self._batchDepth or 0) + 1
    return self
end

function UI:EndBatch()
    self._batchDepth = math.max(0, (self._batchDepth or 1) - 1)
    if self._batchDepth == 0 and not (self._collapsed and self._autoSleep) and self.focusedPage then
        for _, sec in ipairs(self.focusedPage.sections) do
            if sec._vRefreshPending and sec._queueVirtualRefresh then sec:_queueVirtualRefresh() end
            if sec._dirtyResize then sec:_flushResize() end
        end
        if self.focusedPage._dirtyResize then self.focusedPage:_flushResize() end
    end
    return self
end

-- [OPT:SCALE] AutoSleep skips Resize & theme repaints while UI is collapsed (flushes on reopen).
function UI:SetAutoSleep(enabled)
    self._autoSleep = enabled == true
    return self._autoSleep
end

-- [OPT:FASTBOOT] Genuine Frame-Budgeted Async Builder with per-frame ms budget & cancel handle.
function UI:BuildChunked(tasks, budgetMs, onDone)
    if type(tasks) ~= "table" then return nil end
    local budgetSec = (tonumber(budgetMs) or self._frameBudgetMs or 4) / 1000
    local cancelled = false
    local done = false
    local handle = {
        Cancel = function() cancelled = true end,
        cancel = function() cancelled = true end,
        IsCancelled = function() return cancelled end,
        IsDone = function() return done end,
    }
    self._chunkTasks = self._chunkTasks or {}
    self._chunkTasks[handle] = true

    local total = #tasks
    local startedAt = os.clock()
    task.spawn(function()
        local frameStart = os.clock()
        self:BeginBatch()
        for i = 1, total do
            if self._destroyed or cancelled then break end
            if type(tasks[i]) == "function" then safeCall(tasks[i], i) end
            if i < total and (os.clock() - frameStart) >= budgetSec then
                self:EndBatch()
                RunService.Heartbeat:Wait()
                if self._destroyed or cancelled then
                    self._chunkTasks[handle] = nil
                    done = true
                    return
                end
                self:BeginBatch()
                frameStart = os.clock()
            end
        end
        self:EndBatch()
        self._chunkTasks[handle] = nil
        done = true
        self._fullBuildTime = os.clock() - startedAt
        if not self._destroyed and not cancelled and type(onDone) == "function" then
            safeCall(onDone, self._fullBuildTime)
        end
    end)
    return handle
end

-- [OPT:FASTBOOT] Prewarm unbuilt lazy pages in the background right after startup finishes,
-- using BuildChunked (frame-budgeted yielding) so every tab opens instantly when clicked later.
function UI:PrewarmLazyPages(budgetMs, onDone)
    if self._destroyed then return nil end
    if self._prewarmRunning and self._prewarmHandle and self._prewarmHandle.Cancel then
        self._prewarmHandle:Cancel()
    end
    local tasks = {}
    for _, page in ipairs(self.pages) do
        if page and not page._destroyed and not page._built and page._ensureBuilt then
            tasks[#tasks + 1] = function()
                if not self._destroyed and not page._destroyed and not page._built then
                    page:_ensureBuilt()
                end
            end
        end
    end
    if #tasks == 0 then
        self._prewarmRunning = false
        if type(onDone) == "function" then safeCall(onDone, 0) end
        return nil
    end
    self._prewarmRunning = true
    local handle
    handle = self:BuildChunked(tasks, budgetMs or self._frameBudgetMs or 4, function(elapsed)
        self._prewarmRunning = false
        if self._prewarmHandle == handle then self._prewarmHandle = nil end
        -- Check if more lazy pages were added while prewarming
        local hasMore = false
        for _, p in ipairs(self.pages) do
            if p and not p._destroyed and not p._built then
                hasMore = true
                break
            end
        end
        if hasMore and self._autoPrewarm and not self._destroyed then
            self:_schedulePrewarm()
        elseif type(onDone) == "function" then
            safeCall(onDone, elapsed)
        end
    end)
    self._prewarmHandle = handle
    return handle
end

function UI:_schedulePrewarm()
    if self._destroyed or self._prewarmScheduled or not self._autoPrewarm then return end
    self._prewarmScheduled = true
    -- Yield one frame so synchronous addPage() calls finish first (instant First Paint!),
    -- then gradually build remaining lazy pages in the background without blocking input.
    task.defer(function()
        if self._destroyed then return end
        RunService.Heartbeat:Wait()
        self._prewarmScheduled = false
        if self._destroyed or not self._autoPrewarm then return end
        self:PrewarmLazyPages(self._frameBudgetMs or 4)
    end)
end

-- [OPT:FASTBOOT][OPT:IO] Cache-first async asset preloader that waits for ALL downloads (or timeout).
function UI:PreloadAssetsAsync(assetMap, onDone, timeoutSeconds)
    if type(assetMap) ~= "table" then return false end
    local entries = {}
    for key, url in pairs(assetMap) do
        entries[#entries + 1] = { key = tostring(key), url = url }
    end
    local total = #entries
    if total == 0 then
        if not self._destroyed and type(onDone) == "function" then
            safeCall(onDone, { total = 0, loaded = 0, failed = 0, timedOut = false })
        end
        return true
    end
    local timeout = tonumber(timeoutSeconds) or 8
    local remaining = total
    local loaded = 0
    local failed = 0
    local finished = false

    local function finalize(timedOut)
        if finished then return end
        finished = true
        if type(getgenv) == "function" then
            pcall(function() getgenv()._venyxAssetCached = true end)
        end
        if not self._destroyed and type(onDone) == "function" then
            safeCall(onDone, {
                total = total,
                loaded = loaded,
                failed = failed,
                timedOut = timedOut == true,
            })
        end
    end

    task.spawn(function()
        local deadline = os.clock() + timeout
        for i = 1, total do
            if self._destroyed then break end
            local entry = entries[i]
            resolveAssetAsync(entry.key, entry.url, nil, nil, function(uri)
                if uri then loaded += 1 else failed += 1 end
                remaining -= 1
                if remaining <= 0 then finalize(false) end
            end)
        end
        while not finished and remaining > 0 and not self._destroyed do
            if os.clock() >= deadline then
                finalize(true)
                break
            end
            task.wait(0.05)
        end
        if remaining <= 0 and not finished then finalize(false) end
    end)
    return true
end

function UI:MeasureText(text, fontSize, fontEnum, maxWidth)
    return measureTextBounds(text, fontSize, fontEnum, maxWidth)
end

-- [OPT:PERF] Read-only live diagnostic helper to verify zero leaks and count active resources.

-- [OPT:UX] Apply a built-in theme preset name or custom table via O(K) _themeBuckets.
function UI:ChangeTheme(nameOrTable)
    local target = nameOrTable
    if type(nameOrTable) == "string" then target = THEME_PRESETS[nameOrTable:lower()] end
    if type(target) ~= "table" then return false, "Unknown theme" end
    for k, color in pairs(target) do
        if VALID_THEME_KEYS[k] and typeof(color) == "Color3" then self:setTheme(k, color) end
    end
    return true
end

-- [OPT:UX] Lightweight runtime Localization / i18n (zero overhead when unused).
function UI:RegisterTranslations(tables)
    if type(tables) ~= "table" then return self end
    self._translations = self._translations or {}
    for localeId, dict in pairs(tables) do
        if type(dict) == "table" then self._translations[localeId] = dict end
    end
    return self
end

function UI:SetTranslator(fn)
    if type(fn) == "function" or fn == nil then self._translator = fn end
    return self
end

function UI:SetLocale(localeId)
    self._locale = tostring(localeId or "en")
    return self
end

function UI:Translate(key, fallback)
    local k = tostring(key or "")
    if type(self._translator) == "function" then
        local ok, res = pcall(self._translator, k, self._locale)
        if ok and res ~= nil then return tostring(res) end
    end
    local dict = self._translations and self._translations[self._locale]
    if dict and dict[k] ~= nil then return tostring(dict[k]) end
    return fallback ~= nil and tostring(fallback) or k
end

-- [OPT:UX] ToggleMinimise: collapses the window to just the 38px TopBar (keeps drag working).
function UI:ToggleMinimise()
    if self._destroyed or not self._main then return false end
    self._minimised = not self._minimised
    if self._minimised then
        self._maximised = false
        if self._maxBtn then self._maxBtn.Text = "" end
        self._preMinSize = self._main.Size
        self._preMinPos = self._main.Position
        self._main.ClipsDescendants = true
        tween(self._main, 0.2, { Size = UDim2.new(0, self._main.Size.X.Offset, 0, 48) })
    else
        self._main.ClipsDescendants = false
        tween(self._main, 0.2, { Size = self._preMinSize or UDim2.new(0, 511, 0, 428) })
    end
    return self._minimised
end

-- [OPT:UX] ToggleMaximise: expands window to fit viewport (or restores 511x428 Classic size).
function UI:ToggleMaximise()
    if self._destroyed or not self._main then return false end
    local wasMinimised = self._minimised == true
    self._maximised = not self._maximised
    if wasMinimised then
        self._minimised = false
        self._main.ClipsDescendants = false
    end
    if self._maximised then
        if wasMinimised then
            self._restoreSize = self._preMinSize or UDim2.new(0, 511, 0, 428)
            self._restorePos = self._preMinPos or self._expandedPosition
        else
            self._restoreSize = self._main.Size
            self._restorePos = self._main.Position
        end
        local cam = Workspace.CurrentCamera
        local vp = cam and cam.ViewportSize or Vector2.new(1280, 720)
        local targetW = math.clamp(math.floor(vp.X * 0.86), math.min(511, math.floor(vp.X - 16)), math.floor(vp.X - 8))
        local targetH = math.clamp(math.floor(vp.Y * 0.84), math.min(428, math.floor(vp.Y - 16)), math.floor(vp.Y - 8))
        local targetX = math.max(0, math.floor((vp.X - targetW) * 0.5))
        local targetY = math.max(0, math.floor((vp.Y - targetH) * 0.5))
        if self._maxBtn then self._maxBtn.Text = "" end
        tween(self._main, 0.2, {
            Size = UDim2.new(0, targetW, 0, targetH),
            Position = UDim2.new(0, targetX, 0, targetY),
        })
    else
        if self._maxBtn then self._maxBtn.Text = "" end
        tween(self._main, 0.2, {
            Size = self._restoreSize or UDim2.new(0, 511, 0, 428),
            Position = self._restorePos or self._expandedPosition,
        })
    end
    return self._maximised
end

-- [OPT:UX][OPT:SCALE] Client Settings overlay: overrides current tab area WITHOUT creating a new sidebar tab!
function UI:CloseSettings()
    if not self._settingsOverlayOpen then return false end
    self._settingsOverlayOpen = false
    self._settingsAnimToken = (self._settingsAnimToken or 0) + 1
    local tok = self._settingsAnimToken
    if self._settingsIcon then
        tween(self._settingsIcon, 0.22, { Rotation = 0 })
    end
    if self._settingsOverlayContainer then
        if self._settingsOverlayPage then
            for _, sec in ipairs(self._settingsOverlayPage.sections) do
                if sec.outer then tween(sec.outer, 0.14, { ImageTransparency = 1 }) end
                if sec.titleLabel then tween(sec.titleLabel, 0.14, { TextTransparency = 1 }) end
            end
        end
        tween(self._settingsOverlayContainer, 0.18, {
            Position = UDim2.new(0, 134, 0, 74),
        })
        task.delay(0.19, function()
            if tok == self._settingsAnimToken and not self._settingsOverlayOpen and self._settingsOverlayContainer then
                self._settingsOverlayContainer.Visible = false
            end
        end)
    end
    if self.focusedPage and self.focusedPage.container then self.focusedPage.container.Visible = true end
    return true
end

function UI:OpenSettings()
    if self._destroyed or not self._main then return nil end
    -- Toggle off if already open
    if self._settingsOverlayOpen then
        self:CloseSettings()
        return self._settingsOverlayPage
    end

    if not self._settingsOverlayContainer then
        local content = create("ScrollingFrame", self._main, {
            Name = "ClientSettingsOverlay",
            Active = true,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Position = UDim2.new(0, 134, 0, 56),
            Size = UDim2.new(1, -142, 1, -66),
            CanvasSize = UDim2.new(0, 0, 0, 0),
            ScrollBarThickness = 3,
            ScrollBarImageColor3 = self.Theme.DarkContrast,
            Visible = false,
            ZIndex = 6,
        })
        self:_bindTheme(content, "ScrollBarImageColor3", "DarkContrast")
        local list = create("UIListLayout", content, {
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 10),
        })
        local overlayPage = setmetatable({
            library = self,
            title = "Client Settings",
            sections = {},
            container = content,
            layout = list,
            _destroyed = false,
            _built = true,
            _isOverlay = true,
        }, Page)
        self:_connect(list:GetPropertyChangedSignal("AbsoluteContentSize"), function()
            content.CanvasSize = UDim2.new(0, 0, 0, list.AbsoluteContentSize.Y + 12)
        end)

        self._settingsOverlayContainer = content
        self._settingsOverlayPage = overlayPage

        self:BeginBatch()
        local headerSec = overlayPage:addSection({ title = "Client Settings (Overlay)", collapsible = false , virtualized = false })
        headerSec:addButton("< Back to Current Tab", function() self:CloseSettings() end)

        local perfSec = overlayPage:addSection({ title = "Performance", collapsible = true , virtualized = false })
        perfSec:addToggle("Low GPU Mode (Hide Glow)", self._lowGpu == true, function(s) self:SetLowGpu(s) end)
        perfSec:addDropdown("Performance Mode", { "Normal", "Performance", "Ultra" }, self:GetPerformanceMode(), function(mode)
            self:SetPerformanceMode(mode)
        end)
        perfSec:addToggle("Reduced Motion (Snap Tweens)", self._reducedMotion == true, function(s) self:SetReducedMotion(s) end)
        perfSec:addToggle("Auto Sleep When Hidden", self._autoSleep == true, function(s) self:SetAutoSleep(s) end)
        perfSec:addToggle("Mobile Support", self._mobileEnabled == true, function(s) self:EnableMobileSupport(s) end)
        perfSec:addButton("Show Perf Stats", function()
            local st = self:GetPerfStats()
            print(string.format(
                "[Venyx FastBoot " .. tostring(Venyx.Version) .. "] Mode=%s | Inst=%d | Pool=%d | Virt=%d | Conn=%d | Lazy=%d | FirstPaint=%.4fs",
                st.PerformanceMode, st.InstanceCount, st.RecycledInstanceCount,
                st.VirtualizedControls, st.ActiveConnections, st.lazyPagesPending, st.FirstPaintTime
            ))
            self:Notify({
                title = "Perf Stats",
                text = string.format("Inst:%d | Pool:%d | Virt:%d | Conn:%d | %s",
                    st.InstanceCount, st.RecycledInstanceCount, st.VirtualizedControls, st.ActiveConnections, st.PerformanceMode),
                duration = 3.5,
            })
        end)

        local themeSec = overlayPage:addSection({ title = "Theme & Display", collapsible = true , virtualized = false })
        themeSec:addDropdown("Theme Preset", { "default", "cobalt", "ember", "amethyst", "frost", "rose" }, "default", function(name)
            self:ChangeTheme(name)
        end)
        themeSec:addButton("Minimise / Restore TopBar", function() self:ToggleMinimise() end)
        themeSec:addButton("Maximise / Restore Window", function() self:ToggleMaximise() end)
        themeSec:addToggle("Status Bar (FPS / Ping / Time)", self._statusBarEnabled == true, function(s)
            self:SetStatusBar(s)
        end)

        local cfgSec = overlayPage:addSection({ title = "Config Profiles", collapsible = true , virtualized = false })
        local activeCfg = self._configFileName or "VenyxConfig"
        cfgSec:addTextbox("Profile Name", activeCfg, function(txt)
            if txt ~= "" then activeCfg = txt end
        end)
        cfgSec:addButton("Save Config", function()
            local _, p = self:GetConfigPath(activeCfg)
            local ok, res = self:SaveConfig(p, true)
            if ok then
                self:Toast({ title = (res == "unchanged") and "Config Unchanged" or "Config Saved", subtitle = p, duration = 2.5 })
            else
                self:Toast({ title = "Save Failed", subtitle = tostring(res), duration = 3 })
            end
        end)
        cfgSec:addButton("Load Config", function()
            local _, p = self:GetConfigPath(activeCfg)
            local ok, res = self:LoadConfig(p)
            self:Toast({ title = "Load Config", subtitle = ok and ("Loaded " .. tostring(res)) or tostring(res), duration = 2.5 })
        end)
        cfgSec:addButton("List Saved Profiles", function()
            local listNames = self:ListConfigs()
            self:Toast({ title = "Profiles", subtitle = #listNames > 0 and table.concat(listNames, ", ") or "(empty)", duration = 3 })
        end)
        cfgSec:addButton("Delete Active Profile", function()
            local ok, err = self:DeleteConfig(activeCfg)
            self:Toast({ title = "Delete Config", subtitle = ok and ("Deleted " .. activeCfg) or tostring(err), duration = 2.5 })
        end)
        cfgSec:addButton("Reset All Defaults", function()
            self:ResetDefaults()
            self:Toast({ title = "Reset", subtitle = "Restored defaults & expanded sections.", duration = 2.5 })
        end)

        local sysSec = overlayPage:addSection({ title = "System", collapsible = true , virtualized = false })
        sysSec:addButton("Destroy UI Cleanly", function()
            self:Popup({
                title = "Destroy Venyx UI?",
                content = "This will close the window and disconnect all active listeners.",
                options = {
                    { text = "Cancel", style = "neutral" },
                    { text = "Destroy", style = "danger", callback = function() self:Destroy() end },
                },
            })
        end)
        self:EndBatch()
        for _, sec in ipairs(overlayPage.sections) do
            if sec.outer then sec.outer.ImageTransparency = 0 end
            if sec.titleLabel then sec.titleLabel.TextTransparency = 0 end
            sec:Resize(true)
        end
        content.CanvasSize = UDim2.new(0, 0, 0, list.AbsoluteContentSize.Y + 12)
    end

    if self.focusedPage and self.focusedPage.container then self.focusedPage.container.Visible = false end
    if self._settingsOverlayPage then
        for _, sec in ipairs(self._settingsOverlayPage.sections) do
            if sec.outer then
                sec.outer.ImageTransparency = 0.65
                tween(sec.outer, 0.22, { ImageTransparency = 0 })
            end
            if sec.titleLabel then
                sec.titleLabel.TextTransparency = 0.65
                tween(sec.titleLabel, 0.22, { TextTransparency = 0 })
            end
            sec:Resize(true)
        end
        if self._settingsOverlayContainer and self._settingsOverlayPage.layout then
            self._settingsOverlayContainer.CanvasSize = UDim2.new(0, 0, 0, self._settingsOverlayPage.layout.AbsoluteContentSize.Y + 12)
        end
    end
    self._settingsOverlayOpen = true
    self._settingsAnimToken = (self._settingsAnimToken or 0) + 1
    if self._settingsIcon then
        tween(self._settingsIcon, 0.26, { Rotation = 90 })
    end
    self._settingsOverlayContainer.Position = UDim2.new(0, 134, 0, 76)
    self._settingsOverlayContainer.Visible = true
    tween(self._settingsOverlayContainer, 0.24, {
        Position = UDim2.new(0, 134, 0, 56),
    })
    return self._settingsOverlayPage
end

-- [OPT:GC][OPT:UX] Smart multi-word search across ALL pages, sections, controls, and sidebar tabs.
-- Auto-switches to the first matching page if the current page has 0 hits.
function UI:FilterCurrentPage(query)
    local raw = tostring(query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    local tokens = {}
    if raw ~= "" then
        for tok in raw:gmatch("%S+") do
            tokens[#tokens + 1] = tok
        end
    end
    local function matchesAll(haystack)
        if #tokens == 0 then return true end
        for i = 1, #tokens do
            if not haystack:find(tokens[i], 1, true) then return false end
        end
        return true
    end

    local activePage = self._settingsOverlayOpen and self._settingsOverlayPage or self.focusedPage
    local activeHits = 0
    local firstMatchingPage = nil

    -- Search across all built pages + filter sidebar visibility
    local candidates = self._settingsOverlayOpen and { self._settingsOverlayPage } or self.pages
    for _, page in ipairs(candidates) do
        local rawPageTitle = page.title or ""
        if page._searchRawTitle ~= rawPageTitle then
            page._searchRawTitle = rawPageTitle
            page._searchLower = tostring(rawPageTitle):lower()
        end
        local pageTitle = page._searchLower
        local pageHit = matchesAll(pageTitle)
        local controlHits = 0
        for _, sec in ipairs(page.sections or {}) do
            if not sec._destroyed and sec.outer then
                local rawSecTitle = sec.title or ""
                if sec._searchRawTitle ~= rawSecTitle then
                    sec._searchRawTitle = rawSecTitle
                    sec._searchLower = tostring(rawSecTitle):lower()
                end
                local secTitle = sec._searchLower
                local secMatch = (#tokens == 0) or matchesAll(pageTitle .. " " .. secTitle)
                local anyVisible = false
                for _, h in ipairs(sec._handles or {}) do
                    if h and h.Instance then
                        local rawHTitle = (h.Options and h.Options.title) or h.Instance.Name or ""
                        if h._searchRawTitle ~= rawHTitle then
                            h._searchRawTitle = rawHTitle
                            h._searchLower = tostring(rawHTitle):lower()
                        end
                        local match = (#tokens == 0) or secMatch or matchesAll(h._searchLower)
                        h._searchHidden = (#tokens > 0) and not match
                        local nextVis = match and not sec._collapsed
                        if h.Instance.Visible ~= nextVis then h.Instance.Visible = nextVis end
                        if match then
                            anyVisible = true
                            controlHits += 1
                        end
                    end
                end
                sec.outer.Visible = (#tokens == 0) or secMatch or anyVisible
                sec:Resize(true)
            end
        end
        if page == activePage then activeHits = controlHits + (pageHit and 1 or 0) end
        local totalPageMatch = (#tokens == 0) or pageHit or (controlHits > 0)
        if totalPageMatch and not firstMatchingPage then firstMatchingPage = page end
        if page.button and not self._settingsOverlayOpen then
            if #tokens == 0 then
                page.button.Visible = not page._parentPage or (page._parentPage._subExpanded ~= false)
            else
                page.button.Visible = totalPageMatch
                if totalPageMatch and page._parentPage and page._parentPage.button then
                    page._parentPage.button.Visible = true
                end
            end
        end
    end

    -- Auto-jump to first matching page when current tab has 0 hits
    if not self._settingsOverlayOpen and #tokens > 0 and activeHits == 0 and firstMatchingPage and firstMatchingPage ~= activePage then
        self:SelectPage(firstMatchingPage)
    end
end

-- [OPT:UX] Add a compact Classic Venyx status pill/tag to the TopBar ("left" or "right").
function UI:CreateTag(options)
    if self._destroyed or not self._topbar then return nil end
    options = type(options) == "string" and { text = options } or (options or {})
    local text = tostring(options.text or "Tag")
    local align = tostring(options.alignment or "right"):lower()
    if not self._tagContainer then
        self._tagContainer = create("Frame", self._topbar, {
            Name = "TopTags",
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Position = UDim2.new(0, 12, 0, 0),
            Size = UDim2.new(1, -118, 1, 0),
            ZIndex = 7,
        })
        create("UIListLayout", self._tagContainer, {
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = align == "left" and Enum.HorizontalAlignment.Left or Enum.HorizontalAlignment.Right,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 6),
            SortOrder = Enum.SortOrder.LayoutOrder,
        })
    end
    local tag = create("TextLabel", self._tagContainer, {
        Name = "Tag_" .. text,
        AutomaticSize = Enum.AutomaticSize.X,
        Size = UDim2.new(0, 0, 0, 18),
        BackgroundColor3 = options.color or self.Theme.LightContrast,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
        Font = Enum.Font.GothamSemibold,
        Text = "  " .. text .. "  ",
        TextColor3 = self.Theme.TextColor,
        TextSize = 10,
        ZIndex = 8,
    })
    create("UICorner", tag, { CornerRadius = UDim.new(0, 4) })
    self:_bindTheme(tag, "TextColor3", "TextColor")
    if not options.color then self:_bindTheme(tag, "BackgroundColor3", "LightContrast") end
    local handle = { Instance = tag }
    function handle:SetText(nextText) tag.Text = "  " .. tostring(nextText or "") .. "  "; return self end
    function handle:SetColor(nextColor) tag.BackgroundColor3 = nextColor; return self end
    function handle:Destroy() if tag and tag.Parent then tag:Destroy() end end
    return handle
end

-- [OPT:UX] Optional player profile footer inside the Venyx sidebar (disabled by default to keep classic look).
function UI:SetProfile(subtitle)
    if self._destroyed or not self._navRoot then return nil end
    local player = Players.LocalPlayer
    if subtitle == false then
        if self._profileCard and self._profileCard.Parent then self._profileCard:Destroy() end
        self._profileCard = nil
        if self._nav then self._nav.Size = UDim2.new(1, 0, 1, -46) end
        return nil
    end
    if not self._profileCard then
        if self._nav then self._nav.Size = UDim2.new(1, 0, 1, -96) end
        local card = create("Frame", self._navRoot, {
            Name = "ProfileFooter",
            BackgroundColor3 = self.Theme.Accent,
            BackgroundTransparency = 0.25,
            BorderSizePixel = 0,
            AnchorPoint = Vector2.new(0, 1),
            Position = UDim2.new(0, 4, 1, -4),
            Size = UDim2.new(1, -8, 0, 50),
            ZIndex = 4,
        })
        create("UICorner", card, { CornerRadius = UDim.new(0, 4) })
        self:_bindTheme(card, "BackgroundColor3", "Accent")
        local avatar = create("ImageLabel", card, {
            Name = "Avatar",
            BackgroundTransparency = 1,
            Position = UDim2.new(0, 5, 0.5, -14),
            Size = UDim2.new(0, 28, 0, 28),
            Image = player and ("rbxthumb://type=AvatarHeadShot&id=" .. tostring(player.UserId) .. "&w=48&h=48") or "",
            ZIndex = 5,
        })
        create("UICorner", avatar, { CornerRadius = UDim.new(1, 0) })
        local nameLbl = makeText(card, player and player.DisplayName or "Player", 10, self.Theme.TextColor, Enum.Font.GothamSemibold)
        nameLbl.Position = UDim2.new(0, 38, 0, 4)
        nameLbl.Size = UDim2.new(1, -42, 0, 13)
        nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
        nameLbl.ZIndex = 5
        self:_bindTheme(nameLbl, "TextColor3", "TextColor")
        local subLbl = makeText(card, "", 9, self.Theme.TextColor, Enum.Font.Gotham)
        subLbl.Position = UDim2.new(0, 38, 0, 18)
        subLbl.Size = UDim2.new(1, -42, 0, 12)
        subLbl.TextTransparency = 0.25
        subLbl.TextTruncate = Enum.TextTruncate.AtEnd
        subLbl.ZIndex = 5
        self:_bindTheme(subLbl, "TextColor3", "TextColor")
        -- [OPT:UX] Player UserId line in profile footer.
        local idLbl = makeText(card, player and ("ID: " .. tostring(player.UserId)) or "ID: -", 9, self.Theme.TextColor, Enum.Font.Gotham)
        idLbl.TextTransparency = 0.35
        idLbl.Position = UDim2.new(0, 38, 0, 31)
        idLbl.Size = UDim2.new(1, -42, 0, 12)
        idLbl.TextTruncate = Enum.TextTruncate.AtEnd
        idLbl.ZIndex = 5
        self:_bindTheme(idLbl, "TextColor3", "TextColor")
        self._profileCard = card
        self._profileSub = subLbl
        self._profileId = idLbl
    end
    self._profileSub.Text = subtitle and tostring(subtitle) or (player and ("@" .. player.Name) or "")
    return self._profileCard
end

-- [OPT:UX][OPT:GPU] Sleek Top/Bottom Toast banner (auto-dismiss, self-cleaning).
function UI:Toast(options)
    if self._destroyed or not self._gui then return nil end
    options = type(options) == "string" and { title = options } or (options or {})
    local title = tostring(options.title or "Notice")
    local subtitle = options.subtitle and tostring(options.subtitle) or nil
    local duration = tonumber(options.duration) or math.clamp(#title * 0.08 + 2.5, 3, 9)
    local isBottom = tostring(options.position or "Top"):lower() == "bottom"
    local height = subtitle and 46 or 34
    local toast = create("ImageLabel", self._gui, {
        Name = "VenyxToast",
        AnchorPoint = Vector2.new(0.5, isBottom and 1 or 0),
        Position = UDim2.new(0.5, 0, isBottom and 1 or 0, isBottom and (height + 16) or -(height + 16)),
        Size = UDim2.new(0, 290, 0, height),
        BackgroundTransparency = 1,
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = self.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        ZIndex = 120,
    })
    self:_bindTheme(toast, "ImageColor3", "DarkContrast")
    local accentBar = create("Frame", toast, {
        BackgroundColor3 = self.Theme.ModernAccent,
        BorderSizePixel = 0,
        Size = UDim2.new(0, 3, 1, -8),
        Position = UDim2.new(0, 4, 0, 4),
        ZIndex = 121,
    })
    self:_bindTheme(accentBar, "BackgroundColor3", "ModernAccent")
    local tLbl = makeText(toast, title, 12, self.Theme.TextColor, Enum.Font.GothamSemibold)
    tLbl.Position = UDim2.new(0, 14, 0, subtitle and 6 or 0)
    tLbl.Size = UDim2.new(1, -24, 0, subtitle and 16 or height)
    tLbl.ZIndex = 121
    self:_bindTheme(tLbl, "TextColor3", "TextColor")
    if subtitle then
        local sLbl = makeText(toast, subtitle, 10, self.Theme.TextColor, Enum.Font.Gotham)
        sLbl.TextTransparency = 0.25
        sLbl.Position = UDim2.new(0, 14, 0, 23)
        sLbl.Size = UDim2.new(1, -24, 0, 16)
        sLbl.ZIndex = 121
        self:_bindTheme(sLbl, "TextColor3", "TextColor")
    end
    local targetY = isBottom and -18 or 18
    tween(toast, 0.22, { Position = UDim2.new(0.5, 0, isBottom and 1 or 0, targetY) })
    local closed = false
    local function dismiss()
        if closed then return end
        closed = true
        if toast and toast.Parent then
            tween(toast, 0.18, { Position = UDim2.new(0.5, 0, isBottom and 1 or 0, isBottom and (height + 16) or -(height + 16)) })
            task.delay(0.2, function()
                if toast and toast.Parent then toast:Destroy() end
            end)
        end
    end
    task.delay(duration, dismiss)
    return { Close = dismiss, Instance = toast }
end

-- [OPT:UX] Modal Popup dialog with dimmed backdrop, optional boxes list, styled buttons & Escape dismiss.
function UI:Popup(options)
    if self._destroyed or not self._gui then return nil end
    options = options or {}
    local title = tostring(options.title or "Notice")
    local content = options.content and tostring(options.content) or nil
    local boxes = type(options.boxes) == "table" and options.boxes or nil
    local buttons = type(options.options) == "table" and options.options or { { text = "Close", style = "primary" } }
    local dismissable = options.dismissable ~= false

    local backdrop = create("TextButton", self._gui, {
        Name = "VenyxPopupBackdrop",
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.fromScale(1, 1),
        Text = "",
        AutoButtonColor = false,
        ZIndex = 140,
    })
    local card = create("ImageLabel", backdrop, {
        Name = "Card",
        Active = true,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.new(0, 340, 0, 220),
        BackgroundTransparency = 1,
        Image = CLASSIC_ASSETS.Main,
        ImageColor3 = self.Theme.Background,
        ImageTransparency = 1,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_PANEL_SLICE,
        ZIndex = 141,
    })
    local cardScale = create("UIScale", card, { Scale = 0.92 })
    tween(backdrop, 0.16, { BackgroundTransparency = 0.45 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, self)
    tween(card, 0.18, { ImageTransparency = 0 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, self)
    tween(cardScale, 0.22, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, self)
    self:_bindTheme(card, "ImageColor3", "Background")
    local heading = makeText(card, title, 14, self.Theme.TextColor, Enum.Font.GothamBold)
    heading.Position = UDim2.new(0, 14, 0, 10)
    heading.Size = UDim2.new(1, -28, 0, 22)
    heading.ZIndex = 142
    self:_bindTheme(heading, "TextColor3", "TextColor")

    local bodyScroll = create("ScrollingFrame", card, {
        Name = "Body",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 14, 0, 36),
        Size = UDim2.new(1, -28, 1, -86),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollBarThickness = 2,
        ZIndex = 142,
    })
    local bodyLayout = create("UIListLayout", bodyScroll, {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 6),
    })
    if boxes and #boxes > 0 then
        for i, b in ipairs(boxes) do
            local box = create("ImageLabel", bodyScroll, {
                Size = UDim2.new(1, -4, 0, b.description and 44 or 28),
                BackgroundTransparency = 1,
                Image = CLASSIC_ASSETS.Module,
                ImageColor3 = self.Theme.LightContrast,
                ScaleType = Enum.ScaleType.Slice,
                SliceCenter = CLASSIC_SLICE,
                LayoutOrder = i,
                ZIndex = 143,
            })
            local bt = makeText(box, tostring(b.title or ""), 11, self.Theme.TextColor, Enum.Font.GothamSemibold)
            bt.Position = UDim2.new(0, 10, 0, b.description and 4 or 0)
            bt.Size = UDim2.new(1, -20, 0, b.description and 16 or 28)
            bt.ZIndex = 144
            if b.description then
                local bd = makeText(box, tostring(b.description), 10, self.Theme.TextColor, Enum.Font.Gotham)
                bd.TextTransparency = 0.25
                bd.TextWrapped = true
                bd.Position = UDim2.new(0, 10, 0, 20)
                bd.Size = UDim2.new(1, -20, 0, 20)
                bd.ZIndex = 144
            end
        end
    elseif content then
        local bodyText = makeText(bodyScroll, content, 11, self.Theme.TextColor, Enum.Font.Gotham)
        bodyText.TextWrapped = true
        bodyText.AutomaticSize = Enum.AutomaticSize.Y
        bodyText.Size = UDim2.new(1, -6, 0, 0)
        bodyText.ZIndex = 143
    end
    bodyScroll.CanvasSize = UDim2.new(0, 0, 0, bodyLayout.AbsoluteContentSize.Y + 4)

    local footer = create("Frame", card, {
        Name = "Footer",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 14, 1, -12),
        Size = UDim2.new(1, -28, 0, 28),
        ZIndex = 142,
    })
    create("UIListLayout", footer, {
        FillDirection = Enum.FillDirection.Horizontal,
        HorizontalAlignment = Enum.HorizontalAlignment.Right,
        Padding = UDim.new(0, 8),
        SortOrder = Enum.SortOrder.LayoutOrder,
    })

    local closed = false
    local escConn
    local function close()
        if closed then return end
        closed = true
        if escConn then pcall(function() escConn:Disconnect() end) end
        tween(backdrop, 0.12, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In, self)
        tween(card, 0.12, { ImageTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In, self)
        tween(cardScale, 0.12, { Scale = 0.94 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In, self)
        task.delay(0.14, function()
            if backdrop and backdrop.Parent then backdrop:Destroy() end
        end)
    end

    for i, opt in ipairs(buttons) do
        local style = tostring(opt.style or "neutral"):lower()
        local bg = style == "primary" and self.Theme.ModernAccent
            or style == "danger" and Color3.fromRGB(190, 62, 62)
            or self.Theme.LightContrast
        local btn = create("TextButton", footer, {
            Size = UDim2.new(0, 88, 1, 0),
            BackgroundColor3 = bg,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Font = Enum.Font.GothamSemibold,
            Text = tostring(opt.text or "OK"),
            TextColor3 = self.Theme.TextColor,
            TextSize = 11,
            LayoutOrder = i,
            ZIndex = 143,
        })
        create("UICorner", btn, { CornerRadius = UDim.new(0, 4) })
        btn.Activated:Connect(function()
            if type(opt.callback) == "function" then safeCall(opt.callback) end
            close()
        end)
    end
    if dismissable then
        self:_connect(backdrop.Activated, close)
        escConn = self:_connect(UserInputService.InputBegan, function(inp)
            if inp.UserInputType == Enum.UserInputType.Keyboard and inp.KeyCode == Enum.KeyCode.Escape then
                close()
            end
        end)
    end
    return { Close = close, Instance = backdrop }
end

-- [OPT:UX][OPT:IO] Multi-profile Config helpers (ListConfigs, DeleteConfig, GetConfigPath, ResetDefaults).
function UI:GetConfigPath(name, folder)
    local dir = tostring(folder or self._configFolder or "VenyxConfigs")
    local file = tostring(name or self._configFileName or "VenyxConfig")
    if not file:match("%.json$") then file = file .. ".json" end
    return dir, dir .. "/" .. file
end

function UI:ListConfigs(folder)
    local dir = tostring(folder or self._configFolder or "VenyxConfigs")
    if type(listfiles) ~= "function" then return {} end
    if type(isfolder) == "function" then
        local ok, exists = pcall(isfolder, dir)
        if not ok or not exists then return {} end
    end
    local ok, files = pcall(listfiles, dir)
    if not ok or type(files) ~= "table" then return {} end
    local names = {}
    for _, p in ipairs(files) do
        local base = tostring(p):match("([^/\\]+)%.json$")
        if base then names[#names + 1] = base end
    end
    return names
end

function UI:DeleteConfig(name, folder)
    if type(delfile) ~= "function" then return false, "delfile is not available" end
    local _, fullPath = self:GetConfigPath(name, folder)
    local ok, err = pcall(delfile, fullPath)
    return ok, err
end

function UI:ResetDefaults()
    local count = 0
    for _, handle in pairs(self._controls) do
        if handle and not handle._destroyed and handle._defaultValue ~= nil and type(handle.Set) == "function" then
            if pcall(function() handle:Set(handle._defaultValue, false) end) then count += 1 end
        end
    end
    for _, page in ipairs(self.pages) do
        for _, sec in ipairs(page.sections) do
            if sec._collapsible and sec._collapsed then sec:SetCollapsed(false) end
        end
    end
    return true, count
end

-- [OPT:UX][OPT:CPU] Compact draggable FPS / Ping / Time floating status pill.
-- Updates text only once per 0.5s; disconnects Heartbeat immediately when hidden or destroyed.
function UI:SetStatusBar(_enabled)
    -- Floating FPS/Ping/Time StatusBar disabled
    self._statusBarEnabled = false
    if self._statusBarConn then
        pcall(function() self._statusBarConn:Disconnect() end)
        self._statusBarConn = nil
    end
    if self._statusBar and self._statusBar.Parent then
        self._statusBar.Visible = false
    end
    return false
end

function UI:GetPerfStats()
    local connCount, themeCount, controlCount, keyMapKeys, tweenCount, dirtySections = 0, 0, 0, 0, 0, 0
    local activeVirtualRows, pooledVirtualRows, virtualRegistered = 0, 0, 0
    for _ in pairs(self._connections) do connCount += 1 end
    for _ in pairs(self._themeObjects) do themeCount += 1 end
    for _ in pairs(self._controls) do controlCount += 1 end
    for _ in pairs(self._keybindMap) do keyMapKeys += 1 end
    for _ in pairs(self._tweens) do tweenCount += 1 end
    for _, page in ipairs(self.pages) do
        for _, sec in ipairs(page.sections) do
            if sec._dirtyResize then dirtySections += 1 end
            if sec._isVirtualized then
                virtualRegistered += #(sec._vItems or {})
                activeVirtualRows += (sec._vActiveCount or 0)
                pooledVirtualRows += #(sec._vPool or {})
            end
        end
    end
    local lazyPending, pendingCfg = 0, 0
    for _, page in ipairs(self.pages) do
        if not page._built then lazyPending += 1 end
    end
    for _ in pairs(self._pendingConfig) do pendingCfg += 1 end
    local instanceCount = 0
    if self._gui and self._gui.Parent then
        local ok, desc = pcall(function() return #self._gui:GetDescendants() end)
        if ok and type(desc) == "number" then instanceCount = desc end
    end
    return {
        -- FastBoot 3.1.0 benchmark fields
        SourceBytes = self._sourceBytes or Venyx.SourceBytes or 0,
        InitTime = self._initTime or 0,
        FirstPaintTime = self._firstPaintTime or 0,
        FirstPageTime = self._firstPageTime or 0,
        FullBuildTime = self._fullBuildTime or 0,
        InstanceCount = instanceCount,
        ActiveVirtualRows = activeVirtualRows,
        RecycledInstanceCount = pooledVirtualRows,
        RegisteredControls = controlCount,
        VirtualizedControls = virtualRegistered,
        ActiveConnections = connCount,
        AssetCacheHits = ASSET_CACHE_HITS,
        AssetCacheMisses = ASSET_CACHE_MISSES,
        PerformanceMode = self._performanceMode or "Normal",
        AutoPrewarm = self._autoPrewarm == true,
        PrewarmRunning = self._prewarmRunning == true,
        -- Legacy fields preserved
        activeConnections = connCount,
        activeKeybinds = #self._keybinds,
        keybindMapKeys = keyMapKeys,
        activeNotifications = #self._notifications,
        activeTweens = tweenCount,
        themeObjects = themeCount,
        controls = controlCount,
        pages = #self.pages,
        lazyPagesPending = lazyPending,
        pendingConfigKeys = pendingCfg,
        textCacheEntries = #TEXT_METRICS_ORDER - TEXT_METRICS_HEAD + 1,
        assetCacheEntries = #ASSET_LRU_ORDER,
        pendingResizes = dirtySections,
        isHidden = self._collapsed == true,
        isSleeping = (self._collapsed == true) and (self._autoSleep == true),
        mobileEnabled = self._mobileEnabled == true,
        lowGpu = self._lowGpu == true,
        reducedMotion = self._reducedMotion == true,
    }
end


function UI:ShowLoadingScreen(options)
    if self._destroyed or not self._gui then return nil end
    options = type(options) == "table" and options or {}
    local titleText = tostring(options.title or self._title or "Venyx Hub")
    local subtitleText = tostring(options.subtitle or ("FastBoot " .. tostring(Venyx.Version)))
    local duration = tonumber(options.duration) or 1.4
    local steps = type(options.steps) == "table" and options.steps or {
        "Initializing UI engine...",
        "Loading themes & icons...",
        "Preparing components...",
        "Ready!",
    }

    local backdrop = create("Frame", self._gui, {
        Name = "VenyxLoadingScreen",
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 1, 0),
        ZIndex = 90,
    })

    local card = create("Frame", backdrop, {
        Name = "LoadingCard",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        Size = UDim2.new(0, 290, 0, 118),
        BackgroundColor3 = self.Theme.DarkContrast,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 91,
    })
    create("UICorner", card, { CornerRadius = UDim.new(0, 10) })
    local cardStroke = applyHairlineStroke(card, 1, SEMANTIC.Hairline)
    local cardScale = create("UIScale", card, { Scale = 0.94 })

    local titleLbl = makeText(card, titleText, 18, Color3.fromRGB(255, 255, 255), Enum.Font.GothamBold, Enum.TextXAlignment.Left)
    titleLbl.Position = UDim2.new(0, 22, 0, 20)
    titleLbl.Size = UDim2.new(1, -78, 0, 22)
    titleLbl.TextTransparency = 1
    titleLbl.ZIndex = 92

    local pctLbl = makeText(card, "0%", 12, Color3.fromRGB(255, 255, 255), Enum.Font.GothamSemibold, Enum.TextXAlignment.Right)
    pctLbl.Position = UDim2.new(1, -64, 0, 22)
    pctLbl.Size = UDim2.new(0, 42, 0, 18)
    pctLbl.TextTransparency = 1
    pctLbl.ZIndex = 92

    local subLbl = makeText(card, subtitleText, 11, Color3.fromRGB(175, 175, 182), Enum.Font.Gotham, Enum.TextXAlignment.Left)
    subLbl.Position = UDim2.new(0, 22, 0, 42)
    subLbl.Size = UDim2.new(1, -44, 0, 16)
    subLbl.TextTransparency = 1
    subLbl.ZIndex = 92

    local barBg = create("Frame", card, {
        Name = "BarBg",
        Position = UDim2.new(0, 22, 0, 72),
        Size = UDim2.new(1, -44, 0, 4),
        BackgroundColor3 = Color3.fromRGB(48, 48, 54),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 92,
    })
    create("UICorner", barBg, { CornerRadius = UDim.new(1, 0) })

    local barFill = create("Frame", barBg, {
        Name = "BarFill",
        Size = UDim2.new(0, 0, 1, 0),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BorderSizePixel = 0,
        ZIndex = 93,
    })
    create("UICorner", barFill, { CornerRadius = UDim.new(1, 0) })

    local statusLbl = makeText(card, steps[1] or "Loading...", 10, Color3.fromRGB(155, 155, 162), Enum.Font.Gotham, Enum.TextXAlignment.Left)
    statusLbl.Position = UDim2.new(0, 22, 0, 84)
    statusLbl.Size = UDim2.new(1, -44, 0, 14)
    statusLbl.TextTransparency = 1
    statusLbl.ZIndex = 92

    -- Smooth fade & scale in
    tween(backdrop, 0.25, { BackgroundTransparency = 0.5 }, nil, nil, self)
    tween(card, 0.28, { BackgroundTransparency = 0.04 }, nil, nil, self)
    tween(cardStroke, 0.28, { Transparency = 0.9 }, nil, nil, self)
    tween(cardScale, 0.3, { Scale = 1 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out, self)
    local uiSelf = self
    tween(titleLbl, 0.28, { TextTransparency = 0 }, nil, nil, uiSelf)
    tween(subLbl, 0.28, { TextTransparency = 0.3 }, nil, nil, uiSelf)
    tween(barBg, 0.28, { BackgroundTransparency = 0 }, nil, nil, uiSelf)
    tween(statusLbl, 0.28, { TextTransparency = 0.2 }, nil, nil, uiSelf)
    tween(pctLbl, 0.28, { TextTransparency = 0.2 }, nil, nil, uiSelf)
    local closed = false
    local loaderHandle = {}

    function loaderHandle:Update(percent, text)
        if closed or not backdrop.Parent then return end
        local p = math.clamp(tonumber(percent) or 0, 0, 1)
        tween(barFill, 0.22, { Size = UDim2.new(p, 0, 1, 0) }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, uiSelf)
        pctLbl.Text = tostring(math.floor(p * 100 + 0.5)) .. "%"
        if text ~= nil then statusLbl.Text = tostring(text) end
    end

    function loaderHandle:Close()
        if closed then return end
        closed = true
        tween(cardScale, 0.24, { Scale = 0.94 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In, uiSelf)
        tween(card, 0.22, { BackgroundTransparency = 1 }, nil, nil, uiSelf)
        tween(cardStroke, 0.22, { Transparency = 1 }, nil, nil, uiSelf)
        tween(titleLbl, 0.2, { TextTransparency = 1 }, nil, nil, uiSelf)
        tween(subLbl, 0.2, { TextTransparency = 1 }, nil, nil, uiSelf)
        tween(barBg, 0.2, { BackgroundTransparency = 1 }, nil, nil, uiSelf)
        tween(barFill, 0.2, { BackgroundTransparency = 1 }, nil, nil, uiSelf)
        tween(statusLbl, 0.2, { TextTransparency = 1 }, nil, nil, uiSelf)
        tween(pctLbl, 0.2, { TextTransparency = 1 }, nil, nil, uiSelf)
        tween(backdrop, 0.28, { BackgroundTransparency = 1 }, nil, nil, uiSelf)
        if uiSelf._main and not uiSelf._destroyed and not uiSelf._collapsed then
            uiSelf._main.Visible = true
        end
        task.delay(0.3, function()
            if backdrop and backdrop.Parent then backdrop:Destroy() end
        end)
        if type(options.onComplete) == "function" then safeCall(options.onComplete) end
    end

    if options.autoClose ~= false then
        task.spawn(function()
            local count = math.max(1, #steps)
            local stepWait = math.max(0.12, duration / count)
            for i, msg in ipairs(steps) do
                if closed or self._destroyed then return end
                loaderHandle:Update(i / count, msg)
                task.wait(stepWait)
            end
            task.wait(0.15)
            loaderHandle:Close()
        end)
    end

    return loaderHandle
end

-- Backwards-friendly aliases and public API metadata.
UI.AddPage = UI.addPage

-- [OPT:UX] Luna-style Home / Welcome Dashboard Tab rendered in Classic Venyx dark style.
function UI:addHomeTab(options)
    options = type(options) == "table" and options or {}
    local title = tostring(options.title or "Home")
    local page = self:addPage({ title = title, icon = nil })
    page._isHomeTab = true

    local localPlayer = Players.LocalPlayer
    local displayName = localPlayer and localPlayer.DisplayName or "Player"
    local userName = localPlayer and localPlayer.Name or "Unknown"
    local userId = localPlayer and localPlayer.UserId or 1

    local container = create("Frame", page.container, {
        Name = "HomeDashboard",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, -10, 0, 340),
        LayoutOrder = 1,
        ZIndex = 2,
    })

    -- Top greeting banner
    local greet = create("ImageLabel", container, {
        Name = "GreetingCard",
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 68),
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = self.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
        ZIndex = 2,
    })
    self:_bindTheme(greet, "ImageColor3", "DarkContrast")

    local avatar = create("ImageLabel", greet, {
        Name = "Avatar",
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 12, 0.5, 0),
        Size = UDim2.new(0, 44, 0, 44),
        BackgroundColor3 = self.Theme.LightContrast,
        BorderSizePixel = 0,
        Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(userId) .. "&w=100&h=100",
        ZIndex = 3,
    })
    create("UICorner", avatar, { CornerRadius = UDim.new(0, 8) })
    self:_bindTheme(avatar, "BackgroundColor3", "LightContrast")

    local greetTitle = makeText(greet, "Hello, " .. displayName, 16, self.Theme.TextColor, Enum.Font.GothamBold, Enum.TextXAlignment.Left)
    greetTitle.Position = UDim2.new(0, 68, 0, 14)
    greetTitle.Size = UDim2.new(1, -80, 0, 22)
    greetTitle.ZIndex = 3
    self:_bindTheme(greetTitle, "TextColor3", "TextColor")

    local greetSub = makeText(greet, userName .. "  •  " .. tostring(options.subtitle or self._title or "Venyx Hub"), 11, self.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
    greetSub.TextTransparency = 0.25
    greetSub.Position = UDim2.new(0, 68, 0, 36)
    greetSub.Size = UDim2.new(1, -80, 0, 16)
    greetSub.ZIndex = 3
    self:_bindTheme(greetSub, "TextColor3", "TextColor")

    -- Helper for dashboard cards
    local function makeCard(name, pos, size, cardTitle, cardDesc)
        local card = create("ImageLabel", container, {
            Name = name,
            BackgroundTransparency = 1,
            Position = pos,
            Size = size,
            Image = VENYX_MODULE_IMAGE,
            ImageColor3 = self.Theme.DarkContrast,
            ScaleType = Enum.ScaleType.Slice,
            SliceCenter = VENYX_MODULE_SLICE,
            ZIndex = 2,
        })
        self:_bindTheme(card, "ImageColor3", "DarkContrast")
        local cTitle = makeText(card, cardTitle, 13, self.Theme.TextColor, Enum.Font.GothamBold, Enum.TextXAlignment.Left)
        cTitle.Position = UDim2.new(0, 12, 0, 10)
        cTitle.Size = UDim2.new(1, -24, 0, 18)
        cTitle.ZIndex = 3
        self:_bindTheme(cTitle, "TextColor3", "TextColor")
        if cardDesc then
            local cDesc = makeText(card, cardDesc, 10, self.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
            cDesc.TextTransparency = 0.35
            cDesc.TextWrapped = true
            cDesc.TextYAlignment = Enum.TextYAlignment.Top
            cDesc.Position = UDim2.new(0, 12, 0, 30)
            cDesc.Size = UDim2.new(1, -24, 0, 44)
            cDesc.ZIndex = 3
            self:_bindTheme(cDesc, "TextColor3", "TextColor")
        end
        return card
    end

    local function makeTile(parent, labelText, valueText, pos, size, onClick)
        local tile = create(onClick and "TextButton" or "Frame", parent, {
            BackgroundColor3 = self.Theme.LightContrast,
            BackgroundTransparency = 0.35,
            BorderSizePixel = 0,
            Position = pos,
            Size = size,
            ZIndex = 3,
        })
        if onClick then
            tile.AutoButtonColor = false
            tile.Text = ""
            self:_connect(tile.MouseButton1Click, onClick)
        end
        tile.ClipsDescendants = true
        create("UICorner", tile, { CornerRadius = UDim.new(0, 5) })
        self:_bindTheme(tile, "BackgroundColor3", "LightContrast")
        local tLbl = makeText(tile, labelText, 10, self.Theme.TextColor, Enum.Font.GothamSemibold, Enum.TextXAlignment.Left)
        tLbl.Position = UDim2.new(0, 8, 0, 6)
        tLbl.Size = UDim2.new(1, -16, 0, 13)
        tLbl.TextTruncate = Enum.TextTruncate.AtEnd
        tLbl.ZIndex = 4
        self:_bindTheme(tLbl, "TextColor3", "TextColor")
        local vLbl = makeText(tile, valueText, 10, self.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
        vLbl.TextTransparency = 0.25
        vLbl.Position = UDim2.new(0, 8, 0, 20)
        vLbl.Size = UDim2.new(1, -16, 0, 13)
        vLbl.TextTruncate = Enum.TextTruncate.AtEnd
        vLbl.ZIndex = 4
        self:_bindTheme(vLbl, "TextColor3", "TextColor")
        return tile, vLbl
    end

    -- Left Column: Server Info Card
    local serverCard = makeCard("ServerCard", UDim2.new(0, 0, 0, 78), UDim2.new(0.5, -5, 0, 192),
        "Server", "Information on the session you're currently in.")
    local _, playersVal = makeTile(serverCard, "Players", tostring(#Players:GetPlayers()) .. " playing",
        UDim2.new(0, 10, 0, 62), UDim2.new(0.5, -13, 0, 38))
    local _, maxVal = makeTile(serverCard, "Max Players", tostring(Players.MaxPlayers or 0) .. " slots",
        UDim2.new(0.5, 3, 0, 62), UDim2.new(0.5, -13, 0, 38))
    local _, pingVal = makeTile(serverCard, "Latency", "-- ms",
        UDim2.new(0, 10, 0, 105), UDim2.new(0.5, -13, 0, 38))
    local _, uptimeVal = makeTile(serverCard, "Uptime", "0m 0s",
        UDim2.new(0.5, 3, 0, 105), UDim2.new(0.5, -13, 0, 38))
    makeTile(serverCard, "JobId", "Tap to copy",
        UDim2.new(0, 10, 0, 148), UDim2.new(0.5, -13, 0, 36), function()
            if type(setclipboard) == "function" then
                pcall(setclipboard, tostring(game.JobId or ""))
                self:Toast({ title = "Copied JobId", subtitle = tostring(game.JobId or ""), duration = 2 })
            else
                self:Toast({ title = "Clipboard Unavailable", subtitle = tostring(game.JobId or ""), duration = 2.5 })
            end
        end)
    makeTile(serverCard, "PlaceId", tostring(game.PlaceId or 0),
        UDim2.new(0.5, 3, 0, 148), UDim2.new(0.5, -13, 0, 36), function()
            if type(setclipboard) == "function" then
                pcall(setclipboard, tostring(game.PlaceId or 0))
                self:Toast({ title = "Copied PlaceId", subtitle = tostring(game.PlaceId or 0), duration = 2 })
            else
                self:Toast({ title = "PlaceId", subtitle = tostring(game.PlaceId or 0), duration = 2.5 })
            end
        end)

    -- Left Bottom: Action / Discord Banner
    local bannerCfg = type(options.banner) == "table" and options.banner or {}
    local bannerTitle = tostring(bannerCfg.title or options.discordTitle or "Discord")
    local bannerSub = tostring(bannerCfg.subtitle or (options.discord and "Tap to copy invite link." or "Tap to copy hub info."))
    local bannerBtn = create("TextButton", container, {
        Name = "ActionBanner",
        Position = UDim2.new(0, 0, 0, 278),
        Size = UDim2.new(0.5, -5, 0, 56),
        BackgroundColor3 = bannerCfg.color or SEMANTIC.BannerBlue,
        BackgroundTransparency = 0.2,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
        ZIndex = 2,
    })
    create("UICorner", bannerBtn, { CornerRadius = UDim.new(0, 6) })
    local bTitle = makeText(bannerBtn, bannerTitle, 15, Color3.fromRGB(255, 255, 255), Enum.Font.GothamBold, Enum.TextXAlignment.Left)
    bTitle.Position = UDim2.new(0, 14, 0, 10)
    bTitle.Size = UDim2.new(1, -28, 0, 20)
    bTitle.ZIndex = 3
    local bSub = makeText(bannerBtn, bannerSub, 11, Color3.fromRGB(240, 242, 255), Enum.Font.Gotham, Enum.TextXAlignment.Left)
    bSub.TextTransparency = 0.15
    bSub.Position = UDim2.new(0, 14, 0, 32)
    bSub.Size = UDim2.new(1, -28, 0, 16)
    bSub.ZIndex = 3
    self:_connect(bannerBtn.MouseButton1Click, function()
        if type(bannerCfg.callback) == "function" then
            safeCall(bannerCfg.callback)
        elseif options.discord then
            if type(setclipboard) == "function" then
                pcall(setclipboard, tostring(options.discord))
                self:Toast({ title = bannerTitle, subtitle = "Copied invite link!", duration = 2 })
            else
                self:Toast({ title = bannerTitle, subtitle = tostring(options.discord), duration = 3 })
            end
        else
            self:Toast({ title = self._title or "Venyx Hub", subtitle = "Version " .. tostring(Venyx.Version), duration = 2 })
        end
    end)

    -- Right Column Top: Executor / Hub Card
    local execName = "Unknown Executor"
    if type(identifyexecutor) == "function" then
        local ok, n = pcall(identifyexecutor)
        if ok and n then execName = tostring(n) end
    end
    local execCard = makeCard("ExecutorCard", UDim2.new(0.5, 5, 0, 78), UDim2.new(0.5, -5, 0, 86),
        tostring(options.executorTitle or execName),
        tostring(options.executorDesc or ("Running Venyx FastBoot " .. tostring(Venyx.Version) .. " with virtualized rendering & Classic Venyx theme.")))

    -- Right Column Bottom: Friends Card
    local friendsCard = makeCard("FriendsCard", UDim2.new(0.5, 5, 0, 174), UDim2.new(0.5, -5, 0, 152),
        "Friends", "Overview of friends in this server and online.")
    local _, fInServer = makeTile(friendsCard, "In Server", "0 friends", UDim2.new(0, 10, 0, 58), UDim2.new(0.5, -13, 0, 38))
    local _, fOnline = makeTile(friendsCard, "Online", "--", UDim2.new(0.5, 3, 0, 58), UDim2.new(0.5, -13, 0, 38))
    local _, fOffline = makeTile(friendsCard, "Offline", "--", UDim2.new(0, 10, 0, 102), UDim2.new(0.5, -13, 0, 38))
    local _, fAll = makeTile(friendsCard, "All", "--", UDim2.new(0.5, 3, 0, 102), UDim2.new(0.5, -13, 0, 38))

    -- Live lightweight updater (stops automatically when UI is destroyed)
    local startClock = os.clock()
    task.spawn(function()
        while not self._destroyed and container.Parent do
            playersVal.Text = tostring(#Players:GetPlayers()) .. " playing"
            local elapsed = math.floor(os.clock() - startClock)
            uptimeVal.Text = string.format("%dm %ds", math.floor(elapsed / 60), elapsed % 60)
            pcall(function()
                local statsService = game:GetService("Stats")
                local item = statsService and statsService.Network and statsService.Network.ServerStatsItem
                if item and item["Data Ping"] then
                    pingVal.Text = tostring(math.floor(item["Data Ping"]:GetValue() + 0.5)) .. " ms"
                end
            end)
            if localPlayer then
                local inSrv = 0
                for _, plr in ipairs(Players:GetPlayers()) do
                    if plr ~= localPlayer then
                        local okF, isF = pcall(function() return localPlayer:IsFriendsWith(plr.UserId) end)
                        if okF and isF then inSrv += 1 end
                    end
                end
                fInServer.Text = tostring(inSrv) .. " friends"
            end
            task.wait(2.5)
        end
    end)

    -- Async total/online friend count (best-effort pcall)
    task.spawn(function()
        if not localPlayer or not localPlayer.GetFriendsOnline then return end
        local okOn, listOn = pcall(function() return localPlayer:GetFriendsOnline(50) end)
        local okAll, pagesAll = pcall(function() return Players:GetFriendsAsync(userId) end)
        if not self._destroyed and fOnline.Parent then
            local onCount = (okOn and type(listOn) == "table") and #listOn or nil
            local totalCount = nil
            if okAll and pagesAll then
                local count = 0
                while true do
                    local okPage, pageItems = pcall(function() return pagesAll:GetCurrentPage() end)
                    if okPage and type(pageItems) == "table" then count += #pageItems end
                    if pagesAll.IsFinished then break end
                    local okNext = pcall(function() pagesAll:AdvanceToNextPageAsync() end)
                    if not okNext then break end
                    if count > 500 then break end
                end
                totalCount = count
            end
            if onCount ~= nil then fOnline.Text = tostring(onCount) .. " friends" end
            if totalCount ~= nil then
                fAll.Text = tostring(totalCount) .. " friends"
                if onCount ~= nil then
                    fOffline.Text = tostring(math.max(0, totalCount - onCount)) .. " friends"
                end
            end
        end
    end)

    return page
end
UI.CreateHomeTab = UI.addHomeTab

UI.SetAssets = UI.setAssets
Page.AddSection = Page.addSection
Section.AddLabel = Section.addLabel
Section.AddParagraph = Section.addParagraph
Section.AddSeparator = Section.addSeparator
Section.AddButton = Section.addButton
Section.AddToggle = Section.addToggle
Section.AddMobileSupportToggle = Section.addMobileSupportToggle
Section.AddTextbox = Section.addTextbox
Section.AddKeybind = Section.addKeybind
Section.AddSlider = Section.addSlider
Section.AddAnimatedSlider = Section.addAnimatedSlider
Section.AddDropdown = Section.addDropdown
Section.AddSearchDropdown = Section.addSearchDropdown
Section.AddMultiDropdown = Section.addMultiDropdown
Section.AddRadioGroup = Section.addRadioGroup
Section.AddNumberInput = Section.addNumberInput
Section.AddStat = Section.addStat
Section.AddBadge = Section.addBadge
Section.AddPlayerPicker = Section.addPlayerPicker
Section.AddHoldButton = Section.addHoldButton
Section.UpdateButton = Section.updateButton
Section.UpdateToggle = Section.updateToggle
Section.UpdateTextbox = Section.updateTextbox
Section.UpdateKeybind = Section.updateKeybind
Section.UpdateColorPicker = Section.updateColorPicker
Section.UpdateSlider = Section.updateSlider
Section.UpdateDropdown = Section.updateDropdown

Venyx.API = {
    "new",
    "addPage", "SelectPage", "addSection", "addLabel", "addParagraph", "addSeparator",
    "addButton", "addToggle", "addMobileSupportToggle", "addTextbox",
    "addKeybind", "addColorPicker", "addSlider", "addAnimatedSlider",
    "addDropdown", "addSearchDropdown", "addMultiDropdown", "addProgressBar",
    "setTheme", "resetTheme", "setAssets", "EnableMobileSupport", "toggle", "Notify",
    "Confirm", "ExportConfig", "ImportConfig", "SaveConfig", "LoadConfig", "Destroy",
    "reorderPageButtons", "setOrderPos", "getModule", "updateButton", "updateToggle",
    "updateTextbox", "updateKeybind", "updateColorPicker", "updateSlider", "updateDropdown",
}

UI.addPageClassic = UI.addPage
Page.addSectionClassic = Page.addSection
end
    end)()
    if type(_installService) == 'function' then _installService(Venyx, Venyx._ctx) end
end

-- [MERGED MODULE] virtual.lua
do
    local _installVirtual = (function()
-- Venyx Modded (Modular) — virtual.lua
-- Virtualized VRow pooling engine, VIRTUAL_SPECS, batch-aware refresh, ClearVirtual.
return function(Venyx, ctx)
    ctx = ctx or Venyx._ctx
    local Players = ctx.Players
    local UserInputService = ctx.UserInputService
    local SEMANTIC = ctx.SEMANTIC
    local applyHairlineStroke = ctx.applyHairlineStroke
    local tween = ctx.tween
    local safeCall = ctx.safeCall
    local create = ctx.create
    local VENYX_MODULE_IMAGE = ctx.VENYX_MODULE_IMAGE
    local VENYX_MODULE_SLICE = ctx.VENYX_MODULE_SLICE
    local normalizeTitle = ctx.normalizeTitle
    local makeText = ctx.makeText

    Venyx._installVirtual = function(section, ui, content, outer, title, options)
        if section._isVirtualized then return end
        options = options or {}
        section._isVirtualized = true
        section._vItems = {}
        section._vTotalHeight = 0
        section._vGap = tonumber(options.padding) or 4
        local explicitVpH = tonumber(options.viewportHeight or options.height)
        section._vExplicitHeight = explicitVpH ~= nil
        section._vMaxViewportHeight = math.max(120, explicitVpH or 280)
        section._vViewportHeight = explicitVpH and math.max(120, explicitVpH) or 32
        section._vPool = {}
        section._vActive = {}
        section._vActiveCount = 0
        section._vUpdateQueued = false

        local vpFrame = create("ScrollingFrame", content, {
            Name = "VirtualViewport",
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Size = UDim2.new(1, 0, 0, section._vViewportHeight),
            CanvasSize = UDim2.new(0, 0, 0, 0),
            ScrollBarThickness = 3,
            ScrollBarImageColor3 = ui.Theme.LightContrast,
            ClipsDescendants = true,
            LayoutOrder = 1,
            ZIndex = 2,
        })
        ui:_bindTheme(vpFrame, "ScrollBarImageColor3", "LightContrast")
        section._vViewport = vpFrame

        ui._virtualSections = ui._virtualSections or {}
        ui._virtualSections[section] = true

        local function defaultHeightForKind(kind)
            if kind == "label" then return 22
            elseif kind == "separator" then return 10
            elseif kind == "paragraph" then return 46
            elseif kind == "slider" or kind == "rangeslider" then return 46
            elseif kind == "dropdown" or kind == "segmented" or kind == "radiogroup" then return 34
            else return 30 end
        end

        local function findFirstVisible(items, targetY)
            local lo, hi, ans = 1, #items, #items + 1
            while lo <= hi do
                local mid = math.floor((lo + hi) * 0.5)
                local it = items[mid]
                if (it.yOffset + it.height) >= targetY then
                    ans = mid
                    hi = mid - 1
                else
                    lo = mid + 1
                end
            end
            return ans
        end

        local function createVirtualRow()
            local row = create("ImageButton", vpFrame, {
                Name = "VRow",
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                AutoButtonColor = false,
                Visible = false,
                Size = UDim2.new(1, -6, 0, 30),
                Image = VENYX_MODULE_IMAGE,
                ImageColor3 = ui.Theme.DarkContrast,
                ScaleType = Enum.ScaleType.Slice,
                SliceCenter = VENYX_MODULE_SLICE,
                ClipsDescendants = true,
                ZIndex = 3,
            })
            ui:_bindTheme(row, "ImageColor3", "DarkContrast")
            local stroke = create("UIStroke", row, {
                Name = "FlashStroke",
                Color = ui.Theme.ModernAccent,
                Thickness = 1.2,
                Transparency = 1,
                ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
            })
            local titleLbl = makeText(row, "", 12, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
            titleLbl.Name = "Title"
            titleLbl.AnchorPoint = Vector2.new(0, 0.5)
            titleLbl.Position = UDim2.new(0, 10, 0.5, 0)
            titleLbl.Size = UDim2.new(1, -110, 1, 0)
            titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
            titleLbl.TextTransparency = 0.1
            titleLbl.ZIndex = 4
            ui:_bindTheme(titleLbl, "TextColor3", "TextColor")

            -- Toggle visual (Classic Venyx pill + knob)
            local toggleOuter = create("ImageLabel", row, {
                Name = "ToggleTrack",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.new(0, 40, 0, 16),
                BackgroundTransparency = 1,
                Image = VENYX_MODULE_IMAGE,
                ImageColor3 = ui.Theme.LightContrast,
                ScaleType = Enum.ScaleType.Slice,
                SliceCenter = VENYX_MODULE_SLICE,
                Visible = false,
                ZIndex = 4,
            })
            local toggleKnob = create("ImageLabel", toggleOuter, {
                Name = "Knob",
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 2, 0.5, 0),
                Size = UDim2.new(1, -22, 1, -4),
                BackgroundTransparency = 1,
                Image = VENYX_MODULE_IMAGE,
                ImageColor3 = Color3.fromRGB(255, 255, 255),
                ScaleType = Enum.ScaleType.Slice,
                SliceCenter = VENYX_MODULE_SLICE,
                ZIndex = 5,
            })

            -- Value badge / Dropdown button text
            local valueLbl = makeText(row, "", 11, ui.Theme.TextColor, Enum.Font.GothamSemibold, Enum.TextXAlignment.Right)
            valueLbl.Name = "ValueLabel"
            valueLbl.AnchorPoint = Vector2.new(1, 0.5)
            valueLbl.Position = UDim2.new(1, -10, 0.5, 0)
            valueLbl.Size = UDim2.new(0, 100, 0, 20)
            valueLbl.TextTruncate = Enum.TextTruncate.AtEnd
            valueLbl.Visible = false
            valueLbl.ZIndex = 4
            ui:_bindTheme(valueLbl, "TextColor3", "TextColor")

            -- Real Venyx dropdown chevron arrow (no ASCII 'v' text)
            local dropArrow = create("ImageLabel", row, {
                Name = "Arrow",
                BackgroundTransparency = 1,
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.new(0, 10, 0, 10),
                Image = "rbxassetid://5012539403",
                ImageColor3 = ui.Theme.TextColor,
                Visible = false,
                ZIndex = 4,
            })
            ui:_bindTheme(dropArrow, "ImageColor3", "TextColor")

            -- Slider track + fill (exact original 16px Venyx bar)
            local sliderTrack = create("ImageLabel", row, {
                Name = "SliderTrack",
                Position = UDim2.new(0, 10, 0, 28),
                Size = UDim2.new(1, -20, 0, 16),
                BackgroundTransparency = 1,
                Image = VENYX_MODULE_IMAGE,
                ImageColor3 = ui.Theme.LightContrast,
                ScaleType = Enum.ScaleType.Slice,
                SliceCenter = VENYX_MODULE_SLICE,
                Visible = false,
                ZIndex = 4,
            })
            local sliderFill = create("ImageLabel", sliderTrack, {
                Name = "Fill",
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 0, 0.5, 0),
                Size = UDim2.new(0, 0, 0, 4),
                BackgroundTransparency = 1,
                Image = VENYX_MODULE_IMAGE,
                ImageColor3 = ui.Theme.TextColor,
                ScaleType = Enum.ScaleType.Slice,
                SliceCenter = VENYX_MODULE_SLICE,
                ZIndex = 5,
            })
            ui:_bindTheme(sliderFill, "ImageColor3", "TextColor")

            -- Textbox pill (AnchorPoint (1,0.5) paired with Position (1,-10,0.5,0))
            local tbBg = create("ImageLabel", row, {
                Name = "TextboxPill",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.new(0, 110, 0, 18),
                BackgroundTransparency = 1,
                Image = VENYX_MODULE_IMAGE,
                ImageColor3 = ui.Theme.LightContrast,
                ScaleType = Enum.ScaleType.Slice,
                SliceCenter = VENYX_MODULE_SLICE,
                Visible = false,
                ZIndex = 4,
            })
            local tbInput = create("TextBox", tbBg, {
                Name = "Input",
                BackgroundTransparency = 1,
                Size = UDim2.new(1, -10, 1, 0),
                Position = UDim2.new(0, 5, 0, 0),
                ClearTextOnFocus = false,
                Font = Enum.Font.Gotham,
                Text = "",
                TextColor3 = ui.Theme.TextColor,
                TextSize = 11,
                TextTruncate = Enum.TextTruncate.AtEnd,
                ZIndex = 5,
            })
            ui:_bindTheme(tbInput, "TextColor3", "TextColor")

            -- Separator line
            local sepLine = create("Frame", row, {
                Name = "SepLine",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.fromScale(0.5, 0.5),
                Size = UDim2.new(1, -20, 0, 1),
                BackgroundColor3 = ui.Theme.LightContrast,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 4,
            })
            ui:_bindTheme(sepLine, "BackgroundColor3", "LightContrast")

            -- Paragraph description
            local descLbl = makeText(row, "", 10, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
            descLbl.Name = "Desc"
            descLbl.Position = UDim2.new(0, 10, 0, 20)
            descLbl.Size = UDim2.new(1, -20, 0, 22)
            descLbl.TextTransparency = 0.25
            descLbl.TextWrapped = true
            descLbl.TextYAlignment = Enum.TextYAlignment.Top
            descLbl.Visible = false
            descLbl.ZIndex = 4
            ui:_bindTheme(descLbl, "TextColor3", "TextColor")

            -- Badge / Keybind / Segmented pill
            local pillBg = create("Frame", row, {
                Name = "Pill",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.new(0, 86, 0, 20),
                BackgroundColor3 = ui.Theme.LightContrast,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 4,
            })
            create("UICorner", pillBg, { CornerRadius = UDim.new(0, 5) })
            local pillLbl = makeText(pillBg, "", 10, ui.Theme.TextColor, Enum.Font.GothamSemibold, Enum.TextXAlignment.Center)
            pillLbl.Size = UDim2.fromScale(1, 1)
            pillLbl.TextTruncate = Enum.TextTruncate.AtEnd
            pillLbl.ZIndex = 5

            -- Color swatch
            local colorSwatch = create("Frame", row, {
                Name = "ColorSwatch",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.new(0, 26, 0, 16),
                BackgroundColor3 = ui.Theme.ModernAccent,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 4,
            })
            create("UICorner", colorSwatch, { CornerRadius = UDim.new(0, 4) })
            applyHairlineStroke(colorSwatch, 0.75)

            -- Stepper (- / val / +)
            local stepWrap = create("Frame", row, {
                Name = "Stepper",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.new(0, 96, 0, 20),
                BackgroundTransparency = 1,
                Visible = false,
                ZIndex = 4,
            })
            local stepMinus = create("TextButton", stepWrap, {
                Name = "Minus",
                Size = UDim2.new(0, 22, 1, 0),
                BackgroundColor3 = ui.Theme.LightContrast,
                BorderSizePixel = 0,
                AutoButtonColor = false,
                Font = Enum.Font.GothamBold,
                Text = "-",
                TextColor3 = ui.Theme.TextColor,
                TextSize = 13,
                ZIndex = 5,
            })
            create("UICorner", stepMinus, { CornerRadius = UDim.new(0, 4) })
            local stepVal = makeText(stepWrap, "0", 11, ui.Theme.TextColor, Enum.Font.GothamSemibold, Enum.TextXAlignment.Center)
            stepVal.Position = UDim2.new(0, 24, 0, 0)
            stepVal.Size = UDim2.new(1, -48, 1, 0)
            stepVal.ZIndex = 5
            local stepPlus = create("TextButton", stepWrap, {
                Name = "Plus",
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, 0, 0, 0),
                Size = UDim2.new(0, 22, 1, 0),
                BackgroundColor3 = ui.Theme.LightContrast,
                BorderSizePixel = 0,
                AutoButtonColor = false,
                Font = Enum.Font.GothamBold,
                Text = "+",
                TextColor3 = ui.Theme.TextColor,
                TextSize = 13,
                ZIndex = 5,
            })
            create("UICorner", stepPlus, { CornerRadius = UDim.new(0, 4) })
            ui:_bindTheme(stepVal, "TextColor3", "TextColor")

            -- HoldButton progress fill
            local holdFill = create("Frame", row, {
                Name = "HoldFill",
                Size = UDim2.new(0, 0, 1, 0),
                BackgroundColor3 = ui.Theme.ModernAccent,
                BackgroundTransparency = 0.72,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 3,
            })
            ui:_bindTheme(holdFill, "BackgroundColor3", "ModernAccent")

            local slot = {
                row = row,
                stroke = stroke,
                title = titleLbl,
                toggleOuter = toggleOuter,
                toggleKnob = toggleKnob,
                valueLbl = valueLbl,
                dropArrow = dropArrow,
                sliderTrack = sliderTrack,
                sliderFill = sliderFill,
                tbBg = tbBg,
                tbInput = tbInput,
                sepLine = sepLine,
                descLbl = descLbl,
                pillBg = pillBg,
                pillLbl = pillLbl,
                colorSwatch = colorSwatch,
                stepWrap = stepWrap,
                stepMinus = stepMinus,
                stepVal = stepVal,
                stepPlus = stepPlus,
                holdFill = holdFill,
                item = nil,
                _dragging = false,
                _conns = {},
            }

            local COLOR_CYCLE = {
                Color3.fromRGB(59, 130, 246),
                Color3.fromRGB(68, 214, 118),
                Color3.fromRGB(245, 176, 65),
                Color3.fromRGB(235, 87, 87),
                Color3.fromRGB(178, 122, 255),
                Color3.fromRGB(102, 214, 232),
            }

            -- Single persistent Activated handler reads slot.item dynamically (zero connect/disconnect on recycle!)
            ui:_connect(row.Activated, function()
                local it = slot.item
                if not it or ui._destroyed then return end
                if it.kind == "toggle" then
                    it.value = not (it.value == true)
                    local on = it.value == true
                    it._animTok = (it._animTok or 0) + 1
                    local thisTok = it._animTok
                    local dest = on and UDim2.new(0, 20, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
                    local targetColor = on and ui.Theme.ModernAccent or ui.Theme.TextColor
                    tween(toggleKnob, 0.2, {
                        Size = UDim2.new(1, -22, 1, -9),
                        Position = dest,
                        ImageColor3 = targetColor,
                    }, nil, nil, ui)
                    task.delay(0.1, function()
                        if it._animTok ~= thisTok or slot.item ~= it or not toggleKnob.Parent then return end
                        tween(toggleKnob, 0.1, {
                            Size = UDim2.new(1, -22, 1, -4),
                            Position = dest,
                            ImageColor3 = targetColor,
                        }, nil, nil, ui)
                    end)
                    if it.flag then ui:_onControlUserChanged(it.flag, it.value) end
                    safeCall(it.callback, it.value)
                elseif it.kind == "button" then
                    stroke.Transparency = 0
                    tween(stroke, 0.35, { Transparency = 1 }, nil, nil, ui)
                    titleLbl.TextSize = 14
                    tween(titleLbl, 0.2, { TextSize = 12 }, nil, nil, ui)
                    safeCall(it.callback)
                elseif it.kind == "dropdown" then
                    local list = it.list or {}
                    if #list == 0 then
                        warn("[Venyx VDrop] Empty list for:", tostring(it.title))
                        return
                    end
                    local host = ui._main or ui._gui
                    if not host then
                        warn("[Venyx VDrop] Missing ui._main / ui._gui host")
                        return
                    end
                    local oldPop = host:FindFirstChild("_VenyxVDropPopup")
                    if oldPop then
                        local wasSame = (oldPop:GetAttribute("OwnerRow") == tostring(it))
                        oldPop:Destroy()
                        if wasSame then return end
                    end
                    local pop = create("ImageLabel", host, {
                        Name = "_VenyxVDropPopup",
                        Active = true,
                        BackgroundTransparency = 1,
                        BorderSizePixel = 0,
                        Image = VENYX_MODULE_IMAGE,
                        ImageColor3 = ui.Theme.Background,
                        ScaleType = Enum.ScaleType.Slice,
                        SliceCenter = VENYX_MODULE_SLICE,
                        ZIndex = 120,
                        ClipsDescendants = true,
                    })
                    pop:SetAttribute("OwnerRow", tostring(it))
                    applyHairlineStroke(pop, 0.72)
                    local rowAbsPos = row.AbsolutePosition
                    local rowAbsSize = row.AbsoluteSize
                    local hostIsGuiObj = host:IsA("GuiObject")
                    local hostAbsPos = hostIsGuiObj and host.AbsolutePosition or Vector2.zero
                    local hostAbsSize = hostIsGuiObj and host.AbsoluteSize or Vector2.new(800, 600)
                    local invScale = 1
                    if host == ui._main and ui._scale and ui._scale.Scale > 0 then
                        invScale = 1 / ui._scale.Scale
                    end
                    local rowH = 26
                    local popH = math.min(#list * rowH + 8, 170)
                    local relX = (rowAbsPos.X - hostAbsPos.X) * invScale
                    local relY = (rowAbsPos.Y - hostAbsPos.Y + rowAbsSize.Y) * invScale + 2
                    local scaledHostH = hostAbsSize.Y * invScale
                    if relY + popH > scaledHostH - 6 then
                        relY = math.max(6, (rowAbsPos.Y - hostAbsPos.Y) * invScale - popH - 2)
                    end
                    pop.Position = UDim2.new(0, relX, 0, relY)
                    local popW = math.max(120, rowAbsSize.X * invScale)
                    pop.Size = UDim2.new(0, popW, 0, 0)
                    tween(dropArrow, 0.18, { Rotation = 180 }, nil, nil, ui)
                    tween(pop, 0.16, { Size = UDim2.new(0, popW, 0, popH) }, nil, nil, ui)
                    pop.Destroying:Once(function()
                        if slot.item == it and dropArrow and dropArrow.Parent then
                            tween(dropArrow, 0.16, { Rotation = 0 }, nil, nil, ui)
                        end
                    end)
                    local sc = create("ScrollingFrame", pop, {
                        BackgroundTransparency = 1,
                        BorderSizePixel = 0,
                        Position = UDim2.new(0, 4, 0, 4),
                        Size = UDim2.new(1, -8, 1, -8),
                        ScrollBarThickness = 3,
                        ScrollBarImageColor3 = ui.Theme.LightContrast,
                        CanvasSize = UDim2.new(0, 0, 0, #list * rowH),
                        ZIndex = 121,
                    })
                    local ll = create("UIListLayout", sc, {
                        SortOrder = Enum.SortOrder.LayoutOrder,
                        Padding = UDim.new(0, 2),
                    })
                    for idx = 1, #list do
                        local opt = list[idx]
                        local ov = type(opt) == "table" and (opt.value ~= nil and opt.value or opt.title) or opt
                        local ot = type(opt) == "table" and tostring(opt.title or ov) or tostring(ov)
                        local isSel = (ov == it.value)
                        local ob = create("TextButton", sc, {
                            LayoutOrder = idx,
                            Size = UDim2.new(1, -4, 0, rowH - 2),
                            BackgroundColor3 = isSel and ui.Theme.ModernAccent or ui.Theme.DarkContrast,
                            BackgroundTransparency = isSel and 0.2 or 0,
                            BorderSizePixel = 0,
                            AutoButtonColor = false,
                            Font = isSel and Enum.Font.GothamSemibold or Enum.Font.Gotham,
                            Text = "  " .. ot,
                            TextColor3 = ui.Theme.TextColor,
                            TextSize = 11,
                            TextXAlignment = Enum.TextXAlignment.Left,
                            ZIndex = 122,
                        })
                        create("UICorner", ob, { CornerRadius = UDim.new(0, 4) })
                        local optConn
                        optConn = ui:_connect(ob.Activated, function()
                            it.value = ov
                            if slot.item == it then
                                valueLbl.Text = ot
                            end
                            if pop and pop.Parent then pop:Destroy() end
                            if optConn then ui:_disconnectTracked(optConn); optConn = nil end
                            if it.flag then ui:_onControlUserChanged(it.flag, it.value) end
                            safeCall(it.callback, it.value)
                        end)
                        pop.Destroying:Once(function()
                            if optConn then ui:_disconnectTracked(optConn); optConn = nil end
                        end)
                    end
                    local scrollClose
                    scrollClose = ui:_connect(vpFrame:GetPropertyChangedSignal("CanvasPosition"), function()
                        if pop and pop.Parent then pop:Destroy() end
                        if scrollClose then ui:_disconnectTracked(scrollClose); scrollClose = nil end
                    end)
                    local _ = ll
                elseif it.kind == "segmented" or it.kind == "radiogroup" then
                    local list = it.list or {}
                    if #list > 0 then
                        local curIdx = 0
                        for idx = 1, #list do
                            local opt = list[idx]
                            local ov = type(opt) == "table" and (opt.value ~= nil and opt.value or opt.title) or opt
                            if ov == it.value then curIdx = idx break end
                        end
                        local nextIdx = (curIdx % #list) + 1
                        local nextOpt = list[nextIdx]
                        local nextVal = type(nextOpt) == "table" and (nextOpt.value ~= nil and nextOpt.value or nextOpt.title) or nextOpt
                        local nextTxt = type(nextOpt) == "table" and tostring(nextOpt.title or nextVal) or tostring(nextVal)
                        it.value = nextVal
                        pillLbl.Text = (it.kind == "radiogroup" and "● " or "") .. nextTxt
                        if it.flag then ui:_onControlUserChanged(it.flag, it.value) end
                        safeCall(it.callback, it.value)
                    end
                elseif it.kind == "badge" then
                    local states = {
                        { text = "Running", color = SEMANTIC.Success },
                        { text = "Idle", color = SEMANTIC.Idle },
                        { text = "Warning", color = SEMANTIC.Warn },
                        { text = "Error", color = SEMANTIC.Danger },
                    }
                    it._bIdx = ((it._bIdx or 0) % #states) + 1
                    local st = states[it._bIdx]
                    it.value = st.text
                    pillLbl.Text = st.text
                    pillBg.BackgroundColor3 = st.color
                    if it.flag then ui:_onControlUserChanged(it.flag, it.value) end
                    safeCall(it.callback, it.value)
                elseif it.kind == "colorpicker" then
                    it._cIdx = ((it._cIdx or 0) % #COLOR_CYCLE) + 1
                    it.value = COLOR_CYCLE[it._cIdx]
                    colorSwatch.BackgroundColor3 = it.value
                    if it.flag then ui:_onControlUserChanged(it.flag, it.value) end
                    safeCall(it.callback, it.value)
                elseif it.kind == "keybind" then
                    pillLbl.Text = "..."
                    local kConn
                    kConn = ui:_connect(UserInputService.InputBegan, function(inp, gp)
                        if gp then return end
                        if inp.UserInputType == Enum.UserInputType.Keyboard and inp.KeyCode ~= Enum.KeyCode.Unknown then
                            if kConn then ui:_disconnectTracked(kConn); kConn = nil end
                            it.value = inp.KeyCode
                            if slot.item == it then pillLbl.Text = inp.KeyCode.Name end
                            if it.flag then ui:_onControlUserChanged(it.flag, it.value) end
                            safeCall(it.callback, it.value)
                        end
                    end)
                end
            end)

            ui:_connect(stepMinus.Activated, function()
                local it = slot.item
                if not it or it.kind ~= "stepper" or ui._destroyed then return end
                local prev = tonumber(it.value) or it.min
                local v = math.clamp(prev - (it.step or 1), it.min, it.max)
                if v == prev then return end
                it.value = v
                stepVal.Text = tostring(v)
                if it.flag then ui:SetState(it.flag, v, true) end
                safeCall(it.callback, v)
            end)
            ui:_connect(stepPlus.Activated, function()
                local it = slot.item
                if not it or it.kind ~= "stepper" or ui._destroyed then return end
                local prev = tonumber(it.value) or it.min
                local v = math.clamp(prev + (it.step or 1), it.min, it.max)
                if v == prev then return end
                it.value = v
                stepVal.Text = tostring(v)
                if it.flag then ui:SetState(it.flag, v, true) end
                safeCall(it.callback, v)
            end)
            ui:_connect(tbInput.FocusLost, function()
                local it = slot.item
                if not it or ui._destroyed then return end
                if it.kind == "textbox" then
                    if it.value ~= tbInput.Text then
                        it.value = tbInput.Text
                        if it.flag then ui:_onControlUserChanged(it.flag, it.value) end
                        safeCall(it.callback, it.value)
                    end
                elseif it.kind == "numberinput" then
                    local num = tonumber(tbInput.Text)
                    if num then
                        num = math.clamp(num, it.min, it.max)
                        it.value = num
                        tbInput.Text = tostring(num)
                        if it.flag then ui:SetState(it.flag, num, true) end
                        safeCall(it.callback, num, it.unit)
                    else
                        tbInput.Text = tostring(it.value or it.min)
                    end
                end
            end)

            ui:_connect(row.InputBegan, function(inp)
                local it = slot.item
                if not it or ui._destroyed then return end
                if it.kind == "holdbutton" then
                    if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                        local token = (it._holdTok or 0) + 1
                        it._holdTok = token
                        holdFill.Visible = true
                        holdFill.Size = UDim2.new(0, 0, 1, 0)
                        local dur = tonumber(it.duration) or 0.7
                        tween(holdFill, dur, { Size = UDim2.new(1, 0, 1, 0) }, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, ui)
                        local done = false
                        local endConn
                        endConn = ui:_connect(UserInputService.InputEnded, function(eInp)
                            if eInp.UserInputType == Enum.UserInputType.MouseButton1 or eInp.UserInputType == Enum.UserInputType.Touch then
                                if endConn then ui:_disconnectTracked(endConn); endConn = nil end
                                if not done and it._holdTok == token then
                                    it._holdTok = token + 1
                                    tween(holdFill, 0.12, { Size = UDim2.new(0, 0, 1, 0) }, nil, nil, ui)
                                end
                            end
                        end)
                        task.delay(dur, function()
                            if it._holdTok == token and slot.item == it then
                                done = true
                                if endConn then ui:_disconnectTracked(endConn); endConn = nil end
                                holdFill.Size = UDim2.new(0, 0, 1, 0)
                                stroke.Transparency = 0
                                tween(stroke, 0.3, { Transparency = 1 }, nil, nil, ui)
                                safeCall(it.callback)
                            end
                        end)
                    end
                    return
                end
                if it.kind ~= "slider" and it.kind ~= "rangeslider" then return end
                if inp.UserInputType == Enum.UserInputType.MouseButton1 or inp.UserInputType == Enum.UserInputType.Touch then
                    local function applyX(px)
                        local absPos = sliderTrack.AbsolutePosition.X
                        local absW = math.max(1, sliderTrack.AbsoluteSize.X)
                        local alpha = math.clamp((px - absPos) / absW, 0, 1)
                        local raw = it.min + (it.max - it.min) * alpha
                        local val = math.floor(raw / it.step + 0.5) * it.step
                        val = math.clamp(val, it.min, it.max)
                        if it.kind == "rangeslider" then
                            local prevMin = type(it.value) == "table" and (it.value[1] or it.min) or it.min
                            local prevMax = type(it.value) == "table" and (it.value[2] or it.max) or it.max
                            local curMin, curMax = prevMin, prevMax
                            if math.abs(val - curMin) <= math.abs(val - curMax) then
                                curMin = math.min(val, curMax)
                            else
                                curMax = math.max(val, curMin)
                            end
                            if curMin == prevMin and curMax == prevMax then return end
                            it.value = { curMin, curMax }
                            local span = math.max(0.0001, it.max - it.min)
                            local a1 = math.clamp((curMin - it.min) / span, 0, 1)
                            local a2 = math.clamp((curMax - it.min) / span, 0, 1)
                            sliderFill.Position = UDim2.new(a1, 0, 0, 0)
                            sliderFill.Size = UDim2.new(math.max(0.02, a2 - a1), 0, 1, 0)
                            valueLbl.Text = tostring(curMin) .. " - " .. tostring(curMax)
                            if it.flag then ui:_onControlUserChanged(it.flag, it.value) end
                            safeCall(it.callback, curMin, curMax)
                        else
                            if it.value == val then return end
                            it.value = val
                            sliderFill.Position = UDim2.new(0, 0, 0.5, 0)
                            sliderFill.Size = UDim2.new(alpha, 0, 0, 4)
                            valueLbl.Text = tostring(val)
                            if it.flag then ui:_onControlUserChanged(it.flag, val) end
                            safeCall(it.callback, val)
                        end
                    end
                    applyX(inp.Position.X)
                    local moveConn, endConn
                    moveConn = ui:_connect(UserInputService.InputChanged, function(mInp)
                        if not slot.item or slot.item ~= it then
                            if moveConn then ui:_disconnectTracked(moveConn); moveConn = nil end
                            if endConn then ui:_disconnectTracked(endConn); endConn = nil end
                            return
                        end
                        if mInp.UserInputType == Enum.UserInputType.MouseMovement or mInp.UserInputType == Enum.UserInputType.Touch then
                            applyX(mInp.Position.X)
                        end
                    end)
                    endConn = ui:_connect(UserInputService.InputEnded, function(eInp)
                        if eInp.UserInputType == Enum.UserInputType.MouseButton1 or eInp.UserInputType == Enum.UserInputType.Touch then
                            if moveConn then ui:_disconnectTracked(moveConn); moveConn = nil end
                            if endConn then ui:_disconnectTracked(endConn); endConn = nil end
                        end
                    end)
                end
            end)

            return slot
        end

        local function bindSlot(slot, it)
            slot.item = nil -- Prevent accidental callbacks during state reset!
            slot.row.Position = UDim2.new(0, 0, 0, it.yOffset)
            slot.row.Size = UDim2.new(1, -6, 0, it.height)
            slot.row.Visible = true
            slot.stroke.Transparency = 1
            slot.title.Text = tostring(it.title or "")
            slot.title.Visible = true
            slot.row.ImageTransparency = 0
            slot.toggleOuter.Visible = false
            slot.valueLbl.Visible = false
            slot.valueLbl.TextTransparency = 0
            slot.dropArrow.Visible = false
            slot.dropArrow.Rotation = 0
            slot.title.TextSize = 12
            slot.toggleKnob.Size = UDim2.new(1, -22, 1, -4)
            slot.sliderTrack.Visible = false
            slot.sliderFill.Position = UDim2.new(0, 0, 0.5, 0)
            slot.tbBg.Visible = false
            slot.sepLine.Visible = false
            slot.descLbl.Visible = false
            slot.pillBg.Visible = false
            slot.pillBg.BackgroundColor3 = ui.Theme.LightContrast
            slot.colorSwatch.Visible = false
            slot.stepWrap.Visible = false
            slot.holdFill.Visible = false
            slot.holdFill.Size = UDim2.new(0, 0, 1, 0)

            if it.kind == "label" then
                slot.row.ImageTransparency = 1
                slot.title.Size = UDim2.new(1, -20, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
            elseif it.kind == "button" then
                slot.row.ImageTransparency = 0
                slot.title.Size = UDim2.new(1, -20, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Center
            elseif it.kind == "toggle" then
                slot.row.ImageTransparency = 0
                slot.title.Size = UDim2.new(1, -72, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.toggleOuter.Visible = true
                local on = it.value == true
                slot.toggleKnob.Position = on and UDim2.new(1, -20, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
                slot.toggleKnob.ImageColor3 = on and ui.Theme.ModernAccent or ui.Theme.TextColor
            elseif it.kind == "slider" then
                slot.row.ImageTransparency = 0
                slot.title.Size = UDim2.new(1, -80, 0, 16)
                slot.title.Position = UDim2.new(0, 10, 0, 14)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.valueLbl.Visible = true
                slot.valueLbl.Position = UDim2.new(1, -10, 0, 14)
                slot.valueLbl.Text = tostring(it.value)
                slot.sliderTrack.Visible = true
                local span = math.max(0.0001, it.max - it.min)
                local alpha = math.clamp((tonumber(it.value) - it.min) / span, 0, 1)
                slot.sliderFill.Size = UDim2.new(alpha, 0, 0, 4)
            elseif it.kind == "textbox" then
                slot.row.ImageTransparency = 0
                slot.title.Size = UDim2.new(1, -135, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.tbBg.Visible = true
                slot.tbInput.Text = tostring(it.value or "")
            elseif it.kind == "dropdown" then
                slot.title.Size = UDim2.new(1, -140, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.valueLbl.Visible = true
                slot.valueLbl.TextTransparency = 0.2
                slot.valueLbl.Position = UDim2.new(1, -26, 0.5, 0)
                slot.valueLbl.Text = tostring(it.value or "Select")
                slot.dropArrow.Visible = true
            elseif it.kind == "separator" then
                slot.row.ImageTransparency = 1
                slot.title.Visible = false
                slot.sepLine.Visible = true
            elseif it.kind == "paragraph" then
                slot.title.Size = UDim2.new(1, -20, 0, 18)
                slot.title.Position = UDim2.new(0, 10, 0, 10)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.descLbl.Visible = true
                slot.descLbl.Text = tostring(it.desc or it.value or "")
            elseif it.kind == "stat" then
                slot.title.Size = UDim2.new(1, -135, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.valueLbl.Visible = true
                slot.valueLbl.Position = UDim2.new(1, -10, 0.5, 0)
                slot.valueLbl.Text = tostring(it.value or "-")
            elseif it.kind == "badge" or it.kind == "segmented" or it.kind == "radiogroup" or it.kind == "keybind" then
                slot.title.Size = UDim2.new(1, -115, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.pillBg.Visible = true
                if it.kind == "badge" then
                    slot.pillBg.BackgroundColor3 = it.color or SEMANTIC.Info
                    slot.pillLbl.Text = tostring(it.value or "OK")
                elseif it.kind == "keybind" then
                    local kn = typeof(it.value) == "EnumItem" and it.value.Name or tostring(it.value or "None")
                    slot.pillLbl.Text = kn
                elseif it.kind == "radiogroup" then
                    slot.pillLbl.Text = "● " .. tostring(it.value or "")
                else
                    slot.pillLbl.Text = tostring(it.value or "")
                end
            elseif it.kind == "colorpicker" then
                slot.title.Size = UDim2.new(1, -60, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.colorSwatch.Visible = true
                slot.colorSwatch.BackgroundColor3 = typeof(it.value) == "Color3" and it.value or ui.Theme.ModernAccent
            elseif it.kind == "stepper" then
                slot.title.Size = UDim2.new(1, -120, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.stepWrap.Visible = true
                slot.stepVal.Text = tostring(it.value or 0)
            elseif it.kind == "numberinput" then
                slot.title.Size = UDim2.new(1, -135, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.tbBg.Visible = true
                slot.tbInput.Text = tostring(it.value or 0)
            elseif it.kind == "rangeslider" then
                slot.title.Size = UDim2.new(1, -100, 0, 20)
                slot.title.Position = UDim2.new(0, 10, 0, 12)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                local rMin = type(it.value) == "table" and (it.value[1] or it.min) or it.min
                local rMax = type(it.value) == "table" and (it.value[2] or it.max) or it.max
                slot.valueLbl.Visible = true
                slot.valueLbl.Position = UDim2.new(1, -10, 0, 12)
                slot.valueLbl.Text = tostring(rMin) .. " - " .. tostring(rMax)
                slot.sliderTrack.Visible = true
                local span = math.max(0.0001, it.max - it.min)
                local a1 = math.clamp((rMin - it.min) / span, 0, 1)
                local a2 = math.clamp((rMax - it.min) / span, 0, 1)
                slot.sliderFill.Position = UDim2.new(a1, 0, 0, 0)
                slot.sliderFill.Size = UDim2.new(math.max(0.02, a2 - a1), 0, 1, 0)
            elseif it.kind == "holdbutton" then
                slot.title.Size = UDim2.new(1, -20, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Center
                slot.holdFill.Visible = true
            end
            slot.item = it
        end

        function section:_refreshVirtual()
            self._vUpdateQueued = false
            if self._destroyed or not self._vViewport or not self._vViewport.Parent then return end
            if self._vCanvasDirty then
                self._vCanvasDirty = false
                local contentH = math.max(0, self._vTotalHeight - self._vGap)
                self._vViewport.CanvasSize = UDim2.new(0, 0, 0, contentH)
                if not self._vExplicitHeight then
                    local nextH = math.min(self._vMaxViewportHeight, math.max(30, contentH))
                    if nextH ~= self._vViewportHeight then
                        self._vViewportHeight = nextH
                        self._vViewport.Size = UDim2.new(1, 0, 0, nextH)
                    end
                end
            end
            local items = self._vItems
            local count = #items
            local vpH = self._vViewportHeight
            local scrollY = self._vViewport.CanvasPosition.Y
            local overscan = (ui._virtualOverscan or 2) * 32
            local minY = math.max(0, scrollY - overscan)
            local maxY = scrollY + vpH + overscan

            local first = findFirstVisible(items, minY)
            local needed = {}
            for i = first, count do
                local it = items[i]
                if it.yOffset > maxY then break end
                needed[i] = true
            end

            -- Recycle slots that scrolled out of range
            for idx, slot in pairs(self._vActive) do
                if not needed[idx] then
                    slot.item = nil
                    slot.row.Visible = false
                    self._vPool[#self._vPool + 1] = slot
                    self._vActive[idx] = nil
                    self._vActiveCount -= 1
                end
            end

            -- Bind needed slots from pool or allocate new row once
            for idx in pairs(needed) do
                if not self._vActive[idx] then
                    local slot = table.remove(self._vPool) or createVirtualRow()
                    self._vActive[idx] = slot
                    self._vActiveCount += 1
                    bindSlot(slot, items[idx])
                end
            end
        end

        function section:_queueVirtualRefresh()
            if ui._batchDepth and ui._batchDepth > 0 then
                self._vRefreshPending = true
                return
            end
            if self._vUpdateQueued then return end
            self._vRefreshPending = false
            self._vUpdateQueued = true
            task.defer(function()
                if not self._destroyed then self:_refreshVirtual() end
            end)
        end

        function section:_addVirtualItem(kind, titleOrOpts, extra)
            local titleStr, opts = normalizeTitle(titleOrOpts, kind:gsub("^%l", string.upper))
            if type(extra) == "table" then
                for k, v in pairs(extra) do
                    if opts[k] == nil then opts[k] = v end
                end
            end
            local h = tonumber(opts.height) or defaultHeightForKind(kind)
            local y = self._vTotalHeight
            self._vTotalHeight = y + h + self._vGap

            local val = opts.default
            if kind == "toggle" then val = opts.default == true
            elseif kind == "slider" then val = tonumber(opts.default) or tonumber(opts.min) or 0
            elseif kind == "textbox" then val = tostring(opts.default or "")
            elseif kind == "dropdown" or kind == "segmented" or kind == "radiogroup" then
                local list = opts.list or opts.items or {}
                local first = list[1]
                local fv = type(first) == "table" and (first.value ~= nil and first.value or first.title) or first
                val = opts.default ~= nil and opts.default or fv
            elseif kind == "rangeslider" then
                val = { tonumber(opts.defaultMin) or tonumber(opts.min) or 0, tonumber(opts.defaultMax) or tonumber(opts.max) or 100 }
            elseif kind == "stepper" or kind == "numberinput" then
                val = tonumber(opts.default) or tonumber(opts.min) or 0
            elseif kind == "stat" then
                val = opts.value ~= nil and opts.value or opts.default or "-"
            elseif kind == "badge" then
                val = opts.text or opts.default or "OK"
            elseif kind == "keybind" then
                val = opts.key or opts.default or Enum.KeyCode.RightControl
            elseif kind == "colorpicker" then
                val = typeof(opts.default) == "Color3" and opts.default or ui.Theme.ModernAccent
            end

            local flag = opts.flag or opts.Flag
            if flag and ui._pendingConfig and ui._pendingConfig[flag] ~= nil then
                val = ui._pendingConfig[flag]
                ui._pendingConfig[flag] = nil
            end

            local item = {
                id = #self._vItems + 1,
                kind = kind,
                title = titleStr,
                value = val,
                flag = flag,
                callback = opts.callback or opts.Callback,
                min = tonumber(opts.min) or 0,
                max = tonumber(opts.max) or 100,
                step = tonumber(opts.step) or 1,
                list = opts.list or opts.items or opts.options or {},
                desc = opts.desc or opts.description or opts.content or opts.text,
                duration = tonumber(opts.duration) or 0.7,
                unit = (type(opts.units) == "table" and opts.units[1]) or opts.unit or "",
                color = opts.color,
                height = h,
                yOffset = y,
            }
            self._vItems[#self._vItems + 1] = item
            self._vCanvasDirty = true

            local handle = {
                Section = self,
                Options = opts,
                Kind = kind,
                ConfigKey = flag,
                _defaultValue = val,
                Get = function() return item.value end,
                Set = function(_, newVal, silent)
                    if type(newVal) ~= "table" and item.value == newVal then return end
                    item.value = newVal
                    if flag then ui._state[flag] = newVal end
                    local slot = self._vActive[item.id]
                    if slot then bindSlot(slot, item) end
                    if not silent then
                        safeCall(item.callback, newVal)
                        if ui._scheduleAutoSave then ui:_scheduleAutoSave() end
                    end
                end,
            }
            item._handle = handle
            if flag then
                ui._controls[flag] = handle
                ui._state[flag] = val
            else
                -- [OPT:MEMORY] Avoid polluting ui._controls with thousands of unflagged virtual items
                ui._controlIndex += 1
            end
            self._handles[#self._handles + 1] = handle
            self:_queueVirtualRefresh()
            return handle
        end

        -- [STAGE 5] Unified table-driven registration for virtualized controls + uppercase Add* aliases.
        local VIRTUAL_SPECS = {
            { "Toggle", "toggle", function(t, d, cb) return type(t) == "table" and t or { title = t, default = d, callback = cb } end },
            { "Button", "button", function(t, cb) return type(t) == "table" and t or { title = t, callback = cb } end },
            { "Label", "label", function(t) return type(t) == "table" and t or { title = t } end },
            { "Slider", "slider", function(t, d, mn, mx, cb) return type(t) == "table" and t or { title = t, default = d, min = mn, max = mx, callback = cb } end },
            { "Textbox", "textbox", function(t, d, cb) return type(t) == "table" and t or { title = t, default = d, callback = cb } end },
            { "Dropdown", "dropdown", function(t, list, d, cb) return type(t) == "table" and t or { title = t, list = list, default = d, callback = cb } end },
            { "Separator", "separator", function() return { title = "" } end },
            { "Paragraph", "paragraph", function(t, desc) return type(t) == "table" and t or { title = t, desc = desc } end },
            { "Stat", "stat", function(t, v) return type(t) == "table" and t or { title = t, value = v } end },
            { "Badge", "badge", function(t, text, cb) return type(t) == "table" and t or { title = t, text = text, callback = cb } end },
            { "RangeSlider", "rangeslider", function(t) return type(t) == "table" and t or { title = tostring(t or "Range") } end },
            { "SegmentedControl", "segmented", function(t) return type(t) == "table" and t or { title = tostring(t or "Mode") } end },
            { "Stepper", "stepper", function(t) return type(t) == "table" and t or { title = tostring(t or "Step") } end },
            { "RadioGroup", "radiogroup", function(t) return type(t) == "table" and t or { title = tostring(t or "Radio") } end },
            { "NumberInput", "numberinput", function(t) return type(t) == "table" and t or { title = tostring(t or "Number") } end },
            { "ColorPicker", "colorpicker", function(t, d, cb) return type(t) == "table" and t or { title = t, default = d, callback = cb } end },
            { "Keybind", "keybind", function(t, k, cb) return type(t) == "table" and t or { title = t, key = k, callback = cb } end },
            { "HoldButton", "holdbutton", function(t) return type(t) == "table" and t or { title = tostring(t or "Hold Button") } end },
            { "PlayerPicker", "dropdown", function(t)
                local opts = type(t) == "table" and t or { title = tostring(t or "Player") }
                local names = {}
                for _, p in ipairs(Players:GetPlayers()) do names[#names + 1] = p.Name end
                if #names == 0 then names[1] = "None" end
                opts.list = names
                opts.default = opts.default or names[1]
                return opts
            end },
        }
        for _, spec in ipairs(VIRTUAL_SPECS) do
            local suffix, kind, buildOpts = spec[1], spec[2], spec[3]
            local fn = function(selfRef, ...)
                return selfRef:_addVirtualItem(kind, buildOpts(...))
            end
            section["add" .. suffix] = fn
            section["Add" .. suffix] = fn
        end

        function section:ClearVirtual()
            for idx, slot in pairs(self._vActive) do
                slot.item = nil
                slot.row.Visible = false
                self._vPool[#self._vPool + 1] = slot
                self._vActive[idx] = nil
            end
            self._vActiveCount = 0
            if self._handles then
                for i = #self._handles, 1, -1 do
                    local h = self._handles[i]
                    if h and h.ConfigKey and ui._controls[h.ConfigKey] == h then
                        ui._controls[h.ConfigKey] = nil
                    end
                    if h then h._destroyed = true end
                    self._handles[i] = nil
                end
            end
            table.clear(self._vItems)
            self._vTotalHeight = 0
            vpFrame.CanvasSize = UDim2.new(0, 0, 0, 0)
            vpFrame.CanvasPosition = Vector2.new(0, 0)
            if not self._vExplicitHeight then
                self._vViewportHeight = 32
                vpFrame.Size = UDim2.new(1, 0, 0, 32)
            end
        end

        ui:_connect(vpFrame:GetPropertyChangedSignal("CanvasPosition"), function()
            if not section._destroyed then section:_queueVirtualRefresh() end
        end)
    end
end
    end)()
    if type(_installVirtual) == 'function' then _installVirtual(Venyx, Venyx._ctx) end
end

-- [MERGED MODULE] extra.lua
do
    local _installExtra = (function()
-- Venyx Modded (Modular) — extra.lua
-- Extended controls: ColorPicker, Console, VirtualList, ProgressBar, RangeSlider,
-- SegmentedControl, Stepper, XYPad, RadioGroup, NumberInput, Stat, Badge, PlayerPicker, HoldButton.
return function(Venyx, ctx)
    ctx = ctx or Venyx._ctx
    local UI = ctx.UI
    local Page = ctx.Page
    local Section = ctx.Section
    local Players = ctx.Players
    local UserInputService = ctx.UserInputService
    local Workspace = ctx.Workspace
    local SEMANTIC = ctx.SEMANTIC
    local applyHairlineStroke = ctx.applyHairlineStroke
    local tween = ctx.tween
    local bindSubtleHover = ctx.bindSubtleHover
    local CLASSIC_ASSETS = ctx.CLASSIC_ASSETS
    local CLASSIC_SLICE = ctx.CLASSIC_SLICE
    local safeFire = ctx.safeFire
    local measureTextBounds = ctx.measureTextBounds
    local safeCall = ctx.safeCall
    local create = ctx.create
    local VENYX_MODULE_IMAGE = ctx.VENYX_MODULE_IMAGE
    local VENYX_MODULE_SLICE = ctx.VENYX_MODULE_SLICE
    local createVenyxModule = ctx.createVenyxModule
    local normalizeTitle = ctx.normalizeTitle
    local makeText = ctx.makeText

function Section:addColorPicker(titleOrOptions, defaultColor, callback)
    local title, options = normalizeTitle(titleOrOptions, "Color Picker")
    if type(titleOrOptions) == "table" then
        defaultColor = options.default or Color3.fromRGB(255, 150, 150)
        callback = options.callback
    end

    local ui = self.page.library
    local value = typeof(defaultColor) == "Color3" and defaultColor or Color3.fromRGB(255, 150, 150)
    local hue, saturation, brightness = Color3.toHSV(value)
    local rgb = {
        r = math.floor(value.R * 255 + 0.5),
        g = math.floor(value.G * 255 + 0.5),
        b = math.floor(value.B * 255 + 0.5),
    }

    -- Original 30px ImageButton module and 40x14 color swatch.
    local row = createVenyxModule(self.container, "ColorPicker", 30, ui.Theme.DarkContrast)
    ui:_bindTheme(row, "ImageColor3", "DarkContrast")
    local label = makeText(row, title, 12, ui.Theme.TextColor, Enum.Font.Gotham)
    label.Name = "Title"
    label.AnchorPoint = Vector2.new(0, 0.5)
    label.Position = UDim2.new(0, 10, 0.5, 1)
    label.Size = UDim2.new(0.5, 0, 1, 0)
    label.TextTransparency = 0.1
    label.ZIndex = 3
    ui:_bindTheme(label, "TextColor3", "TextColor")

    local swatch = create("ImageButton", row, {
        Name = "Button",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(1, -50, 0.5, -7),
        Size = UDim2.new(0, 40, 0, 14),
        ZIndex = 3,
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = value,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        AutoButtonColor = false,
    })

    local handle = self:_makeHandle(title, row, "Color3", options)
    handle._callback = callback
    handle._defaultValue = value
    handle.Popup = nil
    local popup, popupTitle, canvas, canvasCursor, hueBar, hueSelect, rgbBoxes
    local popupOpen = false
    local draggingMode = nil
    local activeTouch = nil
    local popupTween = nil
    local dragChangedConn, dragEndedConn

    local function stopDrag()
        draggingMode, activeTouch = nil, nil
        if dragChangedConn then dragChangedConn:Disconnect(); dragChangedConn = nil end
        if dragEndedConn then dragEndedConn:Disconnect(); dragEndedConn = nil end
    end

    local function renderColor()
        swatch.ImageColor3 = value
        if not popup then return end
        canvas.ImageColor3 = Color3.fromHSV(hue, 1, 1)
        canvasCursor.Position = UDim2.new(saturation, 0, 1 - brightness, 0)
        hueSelect.Position = UDim2.new(hue, 0, 0, 0)
        for channel, box in pairs(rgbBoxes) do
            if UserInputService:GetFocusedTextBox() ~= box then box.Text = tostring(rgb[channel]) end
        end
    end

    local function setColor(nextColor, silent)
        if typeof(nextColor) ~= "Color3" then return false end
        value = nextColor
        hue, saturation, brightness = Color3.toHSV(value)
        rgb.r = math.floor(value.R * 255 + 0.5)
        rgb.g = math.floor(value.G * 255 + 0.5)
        rgb.b = math.floor(value.B * 255 + 0.5)
        renderColor()
        if not silent then safeFire(handle._callback, value) end
        return true
    end

    local function closePicker()
        if not popupOpen then return end
        popupOpen = false
        stopDrag()
        if ui._activePicker == handle then ui._activePicker = nil end
        if popupTween then pcall(function() popupTween:Cancel() end) end
        if popup and popup.Parent then
            popupTween = tween(popup, 0.2, { Size = UDim2.new(0, 0, 0, 0) })
            task.delay(0.22, function()
                if not popupOpen and popup and popup.Parent then popup.Visible = false end
            end)
        end
    end

    local function setCanvasFromInput(position)
        if not canvas or canvas.AbsoluteSize.X <= 0 or canvas.AbsoluteSize.Y <= 0 then return end
        saturation = math.clamp((position.X - canvas.AbsolutePosition.X) / canvas.AbsoluteSize.X, 0, 1)
        brightness = 1 - math.clamp((position.Y - canvas.AbsolutePosition.Y) / canvas.AbsoluteSize.Y, 0, 1)
        value = Color3.fromHSV(hue, saturation, brightness)
        rgb.r = math.floor(value.R * 255 + 0.5)
        rgb.g = math.floor(value.G * 255 + 0.5)
        rgb.b = math.floor(value.B * 255 + 0.5)
        renderColor()
        safeFire(handle._callback, value)
    end

    local function setHueFromInput(position)
        if not hueBar or hueBar.AbsoluteSize.X <= 0 then return end
        hue = math.clamp((position.X - hueBar.AbsolutePosition.X) / hueBar.AbsoluteSize.X, 0, 1)
        value = Color3.fromHSV(hue, saturation, brightness)
        rgb.r = math.floor(value.R * 255 + 0.5)
        rgb.g = math.floor(value.G * 255 + 0.5)
        rgb.b = math.floor(value.B * 255 + 0.5)
        renderColor()
        safeFire(handle._callback, value)
    end

    -- [OPT:INPUT] Lazy drag listeners: InputChanged/InputEnded connected ONLY while dragging.
    local function beginDrag(mode, inputObject)
        stopDrag()
        draggingMode = mode
        if inputObject.UserInputType == Enum.UserInputType.Touch then activeTouch = inputObject end
        if mode == "Canvas" then
            setCanvasFromInput(inputObject.Position)
        else
            setHueFromInput(inputObject.Position)
        end
        dragChangedConn = UserInputService.InputChanged:Connect(function(changed)
            if not draggingMode then return end
            if changed.UserInputType == Enum.UserInputType.MouseMovement
                or (changed.UserInputType == Enum.UserInputType.Touch and changed == activeTouch) then
                if draggingMode == "Canvas" then setCanvasFromInput(changed.Position) else setHueFromInput(changed.Position) end
            end
        end)
        dragEndedConn = UserInputService.InputEnded:Connect(function(ended)
            if ended.UserInputType == Enum.UserInputType.MouseButton1
                or (ended.UserInputType == Enum.UserInputType.Touch and ended == activeTouch) then
                stopDrag()
            end
        end)
    end

    -- [OPT:MEMORY][OPT:GPU] Lazy-create ColorPicker popup on first open.
    -- Saves ~15 Instances + Glow + UIGradient per unused ColorPicker at startup.
    local function ensurePopup()
        if popup and popup.Parent then return end
        popup = create("ImageLabel", ui._gui, {
            Name = "ColorPicker",
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.75, 0, 0.4, 0),
            Size = UDim2.new(0, 162, 0, 169),
            BackgroundTransparency = 1,
            Image = CLASSIC_ASSETS.Module,
            ImageColor3 = ui.Theme.Background,
            ScaleType = Enum.ScaleType.Slice,
            SliceCenter = CLASSIC_SLICE,
            Visible = false,
            ZIndex = 40,
            ClipsDescendants = true,
        })
        ui:_bindTheme(popup, "ImageColor3", "Background")
        local glow = create("ImageLabel", popup, {
            Name = "Glow",
            BackgroundTransparency = 1,
            Position = UDim2.new(0, -15, 0, -15),
            Size = UDim2.new(1, 30, 1, 30),
            ZIndex = 0,
            Image = CLASSIC_ASSETS.Glow,
            ImageColor3 = ui.Theme.Glow,
            ScaleType = Enum.ScaleType.Slice,
            SliceCenter = Rect.new(22, 22, 278, 278),
            Visible = not ui._lowGpu,
        })
        ui:_bindTheme(glow, "ImageColor3", "Glow")

        popupTitle = makeText(popup, handle.Options.title, 14, ui.Theme.TextColor, Enum.Font.GothamSemibold)
        popupTitle.Position = UDim2.new(0, 10, 0, 8)
        popupTitle.Size = UDim2.new(1, -40, 0, 16)
        popupTitle.ZIndex = 42
        ui:_bindTheme(popupTitle, "TextColor3", "TextColor")

        local close = create("ImageButton", popup, {
            Name = "Close",
            BackgroundTransparency = 1,
            Position = UDim2.new(1, -26, 0, 8),
            Size = UDim2.new(0, 16, 0, 16),
            Image = "rbxassetid://5012538583",
            ImageColor3 = ui.Theme.TextColor,
            ZIndex = 42,
        })
        ui:_bindTheme(close, "ImageColor3", "TextColor")

        local content = create("Frame", popup, {
            Name = "Container",
            BackgroundTransparency = 1,
            Position = UDim2.new(0, 8, 0, 32),
            Size = UDim2.new(1, -18, 1, -40),
            ZIndex = 41,
        })
        create("UIListLayout", content, { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) })

        canvas = create("ImageButton", content, {
            Name = "Canvas",
            BackgroundTransparency = 1,
            BorderColor3 = ui.Theme.LightContrast,
            Size = UDim2.new(1, 0, 0, 60),
            AutoButtonColor = false,
            Image = "rbxassetid://5108535320",
            ImageColor3 = Color3.fromHSV(hue, 1, 1),
            ScaleType = Enum.ScaleType.Slice,
            SliceCenter = CLASSIC_SLICE,
            ZIndex = 42,
        })
        create("ImageLabel", canvas, {
            Name = "White_Overlay",
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 60),
            Image = "rbxassetid://5107152351",
            ScaleType = Enum.ScaleType.Slice,
            SliceCenter = CLASSIC_SLICE,
            ZIndex = 43,
        })
        create("ImageLabel", canvas, {
            Name = "Black_Overlay",
            BackgroundTransparency = 1,
            Size = UDim2.new(1, 0, 0, 60),
            Image = "rbxassetid://5107152095",
            ScaleType = Enum.ScaleType.Slice,
            SliceCenter = CLASSIC_SLICE,
            ZIndex = 44,
        })
        canvasCursor = create("ImageLabel", canvas, {
            Name = "Cursor",
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1,
            Size = UDim2.new(0, 10, 0, 10),
            Image = "rbxassetid://5100115962",
            Position = UDim2.new(saturation, 0, 1 - brightness, 0),
            ZIndex = 45,
        })

        hueBar = create("ImageButton", content, {
            Name = "Color",
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Position = UDim2.new(0, 0, 0, 4),
            Size = UDim2.new(1, 0, 0, 16),
            ZIndex = 42,
            AutoButtonColor = false,
            Image = CLASSIC_ASSETS.Module,
            ScaleType = Enum.ScaleType.Slice,
            SliceCenter = CLASSIC_SLICE,
        })
        hueSelect = create("Frame", hueBar, {
            Name = "Select",
            BackgroundColor3 = ui.Theme.TextColor,
            BorderSizePixel = 1,
            Position = UDim2.new(hue, 0, 0, 0),
            Size = UDim2.new(0, 2, 1, 0),
            ZIndex = 43,
        })
        ui:_bindTheme(hueSelect, "BackgroundColor3", "TextColor")
        create("UIGradient", hueBar, {
            Color = ColorSequence.new({
                ColorSequenceKeypoint.new(0.00, Color3.fromRGB(255, 0, 0)),
                ColorSequenceKeypoint.new(0.17, Color3.fromRGB(255, 255, 0)),
                ColorSequenceKeypoint.new(0.33, Color3.fromRGB(0, 255, 0)),
                ColorSequenceKeypoint.new(0.50, Color3.fromRGB(0, 255, 255)),
                ColorSequenceKeypoint.new(0.66, Color3.fromRGB(0, 0, 255)),
                ColorSequenceKeypoint.new(0.82, Color3.fromRGB(255, 0, 255)),
                ColorSequenceKeypoint.new(1.00, Color3.fromRGB(255, 0, 0)),
            }),
        })

        local inputs = create("Frame", content, {
            Name = "Inputs",
            BackgroundTransparency = 1,
            Position = UDim2.new(0, 10, 0, 158),
            Size = UDim2.new(1, 0, 0, 16),
            ZIndex = 42,
        })
        create("UIListLayout", inputs, {
            FillDirection = Enum.FillDirection.Horizontal,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 6),
        })

        rgbBoxes = {}
        for _, channel in ipairs({ "R", "G", "B" }) do
            local surface = create("ImageLabel", inputs, {
                Name = channel,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Size = UDim2.new(0.305, 0, 1, 0),
                Image = CLASSIC_ASSETS.Module,
                ImageColor3 = ui.Theme.DarkContrast,
                ScaleType = Enum.ScaleType.Slice,
                SliceCenter = CLASSIC_SLICE,
                ZIndex = 42,
            })
            ui:_bindTheme(surface, "ImageColor3", "DarkContrast")
            local channelLabel = makeText(surface, channel .. ":", 10, ui.Theme.TextColor)
            channelLabel.Size = UDim2.new(0.4, 0, 1, 0)
            channelLabel.ZIndex = 43
            local inputBox = create("TextBox", surface, {
                Name = "Textbox",
                BackgroundTransparency = 1,
                Position = UDim2.new(0.3, 0, 0, 0),
                Size = UDim2.new(0.6, 0, 1, 0),
                Font = Enum.Font.Gotham,
                Text = tostring(rgb[channel:lower()]),
                TextColor3 = ui.Theme.TextColor,
                TextSize = 10,
                ClearTextOnFocus = false,
                ZIndex = 43,
            })
            ui:_bindTheme(inputBox, "TextColor3", "TextColor")
            rgbBoxes[channel:lower()] = inputBox
        end

        local submit = createVenyxModule(content, "Submit", 20, ui.Theme.DarkContrast)
        submit.LayoutOrder = 5
        submit.ZIndex = 42
        local submitText = makeText(submit, "Submit", 11, ui.Theme.TextColor, Enum.Font.Gotham)
        submitText.Size = UDim2.fromScale(1, 1)
        submitText.ZIndex = 43
        ui:_bindTheme(submit, "ImageColor3", "DarkContrast")
        ui:_bindTheme(submitText, "TextColor3", "TextColor")

        handle.Popup = popup
        handle:_track(canvas.InputBegan:Connect(function(inputObject)
            if inputObject.UserInputType == Enum.UserInputType.MouseButton1 or inputObject.UserInputType == Enum.UserInputType.Touch then
                beginDrag("Canvas", inputObject)
            end
        end))
        handle:_track(hueBar.InputBegan:Connect(function(inputObject)
            if inputObject.UserInputType == Enum.UserInputType.MouseButton1 or inputObject.UserInputType == Enum.UserInputType.Touch then
                beginDrag("Hue", inputObject)
            end
        end))
        for channel, box in pairs(rgbBoxes) do
            handle:_track(box.FocusLost:Connect(function()
                local parsed = tonumber(box.Text)
                if parsed == nil then
                    renderColor()
                    return
                end
                rgb[channel] = math.clamp(math.floor(parsed + 0.5), 0, 255)
                value = Color3.fromRGB(rgb.r, rgb.g, rgb.b)
                hue, saturation, brightness = Color3.toHSV(value)
                renderColor()
                safeFire(handle._callback, value)
            end))
        end
        handle:_track(close.Activated:Connect(closePicker))
        handle:_track(submit.Activated:Connect(function()
            safeFire(handle._callback, value)
            closePicker()
        end))
        renderColor()
    end

    local function openPicker()
        if popupOpen then return end
        ensurePopup()
        if ui._activePicker and ui._activePicker ~= handle then ui._activePicker:Close() end
        popupOpen = true
        ui._activePicker = handle
        if popupTween then pcall(function() popupTween:Cancel() end) end
        local swatchPosition = swatch.AbsolutePosition
        local camera = Workspace.CurrentCamera
        local viewport = camera and camera.ViewportSize or Vector2.new(800, 600)
        local targetX = math.clamp(swatchPosition.X + 90, 90, viewport.X - 90)
        local targetY = math.clamp(swatchPosition.Y + 90, 90, viewport.Y - 90)
        popup.Position = UDim2.fromOffset(targetX, targetY)
        popup.Size = UDim2.new(0, 0, 0, 0)
        popup.Visible = true
        popupTween = tween(popup, 0.2, { Size = UDim2.new(0, 162, 0, 169) })
    end

    handle.Get = function() return value end
    handle.Set = function(_, nextColor, silent) return setColor(nextColor, silent) end
    function handle:Update(nextOptions)
        nextOptions = nextOptions or {}
        if nextOptions.title ~= nil then
            label.Text = tostring(nextOptions.title)
            if popupTitle then popupTitle.Text = tostring(nextOptions.title) end
            self.Options.title = tostring(nextOptions.title)
        end
        if nextOptions.callback ~= nil then self._callback = nextOptions.callback end
        if nextOptions.default ~= nil then setColor(nextOptions.default, true) end
        return self
    end
    function handle:Open() openPicker() return self end
    function handle:Close() closePicker() return self end
    function handle:Toggle() if popupOpen then closePicker() else openPicker() end return self end

    local originalDestroy = handle.Destroy
    function handle:Destroy()
        stopDrag()
        closePicker()
        if popup and popup.Parent then popup:Destroy() end
        popup = nil
        handle.Popup = nil
        originalDestroy(self)
    end

    handle:_track(swatch.Activated:Connect(function()
        handle:Toggle()
    end))

    renderColor()
    return handle
end


Section.AddColorPicker = Section.addColorPicker

function Section:addConsole(titleOrOptions)
    local title, options = normalizeTitle(titleOrOptions, "Console")
    local maxLines = math.max(10, math.floor(tonumber(options.maxLines) or 200))
    local height = math.max(80, math.floor(tonumber(options.height) or 140))
    local ui = self.page.library

    local row = createVenyxModule(self.container, "Console", height, ui.Theme.DarkContrast)
    ui:_bindTheme(row, "ImageColor3", "DarkContrast")

    local header = makeText(row, title, 12, ui.Theme.TextColor, Enum.Font.GothamSemibold)
    header.Position = UDim2.new(0, 10, 0, 4)
    header.Size = UDim2.new(1, -20, 0, 18)
    header.ZIndex = 3
    ui:_bindTheme(header, "TextColor3", "TextColor")

    local scroller = create("ScrollingFrame", row, {
        Name = "Lines",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 8, 0, 24),
        Size = UDim2.new(1, -16, 1, -30),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = ui.Theme.LightContrast,
        ZIndex = 3,
    })
    ui:_bindTheme(scroller, "ScrollBarImageColor3", "LightContrast")
    create("UIListLayout", scroller, { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) })

    local labels = {}
    local lineHistory = {}
    local head = 0
    local totalWrites = 0
    local handle = self:_makeHandle(title, row, "Console")

    function handle:Log(message, color)
        local text = tostring(message or "")
        totalWrites += 1
        head = (head % maxLines) + 1
        lineHistory[head] = text
        local lbl = labels[head]
        if not lbl then
            lbl = makeText(scroller, text, 11, color or ui.Theme.TextColor, Enum.Font.Code)
            lbl.Size = UDim2.new(1, -4, 0, 14)
            lbl.TextWrapped = false
            lbl.TextTruncate = Enum.TextTruncate.AtEnd
            lbl.ZIndex = 4
            labels[head] = lbl
        else
            lbl.Text = text
            lbl.TextColor3 = color or ui.Theme.TextColor
        end
        lbl.LayoutOrder = totalWrites
        local count = math.min(totalWrites, maxLines)
        scroller.CanvasSize = UDim2.new(0, 0, 0, count * 16)
        scroller.CanvasPosition = Vector2.new(0, math.max(0, count * 16 - scroller.AbsoluteSize.Y))
        return self
    end

    function handle:Clear()
        head = 0
        totalWrites = 0
        table.clear(lineHistory)
        for i = 1, #labels do
            labels[i].Text = ""
            labels[i].LayoutOrder = 0
        end
        scroller.CanvasSize = UDim2.new(0, 0, 0, 0)
        return self
    end

    function handle:GetLines()
        local out = {}
        local count = math.min(totalWrites, maxLines)
        for i = 1, count do
            local idx = ((head - count + i - 1) % maxLines) + 1
            if lineHistory[idx] ~= nil then out[#out + 1] = lineHistory[idx] end
        end
        return out
    end

    return handle
end
Section.AddConsole = Section.addConsole

-- [OPT:SCALE][OPT:MEMORY] Virtual Scrolling List: renders ONLY visible rows (+2 buffer) for 500-10,000+ items.
function Section:addVirtualList(titleOrOptions, items, rowHeight, renderRow)
    local title, options = normalizeTitle(titleOrOptions, "List")
    local data = type(items) == "table" and items or (type(options.items) == "table" and options.items or {})
    local rHeight = math.max(18, math.floor(tonumber(rowHeight or options.rowHeight) or 24))
    local viewHeight = math.max(60, math.floor(tonumber(options.height) or 140))
    local renderer = type(renderRow) == "function" and renderRow or options.renderRow
    local ui = self.page.library

    local row = createVenyxModule(self.container, "VirtualList", viewHeight + 28, ui.Theme.DarkContrast)
    ui:_bindTheme(row, "ImageColor3", "DarkContrast")

    local header = makeText(row, title, 12, ui.Theme.TextColor, Enum.Font.GothamSemibold)
    header.Position = UDim2.new(0, 10, 0, 4)
    header.Size = UDim2.new(1, -20, 0, 18)
    header.ZIndex = 3
    ui:_bindTheme(header, "TextColor3", "TextColor")

    local scroller = create("ScrollingFrame", row, {
        Name = "Viewport",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 8, 0, 24),
        Size = UDim2.new(1, -16, 0, viewHeight),
        CanvasSize = UDim2.new(0, 0, 0, #data * rHeight),
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = ui.Theme.LightContrast,
        ZIndex = 3,
    })
    ui:_bindTheme(scroller, "ScrollBarImageColor3", "LightContrast")

    local poolSize = math.ceil(viewHeight / rHeight) + 2
    local rowPool = {}
    for i = 1, poolSize do
        local slot = makeText(scroller, "", 11, ui.Theme.TextColor)
        slot.Size = UDim2.new(1, -6, 0, rHeight - 2)
        slot.Position = UDim2.new(0, 2, 0, 0)
        slot.Visible = false
        slot.ZIndex = 4
        ui:_bindTheme(slot, "TextColor3", "TextColor")
        rowPool[i] = slot
    end

    local function updateWindow()
        local topY = scroller.CanvasPosition.Y
        local firstIdx = math.max(1, math.floor(topY / rHeight) + 1)
        for i = 1, poolSize do
            local dataIdx = firstIdx + i - 1
            local slot = rowPool[i]
            local item = data[dataIdx]
            if item ~= nil then
                slot.Visible = true
                slot.Position = UDim2.new(0, 2, 0, (dataIdx - 1) * rHeight)
                if renderer then
                    safeCall(renderer, slot, item, dataIdx)
                else
                    slot.Text = tostring(item)
                end
            else
                slot.Visible = false
            end
        end
    end

    local handle = self:_makeHandle(title, row, "VirtualList")
    handle:_track(scroller:GetPropertyChangedSignal("CanvasPosition"):Connect(updateWindow))

    function handle:SetItems(nextItems)
        data = type(nextItems) == "table" and nextItems or {}
        scroller.CanvasSize = UDim2.new(0, 0, 0, #data * rHeight)
        updateWindow()
        return self
    end

    function handle:GetItems()
        return data
    end

    updateWindow()
    return handle
end
Section.AddVirtualList = Section.addVirtualList

function Section:addProgressBar(titleOrOptions, initialValue, callback)
    local title, options = normalizeTitle(titleOrOptions, "Progress")
    if type(titleOrOptions) == "table" then
        initialValue = options.value or options.default or 0
        callback = options.callback
    end
    local ui = self.page.library
    local value = math.clamp(tonumber(initialValue) or 0, 0, 100)
    local row = ui:_makePanel(self.container, "ProgressBar", 43)
    local label = makeText(row, title, 11, ui.Theme.TextColor)
    label.Name = "Title"
    label.Position = UDim2.new(0, 10, 0, 4)
    label.Size = UDim2.new(1, -65, 0, 15)
    local valueLabel = makeText(row, tostring(math.floor(value + 0.5)) .. "%", 11, ui.Theme.TextColor, Enum.Font.GothamSemibold, Enum.TextXAlignment.Right)
    valueLabel.Position = UDim2.new(1, -52, 0, 4)
    valueLabel.Size = UDim2.new(0, 42, 0, 15)
    local track = create("ImageLabel", row, {
        Name = "Track", BackgroundTransparency = 1,
        Position = UDim2.new(0, 10, 0, 25), Size = UDim2.new(1, -20, 0, 6),
        Image = CLASSIC_ASSETS.Module, ImageColor3 = ui.Theme.LightContrast,
        ScaleType = Enum.ScaleType.Slice, SliceCenter = CLASSIC_SLICE,
        ZIndex = 3,
    })
    local fill = create("ImageLabel", track, {
        Name = "Fill", BackgroundTransparency = 1,
        Size = UDim2.new(value / 100, 0, 1, 0),
        Image = CLASSIC_ASSETS.Module, ImageColor3 = ui.Theme.TextColor,
        ScaleType = Enum.ScaleType.Slice, SliceCenter = CLASSIC_SLICE,
        ZIndex = 4,
    })
    ui:_bindTheme(label, "TextColor3", "TextColor")
    ui:_bindTheme(valueLabel, "TextColor3", "TextColor")
    ui:_bindTheme(track, "ImageColor3", "LightContrast")
    ui:_bindTheme(fill, "ImageColor3", "TextColor")
    local handle = self:_makeHandle(title, row, "Number", options)
    handle._callback = callback
    handle._defaultValue = value
    function handle:Set(nextValue, silent)
        value = math.clamp(tonumber(nextValue) or 0, 0, 100)
        tween(fill, 0.2, { Size = UDim2.new(value / 100, 0, 1, 0) })
        valueLabel.Text = tostring(math.floor(value + 0.5)) .. "%"
        if not silent then safeCall(self._callback, value) end
        return value
    end
    function handle:Get() return value end
    function handle:Update(nextOptions)
        nextOptions = nextOptions or {}
        if nextOptions.title then label.Text = tostring(nextOptions.title) end
        if nextOptions.callback ~= nil then self._callback = nextOptions.callback end
        if nextOptions.value ~= nil then self:Set(nextOptions.value) end
        return self
    end
    return handle
end

-- [OPT:UX] Dual-Thumb Range Slider (Classic Venyx track + active span highlight)
Section.AddProgressBar = Section.addProgressBar

function Section:addRangeSlider(titleOrOptions, defaultMin, defaultMax, minValue, maxValue, callback)
    local title, options = normalizeTitle(titleOrOptions, "Range")
    if type(titleOrOptions) ~= "table" then
        options.defaultMin = defaultMin
        options.defaultMax = defaultMax
        options.min = minValue
        options.max = maxValue
        options.callback = callback
    end
    local ui = self.page.library
    local minV = tonumber(options.min) or 0
    local maxV = tonumber(options.max) or 100
    if maxV <= minV then maxV = minV + 100 end
    local step = tonumber(options.step) or 1
    local curMin = math.clamp(tonumber(options.defaultMin) or minV, minV, maxV)
    local curMax = math.clamp(tonumber(options.defaultMax) or maxV, curMin, maxV)

    local root = create("ImageLabel", self.container, {
        Name = "RangeSlider_" .. title,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 48),
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = ui.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
        ZIndex = 2,
    })
    ui:_bindTheme(root, "ImageColor3", "DarkContrast")
    local label = makeText(root, title, 12, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
    label.Position = UDim2.new(0, 10, 0, 6)
    label.Size = UDim2.new(1, -120, 0, 18)
    label.TextTruncate = Enum.TextTruncate.AtEnd
    label.ZIndex = 3
    ui:_bindTheme(label, "TextColor3", "TextColor")

    local valLabel = makeText(root, tostring(curMin) .. " – " .. tostring(curMax), 11, ui.Theme.TextColor, Enum.Font.GothamSemibold, Enum.TextXAlignment.Right)
    valLabel.AnchorPoint = Vector2.new(1, 0)
    valLabel.Position = UDim2.new(1, -10, 0, 6)
    valLabel.Size = UDim2.new(0, 100, 0, 18)
    valLabel.ZIndex = 3
    ui:_bindTheme(valLabel, "TextColor3", "TextColor")

    local track = create("ImageLabel", root, {
        Name = "Track",
        Position = UDim2.new(0, 12, 1, -16),
        Size = UDim2.new(1, -24, 0, 6),
        BackgroundTransparency = 1,
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = ui.Theme.LightContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
        ZIndex = 3,
    })
    ui:_bindTheme(track, "ImageColor3", "LightContrast")

    local fill = create("ImageLabel", track, {
        Name = "ActiveRange",
        BackgroundTransparency = 1,
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = ui.Theme.ModernAccent,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
        ZIndex = 4,
    })
    ui:_bindTheme(fill, "ImageColor3", "ModernAccent")

    local function makeThumb(name)
        local th = create("ImageButton", track, {
            Name = name,
            AnchorPoint = Vector2.new(0.5, 0.5),
            Size = UDim2.new(0, 12, 0, 12),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Image = "",
            ZIndex = 5,
        })
        create("UICorner", th, { CornerRadius = UDim.new(1, 0) })
        return th
    end
    local minThumb = makeThumb("MinThumb")
    local maxThumb = makeThumb("MaxThumb")

    local handle = self:_makeHandle(title, root, "Range", options)
    handle._callback = options.callback
    handle._defaultValue = { min = curMin, max = curMax }
    handle._titleLabel = label

    local function refresh()
        local span = maxV - minV
        local a0 = math.clamp((curMin - minV) / span, 0, 1)
        local a1 = math.clamp((curMax - minV) / span, 0, 1)
        minThumb.Position = UDim2.new(a0, 0, 0.5, 0)
        maxThumb.Position = UDim2.new(a1, 0, 0.5, 0)
        fill.Position = UDim2.new(a0, 0, 0, 0)
        fill.Size = UDim2.new(math.max(0.01, a1 - a0), 0, 1, 0)
        valLabel.Text = tostring(curMin) .. " – " .. tostring(curMax)
    end
    refresh()

    function handle:Set(newMin, newMax, silent)
        if type(newMin) == "table" then
            silent = newMax
            newMax = newMin.max or newMin[2]
            newMin = newMin.min or newMin[1]
        end
        curMin = math.clamp(tonumber(newMin) or curMin, minV, maxV)
        curMax = math.clamp(tonumber(newMax) or curMax, curMin, maxV)
        refresh()
        if not silent then safeCall(self._callback, curMin, curMax) end
        return curMin, curMax
    end
    function handle:Get() return { min = curMin, max = curMax } end

    local function bindThumbDrag(thumb, isMax)
        handle:_track(thumb.InputBegan:Connect(function(inp)
            if inp.UserInputType ~= Enum.UserInputType.MouseButton1 and inp.UserInputType ~= Enum.UserInputType.Touch then return end
            local moveConn, endConn
            local function updateX(px)
                local w = math.max(1, track.AbsoluteSize.X)
                local alpha = math.clamp((px - track.AbsolutePosition.X) / w, 0, 1)
                local raw = minV + (maxV - minV) * alpha
                local snapped = math.clamp(math.floor(raw / step + 0.5) * step, minV, maxV)
                if isMax then
                    curMax = math.max(curMin, snapped)
                else
                    curMin = math.min(curMax, snapped)
                end
                refresh()
                safeCall(handle._callback, curMin, curMax)
            end
            updateX(inp.Position.X)
            moveConn = ui:_connect(UserInputService.InputChanged, function(mInp)
                if mInp.UserInputType == Enum.UserInputType.MouseMovement or mInp.UserInputType == Enum.UserInputType.Touch then
                    updateX(mInp.Position.X)
                end
            end)
            endConn = ui:_connect(UserInputService.InputEnded, function(eInp)
                if eInp.UserInputType == Enum.UserInputType.MouseButton1 or eInp.UserInputType == Enum.UserInputType.Touch then
                    if moveConn then ui:_disconnectTracked(moveConn); moveConn = nil end
                    if endConn then ui:_disconnectTracked(endConn); endConn = nil end
                end
            end)
        end))
    end
    bindThumbDrag(minThumb, false)
    bindThumbDrag(maxThumb, true)
    if options.flag then ui._controls[options.flag] = handle end
    if options.info then handle:AddInfo(options.info) end
    return handle
end
Section.AddRangeSlider = Section.addRangeSlider

-- [OPT:UX] Segmented Pill Control (instant single-row mode switcher with animated accent pill)
function Section:addSegmentedControl(titleOrOptions, items, defaultValue, callback)
    local title, options = normalizeTitle(titleOrOptions, "Mode")
    if type(titleOrOptions) ~= "table" then
        options.items = items
        options.default = defaultValue
        options.callback = callback
    end
    local ui = self.page.library
    local list = options.items or options.list or { "Low", "Mid", "High" }
    local count = math.max(1, #list)
    local selected = options.default ~= nil and options.default or list[1]

    local root = create("ImageLabel", self.container, {
        Name = "Segmented_" .. title,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 50),
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = ui.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
        ZIndex = 2,
    })
    ui:_bindTheme(root, "ImageColor3", "DarkContrast")
    local label = makeText(root, title, 12, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
    label.Position = UDim2.new(0, 10, 0, 5)
    label.Size = UDim2.new(1, -20, 0, 16)
    label.ZIndex = 3
    ui:_bindTheme(label, "TextColor3", "TextColor")

    local bar = create("Frame", root, {
        Name = "SegmentBar",
        Position = UDim2.new(0, 8, 0, 24),
        Size = UDim2.new(1, -16, 0, 20),
        BackgroundColor3 = ui.Theme.LightContrast,
        BorderSizePixel = 0,
        ZIndex = 3,
    })
    create("UICorner", bar, { CornerRadius = UDim.new(0, 4) })
    ui:_bindTheme(bar, "BackgroundColor3", "LightContrast")

    local indicator = create("Frame", bar, {
        Name = "ActivePill",
        Size = UDim2.new(1 / count, -2, 1, -2),
        Position = UDim2.new(0, 1, 0, 1),
        BackgroundColor3 = Color3.fromRGB(58, 62, 72),
        BorderSizePixel = 0,
        ZIndex = 4,
    })
    create("UICorner", indicator, { CornerRadius = UDim.new(0, 3) })
    applyHairlineStroke(indicator, 0.82, SEMANTIC.Hairline)

    local handle = self:_makeHandle(title, root, "Segmented", options)
    handle._callback = options.callback
    handle._defaultValue = selected
    handle._titleLabel = label

    local buttons = {}
    local function setSelected(val, silent)
        local idx = 1
        for i = 1, #list do
            if list[i] == val then idx = i; break end
        end
        selected = list[idx]
        tween(indicator, 0.18, { Position = UDim2.new((idx - 1) / count, 1, 0, 1) }, nil, nil, ui)
        for i, btn in ipairs(buttons) do
            btn.TextColor3 = (i == idx) and Color3.fromRGB(255, 255, 255) or ui.Theme.TextColor
            btn.TextTransparency = (i == idx) and 0 or 0.35
        end
        if not silent then safeCall(handle._callback, selected) end
    end

    for i, opt in ipairs(list) do
        local b = create("TextButton", bar, {
            Name = "Opt_" .. tostring(opt),
            Position = UDim2.new((i - 1) / count, 0, 0, 0),
            Size = UDim2.new(1 / count, 0, 1, 0),
            BackgroundTransparency = 1,
            AutoButtonColor = false,
            Font = Enum.Font.GothamSemibold,
            Text = tostring(opt),
            TextSize = 10,
            TextColor3 = ui.Theme.TextColor,
            ZIndex = 5,
        })
        buttons[i] = b
        handle:_track(b.Activated:Connect(function()
            setSelected(opt, false)
        end))
    end
    setSelected(selected, true)

    function handle:Set(v, silent) setSelected(v, silent); return selected end
    function handle:Get() return selected end
    if options.flag then ui._controls[options.flag] = handle end
    if options.info then handle:AddInfo(options.info) end
    return handle
end
Section.AddSegmentedControl = Section.addSegmentedControl

-- [OPT:UX] Precision Numeric Stepper (– [value] +)
function Section:addStepper(titleOrOptions, defaultValue, minValue, maxValue, stepValue, callback)
    local title, options = normalizeTitle(titleOrOptions, "Stepper")
    if type(titleOrOptions) ~= "table" then
        options.default = defaultValue
        options.min = minValue
        options.max = maxValue
        options.step = stepValue
        options.callback = callback
    end
    local ui = self.page.library
    local minV = tonumber(options.min) or 0
    local maxV = tonumber(options.max) or 100
    local step = tonumber(options.step) or 1
    local val = math.clamp(tonumber(options.default) or minV, minV, maxV)

    local root = create("ImageLabel", self.container, {
        Name = "Stepper_" .. title,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 30),
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = ui.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
        ZIndex = 2,
    })
    ui:_bindTheme(root, "ImageColor3", "DarkContrast")
    local label = makeText(root, title, 12, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
    label.Position = UDim2.new(0, 10, 0, 0)
    label.Size = UDim2.new(1, -120, 1, 0)
    label.TextTruncate = Enum.TextTruncate.AtEnd
    label.ZIndex = 3
    ui:_bindTheme(label, "TextColor3", "TextColor")

    local box = create("Frame", root, {
        Name = "StepperBox",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.new(0, 92, 0, 20),
        BackgroundColor3 = ui.Theme.LightContrast,
        BorderSizePixel = 0,
        ZIndex = 3,
    })
    create("UICorner", box, { CornerRadius = UDim.new(0, 4) })
    ui:_bindTheme(box, "BackgroundColor3", "LightContrast")

    local minusBtn = create("TextButton", box, {
        Size = UDim2.new(0, 22, 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = "–",
        TextColor3 = ui.Theme.TextColor,
        TextSize = 13,
        ZIndex = 4,
    })
    local plusBtn = create("TextButton", box, {
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.new(0, 22, 1, 0),
        BackgroundTransparency = 1,
        Font = Enum.Font.GothamBold,
        Text = "+",
        TextColor3 = ui.Theme.TextColor,
        TextSize = 13,
        ZIndex = 4,
    })
    local valLbl = makeText(box, tostring(val), 11, ui.Theme.TextColor, Enum.Font.GothamSemibold, Enum.TextXAlignment.Center)
    valLbl.Position = UDim2.new(0, 22, 0, 0)
    valLbl.Size = UDim2.new(1, -44, 1, 0)
    valLbl.ZIndex = 4
    ui:_bindTheme(minusBtn, "TextColor3", "TextColor")
    ui:_bindTheme(plusBtn, "TextColor3", "TextColor")
    ui:_bindTheme(valLbl, "TextColor3", "TextColor")

    local handle = self:_makeHandle(title, root, "Stepper", options)
    handle._callback = options.callback
    handle._defaultValue = val
    handle._titleLabel = label

    local function setVal(nextV, silent)
        val = math.clamp(math.floor((tonumber(nextV) or val) / step + 0.5) * step, minV, maxV)
        valLbl.Text = tostring(val)
        if not silent then safeCall(handle._callback, val) end
        return val
    end
    handle:_track(minusBtn.Activated:Connect(function() setVal(val - step, false) end))
    handle:_track(plusBtn.Activated:Connect(function() setVal(val + step, false) end))

    function handle:Set(v, silent) return setVal(v, silent) end
    function handle:Get() return val end
    if options.flag then ui._controls[options.flag] = handle end
    if options.info then handle:AddInfo(options.info) end
    return handle
end
Section.AddStepper = Section.addStepper

-- [OPT:UX] Unique 2D Vector XY Pad (drag crosshair dot for { X, Y } offset picking)
function Section:addXYPad(titleOrOptions, defaultX, defaultY, callback)
    local title, options = normalizeTitle(titleOrOptions, "XY Offset")
    if type(titleOrOptions) ~= "table" then
        options.defaultX = defaultX
        options.defaultY = defaultY
        options.callback = callback
    end
    local ui = self.page.library
    local curX = math.clamp(tonumber(options.defaultX) or 0, -1, 1)
    local curY = math.clamp(tonumber(options.defaultY) or 0, -1, 1)

    local root = create("ImageLabel", self.container, {
        Name = "XYPad_" .. title,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 118),
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = ui.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
        ZIndex = 2,
    })
    ui:_bindTheme(root, "ImageColor3", "DarkContrast")

    local label = makeText(root, title, 12, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
    label.Position = UDim2.new(0, 10, 0, 5)
    label.Size = UDim2.new(1, -110, 0, 16)
    label.ZIndex = 3
    ui:_bindTheme(label, "TextColor3", "TextColor")

    local readLbl = makeText(root, string.format("%.2f, %.2f", curX, curY), 10, ui.Theme.ModernAccent, Enum.Font.GothamSemibold, Enum.TextXAlignment.Right)
    readLbl.AnchorPoint = Vector2.new(1, 0)
    readLbl.Position = UDim2.new(1, -10, 0, 5)
    readLbl.Size = UDim2.new(0, 96, 0, 16)
    readLbl.ZIndex = 3
    ui:_bindTheme(readLbl, "TextColor3", "ModernAccent")

    local pad = create("Frame", root, {
        Name = "PadArea",
        Position = UDim2.new(0, 10, 0, 26),
        Size = UDim2.new(1, -20, 0, 82),
        BackgroundColor3 = ui.Theme.LightContrast,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 3,
    })
    create("UICorner", pad, { CornerRadius = UDim.new(0, 5) })
    ui:_bindTheme(pad, "BackgroundColor3", "LightContrast")

    -- Subtle center crosshair lines
    create("Frame", pad, { AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.new(0, 1, 1, 0), BackgroundColor3 = ui.Theme.TextColor, BackgroundTransparency = 0.85, BorderSizePixel = 0, ZIndex = 4 })
    create("Frame", pad, { AnchorPoint = Vector2.new(0, 0.5), Position = UDim2.fromScale(0, 0.5), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = ui.Theme.TextColor, BackgroundTransparency = 0.85, BorderSizePixel = 0, ZIndex = 4 })

    local dot = create("Frame", pad, {
        Name = "Dot",
        AnchorPoint = Vector2.new(0.5, 0.5),
        Size = UDim2.new(0, 10, 0, 10),
        BackgroundColor3 = ui.Theme.ModernAccent,
        BorderSizePixel = 0,
        ZIndex = 5,
    })
    create("UICorner", dot, { CornerRadius = UDim.new(1, 0) })
    ui:_bindTheme(dot, "BackgroundColor3", "ModernAccent")

    local handle = self:_makeHandle(title, root, "XYPad", options)
    handle._callback = options.callback
    handle._defaultValue = { x = curX, y = curY }
    handle._titleLabel = label

    local function refresh()
        dot.Position = UDim2.fromScale((curX + 1) * 0.5, (curY + 1) * 0.5)
        readLbl.Text = string.format("%.2f, %.2f", curX, curY)
    end
    refresh()

    handle:_track(pad.InputBegan:Connect(function(inp)
        if inp.UserInputType ~= Enum.UserInputType.MouseButton1 and inp.UserInputType ~= Enum.UserInputType.Touch then return end
        local moveConn, endConn
        local function applyPos(pos)
            local ax = math.clamp((pos.X - pad.AbsolutePosition.X) / math.max(1, pad.AbsoluteSize.X), 0, 1)
            local ay = math.clamp((pos.Y - pad.AbsolutePosition.Y) / math.max(1, pad.AbsoluteSize.Y), 0, 1)
            curX = math.floor((ax * 2 - 1) * 100 + 0.5) / 100
            curY = math.floor((ay * 2 - 1) * 100 + 0.5) / 100
            refresh()
            safeCall(handle._callback, curX, curY)
        end
        applyPos(inp.Position)
        moveConn = ui:_connect(UserInputService.InputChanged, function(mInp)
            if mInp.UserInputType == Enum.UserInputType.MouseMovement or mInp.UserInputType == Enum.UserInputType.Touch then
                applyPos(mInp.Position)
            end
        end)
        endConn = ui:_connect(UserInputService.InputEnded, function(eInp)
            if eInp.UserInputType == Enum.UserInputType.MouseButton1 or eInp.UserInputType == Enum.UserInputType.Touch then
                if moveConn then ui:_disconnectTracked(moveConn); moveConn = nil end
                if endConn then ui:_disconnectTracked(endConn); endConn = nil end
            end
        end)
    end))

    function handle:Set(x, y, silent)
        if type(x) == "table" then silent, x, y = y, x.x, x.y end
        curX = math.clamp(tonumber(x) or curX, -1, 1)
        curY = math.clamp(tonumber(y) or curY, -1, 1)
        refresh()
        if not silent then safeCall(self._callback, curX, curY) end
        return curX, curY
    end
    function handle:Get() return { x = curX, y = curY } end
    if options.flag then ui._controls[options.flag] = handle end
    if options.info then handle:AddInfo(options.info) end
    return handle
end
Section.AddXYPad = Section.addXYPad

-- =========================================================================
-- [OPT:UX] Extended Venyx Components (RadioGroup, NumberInput, Stat, Badge,
--          PlayerPicker, HoldButton) — Classic Venyx dark style
-- =========================================================================

-- 1) Radio Group: single choice with circular indicator dot + optional description.
function Section:addRadioGroup(titleOrOptions, items, defaultValue, callback)
    local title, options = normalizeTitle(titleOrOptions, "Radio Group")
    if type(titleOrOptions) ~= "table" then
        options.items = items
        options.default = defaultValue
        options.callback = callback
    end
    local ui = self.page.library
    local rawItems = options.items or options.options or {}
    local normalized = {}
    for i, entry in ipairs(rawItems) do
        if type(entry) == "table" then
            normalized[i] = {
                title = tostring(entry.title or entry.name or entry.value or ("Option " .. i)),
                desc = entry.desc or entry.description,
                value = entry.value ~= nil and entry.value or tostring(entry.title or entry.name or ("Option " .. i)),
            }
        else
            normalized[i] = { title = tostring(entry), desc = nil, value = entry }
        end
    end
    local selected = options.default
    if selected == nil and #normalized > 0 then selected = normalized[1].value end

    local root = create("ImageLabel", self.container, {
        Name = "RadioGroup_" .. title,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 0, 26),
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = ui.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
        ZIndex = 2,
    })
    ui:_bindTheme(root, "ImageColor3", "DarkContrast")

    local header = makeText(root, title, 12, ui.Theme.TextColor, Enum.Font.GothamSemibold, Enum.TextXAlignment.Left)
    header.Name = "Title"
    header.Position = UDim2.new(0, 10, 0, 4)
    header.Size = UDim2.new(1, -20, 0, 18)
    header.ZIndex = 3
    ui:_bindTheme(header, "TextColor3", "TextColor")

    local listFrame = create("Frame", root, {
        Name = "Options",
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 8, 0, 24),
        Size = UDim2.new(1, -16, 0, 0),
        ZIndex = 3,
    })
    local listLayout = create("UIListLayout", listFrame, {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 3),
    })

    local handle = self:_makeHandle(title, root, "String", options)
    handle._callback = options.callback
    handle._titleLabel = header
    handle._defaultValue = selected

    local rows = {}
    local function paintSelection()
        for _, r in ipairs(rows) do
            local active = (r.value == selected)
            tween(r.dot, 0.16, {
                Size = active and UDim2.new(0, 8, 0, 8) or UDim2.new(0, 0, 0, 0),
                BackgroundTransparency = active and 0 or 1,
            }, nil, nil, ui)
            tween(r.ringStroke, 0.16, {
                Color = active and ui.Theme.ModernAccent or SEMANTIC.RingIdle,
            }, nil, nil, ui)
            r.label.TextTransparency = active and 0 or 0.25
        end
    end

    local rowConns = {}
    local function clearRowConns()
        for i = #rowConns, 1, -1 do
            local conn = rowConns[i]
            rowConns[i] = nil
            if conn then
                handle._connections[conn] = nil
                ui._connections[conn] = nil
                pcall(function() conn:Disconnect() end)
            end
        end
    end

    local function rebuild(nextList)
        clearRowConns()
        for _, r in ipairs(rows) do
            if r.btn then r.btn:Destroy() end
        end
        table.clear(rows)
        local totalH = 0
        for i, item in ipairs(nextList) do
            local rowH = item.desc and 36 or 24
            local btn = create("TextButton", listFrame, {
                Name = "Opt_" .. i,
                BackgroundColor3 = ui.Theme.LightContrast,
                BackgroundTransparency = 0.65,
                BorderSizePixel = 0,
                AutoButtonColor = false,
                LayoutOrder = i,
                Size = UDim2.new(1, 0, 0, rowH),
                Text = "",
                ZIndex = 3,
            })
            create("UICorner", btn, { CornerRadius = UDim.new(0, 4) })
            ui:_bindTheme(btn, "BackgroundColor3", "LightContrast")

            local ring = create("Frame", btn, {
                Name = "Ring",
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 8, 0.5, 0),
                Size = UDim2.new(0, 14, 0, 14),
                BackgroundTransparency = 1,
                ZIndex = 4,
            })
            create("UICorner", ring, { CornerRadius = UDim.new(1, 0) })
            local ringStroke = create("UIStroke", ring, { Color = SEMANTIC.RingIdle, Thickness = 1.4 })
            local dot = create("Frame", ring, {
                Name = "Dot",
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                Size = UDim2.new(0, 0, 0, 0),
                BackgroundColor3 = ui.Theme.ModernAccent,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                ZIndex = 5,
            })
            create("UICorner", dot, { CornerRadius = UDim.new(1, 0) })
            ui:_bindTheme(dot, "BackgroundColor3", "ModernAccent")

            local lbl = makeText(btn, item.title, 11, ui.Theme.TextColor, Enum.Font.GothamMedium, Enum.TextXAlignment.Left)
            lbl.Position = UDim2.new(0, 28, 0, item.desc and 3 or 0)
            lbl.Size = UDim2.new(1, -34, 0, item.desc and 15 or rowH)
            lbl.ZIndex = 4
            ui:_bindTheme(lbl, "TextColor3", "TextColor")

            if item.desc then
                local descLbl = makeText(btn, tostring(item.desc), 10, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
                descLbl.TextTransparency = 0.4
                descLbl.Position = UDim2.new(0, 28, 0, 18)
                descLbl.Size = UDim2.new(1, -34, 0, 14)
                descLbl.ZIndex = 4
                ui:_bindTheme(descLbl, "TextColor3", "TextColor")
            end

            rows[#rows + 1] = { btn = btn, dot = dot, ringStroke = ringStroke, label = lbl, value = item.value }
            local rowConn = btn.MouseButton1Click:Connect(function()
                handle:Set(item.value, false)
            end)
            rowConns[#rowConns + 1] = rowConn
            handle:_track(rowConn)
            totalH += rowH + (i > 1 and 3 or 0)
        end
        listFrame.Size = UDim2.new(1, -16, 0, totalH)
        root.Size = UDim2.new(1, 0, 0, totalH + 32)
        paintSelection()
        if self.Resize then self:Resize() end
    end

    function handle:Get() return selected end
    function handle:Set(val, silent)
        selected = val
        paintSelection()
        if not silent then
            safeCall(self._callback, selected)
            if ui._scheduleAutoSave then ui:_scheduleAutoSave() end
        end
        return selected
    end
    function handle:Refresh(newItems)
        local nextNorm = {}
        for i, entry in ipairs(newItems or {}) do
            if type(entry) == "table" then
                nextNorm[i] = {
                    title = tostring(entry.title or entry.name or entry.value or ("Option " .. i)),
                    desc = entry.desc or entry.description,
                    value = entry.value ~= nil and entry.value or tostring(entry.title or entry.name or ("Option " .. i)),
                }
            else
                nextNorm[i] = { title = tostring(entry), desc = nil, value = entry }
            end
        end
        normalized = nextNorm
        rebuild(normalized)
        return self
    end

    rebuild(normalized)
    if options.info then handle:AddInfo(options.info) end
    return handle
end
Section.AddRadioGroup = Section.addRadioGroup

-- 2) Number Input: numeric-only textbox clamped to [min, max] with optional clickable unit switcher.
function Section:addNumberInput(titleOrOptions, defaultValue, minValue, maxValue, callback)
    local title, options = normalizeTitle(titleOrOptions, "Number Input")
    if type(titleOrOptions) ~= "table" then
        options.default = defaultValue
        options.min = minValue
        options.max = maxValue
        options.callback = callback
    end
    local ui = self.page.library
    local minV = tonumber(options.min) or 0
    local maxV = tonumber(options.max) or 100
    if maxV < minV then minV, maxV = maxV, minV end
    local step = tonumber(options.step)
    local precision = tonumber(options.precision)
    local units = type(options.units) == "table" and options.units or (options.unit and { tostring(options.unit) } or nil)
    local unitIdx = 1
    local function clampVal(v)
        local n = tonumber(v)
        if not n then return nil end
        n = math.clamp(n, minV, maxV)
        if step and step > 0 then
            n = minV + math.floor(((n - minV) / step) + 0.5) * step
            n = math.clamp(n, minV, maxV)
        end
        if precision ~= nil then
            local mult = 10 ^ math.max(0, precision)
            n = math.floor(n * mult + 0.5) / mult
        end
        return n
    end
    local value = clampVal(options.default) or minV

    local row = ui:_makePanel(self.container, "NumberInput", 30)
    local label = makeText(row, title, 12, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
    label.Name = "Title"
    label.Position = UDim2.new(0, 10, 0, 0)
    label.Size = UDim2.new(0.5, -10, 1, 0)
    label.TextTruncate = Enum.TextTruncate.AtEnd
    label.ZIndex = 3
    ui:_bindTheme(label, "TextColor3", "TextColor")

    local hasUnits = units and #units > 0
    local unitW = hasUnits and 34 or 0
    local unitBtn
    if hasUnits then
        unitBtn = create("TextButton", row, {
            Name = "UnitBtn",
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -10, 0.5, 0),
            Size = UDim2.new(0, unitW, 0, 18),
            BackgroundColor3 = ui.Theme.LightContrast,
            BorderSizePixel = 0,
            AutoButtonColor = false,
            Font = Enum.Font.GothamSemibold,
            Text = tostring(units[unitIdx]),
            TextSize = 10,
            TextColor3 = ui.Theme.ModernAccent,
            ZIndex = 5,
        })
        create("UICorner", unitBtn, { CornerRadius = UDim.new(0, 4) })
        ui:_bindTheme(unitBtn, "BackgroundColor3", "LightContrast")
        ui:_bindTheme(unitBtn, "TextColor3", "ModernAccent")
    end

    local boxRightOffset = hasUnits and (-14 - unitW) or -10
    local surface = create("ImageLabel", row, {
        Name = "InputSurface",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, boxRightOffset, 0.5, 0),
        Size = UDim2.new(0, 74, 0, 18),
        BackgroundTransparency = 1,
        Image = CLASSIC_ASSETS.Module,
        ImageColor3 = ui.Theme.LightContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = CLASSIC_SLICE,
        ZIndex = 3,
    })
    ui:_bindTheme(surface, "ImageColor3", "LightContrast")

    local box = create("TextBox", surface, {
        Name = "Box",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 4, 0, 0),
        Size = UDim2.new(1, -8, 1, 0),
        ClearTextOnFocus = false,
        Font = Enum.Font.GothamSemibold,
        Text = tostring(value),
        PlaceholderText = tostring(minV) .. "–" .. tostring(maxV),
        PlaceholderColor3 = SEMANTIC.Placeholder,
        TextColor3 = ui.Theme.TextColor,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Center,
        ZIndex = 4,
    })
    ui:_bindTheme(box, "TextColor3", "TextColor")

    local handle = self:_makeHandle(title, row, "Number", options)
    handle._callback = options.callback
    handle._titleLabel = label
    handle._defaultValue = value

    function handle:Get() return value end
    function handle:GetUnit() return hasUnits and tostring(units[unitIdx]) or nil end
    function handle:SetUnit(u)
        if not hasUnits then return self end
        for i, name in ipairs(units) do
            if tostring(name) == tostring(u) then
                unitIdx = i
                if unitBtn then unitBtn.Text = tostring(units[unitIdx]) end
                break
            end
        end
        return self
    end
    function handle:Set(nextVal, silent)
        local c = clampVal(nextVal)
        if c == nil then
            box.Text = tostring(value)
            return value
        end
        value = c
        box.Text = tostring(value)
        if not silent then
            safeCall(self._callback, value, self:GetUnit())
            if ui._scheduleAutoSave then ui:_scheduleAutoSave() end
        end
        return value
    end

    handle:_track(box.FocusLost:Connect(function()
        handle:Set(box.Text, false)
    end))
    if unitBtn and #units > 1 then
        handle:_track(unitBtn.MouseButton1Click:Connect(function()
            unitIdx = (unitIdx % #units) + 1
            unitBtn.Text = tostring(units[unitIdx])
            safeCall(handle._callback, value, handle:GetUnit())
        end))
    end
    if options.info then handle:AddInfo(options.info) end
    return handle
end
Section.AddNumberInput = Section.addNumberInput

-- 3) Stat Row: lightweight Label-like row with title on left and bold value on right.
function Section:addStat(titleOrOptions, initialValue, valueColor)
    local title, options = normalizeTitle(titleOrOptions, "Stat")
    if type(titleOrOptions) ~= "table" then
        options.value = initialValue
        options.color = valueColor
    end
    local ui = self.page.library
    local curVal = tostring(options.value ~= nil and options.value or "0")

    local row = ui:_makePanel(self.container, "Stat", 26)
    local label = makeText(row, title, 12, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
    label.Name = "Title"
    label.TextTransparency = 0.2
    label.Position = UDim2.new(0, 10, 0, 0)
    label.Size = UDim2.new(0.55, -10, 1, 0)
    label.TextTruncate = Enum.TextTruncate.AtEnd
    label.ZIndex = 3
    ui:_bindTheme(label, "TextColor3", "TextColor")

    local valLabel = makeText(row, curVal, 12, options.color or ui.Theme.TextColor, Enum.Font.GothamSemibold, Enum.TextXAlignment.Right)
    valLabel.Name = "StatValue"
    valLabel.AnchorPoint = Vector2.new(1, 0.5)
    valLabel.Position = UDim2.new(1, -10, 0.5, 0)
    valLabel.Size = UDim2.new(0.45, -10, 1, 0)
    valLabel.TextTruncate = Enum.TextTruncate.AtEnd
    valLabel.ZIndex = 3
    if not options.color then ui:_bindTheme(valLabel, "TextColor3", "TextColor") end

    local handle = self:_makeHandle(title, row, "Stat", options)
    handle._titleLabel = label
    function handle:Get() return curVal end
    function handle:Set(nextVal, nextColor)
        curVal = tostring(nextVal ~= nil and nextVal or "")
        valLabel.Text = curVal
        if typeof(nextColor) == "Color3" then valLabel.TextColor3 = nextColor end
        return self
    end
    if options.info then handle:AddInfo(options.info) end
    return handle
end
Section.AddStat = Section.addStat

-- 4) Badge / Status Indicator: title + colored status dot & pill badge (optional click action).
local BADGE_PRESETS = {
    ok = SEMANTIC.Success,
    online = SEMANTIC.Success,
    running = SEMANTIC.Success,
    warn = SEMANTIC.Warn,
    paused = SEMANTIC.Warn,
    error = SEMANTIC.Danger,
    offline = SEMANTIC.Danger,
    idle = SEMANTIC.Idle,
    info = SEMANTIC.Info,
}

function Section:addBadge(titleOrOptions, badgeText, statusOrColor, actionCallback)
    local title, options = normalizeTitle(titleOrOptions, "Status")
    if type(titleOrOptions) ~= "table" then
        options.text = badgeText
        options.status = statusOrColor
        options.callback = actionCallback
    end
    local ui = self.page.library
    local curText = tostring(options.text or "Idle")
    local function resolveColor(c)
        if typeof(c) == "Color3" then return c end
        if type(c) == "string" then return BADGE_PRESETS[c:lower()] or ui.Theme.ModernAccent end
        return BADGE_PRESETS.idle
    end
    local curColor = resolveColor(options.status or options.color)

    local row = ui:_makePanel(self.container, "Badge", 28)
    local label = makeText(row, title, 12, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
    label.Name = "Title"
    label.Position = UDim2.new(0, 10, 0, 0)
    label.Size = UDim2.new(0.58, -10, 1, 0)
    label.TextTruncate = Enum.TextTruncate.AtEnd
    label.ZIndex = 3
    ui:_bindTheme(label, "TextColor3", "TextColor")

    local pill = create("TextButton", row, {
        Name = "BadgePill",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -10, 0.5, 0),
        Size = UDim2.new(0, 82, 0, 18),
        BackgroundColor3 = curColor,
        BackgroundTransparency = 0.82,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
        ZIndex = 4,
    })
    create("UICorner", pill, { CornerRadius = UDim.new(1, 0) })
    local pillStroke = create("UIStroke", pill, { Color = curColor, Thickness = 1, Transparency = 0.45 })
    local dot = create("Frame", pill, {
        Name = "Dot",
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 7, 0.5, 0),
        Size = UDim2.new(0, 6, 0, 6),
        BackgroundColor3 = curColor,
        BorderSizePixel = 0,
        ZIndex = 5,
    })
    create("UICorner", dot, { CornerRadius = UDim.new(1, 0) })
    local pillLbl = makeText(pill, curText, 10, Color3.fromRGB(255, 255, 255), Enum.Font.GothamSemibold, Enum.TextXAlignment.Center)
    pillLbl.Position = UDim2.new(0, 14, 0, 0)
    pillLbl.Size = UDim2.new(1, -18, 1, 0)
    pillLbl.TextTruncate = Enum.TextTruncate.AtEnd
    pillLbl.ZIndex = 5

    local function fitPill()
        local w = math.clamp(measureTextBounds(curText, 10, Enum.Font.GothamSemibold).X + 28, 54, 140)
        pill.Size = UDim2.new(0, w, 0, 18)
    end
    fitPill()

    local handle = self:_makeHandle(title, row, "Badge", options)
    handle._callback = options.callback
    handle._titleLabel = label

    function handle:Get() return curText end
    function handle:Set(nextText, nextStatusOrColor)
        if nextText ~= nil then
            curText = tostring(nextText)
            pillLbl.Text = curText
            fitPill()
        end
        if nextStatusOrColor ~= nil then
            curColor = resolveColor(nextStatusOrColor)
            tween(pill, 0.16, { BackgroundColor3 = curColor }, nil, nil, ui)
            tween(pillStroke, 0.16, { Color = curColor }, nil, nil, ui)
            tween(dot, 0.16, { BackgroundColor3 = curColor }, nil, nil, ui)
        end
        return self
    end

    handle:_track(pill.MouseButton1Click:Connect(function()
        if type(handle._callback) == "function" then safeCall(handle._callback, curText) end
    end))
    if options.info then handle:AddInfo(options.info) end
    return handle
end
Section.AddBadge = Section.addBadge

-- 5) Player Picker: live Players selector with circular avatar headshot + DisplayName/Username + search.
function Section:addPlayerPicker(titleOrOptions, defaultPlayer, callback)
    local title, options = normalizeTitle(titleOrOptions, "Player Picker")
    if type(titleOrOptions) ~= "table" then
        options.default = defaultPlayer
        options.callback = callback
    end
    local ui = self.page.library
    local excludeLocal = options.excludeLocal == true
    local localPlayer = Players.LocalPlayer
    local selectedName = type(options.default) == "string" and options.default
        or (typeof(options.default) == "Instance" and options.default:IsA("Player") and options.default.Name or nil)
    local opened = false

    local root = create("Frame", self.container, {
        Name = "PlayerPicker_" .. title,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Size = UDim2.new(1, 0, 0, 32),
        ZIndex = 2,
    })
    local topBtn = create("ImageButton", root, {
        Name = "Header",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Size = UDim2.new(1, 0, 0, 32),
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = ui.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
        ZIndex = 3,
    })
    ui:_bindTheme(topBtn, "ImageColor3", "DarkContrast")

    local selAvatar = create("ImageLabel", topBtn, {
        Name = "SelectedAvatar",
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 8, 0.5, 0),
        Size = UDim2.new(0, 20, 0, 20),
        BackgroundColor3 = ui.Theme.LightContrast,
        BorderSizePixel = 0,
        Image = "",
        ZIndex = 4,
    })
    create("UICorner", selAvatar, { CornerRadius = UDim.new(1, 0) })
    ui:_bindTheme(selAvatar, "BackgroundColor3", "LightContrast")

    local titleLbl = makeText(topBtn, title, 12, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
    titleLbl.Name = "Title"
    titleLbl.Position = UDim2.new(0, 34, 0, 0)
    titleLbl.Size = UDim2.new(0.45, -34, 1, 0)
    titleLbl.TextTruncate = Enum.TextTruncate.AtEnd
    titleLbl.ZIndex = 4
    ui:_bindTheme(titleLbl, "TextColor3", "TextColor")

    local selLbl = makeText(topBtn, selectedName or "Select player...", 11, ui.Theme.TextColor, Enum.Font.GothamMedium, Enum.TextXAlignment.Right)
    selLbl.TextTransparency = 0.25
    selLbl.AnchorPoint = Vector2.new(1, 0.5)
    selLbl.Position = UDim2.new(1, -24, 0.5, 0)
    selLbl.Size = UDim2.new(0.48, 0, 1, 0)
    selLbl.TextTruncate = Enum.TextTruncate.AtEnd
    selLbl.ZIndex = 4
    ui:_bindTheme(selLbl, "TextColor3", "TextColor")

    local arrow = create("ImageLabel", topBtn, {
        Name = "Arrow",
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -8, 0.5, 0),
        Size = UDim2.new(0, 10, 0, 10),
        BackgroundTransparency = 1,
        Image = "rbxassetid://5012539403",
        ImageColor3 = ui.Theme.TextColor,
        ZIndex = 4,
    })
    ui:_bindTheme(arrow, "ImageColor3", "TextColor")

    local drawer = create("ImageLabel", root, {
        Name = "Drawer",
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 0, 0, 35),
        Size = UDim2.new(1, 0, 0, 148),
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = ui.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
        ZIndex = 3,
    })
    ui:_bindTheme(drawer, "ImageColor3", "DarkContrast")

    local searchBox = create("TextBox", drawer, {
        Name = "Search",
        Position = UDim2.new(0, 8, 0, 6),
        Size = UDim2.new(1, -16, 0, 22),
        BackgroundColor3 = ui.Theme.LightContrast,
        BorderSizePixel = 0,
        ClearTextOnFocus = false,
        Font = Enum.Font.Gotham,
        PlaceholderText = "Search player...",
        PlaceholderColor3 = SEMANTIC.Placeholder,
        Text = "",
        TextColor3 = ui.Theme.TextColor,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        ZIndex = 4,
    })
    create("UICorner", searchBox, { CornerRadius = UDim.new(0, 4) })
    create("UIPadding", searchBox, { PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8) })
    ui:_bindTheme(searchBox, "BackgroundColor3", "LightContrast")
    ui:_bindTheme(searchBox, "TextColor3", "TextColor")

    local scroll = create("ScrollingFrame", drawer, {
        Name = "PlayerList",
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 6, 0, 32),
        Size = UDim2.new(1, -12, 1, -38),
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ScrollBarThickness = 2,
        ScrollBarImageColor3 = ui.Theme.LightContrast,
        ZIndex = 4,
    })
    local scrollLayout = create("UIListLayout", scroll, {
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 3),
    })

    local handle = self:_makeHandle(title, root, "String", options)
    handle._callback = options.callback
    handle._titleLabel = titleLbl
    handle._defaultValue = selectedName or ""

    local function syncHeader()
        local plr = selectedName and Players:FindFirstChild(selectedName) or nil
        if plr then
            selLbl.Text = plr.DisplayName ~= plr.Name and (plr.DisplayName .. " (@" .. plr.Name .. ")") or plr.Name
            selAvatar.Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(plr.UserId) .. "&w=48&h=48"
        elseif selectedName and selectedName ~= "" then
            selLbl.Text = selectedName
            selAvatar.Image = ""
        else
            selLbl.Text = "Select player..."
            selAvatar.Image = ""
        end
    end

    local rowCache = {}
    local function removePlayerRow(userId)
        local entry = rowCache[userId]
        if not entry then return end
        rowCache[userId] = nil
        if entry.conn then
            handle._connections[entry.conn] = nil
            ui._connections[entry.conn] = nil
            pcall(function() entry.conn:Disconnect() end)
        end
        if entry.btn and entry.btn.Parent then entry.btn:Destroy() end
    end

    local function refreshList()
        local q = searchBox.Text:lower()
        local present = {}
        local yCount = 0
        for _, plr in ipairs(Players:GetPlayers()) do
            if excludeLocal and plr == localPlayer then continue end
            local uid = plr.UserId
            present[uid] = true
            local entry = rowCache[uid]
            if not entry then
                local itemBtn = create("TextButton", scroll, {
                    Name = "Plr_" .. plr.Name,
                    LayoutOrder = 0,
                    Size = UDim2.new(1, -4, 0, 30),
                    BackgroundColor3 = ui.Theme.LightContrast,
                    BackgroundTransparency = 0.72,
                    BorderSizePixel = 0,
                    AutoButtonColor = false,
                    Text = "",
                    ZIndex = 4,
                })
                create("UICorner", itemBtn, { CornerRadius = UDim.new(0, 4) })
                ui:_bindTheme(itemBtn, "BackgroundColor3", "LightContrast")

                local av = create("ImageLabel", itemBtn, {
                    AnchorPoint = Vector2.new(0, 0.5),
                    Position = UDim2.new(0, 6, 0.5, 0),
                    Size = UDim2.new(0, 20, 0, 20),
                    BackgroundColor3 = ui.Theme.DarkContrast,
                    BorderSizePixel = 0,
                    Image = "rbxthumb://type=AvatarHeadShot&id=" .. tostring(uid) .. "&w=48&h=48",
                    ZIndex = 5,
                })
                create("UICorner", av, { CornerRadius = UDim.new(1, 0) })

                local nameLbl = makeText(itemBtn, plr.DisplayName, 11, ui.Theme.TextColor, Enum.Font.GothamMedium, Enum.TextXAlignment.Left)
                nameLbl.Position = UDim2.new(0, 32, 0, 2)
                nameLbl.Size = UDim2.new(1, -38, 0, 13)
                nameLbl.ZIndex = 5
                ui:_bindTheme(nameLbl, "TextColor3", "TextColor")

                local subLbl = makeText(itemBtn, "@" .. plr.Name .. " • " .. tostring(uid), 9, ui.Theme.TextColor, Enum.Font.Gotham, Enum.TextXAlignment.Left)
                subLbl.TextTransparency = 0.45
                subLbl.Position = UDim2.new(0, 32, 0, 15)
                subLbl.Size = UDim2.new(1, -38, 0, 12)
                subLbl.ZIndex = 5
                ui:_bindTheme(subLbl, "TextColor3", "TextColor")

                local rowConn = itemBtn.MouseButton1Click:Connect(function()
                    handle:Set(plr.Name, false)
                    opened = false
                    tween(root, 0.18, { Size = UDim2.new(1, 0, 0, 32) }, nil, nil, ui)
                    tween(arrow, 0.16, { Rotation = 0 }, nil, nil, ui)
                    task.delay(0.19, function() if self.Resize then self:Resize() end end)
                end)
                handle:_track(rowConn)

                entry = {
                    btn = itemBtn,
                    conn = rowConn,
                    nameLower = plr.Name:lower(),
                    displayLower = plr.DisplayName:lower(),
                    name = plr.Name,
                }
                rowCache[uid] = entry
            end
            local match = (q == "") or (entry.nameLower:find(q, 1, true) ~= nil) or (entry.displayLower:find(q, 1, true) ~= nil)
            if entry.btn.Visible ~= match then entry.btn.Visible = match end
            if match then
                yCount += 1
                entry.btn.LayoutOrder = yCount
                local targetTrans = (selectedName == entry.name) and 0.25 or 0.72
                if entry.btn.BackgroundTransparency ~= targetTrans then
                    entry.btn.BackgroundTransparency = targetTrans
                end
            end
        end
        for uid in pairs(rowCache) do
            if not present[uid] then removePlayerRow(uid) end
        end
        scroll.CanvasSize = UDim2.new(0, 0, 0, yCount * 33)
    end

    function handle:Get() return selectedName end
    function handle:GetPlayer() return selectedName and Players:FindFirstChild(selectedName) or nil end
    function handle:Set(val, silent)
        if typeof(val) == "Instance" and val:IsA("Player") then
            selectedName = val.Name
        else
            selectedName = tostring(val or "")
        end
        syncHeader()
        refreshList()
        if not silent then
            safeCall(self._callback, self:GetPlayer() or selectedName, selectedName)
            if ui._scheduleAutoSave then ui:_scheduleAutoSave() end
        end
        return selectedName
    end
    function handle:Refresh()
        syncHeader()
        refreshList()
        return self
    end

    handle:_track(topBtn.MouseButton1Click:Connect(function()
        opened = not opened
        if opened then refreshList() end
        tween(root, 0.2, { Size = UDim2.new(1, 0, 0, opened and 184 or 32) }, nil, nil, ui)
        tween(arrow, 0.18, { Rotation = opened and 180 or 0 }, nil, nil, ui)
        task.delay(0.21, function() if self.Resize then self:Resize() end end)
    end))
    local pickerSearchToken = 0
    handle:_track(searchBox:GetPropertyChangedSignal("Text"):Connect(function()
        if not opened then return end
        pickerSearchToken += 1
        local tok = pickerSearchToken
        task.delay(0.08, function()
            if tok == pickerSearchToken and opened and not handle._destroyed then
                refreshList()
            end
        end)
    end))
    handle:_track(Players.PlayerAdded:Connect(function() if opened then refreshList() end end))
    handle:_track(Players.PlayerRemoving:Connect(function(plr)
        if selectedName == plr.Name then syncHeader() end
        if opened then refreshList() end
    end))

    syncHeader()
    if options.info then handle:AddInfo(options.info) end
    return handle
end
Section.AddPlayerPicker = Section.addPlayerPicker

-- 6) Hold-to-Confirm Button: hold mouse/touch for duration seconds to fill progress bar & fire callback.
function Section:addHoldButton(titleOrOptions, durationOrCallback, callback)
    local title, options = normalizeTitle(titleOrOptions, "Hold to Confirm")
    if type(titleOrOptions) ~= "table" then
        if type(durationOrCallback) == "function" then
            options.duration = 0.8
            options.callback = durationOrCallback
        else
            options.duration = tonumber(durationOrCallback) or 0.8
            options.callback = callback
        end
    end
    local ui = self.page.library
    local duration = math.max(0.2, tonumber(options.duration) or 0.8)
    local confirmText = tostring(options.confirmText or ("Hold " .. string.format("%.1fs", duration) .. "..."))
    local accentColor = options.color or SEMANTIC.Danger

    local btn = create("ImageButton", self.container, {
        Name = "HoldButton_" .. title,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        ClipsDescendants = true,
        Size = UDim2.new(1, 0, 0, 30),
        Image = VENYX_MODULE_IMAGE,
        ImageColor3 = ui.Theme.DarkContrast,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = VENYX_MODULE_SLICE,
        ZIndex = 2,
    })
    ui:_bindTheme(btn, "ImageColor3", "DarkContrast")

    local fill = create("Frame", btn, {
        Name = "HoldFill",
        BackgroundColor3 = accentColor,
        BackgroundTransparency = 0.72,
        BorderSizePixel = 0,
        Size = UDim2.new(0, 0, 1, 0),
        ZIndex = 3,
    })
    create("UICorner", fill, { CornerRadius = UDim.new(0, 5) })

    local label = makeText(btn, title, 12, ui.Theme.TextColor, Enum.Font.GothamMedium, Enum.TextXAlignment.Center)
    label.Name = "Title"
    label.Size = UDim2.new(1, -16, 1, 0)
    label.Position = UDim2.new(0, 8, 0, 0)
    label.ZIndex = 4
    ui:_bindTheme(label, "TextColor3", "TextColor")

    local handle = self:_makeHandle(title, btn, "HoldButton", options)
    handle._callback = options.callback
    handle._titleLabel = label

    local holding = false
    local holdToken = 0
    local activeTouch = nil
    local endConn = nil

    local function cancelHold()
        if not holding then return end
        holding = false
        holdToken += 1
        activeTouch = nil
        if endConn then endConn:Disconnect(); endConn = nil end
        tween(fill, 0.18, { Size = UDim2.new(0, 0, 1, 0) }, nil, nil, ui)
        label.Text = handle.Options.title or title
    end

    local function beginHold(inputObject)
        if holding or handle._destroyed then return end
        holding = true
        holdToken += 1
        local tok = holdToken
        if inputObject.UserInputType == Enum.UserInputType.Touch then activeTouch = inputObject end
        label.Text = confirmText
        fill.BackgroundColor3 = accentColor
        fill.Size = UDim2.new(0, 0, 1, 0)
        tween(fill, duration, { Size = UDim2.new(1, 0, 1, 0) }, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, ui)

        endConn = UserInputService.InputEnded:Connect(function(ended)
            local isEnd = (ended.UserInputType == Enum.UserInputType.MouseButton1)
                or (ended.UserInputType == Enum.UserInputType.Touch and ended == activeTouch)
            if isEnd then cancelHold() end
        end)

        task.delay(duration, function()
            if tok ~= holdToken or not holding or handle._destroyed then return end
            holding = false
            activeTouch = nil
            if endConn then endConn:Disconnect(); endConn = nil end
            fill.BackgroundColor3 = SEMANTIC.Success
            label.Text = tostring(options.doneText or "Confirmed!")
            if type(handle._callback) == "function" then safeCall(handle._callback) end
            task.delay(0.45, function()
                if btn.Parent and not holding then
                    tween(fill, 0.25, { Size = UDim2.new(0, 0, 1, 0) }, nil, nil, ui)
                    label.Text = handle.Options.title or title
                end
            end)
        end)
    end

    bindSubtleHover(ui, btn, handle)
    handle:_track(btn.InputBegan:Connect(function(inputObject)
        if inputObject.UserInputType == Enum.UserInputType.MouseButton1 or inputObject.UserInputType == Enum.UserInputType.Touch then
            beginHold(inputObject)
        end
    end))
    local origDestroy = handle.Destroy
    function handle:Destroy()
        cancelHold()
        origDestroy(self)
    end
    if options.info then handle:AddInfo(options.info) end
    return handle
end
Section.AddHoldButton = Section.addHoldButton

-- [OPT:SCALE][OPT:CPU] Coalesced & Sleep-Aware Resize.
-- Adding 500 controls in a loop triggers ONE layout pass per frame instead of 500.
-- Hidden pages & collapsed UI defer their Resize until opened.
end
    end)()
    if type(_installExtra) == 'function' then _installExtra(Venyx, Venyx._ctx) end
end

if type(Venyx._applyGuards) == 'function' then Venyx._applyGuards() end

return Venyx
