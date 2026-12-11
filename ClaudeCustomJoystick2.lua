--[[
    CustomJoystick v2
    • Rings are centered on the base and scale with it
    • Stick (shaft + pivot) with a spring-physics knob
    • Draggable menu (drag the header, collapse or close it) and draggable toggle button
    • Sliders with text boxes for every number (text boxes accept values past the slider range)
    • Drag Mode: place the joystick anywhere on screen
    • Knob color swatches + hex input
]]

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local Player = Players.LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")

---------------------------------------------------------------------------
-- SETTINGS
---------------------------------------------------------------------------
local DEFAULTS = {
    Size = 220,                 -- base diameter (px)
    KnobSize = 76,              -- knob diameter (px)
    StickWidth = 14,            -- shaft thickness (px)
    Opacity = 1,                -- 0 to 1
    Sensitivity = 1,            -- above 1 reaches full speed with less tilt
    Deadzone = 0.08,            -- 0 to 0.9, fraction of stick travel ignored
    Springiness = 320,          -- knob spring stiffness
    PosX = 0.16,                -- base center as a fraction of screen width
    PosY = 0.70,                -- base center as a fraction of screen height
    KnobColor = Color3.fromRGB(255, 35, 35),
    DragMode = false,
}

local Config = table.clone(DEFAULTS)

local Colors = {
    Color3.fromRGB(255, 35, 35),
    Color3.fromRGB(40, 150, 255),
    Color3.fromRGB(50, 220, 100),
    Color3.fromRGB(180, 80, 255),
    Color3.fromRGB(255, 170, 30),
    Color3.fromRGB(255, 255, 255),
}

local MENU_WIDTH = 290
local MENU_MAX_HEIGHT = 460

---------------------------------------------------------------------------
-- STATE
---------------------------------------------------------------------------
local Character, Humanoid
local StickVector = Vector2.zero  -- raw stick input, length 0..1
local KnobPos = Vector2.zero      -- animated knob position (px)
local KnobVel = Vector2.zero      -- spring velocity
local Press = 0                   -- eased 0..1 while the stick is held
local WasMoving = false
local MenuCollapsed = false

local syncAll                     -- assigned at the bottom of the script

local function getCharacter()
    Character = Player.Character or Player.CharacterAdded:Wait()
    Humanoid = Character:WaitForChild("Humanoid")
end

getCharacter()

Player.CharacterAdded:Connect(function()
    task.wait(0.2)
    getCharacter()
end)

local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "CustomJoystickGUI"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.DisplayOrder = 10
ScreenGui.Parent = PlayerGui

---------------------------------------------------------------------------
-- HELPERS
---------------------------------------------------------------------------
local function corner(object, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = radius or UDim.new(1, 0)
    c.Parent = object
    return c
end

local function stroke(object, color, thickness, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness
    s.Transparency = transparency or 0
    s.Parent = object
    return s
end

local function round(n, decimals)
    local m = 10 ^ (decimals or 0)
    return math.floor(n * m + 0.5) / m
end

local function hexOf(color)
    return string.format("%02X%02X%02X",
        math.floor(color.R * 255 + 0.5),
        math.floor(color.G * 255 + 0.5),
        math.floor(color.B * 255 + 0.5))
end

local function parseHex(text)
    local hex = text:gsub("[#%s]", "")
    if #hex ~= 6 then return nil end
    local r = tonumber(hex:sub(1, 2), 16)
    local g = tonumber(hex:sub(3, 4), 16)
    local b = tonumber(hex:sub(5, 6), 16)
    if not (r and g and b) then return nil end
    return Color3.fromRGB(r, g, b)
end

-- Calls onBegan / onMoved / onEnded with a Vector2 for a mouse or touch on `handle`.
local function trackPointer(handle, onBegan, onMoved, onEnded)
    local tracked = nil

    handle.InputBegan:Connect(function(input)
        if tracked then return end
        local kind = input.UserInputType
        if kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1 then
            return
        end
        tracked = input
        onBegan(Vector2.new(input.Position.X, input.Position.Y))
    end)

    UIS.InputChanged:Connect(function(input)
        if not tracked then return end
        if tracked.UserInputType == Enum.UserInputType.Touch then
            if input ~= tracked then return end
        elseif input.UserInputType ~= Enum.UserInputType.MouseMovement then
            return
        end
        onMoved(Vector2.new(input.Position.X, input.Position.Y))
    end)

    UIS.InputEnded:Connect(function(input)
        if not tracked then return end
        local same = input == tracked
            or (tracked.UserInputType == Enum.UserInputType.MouseButton1
                and input.UserInputType == Enum.UserInputType.MouseButton1)
        if same then
            tracked = nil
            onEnded(Vector2.new(input.Position.X, input.Position.Y))
        end
    end)
end

local function clampToScreen(origin, size)
    local screen = ScreenGui.AbsoluteSize
    return Vector2.new(
        math.clamp(origin.X, 0, math.max(0, screen.X - size.X)),
        math.clamp(origin.Y, 0, math.max(0, screen.Y - size.Y))
    )
end

-- Everything the Opacity setting fades, with its own base alpha.
local Visuals = {}
local function track(object, alpha)
    table.insert(Visuals, { Object = object, Alpha = alpha or 1 })
    return object
end

-- Menu controls register a refresh function here so they stay in sync.
local Controls = {}
local function refreshControls()
    for _, refresh in ipairs(Controls) do
        refresh()
    end
end

local layoutOrder = 0
local function nextOrder()
    layoutOrder += 1
    return layoutOrder
end

---------------------------------------------------------------------------
-- JOYSTICK
---------------------------------------------------------------------------
local Base = Instance.new("Frame")
Base.Name = "JoystickBase"
Base.AnchorPoint = Vector2.new(0.5, 0.5)
Base.BackgroundColor3 = Color3.fromRGB(22, 22, 24)
Base.BorderSizePixel = 0
Base.Active = true
Base.Parent = ScreenGui
corner(Base)
local BaseStroke = track(stroke(Base, Color3.fromRGB(5, 5, 5), 5))
track(Base, 0.92)

local function createRing(name, scale, color, strokeColor, zIndex)
    local ring = Instance.new("Frame")
    ring.Name = name
    ring.AnchorPoint = Vector2.new(0.5, 0.5)
    ring.Position = UDim2.fromScale(0.5, 0.5)   -- centered on the base
    ring.Size = UDim2.fromScale(scale, scale)   -- scales with the base
    ring.BackgroundColor3 = color
    ring.BorderSizePixel = 0
    ring.ZIndex = zIndex
    ring.Parent = Base
    corner(ring)
    track(ring)
    track(stroke(ring, strokeColor, 4))
    return ring
end

createRing("OuterRing", 0.855, Color3.fromRGB(48, 48, 51), Color3.fromRGB(8, 8, 8), 1)
createRing("MiddleRing", 0.645, Color3.fromRGB(30, 30, 33), Color3.fromRGB(8, 8, 8), 1)
createRing("InnerRing", 0.427, Color3.fromRGB(65, 65, 68), Color3.fromRGB(10, 10, 10), 1)
createRing("Center", 0.236, Color3.fromRGB(20, 20, 22), Color3.fromRGB(5, 5, 5), 2)

local Shadow = Instance.new("Frame")
Shadow.Name = "KnobShadow"
Shadow.AnchorPoint = Vector2.new(0.5, 0.5)
Shadow.Position = UDim2.fromScale(0.5, 0.5)
Shadow.BackgroundColor3 = Color3.new(0, 0, 0)
Shadow.BorderSizePixel = 0
Shadow.ZIndex = 3
Shadow.Parent = Base
corner(Shadow)
track(Shadow, 0.4)

local Shaft = Instance.new("Frame")
Shaft.Name = "JoystickShaft"
Shaft.AnchorPoint = Vector2.new(0, 0.5)     -- rotates around the base center
Shaft.Position = UDim2.fromScale(0.5, 0.5)
Shaft.BackgroundColor3 = Color3.fromRGB(90, 90, 96)
Shaft.BorderSizePixel = 0
Shaft.ZIndex = 4
Shaft.Parent = Base
corner(Shaft)
track(Shaft)

local ShaftGradient = Instance.new("UIGradient")
ShaftGradient.Color = ColorSequence.new(Color3.fromRGB(130, 130, 138), Color3.fromRGB(45, 45, 50))
ShaftGradient.Parent = Shaft

local Pivot = Instance.new("Frame")
Pivot.Name = "StickPivot"
Pivot.AnchorPoint = Vector2.new(0.5, 0.5)
Pivot.Position = UDim2.fromScale(0.5, 0.5)
Pivot.BackgroundColor3 = Color3.fromRGB(38, 38, 42)
Pivot.BorderSizePixel = 0
Pivot.ZIndex = 5
Pivot.Parent = Base
corner(Pivot)
track(Pivot)
track(stroke(Pivot, Color3.fromRGB(5, 5, 5), 2))

local Knob = Instance.new("Frame")
Knob.Name = "JoystickKnob"
Knob.AnchorPoint = Vector2.new(0.5, 0.5)
Knob.BorderSizePixel = 0
Knob.ZIndex = 6
Knob.Parent = Base
corner(Knob)
track(Knob)
local KnobStroke = track(stroke(Knob, Color3.fromRGB(0, 0, 0), 4))

local KnobGradient = Instance.new("UIGradient")
KnobGradient.Rotation = 45
KnobGradient.Parent = Knob

local Highlight = Instance.new("Frame")
Highlight.Name = "Highlight"
Highlight.Position = UDim2.fromScale(0.24, 0.24)
Highlight.Size = UDim2.fromScale(0.22, 0.22)
Highlight.BackgroundColor3 = Color3.new(1, 1, 1)
Highlight.BorderSizePixel = 0
Highlight.ZIndex = 7
Highlight.Parent = Knob
corner(Highlight)
track(Highlight, 0.65)

local function paintKnob()
    local c = Config.KnobColor
    Knob.BackgroundColor3 = c
    KnobGradient.Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, c:Lerp(Color3.new(1, 1, 1), 0.35)),
        ColorSequenceKeypoint.new(0.45, c),
        ColorSequenceKeypoint.new(1, c:Lerp(Color3.new(0, 0, 0), 0.45)),
    })
    KnobStroke.Color = c:Lerp(Color3.new(0, 0, 0), 0.6)
end

-- How far the knob may travel from the center (px)
local function travel()
    return math.max(8, (Config.Size - Config.KnobSize) / 2.4)
end

local function applyPosition()
    local screen = ScreenGui.AbsoluteSize
    if screen.X == 0 or screen.Y == 0 then
        Base.Position = UDim2.fromScale(Config.PosX, Config.PosY)
        return
    end
    local half = Config.Size / 2
    local x = math.clamp(Config.PosX * screen.X, half, math.max(half, screen.X - half))
    local y = math.clamp(Config.PosY * screen.Y, half, math.max(half, screen.Y - half))
    Config.PosX = x / screen.X
    Config.PosY = y / screen.Y
    Base.Position = UDim2.fromOffset(x, y)
end

local function applyLayout()
    Base.Size = UDim2.fromOffset(Config.Size, Config.Size)
    Knob.Size = UDim2.fromOffset(Config.KnobSize, Config.KnobSize)
    Shadow.Size = UDim2.fromOffset(Config.KnobSize, Config.KnobSize)
    Pivot.Size = UDim2.fromOffset(Config.StickWidth + 10, Config.StickWidth + 10)
    applyPosition()
end

local function applyOpacity()
    for _, v in ipairs(Visuals) do
        local alpha = v.Alpha * Config.Opacity
        if v.Object:IsA("UIStroke") then
            v.Object.Transparency = 1 - alpha
        else
            v.Object.BackgroundTransparency = 1 - alpha
        end
    end
end

local function drawStick()
    local limit = travel() * 1.06
    local pos = KnobPos
    if pos.Magnitude > limit then
        pos = pos.Unit * limit
    end

    local lift = 6 * (1 - 0.6 * Press)      -- shadow tucks in while pressed
    Knob.Position = UDim2.new(0.5, pos.X, 0.5, pos.Y)
    Shadow.Position = UDim2.new(0.5, pos.X, 0.5, pos.Y + lift)

    local length = pos.Magnitude
    Shaft.Size = UDim2.fromOffset(length, Config.StickWidth)
    Shaft.Rotation = math.deg(math.atan2(pos.Y, pos.X))
    Shaft.Visible = length > 0.5
end

local function stickFromPointer(pointer)
    local center = Base.AbsolutePosition + Base.AbsoluteSize / 2
    local delta = pointer - center
    local maxDist = travel()
    if delta.Magnitude > maxDist then
        delta = delta.Unit * maxDist
    end
    StickVector = delta / maxDist
end

-- Deadzone is rescaled so movement ramps up from zero instead of jumping.
local function shapedStick()
    local mag = StickVector.Magnitude
    if mag <= Config.Deadzone then
        return Vector2.zero
    end
    local scaled = (mag - Config.Deadzone) / (1 - Config.Deadzone)
    return StickVector.Unit * math.min(scaled * Config.Sensitivity, 1)
end

---------------------------------------------------------------------------
-- BASE INPUT (moves the stick, or drags the joystick in Drag Mode)
---------------------------------------------------------------------------
local DraggingBase = false
local BasePointer, BaseCenter = nil, nil

trackPointer(Base,
    function(pointer)
        DraggingBase = Config.DragMode
        if DraggingBase then
            BasePointer = pointer
            BaseCenter = Base.AbsolutePosition + Base.AbsoluteSize / 2
        else
            stickFromPointer(pointer)
        end
    end,
    function(pointer)
        if DraggingBase then
            local wanted = BaseCenter + (pointer - BasePointer)
            local screen = ScreenGui.AbsoluteSize
            Config.PosX = wanted.X / screen.X
            Config.PosY = wanted.Y / screen.Y
            applyPosition()
            refreshControls()
        else
            stickFromPointer(pointer)
        end
    end,
    function()
        DraggingBase = false
        StickVector = Vector2.zero
    end
)

---------------------------------------------------------------------------
-- MAIN LOOP
---------------------------------------------------------------------------
RunService.RenderStepped:Connect(function(dt)
    dt = math.min(dt, 1 / 30)

    -- Spring simulation: each frame the knob is pulled toward the stick target
    -- (stiffness) and slowed by damping. One continuous simulation replaces a
    -- separate tween per input, so the knob overshoots slightly and settles.
    local dist = travel()
    local target = StickVector * dist
    local k = Config.Springiness
    local damping = 2 * math.sqrt(k) * 0.7
    local accel = (target - KnobPos) * k - KnobVel * damping
    KnobVel += accel * dt
    KnobPos += KnobVel * dt

    -- Eased press amount (0..1), used for the glow and the shadow.
    local held = StickVector.Magnitude > 0 and not Config.DragMode
    Press += ((held and 1 or 0) - Press) * (1 - math.exp(-12 * dt))

    drawStick()

    if Config.DragMode then
        BaseStroke.Color = Color3.fromRGB(255, 200, 50)
        BaseStroke.Thickness = 3
    else
        BaseStroke.Color = Color3.fromRGB(5, 5, 5):Lerp(Config.KnobColor, Press * 0.7)
        BaseStroke.Thickness = 5
    end

    -- Only drive the Humanoid while the stick is in use (or just released),
    -- so keyboard and default controls aren't overridden every frame.
    if Humanoid and Humanoid.Health > 0 and not Config.DragMode then
        local move = shapedStick()
        local moving = move.Magnitude > 0
        if moving or WasMoving then
            Humanoid:Move(Vector3.new(move.X, 0, move.Y), true)
        end
        WasMoving = moving
    end
end)

---------------------------------------------------------------------------
-- MENU
---------------------------------------------------------------------------
local Menu = Instance.new("Frame")
Menu.Name = "CustomizationMenu"
Menu.Size = UDim2.fromOffset(MENU_WIDTH, MENU_MAX_HEIGHT)
Menu.Position = UDim2.new(0.5, -MENU_WIDTH / 2, 0.5, -MENU_MAX_HEIGHT / 2)
Menu.BackgroundColor3 = Color3.fromRGB(25, 25, 29)
Menu.BackgroundTransparency = 0.04
Menu.BorderSizePixel = 0
Menu.Active = true            -- keeps touches on the menu from driving the stick
Menu.Visible = false
Menu.Parent = ScreenGui
corner(Menu, UDim.new(0, 14))
stroke(Menu, Color3.fromRGB(75, 75, 80), 2)

local Header = Instance.new("Frame")
Header.Name = "Header"
Header.Size = UDim2.new(1, 0, 0, 44)
Header.BackgroundTransparency = 1
Header.Active = true          -- this strip is the drag handle
Header.Parent = Menu

local Title = Instance.new("TextLabel")
Title.Size = UDim2.new(1, -92, 1, 0)
Title.Position = UDim2.fromOffset(12, 0)
Title.BackgroundTransparency = 1
Title.Text = "JOYSTICK CUSTOMIZER"
Title.TextColor3 = Color3.new(1, 1, 1)
Title.Font = Enum.Font.GothamBold
Title.TextSize = 13
Title.TextXAlignment = Enum.TextXAlignment.Left
Title.Parent = Header

local function headerButton(text, xOffset)
    local b = Instance.new("TextButton")
    b.Size = UDim2.fromOffset(28, 28)
    b.Position = UDim2.new(1, xOffset, 0.5, -14)
    b.BackgroundColor3 = Color3.fromRGB(45, 45, 52)
    b.BorderSizePixel = 0
    b.Text = text
    b.TextColor3 = Color3.new(1, 1, 1)
    b.Font = Enum.Font.GothamBold
    b.TextSize = 14
    b.Parent = Header
    corner(b, UDim.new(0, 7))
    return b
end

local CollapseButton = headerButton("–", -68)
local CloseButton = headerButton("✕", -34)

local Body = Instance.new("ScrollingFrame")
Body.Name = "Body"
Body.Position = UDim2.fromOffset(0, 44)
Body.Size = UDim2.new(1, 0, 1, -44)
Body.BackgroundTransparency = 1
Body.BorderSizePixel = 0
Body.ScrollBarThickness = 4
Body.CanvasSize = UDim2.new()
Body.AutomaticCanvasSize = Enum.AutomaticSize.Y
Body.ScrollingDirection = Enum.ScrollingDirection.Y
Body.Parent = Menu

local BodyPadding = Instance.new("UIPadding")
BodyPadding.PaddingLeft = UDim.new(0, 12)
BodyPadding.PaddingRight = UDim.new(0, 12)
BodyPadding.PaddingTop = UDim.new(0, 4)
BodyPadding.PaddingBottom = UDim.new(0, 12)
BodyPadding.Parent = Body

local BodyLayout = Instance.new("UIListLayout")
BodyLayout.Padding = UDim.new(0, 8)
BodyLayout.SortOrder = Enum.SortOrder.LayoutOrder
BodyLayout.Parent = Body

local function fitMenu()
    local screenY = ScreenGui.AbsoluteSize.Y
    local height = math.min(MENU_MAX_HEIGHT, math.max(120, screenY - 24))
    Menu.Size = UDim2.fromOffset(MENU_WIDTH, MenuCollapsed and 44 or height)
end

local function setMenuOpen(open)
    Menu.Visible = open
    if open then
        fitMenu()
    end
end

CollapseButton.Activated:Connect(function()
    MenuCollapsed = not MenuCollapsed
    Body.Visible = not MenuCollapsed
    CollapseButton.Text = MenuCollapsed and "+" or "–"
    fitMenu()
end)

CloseButton.Activated:Connect(function()
    setMenuOpen(false)
end)

local MenuPointer, MenuOrigin = nil, nil
trackPointer(Header,
    function(pointer)
        MenuPointer = pointer
        MenuOrigin = Menu.AbsolutePosition
    end,
    function(pointer)
        local top = clampToScreen(MenuOrigin + (pointer - MenuPointer), Menu.AbsoluteSize)
        Menu.Position = UDim2.fromOffset(top.X, top.Y)
    end,
    function() end
)

---------------------------------------------------------------------------
-- MENU BUILDERS
---------------------------------------------------------------------------
local function sectionLabel(text)
    local label = Instance.new("TextLabel")
    label.Size = UDim2.new(1, 0, 0, 16)
    label.BackgroundTransparency = 1
    label.Text = text
    label.TextColor3 = Color3.fromRGB(130, 130, 140)
    label.Font = Enum.Font.GothamBold
    label.TextSize = 11
    label.TextXAlignment = Enum.TextXAlignment.Left
    label.LayoutOrder = nextOrder()
    label.Parent = Body
end

local function createButton(text, callback)
    local button = Instance.new("TextButton")
    button.Size = UDim2.new(1, 0, 0, 36)
    button.BackgroundColor3 = Color3.fromRGB(45, 45, 52)
    button.BorderSizePixel = 0
    button.Text = text
    button.TextColor3 = Color3.new(1, 1, 1)
    button.Font = Enum.Font.GothamMedium
    button.TextSize = 13
    button.AutoButtonColor = true
    button.LayoutOrder = nextOrder()
    button.Parent = Body
    corner(button, UDim.new(0, 7))
    button.Activated:Connect(callback)
    return button
end

-- opts: Label, Min, Max (slider range), HardMin/HardMax (what the text box accepts),
--       Decimals, Get() and Set(v), both in the display units shown in the box.
local function createSlider(opts)
    local decimals = opts.Decimals or 0
    local hardMin = opts.HardMin or opts.Min
    local hardMax = opts.HardMax or opts.Max

    local row = Instance.new("Frame")
    row.Size = UDim2.new(1, 0, 0, 50)
    row.BackgroundTransparency = 1
    row.LayoutOrder = nextOrder()
    row.Parent = Body

    local nameLabel = Instance.new("TextLabel")
    nameLabel.Size = UDim2.new(1, -74, 0, 22)
    nameLabel.BackgroundTransparency = 1
    nameLabel.Text = opts.Label
    nameLabel.TextColor3 = Color3.fromRGB(215, 215, 220)
    nameLabel.Font = Enum.Font.GothamMedium
    nameLabel.TextSize = 12
    nameLabel.TextXAlignment = Enum.TextXAlignment.Left
    nameLabel.Parent = row

    local box = Instance.new("TextBox")
    box.Size = UDim2.fromOffset(64, 22)
    box.Position = UDim2.new(1, -64, 0, 0)
    box.BackgroundColor3 = Color3.fromRGB(40, 40, 46)
    box.BorderSizePixel = 0
    box.ClearTextOnFocus = false
    box.Text = ""
    box.TextColor3 = Color3.new(1, 1, 1)
    box.Font = Enum.Font.GothamBold
    box.TextSize = 12
    box.Parent = row
    corner(box, UDim.new(0, 6))

    local hit = Instance.new("Frame")
    hit.Size = UDim2.new(1, 0, 0, 24)
    hit.Position = UDim2.new(0, 0, 0, 26)
    hit.BackgroundTransparency = 1
    hit.Active = true
    hit.Parent = row

    local rail = Instance.new("Frame")
    rail.Size = UDim2.new(1, 0, 0, 6)
    rail.Position = UDim2.new(0, 0, 0.5, -3)
    rail.BackgroundColor3 = Color3.fromRGB(50, 50, 56)
    rail.BorderSizePixel = 0
    rail.Parent = hit
    corner(rail)

    local fill = Instance.new("Frame")
    fill.Size = UDim2.new(0, 0, 1, 0)
    fill.BackgroundColor3 = Color3.fromRGB(90, 160, 255)
    fill.BorderSizePixel = 0
    fill.Parent = rail
    corner(fill)

    local thumb = Instance.new("Frame")
    thumb.Size = UDim2.fromOffset(16, 16)
    thumb.AnchorPoint = Vector2.new(0.5, 0.5)
    thumb.Position = UDim2.new(0, 0, 0.5, 0)
    thumb.BackgroundColor3 = Color3.new(1, 1, 1)
    thumb.BorderSizePixel = 0
    thumb.ZIndex = 2
    thumb.Parent = hit
    corner(thumb)

    local function refresh()
        local value = opts.Get()
        local ratio = math.clamp((value - opts.Min) / (opts.Max - opts.Min), 0, 1)
        fill.Size = UDim2.fromScale(ratio, 1)
        thumb.Position = UDim2.fromScale(ratio, 0.5)
        if not box:IsFocused() then
            box.Text = string.format("%." .. decimals .. "f", value)
        end
    end

    local function commit(value)
        opts.Set(round(math.clamp(value, hardMin, hardMax), decimals))
        syncAll()
    end

    local function onDrag(pointer)
        local ratio = math.clamp((pointer.X - hit.AbsolutePosition.X) / hit.AbsoluteSize.X, 0, 1)
        commit(opts.Min + ratio * (opts.Max - opts.Min))
    end
    trackPointer(hit, onDrag, onDrag, function() end)

    box.FocusLost:Connect(function()
        local typed = tonumber(box.Text)
        if typed then
            commit(typed)
        else
            refresh()
        end
    end)

    table.insert(Controls, refresh)
    refresh()
end

---------------------------------------------------------------------------
-- CONTROLS
---------------------------------------------------------------------------
sectionLabel("SIZE & LOOK")

createSlider({
    Label = "Joystick size (px)", Min = 120, Max = 400, HardMin = 60, HardMax = 800, Decimals = 0,
    Get = function() return Config.Size end,
    Set = function(v) Config.Size = v end,
})

createSlider({
    Label = "Knob size (px)", Min = 30, Max = 140, HardMin = 10, HardMax = 300, Decimals = 0,
    Get = function() return Config.KnobSize end,
    Set = function(v) Config.KnobSize = v end,
})

createSlider({
    Label = "Stick thickness (px)", Min = 4, Max = 30, HardMin = 1, HardMax = 100, Decimals = 0,
    Get = function() return Config.StickWidth end,
    Set = function(v) Config.StickWidth = v end,
})

createSlider({
    Label = "Opacity (%)", Min = 5, Max = 100, HardMin = 0, HardMax = 100, Decimals = 0,
    Get = function() return Config.Opacity * 100 end,
    Set = function(v) Config.Opacity = v / 100 end,
})

sectionLabel("FEEL")

createSlider({
    Label = "Sensitivity (x)", Min = 0.1, Max = 2, HardMin = 0.05, HardMax = 5, Decimals = 2,
    Get = function() return Config.Sensitivity end,
    Set = function(v) Config.Sensitivity = v end,
})

createSlider({
    Label = "Deadzone (%)", Min = 0, Max = 50, HardMin = 0, HardMax = 90, Decimals = 0,
    Get = function() return Config.Deadzone * 100 end,
    Set = function(v) Config.Deadzone = v / 100 end,
})

createSlider({
    Label = "Spring stiffness", Min = 40, Max = 600, HardMin = 10, HardMax = 2000, Decimals = 0,
    Get = function() return Config.Springiness end,
    Set = function(v) Config.Springiness = v end,
})

sectionLabel("PLACEMENT")

local DragToggle = createButton("", function()
    Config.DragMode = not Config.DragMode
    StickVector = Vector2.zero
    syncAll()
end)

local DragHint = Instance.new("TextLabel")
DragHint.Size = UDim2.new(1, 0, 0, 28)
DragHint.BackgroundTransparency = 1
DragHint.Text = "Drag the joystick anywhere on screen. Stick input is paused."
DragHint.TextWrapped = true
DragHint.TextColor3 = Color3.fromRGB(255, 200, 50)
DragHint.Font = Enum.Font.GothamMedium
DragHint.TextSize = 11
DragHint.Visible = false
DragHint.LayoutOrder = nextOrder()
DragHint.Parent = Body

createSlider({
    Label = "Position X (%)", Min = 0, Max = 100, Decimals = 0,
    Get = function() return Config.PosX * 100 end,
    Set = function(v) Config.PosX = v / 100 end,
})

createSlider({
    Label = "Position Y (%)", Min = 0, Max = 100, Decimals = 0,
    Get = function() return Config.PosY * 100 end,
    Set = function(v) Config.PosY = v / 100 end,
})

createButton("RESET POSITION", function()
    Config.PosX = DEFAULTS.PosX
    Config.PosY = DEFAULTS.PosY
    syncAll()
end)

sectionLabel("KNOB COLOR")

local SwatchRow = Instance.new("Frame")
SwatchRow.Size = UDim2.new(1, 0, 0, 28)
SwatchRow.BackgroundTransparency = 1
SwatchRow.LayoutOrder = nextOrder()
SwatchRow.Parent = Body

local SwatchLayout = Instance.new("UIListLayout")
SwatchLayout.FillDirection = Enum.FillDirection.Horizontal
SwatchLayout.Padding = UDim.new(0, 8)
SwatchLayout.SortOrder = Enum.SortOrder.LayoutOrder
SwatchLayout.Parent = SwatchRow

local Swatches = {}
for i, color in ipairs(Colors) do
    local swatch = Instance.new("TextButton")
    swatch.Size = UDim2.fromOffset(26, 26)
    swatch.Text = ""
    swatch.AutoButtonColor = false
    swatch.BackgroundColor3 = color
    swatch.BorderSizePixel = 0
    swatch.LayoutOrder = i
    swatch.Parent = SwatchRow
    corner(swatch)
    local ring = stroke(swatch, Color3.new(1, 1, 1), 2)
    swatch.Activated:Connect(function()
        Config.KnobColor = color
        syncAll()
    end)
    table.insert(Swatches, { Color = color, Ring = ring })
end

local HexRow = Instance.new("Frame")
HexRow.Size = UDim2.new(1, 0, 0, 24)
HexRow.BackgroundTransparency = 1
HexRow.LayoutOrder = nextOrder()
HexRow.Parent = Body

local HexLabel = Instance.new("TextLabel")
HexLabel.Size = UDim2.new(1, -90, 1, 0)
HexLabel.BackgroundTransparency = 1
HexLabel.Text = "Custom hex (#RRGGBB)"
HexLabel.TextColor3 = Color3.fromRGB(215, 215, 220)
HexLabel.Font = Enum.Font.GothamMedium
HexLabel.TextSize = 12
HexLabel.TextXAlignment = Enum.TextXAlignment.Left
HexLabel.Parent = HexRow

local HexBox = Instance.new("TextBox")
HexBox.Size = UDim2.fromOffset(80, 24)
HexBox.Position = UDim2.new(1, -80, 0, 0)
HexBox.BackgroundColor3 = Color3.fromRGB(40, 40, 46)
HexBox.BorderSizePixel = 0
HexBox.ClearTextOnFocus = false
HexBox.Text = ""
HexBox.TextColor3 = Color3.new(1, 1, 1)
HexBox.Font = Enum.Font.GothamBold
HexBox.TextSize = 12
HexBox.Parent = HexRow
corner(HexBox, UDim.new(0, 6))

HexBox.FocusLost:Connect(function()
    local color = parseHex(HexBox.Text)
    if color then
        Config.KnobColor = color
    end
    syncAll()   -- also restores the box text if the input was invalid
end)

createButton("RESET ALL SETTINGS", function()
    for key, value in pairs(DEFAULTS) do
        Config[key] = value
    end
    StickVector = Vector2.zero
    syncAll()
end)

---------------------------------------------------------------------------
-- MENU TOGGLE (draggable; a tap opens or closes the menu)
---------------------------------------------------------------------------
local Toggle = Instance.new("TextButton")
Toggle.Name = "MenuToggle"
Toggle.Size = UDim2.fromOffset(105, 38)
Toggle.Position = UDim2.new(1, -115, 0, 20)
Toggle.BackgroundColor3 = Color3.fromRGB(30, 30, 35)
Toggle.BorderSizePixel = 0
Toggle.Text = "⚙ JOYSTICK"
Toggle.TextColor3 = Color3.new(1, 1, 1)
Toggle.Font = Enum.Font.GothamBold
Toggle.TextSize = 13
Toggle.Parent = ScreenGui
corner(Toggle, UDim.new(0, 8))

local TogglePointer, ToggleOrigin = nil, nil
local ToggleMoved = false
trackPointer(Toggle,
    function(pointer)
        TogglePointer = pointer
        ToggleOrigin = Toggle.AbsolutePosition
        ToggleMoved = false
    end,
    function(pointer)
        local delta = pointer - TogglePointer
        if delta.Magnitude > 8 then
            ToggleMoved = true
        end
        if ToggleMoved then
            local top = clampToScreen(ToggleOrigin + delta, Toggle.AbsoluteSize)
            Toggle.Position = UDim2.fromOffset(top.X, top.Y)
        end
    end,
    function()
        if not ToggleMoved then
            setMenuOpen(not Menu.Visible)
        end
    end
)

---------------------------------------------------------------------------
-- SYNC: push Config into every visual and control
---------------------------------------------------------------------------
function syncAll()
    applyLayout()
    applyOpacity()
    paintKnob()

    for _, s in ipairs(Swatches) do
        s.Ring.Transparency = (s.Color == Config.KnobColor) and 0 or 1
    end
    if not HexBox:IsFocused() then
        HexBox.Text = hexOf(Config.KnobColor)
    end

    DragToggle.Text = Config.DragMode and "DRAG MODE: ON" or "DRAG MODE: OFF"
    DragToggle.BackgroundColor3 = Config.DragMode and Color3.fromRGB(40, 120, 60) or Color3.fromRGB(45, 45, 52)
    DragHint.Visible = Config.DragMode

    refreshControls()
end

-- Keep the joystick and menu sensible when the screen size changes (rotation, etc.)
ScreenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
    applyPosition()
    if Menu.Visible then
        fitMenu()
    end
end)

syncAll()

print("[CustomJoystick] Loaded successfully!")
