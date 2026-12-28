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
