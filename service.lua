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
    elseif value.__venyxType == "EnumItem" and value.enum == "Enum.KeyCode" and Enum.KeyCode[value.name] then
        return Enum.KeyCode[value.name]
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
        if handle and not handle._destroyed and type(handle.Get) == "function" then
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
    for key, value in pairs(config.Controls) do
        local restored = restoreSerializable(value)
        local handle = self._controls[key]
        if handle and not handle._destroyed and type(handle.Set) == "function" then
            local defVal = handle._defaultValue
            local typeOk = (defVal == nil) or (type(defVal) == "table") or (typeof(restored) == typeof(defVal))
            if typeOk then
                local ok = pcall(function() handle:Set(restored, true) end)
                if ok then
                    self._state[key] = restored
                    self._pendingConfig[key] = nil
                    count = count + 1
                end
            end
        else
            -- [OPT:SCALE] Queue unloaded lazy-tab flags in _pendingConfig & _state.
            self._pendingConfig[key] = restored
            self._state[key] = restored
        end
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
    local targetPath = tostring(fileName or "VenyxConfig.json")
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
    local okRead, content = pcall(reader, tostring(fileName or "VenyxConfig.json"))
    if not okRead then return false, tostring(content) end
    local okDecode, config = pcall(function() return HttpService:JSONDecode(content) end)
    if not okDecode then return false, tostring(config) end
    return self:ImportConfig(config)
end

function UI:Destroy()
    if self._destroyed then return end
    self._destroyed = true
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
        backdrop.Activated:Connect(close)
        escConn = UserInputService.InputBegan:Connect(function(inp)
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
Section.AddColorPicker = Section.addColorPicker
Section.AddSlider = Section.addSlider
Section.AddAnimatedSlider = Section.addAnimatedSlider
Section.AddDropdown = Section.addDropdown
Section.AddSearchDropdown = Section.addSearchDropdown
Section.AddMultiDropdown = Section.addMultiDropdown
Section.AddProgressBar = Section.addProgressBar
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
