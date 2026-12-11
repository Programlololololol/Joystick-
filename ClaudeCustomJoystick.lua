local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local GuiService = game:GetService("GuiService")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local TOUCH_ONLY = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled

local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local THEME = {
    Panel = Color3.fromRGB(22, 22, 27),
    Row = Color3.fromRGB(36, 36, 44),
    Button = Color3.fromRGB(52, 52, 62),
    Accent = Color3.fromRGB(70, 150, 255),
    Text = Color3.fromRGB(240, 240, 245),
    SubText = Color3.fromRGB(150, 150, 165),
}

local RESPONSE_CURVES = { Linear = 1, Precise = 2, Aggressive = 0.6 }
local RESPONSE_ORDER = { "Linear", "Precise", "Aggressive" }
local STYLE_ORDER = { "Ball", "Flat" }

local BASE_PRESETS = {
    Color3.fromRGB(34, 34, 38),
    Color3.fromRGB(55, 55, 62),
    Color3.fromRGB(25, 35, 70),
    Color3.fromRGB(60, 22, 26),
    Color3.fromRGB(20, 50, 32),
    Color3.fromRGB(110, 110, 118),
    Color3.fromRGB(190, 190, 198),
    Color3.fromRGB(245, 245, 245),
}

local KNOB_PRESETS = {
    Color3.fromRGB(230, 35, 35),
    Color3.fromRGB(50, 120, 255),
    Color3.fromRGB(40, 200, 90),
    Color3.fromRGB(255, 200, 40),
    Color3.fromRGB(255, 130, 30),
    Color3.fromRGB(150, 70, 230),
    Color3.fromRGB(40, 220, 230),
    Color3.fromRGB(245, 245, 245),
}

local DEFAULTS = {
    Enabled = true,
    Dynamic = false,
    PosX = 0.16,
    PosY = 0.72,
    Size = 150,
    Transparency = 0.15,
    KnobScale = 0.46,
    Range = 0.8,
    DeadZone = 0.1,
    Response = "Linear",
    Style = "Ball",
    ShowRings = true,
    ShowShaft = true,
    ShowJump = TOUCH_ONLY,
    BaseColor = BASE_PRESETS[1],
    KnobColor = KNOB_PRESETS[1],
}

local Config = {}

local function resetConfig()
    for key, value in pairs(DEFAULTS) do
        Config[key] = value
    end
end

resetConfig()

local activeInput = nil
local activeTouch = false
local lastTouchPosition = Vector2.zero
local dragCenter = Vector2.zero
local currentOffset = Vector2.zero
local playerControls = nil
local controlsLocked = false
local syncers = {}
local applyAll

local function new(className, props)
    local instance = Instance.new(className)
    for key, value in pairs(props or {}) do
        if key ~= "Parent" then
            instance[key] = value
        end
    end
    if props and props.Parent then
        instance.Parent = props.Parent
    end
    return instance
end

local function corner(parent, radius)
    return new("UICorner", {
        CornerRadius = radius or UDim.new(1, 0),
        Parent = parent,
    })
end

local function stroke(parent, color, thickness, transparency)
    return new("UIStroke", {
        Color = color,
        Thickness = thickness or 1,
        Transparency = transparency or 0,
        Parent = parent,
    })
end

local function getViewport()
    local camera = workspace.CurrentCamera
    return camera and camera.ViewportSize or Vector2.new(1920, 1080)
end

local function getHumanoid()
    local character = player.Character
    return character and character:FindFirstChildOfClass("Humanoid")
end

local function fixedCenter()
    local viewport = getViewport()
    return Vector2.new(viewport.X * Config.PosX, viewport.Y * Config.PosY)
end

local gui = new("ScreenGui", {
    Name = "CustomJoystick",
    ResetOnSpawn = false,
    IgnoreGuiInset = true,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    Parent = playerGui,
})

local zone = new("Frame", {
    Name = "InputZone",
    BackgroundTransparency = 1,
    Active = true,
    Parent = gui,
})

local base = new("Frame", {
    Name = "Joystick",
    AnchorPoint = Vector2.new(0.5, 0.5),
    BackgroundTransparency = 1,
    Parent = gui,
})

local ringGroup = new("CanvasGroup", {
    Name = "Rings",
    Size = UDim2.fromScale(1, 1),
    BorderSizePixel = 0,
    Parent = base,
})
corner(ringGroup)
stroke(ringGroup, BLACK, 3)

local rings = {}
for _, scale in ipairs({ 0.86, 0.68, 0.5 }) do
    local ring = new("Frame", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromScale(0.5, 0.5),
        Size = UDim2.fromScale(scale, scale),
        BackgroundTransparency = 1,
        Parent = ringGroup,
    })
    corner(ring)
    table.insert(rings, { frame = ring, stroke = stroke(ring, WHITE, 2, 0.6) })
end

local hub = new("Frame", {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.fromScale(0.3, 0.3),
    BorderSizePixel = 0,
    Parent = ringGroup,
})
corner(hub)
stroke(hub, BLACK, 2)

local shaft = new("Frame", {
    Name = "Shaft",
    AnchorPoint = Vector2.new(0, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    BackgroundColor3 = Color3.fromRGB(18, 18, 20),
    BorderSizePixel = 0,
    Parent = base,
})
corner(shaft)

local knob = new("Frame", {
    Name = "Knob",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    BorderSizePixel = 0,
    Parent = base,
})
corner(knob)
local knobStroke = stroke(knob, BLACK, 2)
local knobGradient = new("UIGradient", { Rotation = 90, Parent = knob })
local highlight = new("Frame", {
    Name = "Highlight",
    Position = UDim2.fromScale(0.2, 0.16),
    Size = UDim2.fromScale(0.28, 0.28),
    BackgroundColor3 = WHITE,
    BackgroundTransparency = 0.25,
    BorderSizePixel = 0,
    Parent = knob,
})
corner(highlight)

local jumpButton = new("TextButton", {
    Name = "JumpButton",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(1, -70, 1, -110),
    Size = UDim2.fromOffset(74, 74),
    BackgroundTransparency = 0.2,
    Text = "JUMP",
    TextColor3 = WHITE,
    TextSize = 16,
    Font = Enum.Font.GothamBold,
    AutoButtonColor = false,
    Parent = gui,
})
corner(jumpButton)
stroke(jumpButton, BLACK, 2)

local topInset = GuiService:GetGuiInset().Y
local settingsButton = new("TextButton", {
    Name = "SettingsButton",
    AnchorPoint = Vector2.new(1, 0),
    Position = UDim2.new(1, -12, 0, topInset + 10),
    Size = UDim2.fromOffset(96, 32),
    BackgroundColor3 = THEME.Panel,
    BackgroundTransparency = 0.1,
    Text = "Settings",
    TextColor3 = THEME.Text,
    TextSize = 14,
    Font = Enum.Font.GothamBold,
    Parent = gui,
})
corner(settingsButton, UDim.new(0, 8))

local function setKnob(offset)
    currentOffset = offset
    knob.Position = UDim2.new(0.5, offset.X, 0.5, offset.Y)
    shaft.Size = UDim2.fromOffset(offset.Magnitude, Config.Size * 0.075)
    shaft.Rotation = math.deg(math.atan2(offset.Y, offset.X))
end

local function endDrag()
    if not activeInput then
        return
    end
    activeInput = nil
    activeTouch = false
    setKnob(Vector2.zero)
    local humanoid = getHumanoid()
    if humanoid then
        humanoid:Move(Vector3.zero, true)
    end
    if Config.Dynamic then
        base.Visible = false
    end
end

local function beginDrag(input)
    activeInput = input
    activeTouch = input.UserInputType == Enum.UserInputType.Touch

    local pointer = Vector2.new(input.Position.X, input.Position.Y)
    lastTouchPosition = pointer

    if Config.Dynamic then
        local viewport = getViewport()
        local radius = Config.Size * 0.5
        dragCenter = Vector2.new(
            math.max(radius, math.min(pointer.X, viewport.X - radius)),
            math.max(radius, math.min(pointer.Y, viewport.Y - radius))
        )
        base.Position = UDim2.fromOffset(dragCenter.X, dragCenter.Y)
        base.Visible = Config.Enabled
    else
        dragCenter = fixedCenter()
    end

    setKnob(Vector2.zero)
end

local function currentPointer()
    if activeTouch then
        return lastTouchPosition
    end
    local mouse = UserInputService:GetMouseLocation()
    return Vector2.new(mouse.X, mouse.Y)
end

local function applyColors()
    local baseColor = Config.BaseColor
    local knobColor = Config.KnobColor
    local ball = Config.Style == "Ball"

    ringGroup.BackgroundColor3 = baseColor
    for _, ring in ipairs(rings) do
        ring.stroke.Color = baseColor:Lerp(WHITE, 0.3)
    end
    hub.BackgroundColor3 = baseColor:Lerp(WHITE, 0.06)

    knobStroke.Color = knobColor:Lerp(BLACK, 0.55)
    knobGradient.Color = ColorSequence.new(knobColor:Lerp(WHITE, 0.3), knobColor:Lerp(BLACK, 0.2))
    knobGradient.Enabled = ball
    knob.BackgroundColor3 = ball and WHITE or knobColor
    highlight.Visible = ball

    jumpButton.BackgroundColor3 = knobColor
end

local function applyLayout()
    local size = Config.Size
    local enabled = Config.Enabled

    base.Size = UDim2.fromOffset(size, size)
    knob.Size = UDim2.fromOffset(size * Config.KnobScale, size * Config.KnobScale)
    shaft.Visible = Config.ShowShaft
    ringGroup.GroupTransparency = Config.Transparency
    for _, ring in ipairs(rings) do
        ring.frame.Visible = Config.ShowRings
    end
    hub.Visible = Config.ShowRings

    if Config.Dynamic then
        zone.AnchorPoint = Vector2.new(0, 0)
        zone.Size = UDim2.fromScale(0.5, 1)
        zone.Position = Config.PosX < 0.5 and UDim2.fromScale(0, 0) or UDim2.fromScale(0.5, 0)
        base.Visible = enabled and activeInput ~= nil
    else
        zone.AnchorPoint = Vector2.new(0.5, 0.5)
        zone.Size = UDim2.fromOffset(size * 1.4, size * 1.4)
        zone.Position = UDim2.fromScale(Config.PosX, Config.PosY)
        base.Position = UDim2.fromScale(Config.PosX, Config.PosY)
        base.Visible = enabled
    end

    zone.Visible = enabled
    jumpButton.Visible = enabled and Config.ShowJump
    setKnob(currentOffset)

    if not enabled then
        endDrag()
    end
end

local function applyControls()
    if not playerControls then
        return
    end
    local shouldLock = TOUCH_ONLY and Config.Enabled
    if shouldLock == controlsLocked then
        return
    end
    controlsLocked = shouldLock
    if shouldLock then
        playerControls:Disable()
    else
        playerControls:Enable()
    end
end

applyAll = function()
    applyColors()
    applyLayout()
    applyControls()
    for _, sync in ipairs(syncers) do
        sync()
    end
end

local orderCounter = 0
local function nextOrder()
    orderCounter += 1
    return orderCounter
end

local function makeLabel(parent, text, size, position)
    return new("TextLabel", {
        BackgroundTransparency = 1,
        Position = position or UDim2.fromOffset(12, 0),
        Size = size or UDim2.new(1, -24, 1, 0),
        Text = text,
        TextColor3 = THEME.Text,
        TextSize = 14,
        Font = Enum.Font.GothamMedium,
        TextXAlignment = Enum.TextXAlignment.Left,
        Parent = parent,
    })
end

local function makeButton(parent, text, size, position)
    local button = new("TextButton", {
        Size = size,
        Position = position,
        BackgroundColor3 = THEME.Button,
        Text = text,
        TextColor3 = THEME.Text,
        TextSize = 14,
        Font = Enum.Font.GothamBold,
        AutoButtonColor = true,
        Parent = parent,
    })
    corner(button, UDim.new(0, 6))
    return button
end

local function sectionHeader(parent, text)
    new("TextLabel", {
        BackgroundTransparency = 1,
        Size = UDim2.new(1, 0, 0, 24),
        Text = string.upper(text),
        TextColor3 = THEME.SubText,
        TextSize = 12,
        Font = Enum.Font.GothamBold,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = nextOrder(),
        Parent = parent,
    })
end

local function makeRow(parent, height)
    local row = new("Frame", {
        Size = UDim2.new(1, 0, 0, height),
        BackgroundColor3 = THEME.Row,
        BorderSizePixel = 0,
        LayoutOrder = nextOrder(),
        Parent = parent,
    })
    corner(row, UDim.new(0, 8))
    return row
end

local function addStepper(parent, text, key, minValue, maxValue, step, decimals, suffix)
    local row = makeRow(parent, 44)
    makeLabel(row, text, UDim2.new(1, -170, 1, 0))

    local minus = makeButton(row, "-", UDim2.fromOffset(32, 30), UDim2.new(1, -150, 0.5, -15))
    local valueLabel = new("TextLabel", {
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -114, 0.5, -15),
        Size = UDim2.fromOffset(64, 30),
        TextColor3 = THEME.Text,
        TextSize = 14,
        Font = Enum.Font.GothamBold,
        Parent = row,
    })
    local plus = makeButton(row, "+", UDim2.fromOffset(32, 30), UDim2.new(1, -44, 0.5, -15))

    local format = "%." .. decimals .. "f"

    local function sync()
        valueLabel.Text = string.format(format, Config[key]) .. (suffix or "")
    end

    local function nudge(direction)
        local value = math.clamp(Config[key] + direction * step, minValue, maxValue)
        Config[key] = tonumber(string.format(format, value))
        applyAll()
    end

    minus.Activated:Connect(function()
        nudge(-1)
    end)
    plus.Activated:Connect(function()
        nudge(1)
    end)

    table.insert(syncers, sync)
    sync()
end

local function addToggle(parent, text, key)
    local row = makeRow(parent, 44)
    makeLabel(row, text, UDim2.new(1, -110, 1, 0))

    local button = makeButton(row, "OFF", UDim2.fromOffset(74, 28), UDim2.new(1, -86, 0.5, -14))

    local function sync()
        button.Text = Config[key] and "ON" or "OFF"
        button.BackgroundColor3 = Config[key] and THEME.Accent or THEME.Button
    end

    button.Activated:Connect(function()
        Config[key] = not Config[key]
        applyAll()
    end)

    table.insert(syncers, sync)
    sync()
end

local function addCycle(parent, text, key, options)
    local row = makeRow(parent, 44)
    makeLabel(row, text, UDim2.new(1, -170, 1, 0))

    local button = makeButton(row, "", UDim2.fromOffset(140, 28), UDim2.new(1, -152, 0.5, -14))

    local function sync()
        button.Text = Config[key]
    end

    button.Activated:Connect(function()
        local index = table.find(options, Config[key]) or 0
        Config[key] = options[(index % #options) + 1]
        applyAll()
    end)

    table.insert(syncers, sync)
    sync()
end

local function addColorRow(parent, text, key, presets)
    local row = makeRow(parent, 66)
    makeLabel(row, text, UDim2.new(1, -24, 0, 24), UDim2.fromOffset(12, 6))

    local swatches = {}
    for index, color in ipairs(presets) do
        local swatch = new("TextButton", {
            Size = UDim2.fromOffset(26, 26),
            Position = UDim2.fromOffset(12 + (index - 1) * 31, 34),
            BackgroundColor3 = color,
            Text = "",
            AutoButtonColor = false,
            Parent = row,
        })
        corner(swatch)
        local selectedStroke = stroke(swatch, WHITE, 2)
        selectedStroke.Transparency = 1

        swatch.Activated:Connect(function()
            Config[key] = color
            applyAll()
        end)

        table.insert(swatches, { color = color, stroke = selectedStroke })
    end

    local function sync()
        for _, entry in ipairs(swatches) do
            entry.stroke.Transparency = (entry.color == Config[key]) and 0 or 1
        end
    end

    table.insert(syncers, sync)
    sync()
end

local function serialize(value)
    if typeof(value) == "Color3" then
        return string.format(
            "Color3.fromRGB(%d, %d, %d)",
            math.floor(value.R * 255 + 0.5),
            math.floor(value.G * 255 + 0.5),
            math.floor(value.B * 255 + 0.5)
        )
    elseif type(value) == "string" then
        return '"' .. value .. '"'
    end
    return tostring(value)
end

local function printConfig()
    local keys = {}
    for key in pairs(DEFAULTS) do
        table.insert(keys, key)
    end
    table.sort(keys)

    local lines = { "
    for _, key in ipairs(keys) do
        table.insert(lines, string.format("    %s = %s,", key, serialize(Config[key])))
    end
    print(table.concat(lines, "\n"))
end

local menu = new("Frame", {
    Name = "Menu",
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.fromScale(0.5, 0.5),
    Size = UDim2.new(0, 300, 0.85, 0),
    BackgroundColor3 = THEME.Panel,
    BorderSizePixel = 0,
    Active = true,
    Visible = false,
    Parent = gui,
})
corner(menu, UDim.new(0, 14))
stroke(menu, Color3.fromRGB(70, 70, 80), 1)
new("UISizeConstraint", {
    MinSize = Vector2.new(260, 300),
    MaxSize = Vector2.new(330, 560),
    Parent = menu,
})

local title = makeLabel(menu, "Joystick Settings", UDim2.new(1, -64, 0, 44), UDim2.fromOffset(16, 0))
title.TextSize = 16
title.Font = Enum.Font.GothamBold

local closeButton = makeButton(menu, "X", UDim2.fromOffset(32, 30), UDim2.new(1, -44, 0, 7))

local body = new("ScrollingFrame", {
    Position = UDim2.fromOffset(0, 46),
    Size = UDim2.new(1, 0, 1, -110),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ScrollBarThickness = 4,
    CanvasSize = UDim2.new(0, 0, 0, 0),
    AutomaticCanvasSize = Enum.AutomaticSize.Y,
    Parent = menu,
})
new("UIListLayout", {
    Padding = UDim.new(0, 8),
    SortOrder = Enum.SortOrder.LayoutOrder,
    Parent = body,
})
new("UIPadding", {
    PaddingLeft = UDim.new(0, 12),
    PaddingRight = UDim.new(0, 12),
    PaddingTop = UDim.new(0, 4),
    PaddingBottom = UDim.new(0, 12),
    Parent = body,
})

local footer = new("Frame", {
    Position = UDim2.new(0, 0, 1, -64),
    Size = UDim2.new(1, 0, 0, 64),
    BackgroundTransparency = 1,
    Parent = menu,
})
local resetButton = makeButton(footer, "Reset", UDim2.new(0.5, -18, 0, 38), UDim2.fromOffset(12, 12))
local printButton = makeButton(footer, "Print Config", UDim2.new(0.5, -18, 0, 38), UDim2.new(0.5, 6, 0, 12))

sectionHeader(body, "Layout")
addToggle(body, "Joystick enabled", "Enabled")
addToggle(body, "Floating mode", "Dynamic")
addStepper(body, "Size", "Size", 80, 260, 10, 0, " px")
addStepper(body, "Position X", "PosX", 0.05, 0.95, 0.05, 2)
addStepper(body, "Position Y", "PosY", 0.2, 0.95, 0.05, 2)
addStepper(body, "Transparency", "Transparency", 0, 0.9, 0.05, 2)

sectionHeader(body, "Feel")
addStepper(body, "Dead zone", "DeadZone", 0, 0.5, 0.05, 2)
addStepper(body, "Travel range", "Range", 0.4, 1, 0.05, 2)
addCycle(body, "Response", "Response", RESPONSE_ORDER)

sectionHeader(body, "Style")
addCycle(body, "Knob style", "Style", STYLE_ORDER)
addStepper(body, "Knob size", "KnobScale", 0.3, 0.7, 0.05, 2)
addToggle(body, "Show rings", "ShowRings")
addToggle(body, "Show shaft", "ShowShaft")
addToggle(body, "Jump button", "ShowJump")
addColorRow(body, "Base color", "BaseColor", BASE_PRESETS)
addColorRow(body, "Knob color", "KnobColor", KNOB_PRESETS)

local function setMenuOpen(open)
    menu.Visible = open
    settingsButton.Visible = not open
end

zone.InputBegan:Connect(function(input)
    if activeInput then
        return
    end
    local kind = input.UserInputType
    if kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1 then
        return
    end
    beginDrag(input)
end)

UserInputService.InputChanged:Connect(function(input)
    if activeTouch and input == activeInput then
        lastTouchPosition = Vector2.new(input.Position.X, input.Position.Y)
    end
end)

UserInputService.InputEnded:Connect(function(input)
    if not activeInput then
        return
    end
    if activeTouch then
        if input == activeInput then
            endDrag()
        end
    elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
        endDrag()
    end
end)

RunService.RenderStepped:Connect(function()
    if not activeInput then
        return
    end

    if activeTouch and activeInput.UserInputState == Enum.UserInputState.End then
        endDrag()
        return
    end

    local pointer = currentPointer()
    local delta = pointer - dragCenter
    local distance = delta.Magnitude
    local travel = math.max(Config.Size * 0.5 * Config.Range, 1)

    local offset = delta
    if distance > travel then
        offset = delta.Unit * travel
    end
    setKnob(offset)

    local output = Vector2.zero
    if distance > 0 then
        local magnitude = math.min(distance / travel, 1)
        if magnitude > Config.DeadZone then
            local scaled = (magnitude - Config.DeadZone) / (1 - Config.DeadZone)
            scaled = scaled ^ (RESPONSE_CURVES[Config.Response] or 1)
            output = delta.Unit * scaled
        end
    end

    local humanoid = getHumanoid()
    if humanoid then
        humanoid:Move(Vector3.new(output.X, 0, output.Y), true)
    end
end)

settingsButton.Activated:Connect(function()
    setMenuOpen(not menu.Visible)
end)

closeButton.Activated:Connect(function()
    setMenuOpen(false)
end)

resetButton.Activated:Connect(function()
    resetConfig()
    applyAll()
end)

printButton.Activated:Connect(printConfig)

jumpButton.Activated:Connect(function()
    local humanoid = getHumanoid()
    if humanoid then
        humanoid.Jump = true
    end
end)

applyAll()

task.spawn(function()
    local ok, controls = pcall(function()
        local playerModule = player:WaitForChild("PlayerScripts"):WaitForChild("PlayerModule")
        return require(playerModule):GetControls()
    end)
    if ok and controls then
        playerControls = controls
        applyControls()
    end
end)
