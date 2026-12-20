# Venyx Modded UI Library 2.1

A standalone Roblox Luau UI library with a Venyx-compatible API style, a dark theme, responsive mobile layout, and extra reusable components.

> This is an independently authored implementation. It does not download or execute the archived upstream `source.lua` at runtime. The original Venyx project is referenced for API compatibility and attribution; this package is not an official release.

## Files

- `VenyxModded.lua` — the actual library source. Use this as a ModuleScript.
- `VenyxModded_Example.client.lua` — example LocalScript showing the public API.

## Installation in Roblox Studio

1. Create a `ModuleScript` named `VenyxModded` under `ReplicatedStorage`.
2. Paste the contents of `VenyxModded.lua` into that ModuleScript.
3. Put the example code in a `LocalScript` under `StarterPlayerScripts` or `StarterGui`.
4. Run the experience. The library creates its ScreenGui under the local player's `PlayerGui` by default.

## Quick start

```lua
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Venyx = require(ReplicatedStorage:WaitForChild("VenyxModded"))

local UI = Venyx.new({
    title = "My UI",
    toggleKey = Enum.KeyCode.RightShift,
    mobileSupport = true,
})

local Page = UI:addPage({ title = "Main" })
local Section = Page:addSection({ title = "General" })

Section:addButton({
    title = "Click me",
    callback = function()
        UI:Notify({ title = "Hello", text = "Button clicked!" })
    end,
})

Section:addToggle({
    title = "Enabled",
    toggled = false,
    callback = function(value)
        print("Enabled:", value)
    end,
})
```

## Core API

### Library

- `Venyx.new(options)` — creates a UI. `options.title`, `options.Parent`, `options.toggleKey`, and `options.mobileSupport` are supported.
- `UI:addPage({title, icon})` — creates a page. A string title is also accepted.
- `UI:SelectPage(pageOrTitle)` — selects a page.
- `UI:Notify({title, text, duration})` — displays a notification.
- `UI:Confirm(title, message, callback)` — displays a confirmation dialog; callback receives `true` or `false`.
- `UI:setTheme(themeKey, color3)` — changes one of `Background`, `Glow`, `Accent`, `LightContrast`, `DarkContrast`, or `TextColor`.
- `UI:resetTheme()` — restores the default theme.
- `UI:EnableMobileSupport(boolean)` — responsive scale and touch dragging for the Venyx window only. It does not modify Roblox's default joystick or Jump control.
- `UI:toggle(boolean?)` — shows/hides the window. With no argument, it toggles.
- `UI:setTitle(text)` — changes the window title.
- `UI:ExportConfig()` / `UI:ImportConfig(config)` — exports/imports flagged control values.
- `UI:SaveConfig(name)` / `UI:LoadConfig(name)` — optional; requires `writefile`/`readfile` from the runtime environment.
- `UI:Destroy()` — disconnects events and destroys the UI.
- `Venyx.LoadingScreen(options)` — creates a separate optional loading screen. Handle methods: `SetProgress(percent, status)`, `SetTip(text)`, `SetTitle(text)`, `Destroy()`.

### Page and Section

- `Page:addSection({title})` — creates a section. A string title is also accepted.
- `Section:addButton({title, callback})`
- `Section:addToggle({title, toggled, callback})`
- `Section:addTextbox({title, default, callback})`
- `Section:addKeybind({title, key, callback, changedCallback})`
- `Section:addColorPicker({title, default, callback})`
- `Section:addSlider({title, min, max, default, value, step, callback})`
- `Section:addDropdown({title, list, default, callback})`
- `Section:addSearchDropdown(title, list, default, callback)`
- `Section:addMultiDropdown(title, list, defaults, callback)`
- `Section:addAnimatedSlider(...)` — alias of the animated slider implementation.
- `Section:addLabel(text)`
- `Section:addParagraph(title, description)`
- `Section:addSeparator()`
- `Section:addProgressBar(title, value, callback)`

Most controls return a handle with `Instance`, `Get()`, `Set(value, silent?)`, `Update(options)`, and `Destroy()` where applicable.

## Example compatibility

The library accepts the documented options-table style and common positional forms for buttons, toggles, textboxes, keybinds, color pickers, sliders, and dropdowns. Prefer options tables in new scripts because they are clearer and easier to extend.

## Notes and limitations

- This is a client-side UI library. Create it from a `LocalScript`.
- The default parent is `LocalPlayer.PlayerGui`, not `CoreGui`.
- The Mobile Support feature only scales and lets users drag the library window; it does not override the Roblox mobile controls.
- Saving config to local files depends on executor-specific `readfile`/`writefile`; `ExportConfig` and `ImportConfig` are the portable options.
- Run and test in Roblox Studio before publishing. This package has been statically reviewed in this environment, but it has not been executed inside a live Roblox client here.

## Attribution

The Venyx API reference and original project are by the Venyx project contributors. The upstream repository identifies Dino as creator and Stefanuk12 as forker. This implementation was written independently for this package and does not include the upstream source file.

- Original repository: https://github.com/Stefanuk12/Venyx-UI-Library
- Documentation: https://stefanuk12.github.io/Venyx-UI-Library/

## License

The independently authored files in this package are released under the MIT License. This statement does not grant rights to third-party assets, names, or the original upstream project.
