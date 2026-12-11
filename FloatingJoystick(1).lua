--[[
    FloatingJoystick
    Plain joystick with no menu and no styling. The small button at the top right cycles modes:

    FLOAT (default)  Touch the left half of the screen and the circle appears under your thumb,
                     like Roblox's default stick. It disappears when you let go.
    FIXED            The circle stays at its spot and works from there.
    DRAG             Drag the circle to a new spot. The stick is paused in this mode.

    Numbers you can tweak are in CONFIG below.
]]

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")

local Player = Players.LocalPlayer
local PlayerGui = Player:WaitForChild("PlayerGui")

---------------------------------------------------------------------------
-- CONFIG
---------------------------------------------------------------------------
local CONFIG = {
    CircleSize = 150,     -- circle of influence diameter (px)
    KnobSize = 64,        -- knob diameter (px)
    Deadzone = 0.1,       -- fraction of travel ignored (0 to 0.9)
    FloatSide = 0.5,      -- FLOAT starts when a touch is left of this fraction of the screen
    FixedX = 0.16,        -- FIXED/DRAG spot, fraction of screen width
    FixedY = 0.7,         -- FIXED/DRAG spot, fraction of screen height
}

local MODES = { "FLOAT", "FIXED", "DRAG" }

---------------------------------------------------------------------------
-- STATE
---------------------------------------------------------------------------
local Character, Humanoid
local ModeIndex = 1
local StickInput = nil            -- input object driving the stick
local DragInput = nil             -- input object moving the circle (DRAG mode)
local DragOffset = Vector2.zero
local StickVector = Vector2.zero  -- stick input, length 0..1
local BaseCenter = Vector2.zero   -- current circle center (px)
local WasMoving = false

local function getCharacter()
    Character = Player.Character or Player.CharacterAdded:Wait()
    Humanoid = Character:WaitForChild("Humanoid")
end

getCharacter()

---------------------------------------------------------------------------
-- HELPERS
---------------------------------------------------------------------------
local function corner(object, radius)
    local c = Instance.new("UICorner")
    c.CornerRadius = radius or UDim.new(1, 0)
    c.Parent = object
end

local function stroke(object, color, thickness, transparency)
    local s = Instance.new("UIStroke")
    s.Color = color
    s.Thickness = thickness
    s.Transparency = transparency or 0
    s.Parent = object
end

local function toVector2(v3)
    return Vector2.new(v3.X, v3.Y)
end

local function travel()
    return math.max(1, (CONFIG.CircleSize - CONFIG.KnobSize) / 2)
end

-- Stick response with the deadzone rescaled so movement ramps up from zero.
local function shapedStick()
    local mag = StickVector.Magnitude
    if mag <= CONFIG.Deadzone then
        return Vector2.zero
    end
    local scaled = (mag - CONFIG.Deadzone) / (1 - CONFIG.Deadzone)
    return StickVector.Unit * scaled
end

-- Input matching: touches are matched by object, mouse by button.
local function sameInput(a, input)
    if a.UserInputType == Enum.UserInputType.Touch then
        return input == a
    end
    return input.UserInputType == Enum.UserInputType.MouseMovement
end

local function sameRelease(a, input)
    return input == a
        or (a.UserInputType == Enum.UserInputType.MouseButton1
            and input.UserInputType == Enum.UserInputType.MouseButton1)
end

---------------------------------------------------------------------------
-- GUI
---------------------------------------------------------------------------
local ScreenGui = Instance.new("ScreenGui")
ScreenGui.Name = "FloatingJoystickGUI"
ScreenGui.ResetOnSpawn = false
ScreenGui.IgnoreGuiInset = true
ScreenGui.DisplayOrder = 10
ScreenGui.Parent = PlayerGui

-- Circle of influence
local Base = Instance.new("Frame")
Base.Name = "Circle"
Base.AnchorPoint = Vector2.new(0.5, 0.5)
Base.Size = UDim2.fromOffset(CONFIG.CircleSize, CONFIG.CircleSize)
Base.BackgroundColor3 = Color3.new(0, 0, 0)
Base.BackgroundTransparency = 0.6
Base.BorderSizePixel = 0
Base.Visible = false
Base.Parent = ScreenGui
corner(Base)
stroke(Base, Color3.new(1, 1, 1), 2, 0.5)

-- Knob
local Knob = Instance.new("Frame")
Knob.Name = "Knob"
Knob.AnchorPoint = Vector2.new(0.5, 0.5)
Knob.Position = UDim2.fromScale(0.5, 0.5)
Knob.Size = UDim2.fromOffset(CONFIG.KnobSize, CONFIG.KnobSize)
Knob.BackgroundColor3 = Color3.new(1, 1, 1)
Knob.BackgroundTransparency = 0.25
Knob.BorderSizePixel = 0
Knob.Parent = Base
corner(Knob)

-- Mode button
local ModeButton = Instance.new("TextButton")
ModeButton.Name = "ModeButton"
ModeButton.Size = UDim2.fromOffset(84, 28)
ModeButton.Position = UDim2.new(1, -96, 0, 50)
ModeButton.BackgroundColor3 = Color3.new(0, 0, 0)
ModeButton.BackgroundTransparency = 0.5
ModeButton.BorderSizePixel = 0
ModeButton.Text = MODES[1]
ModeButton.TextColor3 = Color3.new(1, 1, 1)
ModeButton.Font = Enum.Font.GothamBold
ModeButton.TextSize = 12
ModeButton.Parent = ScreenGui
corner(ModeButton, UDim.new(0, 6))

---------------------------------------------------------------------------
-- POSITIONING
---------------------------------------------------------------------------
local function setBaseCenter(x, y)
    BaseCenter = Vector2.new(x, y)
    Base.Position = UDim2.fromOffset(x, y)
end

-- Puts the circle at its saved FIXED/DRAG spot, kept on screen.
local function placeFixed()
    local screen = ScreenGui.AbsoluteSize
    if screen.X == 0 then return end
    local half = CONFIG.CircleSize / 2
    local x = math.clamp(CONFIG.FixedX * screen.X, half, math.max(half, screen.X - half))
    local y = math.clamp(CONFIG.FixedY * screen.Y, half, math.max(half, screen.Y - half))
    setBaseCenter(x, y)
end

local function moveBase(pointer)
    local screen = ScreenGui.AbsoluteSize
    if screen.X == 0 then return end
    local half = CONFIG.CircleSize / 2
    local wanted = pointer - DragOffset
    local x = math.clamp(wanted.X, half, math.max(half, screen.X - half))
    local y = math.clamp(wanted.Y, half, math.max(half, screen.Y - half))
    CONFIG.FixedX = x / screen.X
    CONFIG.FixedY = y / screen.Y
    setBaseCenter(x, y)
end

---------------------------------------------------------------------------
-- STICK
---------------------------------------------------------------------------
local function updateStick(pointer)
    local maxDist = travel()
    local delta = pointer - BaseCenter
    if delta.Magnitude > maxDist then
        delta = delta.Unit * maxDist
    end
    StickVector = delta / maxDist
    Knob.Position = UDim2.new(0.5, delta.X, 0.5, delta.Y)
end

local function releaseStick()
    StickInput = nil
    StickVector = Vector2.zero
    Knob.Position = UDim2.fromScale(0.5, 0.5)
    if MODES[ModeIndex] == "FLOAT" then
        Base.Visible = false
    end
end

local function setMode(index)
    ModeIndex = index
    local mode = MODES[index]
    ModeButton.Text = mode

    StickInput = nil
    DragInput = nil
    StickVector = Vector2.zero
    Knob.Position = UDim2.fromScale(0.5, 0.5)

    if mode == "FLOAT" then
        Base.Visible = false
    else
        placeFixed()
        Base.Visible = true
    end
end

ModeButton.Activated:Connect(function()
    setMode(ModeIndex % #MODES + 1)
end)

---------------------------------------------------------------------------
-- INPUT
---------------------------------------------------------------------------
UIS.InputBegan:Connect(function(input, gameProcessed)
    -- Taps on our buttons (or other UI) are ignored here.
    if gameProcessed then return end

    local kind = input.UserInputType
    if kind ~= Enum.UserInputType.Touch and kind ~= Enum.UserInputType.MouseButton1 then
        return
    end

    local pointer = toVector2(input.Position)
    local mode = MODES[ModeIndex]

    if mode == "FLOAT" then
        local screen = ScreenGui.AbsoluteSize
        if not StickInput and pointer.X < screen.X * CONFIG.FloatSide then
            StickInput = input
            setBaseCenter(pointer.X, pointer.Y)   -- circle appears under the thumb
            Base.Visible = true
            updateStick(pointer)
        end

    elseif mode == "FIXED" then
        local inside = (pointer - BaseCenter).Magnitude <= CONFIG.CircleSize / 2
        if not StickInput and inside then
            StickInput = input
            updateStick(pointer)
        end

    else -- DRAG
        local inside = (pointer - BaseCenter).Magnitude <= CONFIG.CircleSize / 2
        if not DragInput and inside then
            DragInput = input
            DragOffset = pointer - BaseCenter
        end
    end
end)

UIS.InputChanged:Connect(function(input)
    if StickInput and sameInput(StickInput, input) then
        updateStick(toVector2(input.Position))
    end
    if DragInput and sameInput(DragInput, input) then
        moveBase(toVector2(input.Position))
    end
end)

UIS.InputEnded:Connect(function(input)
    if StickInput and sameRelease(StickInput, input) then
        releaseStick()
    end
    if DragInput and sameRelease(DragInput, input) then
        DragInput = nil
    end
end)

---------------------------------------------------------------------------
-- MOVEMENT
---------------------------------------------------------------------------
RunService.RenderStepped:Connect(function()
    if not Humanoid or Humanoid.Health <= 0 then return end

    local move = shapedStick()
    local moving = move.Magnitude > 0

    -- Only drive the Humanoid while the stick is in use (plus one frame after release),
    -- so keyboard and default controls aren't overridden every frame.
    if moving or WasMoving then
        -- Camera-relative; negative Y on the stick (pushed up) is forward.
        Humanoid:Move(Vector3.new(move.X, 0, move.Y), true)
    end
    WasMoving = moving
end)

----------------------------------------------------------------------------
-- TOUCH SETUP
-- Hide only Roblox's default movement thumbstick. Leave its built-in jump
-- button untouched, so Roblox continues to handle jumping normally.
---------------------------------------------------------------------------
local function setupTouchControls()
    if not UIS.TouchEnabled or UIS.KeyboardEnabled then return end

    task.spawn(function()
        -- TouchGui can appear a moment after this LocalScript starts.
        for _ = 1, 40 do
            local touchGui = PlayerGui:FindFirstChild("TouchGui")
            local controlFrame = touchGui and touchGui:FindFirstChild("TouchControlFrame")

            if controlFrame then
                -- Roblox may use either name depending on the touch-control mode.
                local dynamicThumbstick = controlFrame:FindFirstChild("DynamicThumbstickFrame")
                local classicThumbstick = controlFrame:FindFirstChild("ThumbstickFrame")

                if dynamicThumbstick then
                    dynamicThumbstick.Visible = false
                end
                if classicThumbstick then
                    classicThumbstick.Visible = false
                end

                -- Intentionally do not disable PlayerModule controls or alter
                -- TouchJump/JumpButton; the stock Roblox jump button stays active.
                return
            end
            task.wait(0.25)
        end
    end)
end

--------------------------------------------------------------------------
-- CONNECTIONS AND START
---------------------------------------------------------------------------
Player.CharacterAdded:Connect(function()
    task.wait(0.2)
    getCharacter()
    setupTouchControls()
end)

ScreenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
    if MODES[ModeIndex] ~= "FLOAT" then
        placeFixed()
    end
end)

setMode(1)
setupTouchControls()

print("[FloatingJoystick] Loaded successfully!")
