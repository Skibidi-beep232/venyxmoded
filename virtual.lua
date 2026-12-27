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

    Venyx._installVirtual = function(section, ui, content, outer, title)
        if section._isVirtualized then return end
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
            ScrollBarImageColor3 = self.library.Theme.LightContrast,
            ClipsDescendants = true,
            LayoutOrder = 1,
            ZIndex = 2,
        })
        self.library:_bindTheme(vpFrame, "ScrollBarImageColor3", "LightContrast")
        section._vViewport = vpFrame

        local ui = self.library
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
            titleLbl.ZIndex = 4
            ui:_bindTheme(titleLbl, "TextColor3", "TextColor")

            -- Toggle visual (Classic Venyx pill + knob)
            local toggleOuter = create("ImageLabel", row, {
                Name = "ToggleTrack",
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0),
                Size = UDim2.new(0, 42, 0, 16),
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
                Size = UDim2.new(0, 16, 0, 12),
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

            -- Slider track + fill
            local sliderTrack = create("ImageLabel", row, {
                Name = "SliderTrack",
                Position = UDim2.new(0, 10, 1, -14),
                Size = UDim2.new(1, -20, 0, 6),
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
                Size = UDim2.new(0, 0, 1, 0),
                BackgroundTransparency = 1,
                Image = VENYX_MODULE_IMAGE,
                ImageColor3 = ui.Theme.ModernAccent,
                ScaleType = Enum.ScaleType.Slice,
                SliceCenter = VENYX_MODULE_SLICE,
                ZIndex = 5,
            })
            ui:_bindTheme(sliderFill, "ImageColor3", "ModernAccent")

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
                    tween(toggleKnob, 0.12, {
                        Position = on and UDim2.new(1, -18, 0.5, 0) or UDim2.new(0, 2, 0.5, 0),
                        ImageColor3 = on and ui.Theme.ModernAccent or ui.Theme.TextColor,
                    }, nil, nil, ui)
                    if it.flag then ui:SetState(it.flag, it.value, true) end
                    safeCall(it.callback, it.value)
                elseif it.kind == "button" then
                    stroke.Transparency = 0
                    tween(stroke, 0.35, { Transparency = 1 }, nil, nil, ui)
                    safeCall(it.callback)
                elseif it.kind == "dropdown" or it.kind == "segmented" or it.kind == "radiogroup" then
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
                        if it.kind == "dropdown" then
                            valueLbl.Text = nextTxt .. " v"
                        else
                            pillLbl.Text = (it.kind == "radiogroup" and "● " or "") .. nextTxt
                        end
                        if it.flag then ui:SetState(it.flag, it.value, true) end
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
                    if it.flag then ui:SetState(it.flag, it.value, true) end
                    safeCall(it.callback, it.value)
                elseif it.kind == "colorpicker" then
                    it._cIdx = ((it._cIdx or 0) % #COLOR_CYCLE) + 1
                    it.value = COLOR_CYCLE[it._cIdx]
                    colorSwatch.BackgroundColor3 = it.value
                    if it.flag then ui:SetState(it.flag, it.value, true) end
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
                            if it.flag then ui:SetState(it.flag, it.value, true) end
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
                        if it.flag then ui:SetState(it.flag, it.value, true) end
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
                            if it.flag then ui:SetState(it.flag, it.value, true) end
                            safeCall(it.callback, curMin, curMax)
                        else
                            if it.value == val then return end
                            it.value = val
                            sliderFill.Position = UDim2.new(0, 0, 0, 0)
                            sliderFill.Size = UDim2.new(alpha, 0, 1, 0)
                            valueLbl.Text = tostring(val)
                            if it.flag then ui:SetState(it.flag, val, true) end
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
            slot.sliderTrack.Visible = false
            slot.sliderFill.Position = UDim2.new(0, 0, 0, 0)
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
                slot.toggleKnob.Position = on and UDim2.new(1, -18, 0.5, 0) or UDim2.new(0, 2, 0.5, 0)
                slot.toggleKnob.ImageColor3 = on and ui.Theme.ModernAccent or ui.Theme.TextColor
            elseif it.kind == "slider" then
                slot.row.ImageTransparency = 0
                slot.title.Size = UDim2.new(1, -80, 0, 20)
                slot.title.Position = UDim2.new(0, 10, 0, 12)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.valueLbl.Visible = true
                slot.valueLbl.Position = UDim2.new(1, -10, 0, 12)
                slot.valueLbl.Text = tostring(it.value)
                slot.sliderTrack.Visible = true
                local span = math.max(0.0001, it.max - it.min)
                local alpha = math.clamp((tonumber(it.value) - it.min) / span, 0, 1)
                slot.sliderFill.Size = UDim2.new(alpha, 0, 1, 0)
            elseif it.kind == "textbox" then
                slot.row.ImageTransparency = 0
                slot.title.Size = UDim2.new(1, -135, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.tbBg.Visible = true
                slot.tbInput.Text = tostring(it.value or "")
            elseif it.kind == "dropdown" then
                slot.title.Size = UDim2.new(1, -125, 1, 0)
                slot.title.Position = UDim2.new(0, 10, 0.5, 0)
                slot.title.TextXAlignment = Enum.TextXAlignment.Left
                slot.valueLbl.Visible = true
                slot.valueLbl.Position = UDim2.new(1, -10, 0.5, 0)
                slot.valueLbl.Text = tostring(it.value or "Select") .. " v"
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
