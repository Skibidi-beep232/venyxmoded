-- Venyx Modded 2.3.0 - Full Example
-- Replace RAW_SOURCE_URL with the raw URL of VenyxModded_source.lua.

local RAW_SOURCE_URL = "https://raw.githubusercontent.com/YOUR-USERNAME/YOUR-REPO/main/source.lua"

local rawSource = game:HttpGet(RAW_SOURCE_URL)
local loader, loadError = loadstring(rawSource)
assert(loader, "Could not compile Venyx Modded: " .. tostring(loadError))
local Venyx = loader()
assert(type(Venyx) == "table" and type(Venyx.new) == "function", "Invalid Venyx API returned")

local loading = Venyx.LoadingScreen({
    title = "Venyx Modded 2.3.0",
    status = "Starting example...",
    tip = "Organize your controls into Pages and Sections.",
})
loading:SetProgress(20, "Creating window...", "This is an independent UI library; it does not download the old Venyx source.")

local UI = Venyx.new({
    title = "Venyx Modded | Example",
    mobileSupport = true,
})

-- HOME
local home = UI:addPage("Home")
local welcome = home:addSection("Welcome")
welcome:addLabel("VENYX MODDED 2.3.0")
welcome:addParagraph("Independent UI Framework", "A dark, Venyx-inspired interface with an independent implementation and a reusable API.")
welcome:addSeparator()
welcome:addButton("Show notification", "Test the notification system.", function()
    UI:Notify("Venyx Modded", "The notification API is working.", 3)
end)
welcome:addButton("Show confirmation", function()
    UI:Confirm("Confirm", "Keep this window open?", function(confirmed)
        UI:Notify(confirmed and "Confirmed" or "Cancelled", confirmed and "The UI remains open." or "No changes made.", 2)
    end)
end)
welcome:addButton({ title = "Change title", description = "Demonstrates UI:SetTitle().", callback = function()
    UI:SetTitle("Venyx Modded | Custom Title")
end })

-- CONTROLS
local controlsPage = UI:addPage("Controls")
local controls = controlsPage:addSection("Basic Controls")
local status = controls:addLabel("Status: Ready")
controls:addToggle("Example Toggle", false, function(value)
    status:Set("Toggle: " .. (value and "ON" or "OFF"))
end)
controls:addTextbox("Display name", "Player", "Enter text...", function(value)
    status:Set("Name: " .. tostring(value))
end)
controls:addKeybind("Notification Key", Enum.KeyCode.P, function()
    UI:Notify("Keybind", "You pressed P (or the assigned key).", 2)
end)
controls:addColorPicker("Accent Preset", Color3.fromRGB(90, 145, 220), function(color)
    UI:setTheme("Highlight", color)
end)

-- SLIDERS / PROGRESS
local slidersPage = UI:addPage("Sliders")
local sliders = slidersPage:addSection("Sliders and Progress")
local progress = sliders:addProgressBar("Progress", 25, function(value)
    print("Progress:", value)
end)
local standardSlider = sliders:addSlider("Slider", 25, 0, 100, function(value)
    progress:Set(value, true)
end, 1)
local animatedSlider = sliders:addAnimatedSlider("Animated Slider", 0, 1, 0.5, function(value)
    print("Animated slider:", value)
end, 0.05)
sliders:addButton("Set to 75", function()
    standardSlider:Set(75)
    progress:Set(75, true)
end)

-- DROPDOWNS
local dropdownPage = UI:addPage("Dropdowns")
local dropdowns = dropdownPage:addSection("Selection Controls")
dropdowns:addDropdown("Fruit", { "Apple", "Banana", "Cherry", "Mango" }, "Apple", function(value)
    UI:Notify("Fruit selected", tostring(value), 2)
end)
dropdowns:addSearchDropdown("Search a color", { "Blue", "Green", "Orange", "Purple", "Red", "Yellow" }, "Blue", function(value)
    print("Search selection:", value)
end)
dropdowns:addMultiDropdown("Multiple options", { "FPS", "Ping", "Clock", "Position" }, { "FPS", "Ping" }, function(values)
    print("Selected:", table.concat(values, ", "))
end)

-- SETTINGS
local settingsPage = UI:addPage("Settings")
local settings = settingsPage:addSection("Interface")
UI:addMobileSupportToggle(settings, "Mobile Support")
settings:addParagraph("Mobile Support", "Changes responsive scaling and enables touch dragging for the Venyx window. It does not disable Roblox's default joystick or Jump control.")
local theme = settingsPage:addSection("Theme")
theme:addButton("Blue accent", function() UI:setTheme("Highlight", Color3.fromRGB(90, 145, 220)) end)
theme:addButton("Purple accent", function() UI:setTheme("Highlight", Color3.fromRGB(165, 100, 220)) end)
theme:addButton("Green accent", function() UI:setTheme("Highlight", Color3.fromRGB(75, 175, 125)) end)

-- CONFIG
local configPage = UI:addPage("Config")
local config = configPage:addSection("Configuration")
config:addParagraph("Save / Load", "SaveConfig and LoadConfig require executor file APIs (writefile/readfile). ExportConfig and ImportConfig work in memory.")
config:addButton("Print exported config", function()
    local json = game:GetService("HttpService"):JSONEncode(UI:ExportConfig())
    print("[Venyx Config]", json)
    UI:Notify("Exported", "Config JSON printed to the console.", 3)
end)
config:addButton("Save config", function()
    local ok, result = UI:SaveConfig("VenyxModdedConfig.json")
    UI:Notify(ok and "Saved" or "Save unavailable", ok and "VenyxModdedConfig.json" or tostring(result), 3)
end)
config:addButton("Load config", function()
    local ok, result = UI:LoadConfig("VenyxModdedConfig.json")
    UI:Notify(ok and "Loaded" or "Load unavailable", tostring(result), 3)
end)

loading:SetProgress(100, "Venyx Modded is ready", "Use Settings to switch Mobile Support on or off.")
task.wait(0.35)
loading:Close()

print("[Venyx Modded] Example loaded. Version:", Venyx.Version)
