--========================================================
-- SXB GORILLA LOCOMOTION V13
-- R6 + R15 | CAMERA BODY ROTATION | ARM COLLIDERS
-- LocalScript: StarterPlayerScripts
-- BACKUP: Original V13 supplied by user on 2027-01-01.
-- Known issues at backup time:
--   * Arms are hidden by LocalTransparencyModifier = 1.
--   * Hand colliders do not implement player pushback locomotion.
--   * RopeConstraint + AlignPosition alone do not provide Gorilla-style movement.
-- Preserve this baseline; create a new versioned file for fixes.
--========================================================

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Player = Players.LocalPlayer

local CFG = {
    Reach = 3.6,
    HandRadius = 0.42,
    HandResponsiveness = 24,
    HandForce = 22000,
    RopeLength = 4.4,

    CameraSensitivity = 0.35,
    CameraPitchLimit = 80,

    ArmWidth = 0.34,
    BodyTurnResponsiveness = 18,

    PushMultiplier = 1.0,
    MaxPushSpeed = 55,
}

local function startCharacter(character)
    local humanoid = character:WaitForChild("Humanoid")
    local root = character:WaitForChild("HumanoidRootPart")
    local head = character:WaitForChild("Head")

    local isR6 = humanoid.RigType == Enum.HumanoidRigType.R6

    local function findPart(...)
        for _, name in ipairs({...}) do
            local p = character:FindFirstChild(name)
            if p and p:IsA("BasePart") then
                return p
            end
        end
    end

    local leftArm = isR6
        and findPart("Left Arm")
        or findPart("LeftLowerArm", "LeftUpperArm")

    local rightArm = isR6
        and findPart("Right Arm")
        or findPart("RightLowerArm", "RightUpperArm")

    assert(leftArm and rightArm, "Missing rig arms")

    local camera = Workspace.CurrentCamera
    assert(camera, "Camera unavailable")

    local folder = Workspace:FindFirstChild("SXB_Gorilla_Local")
    if folder then folder:Destroy() end

    folder = Instance.new("Folder")
    folder.Name = "SXB_Gorilla_Local"
    folder.Parent = Workspace

    local alive = true
    local connections = {}
    local hands = {}
    local touches = {}

    local yaw = math.rad(root.Orientation.Y)
    local pitch = 0

    local shoulderHeight = isR6 and 0.65 or 0.9
    local shoulderWidth = isR6 and 1.05 or 0.85

    local function connect(signal, callback)
        local c = signal:Connect(callback)
        table.insert(connections, c)
        return c
    end

    local function cleanup()
        if not alive then return end
        alive = false

        for _, c in ipairs(connections) do
            c:Disconnect()
        end

        if folder.Parent then
            folder:Destroy()
        end

        camera.CameraType = Enum.CameraType.Custom
        camera.CameraSubject = humanoid
    end

    -- Disable every original body collider.
    for _, obj in ipairs(character:GetDescendants()) do
        if obj:IsA("BasePart") then
            obj.CanCollide = false
            obj.LocalTransparencyModifier = 1
        end
    end

    humanoid.WalkSpeed = 0
    humanoid.JumpPower = 0
    humanoid.JumpHeight = 0
    humanoid.AutoRotate = false

    local function shoulderPosition(side)
        return root.CFrame:PointToWorldSpace(
            Vector3.new(
                side * shoulderWidth,
                shoulderHeight,
                0
            )
        )
    end

    local function makeVisual(name)
        local p = Instance.new("Part")
        p.Name = name
        p.Anchored = true
        p.CanCollide = false
        p.CanTouch = false
        p.CanQuery = false
        p.CastShadow = false
        p.Material = Enum.Material.SmoothPlastic
        p.Color = Color3.fromRGB(220, 190, 160)
        p.Size = Vector3.new(CFG.ArmWidth, 1, CFG.ArmWidth)
        p.Parent = folder
        return p
    end

    local function createHand(name, side)
        local hand = Instance.new("Part")
        hand.Name = name
        hand.Shape = Enum.PartType.Ball
        hand.Size = Vector3.one * CFG.HandRadius * 2
        hand.Transparency = 1
        hand.CanCollide = true
        hand.CanTouch = false
        hand.CanQuery = true
        hand.Anchored = false
        hand.Massless = true
        hand.CFrame = CFrame.new(shoulderPosition(side))
        hand.Parent = folder

        local shoulder = Instance.new("Attachment")
        shoulder.Position = Vector3.new(
            side * shoulderWidth,
            shoulderHeight,
            0
        )
        shoulder.Parent = root

        local handAttachment = Instance.new("Attachment")
        handAttachment.Parent = hand

        local rope = Instance.new("RopeConstraint")
        rope.Attachment0 = shoulder
        rope.Attachment1 = handAttachment
        rope.Length = CFG.RopeLength
        rope.Visible = false
        rope.Parent = hand

        local align = Instance.new("AlignPosition")
        align.Mode = Enum.PositionAlignmentMode.OneAttachment
        align.Attachment0 = handAttachment
        align.MaxForce = CFG.HandForce
        align.MaxVelocity = 70
        align.Responsiveness = CFG.HandResponsiveness
        align.RigidityEnabled = false
        align.Enabled = false
        align.Parent = hand

        return {
            part = hand,
            align = align,
            shoulder = shoulder,
            side = side,
            active = false,
            target = hand.Position,
            upper = makeVisual(name .. "_Upper"),
            lower = makeVisual(name .. "_Lower"),
        }
    end

    hands.Left = createHand("LeftHandCollider", -1)
    hands.Right = createHand("RightHandCollider", 1)

    -- Camera and body rotation.
    camera.CameraType = Enum.CameraType.Scriptable

    local function updateCamera()
        camera = Workspace.CurrentCamera
        if not camera then return end

        camera.CameraType = Enum.CameraType.Scriptable

        camera.CFrame =
            CFrame.new(head.Position) *
            CFrame.Angles(0, yaw, 0) *
            CFrame.Angles(pitch, 0, 0)
    end

    local function updateBodyRotation(dt)
        local position = root.Position
        local desired = CFrame.new(position) * CFrame.Angles(0, yaw, 0)

        -- Rotate the complete character with the camera yaw.
        local current = root.CFrame
        local alpha = 1 - math.exp(
            -CFG.BodyTurnResponsiveness * dt
        )

        local target = current:Lerp(desired, alpha)
        root.CFrame = target
    end

    local function getTarget(hand, screenPosition)
        local ray = camera:ViewportPointToRay(
            screenPosition.X,
            screenPosition.Y
        )

        return shoulderPosition(hand.side)
            + ray.Direction.Unit * CFG.Reach
    end

    local function activateHand(name, position)
        local hand = hands[name]
        hand.active = true
        hand.align.Enabled = true
        hand.target = getTarget(hand, position)
    end

    local function releaseHand(name)
        local hand = hands[name]
        if not hand then return end

        hand.active = false
        hand.align.Enabled = false
    end

    -- Mobile controls.
    connect(UIS.InputBegan, function(input, processed)
        if processed or not alive then return end

        if input.UserInputType ~= Enum.UserInputType.Touch then
            return
        end

        local pos = input.Position
        local viewport = camera.ViewportSize

        if pos.Y < viewport.Y / 3 then
            touches[input] = "Camera"

        elseif pos.X < viewport.X / 2 then
            touches[input] = "Left"
            activateHand("Left", pos)

        else
            touches[input] = "Right"
            activateHand("Right", pos)
        end
    end)

    connect(UIS.TouchMoved, function(input)
        local kind = touches[input]
        if not kind then return end

        if kind == "Camera" then
            local delta = input.Delta

            yaw -= math.rad(
                delta.X * CFG.CameraSensitivity
            )

            pitch = math.clamp(
                pitch - math.rad(
                    delta.Y * CFG.CameraSensitivity
                ),
                math.rad(-CFG.CameraPitchLimit),
                math.rad(CFG.CameraPitchLimit)
            )

        elseif kind == "Left" or kind == "Right" then
            hands[kind].target =
                getTarget(hands[kind], input.Position)
        end
    end)

    connect(UIS.InputEnded, function(input)
        local kind = touches[input]
        if not kind then return end

        touches[input] = nil

        if kind == "Left" or kind == "Right" then
            releaseHand(kind)
        end
    end)

    -- Mouse testing.
    connect(UIS.InputBegan, function(input, processed)
        if processed then return end

        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            activateHand("Left", UIS:GetMouseLocation())
        elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
            activateHand("Right", UIS:GetMouseLocation())
        end
    end)

    connect(UIS.InputEnded, function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            releaseHand("Left")
        elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
            releaseHand("Right")
        end
    end)

    connect(UIS.InputChanged, function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseMovement then
            return
        end

        local position = UIS:GetMouseLocation()

        for name, hand in pairs(hands) do
            if hand.active then
                hand.target = getTarget(hand, position)
            end
        end
    end)

    -- Arm visual rendering.
    local function updateSegment(part, a, b)
        local difference = b - a
        local length = difference.Magnitude
        if length < 0.01 then return end

        part.Size = Vector3.new(CFG.ARM_WIDTH, length, CFG.ARM_WIDTH)
        part.CFrame =
            CFrame.lookAt((a + b) / 2, b) *
            CFrame.Angles(math.rad(90), 0, 0)
    end

    connect(RunService.PreSimulation, function()
        if not alive or not character.Parent then return end

        for _, hand in pairs(hands) do
            if hand.active then
                hand.align.Position = hand.target
            end
        end
    end)

    connect(RunService.RenderStepped, function(dt)
        if not alive or not character.Parent then return end

        updateBodyRotation(dt)
        updateCamera()

        for _, hand in pairs(hands) do
            local shoulder = shoulderPosition(hand.side)
            local wrist = hand.part.Position
            local elbow = shoulder:Lerp(wrist, 0.5)

            updateSegment(hand.upper, shoulder, elbow)
            updateSegment(hand.lower, elbow, wrist)
        end
    end)

    connect(character.AncestryChanged, function(_, parent)
        if not parent then cleanup() end
    end)

    print("[SXB] V13 READY |", isR6 and "R6" or "R15")
end

local function onCharacter(character)
    local ok, err = xpcall(function()
        startCharacter(character)
    end, debug.traceback)

    if not ok then
        warn("[SXB V13 ERROR]\n" .. tostring(err))
    end
end

Player.CharacterAdded:Connect(onCharacter)

if Player.Character then
    task.spawn(onCharacter, Player.Character)
end
