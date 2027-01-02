--========================================================
-- SXB GORILLA LOCOMOTION V14
-- R6 + R15 | ARM-PUSH LOCOMOTION | MOBILE + MOUSE
-- LocalScript: StarterPlayerScripts
--
-- V14 replaces V13's RopeConstraint/AlignPosition-only setup.
-- Hand movement is collision-tested with Spherecast; blocked
-- hand motion displaces the player in the opposite direction.
--========================================================

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Player = Players.LocalPlayer

local CFG = {
    Reach = 3.1,
    HandRadius = 0.38,
    ShoulderWidthR6 = 0.88,
    ShoulderWidthR15 = 0.78,
    ShoulderHeightR6 = 0.55,
    ShoulderHeightR15 = 0.72,

    CameraSensitivity = 0.32,
    CameraPitchLimit = 78,
    BodyTurnResponsiveness = 20,

    PushMultiplier = 1.0,
    MaxPushPerFrame = 1.35,
    MaxLaunchSpeed = 55,
    VelocityDamping = 0.995,

    ArmWidth = 0.34,
    HandColor = Color3.fromRGB(220, 190, 160),
}

local function isArmPart(part)
    local n = part.Name
    return n == "Left Arm" or n == "Right Arm"
        or n == "LeftUpperArm" or n == "LeftLowerArm" or n == "LeftHand"
        or n == "RightUpperArm" or n == "RightLowerArm" or n == "RightHand"
end

local function startCharacter(character)
    local humanoid = character:WaitForChild("Humanoid")
    local root = character:WaitForChild("HumanoidRootPart")
    local head = character:WaitForChild("Head")
    local isR6 = humanoid.RigType == Enum.HumanoidRigType.R6
    local camera = Workspace.CurrentCamera
    if not camera then error("Camera unavailable") end

    local previous = Workspace:FindFirstChild("SXB_Gorilla_Local")
    if previous then previous:Destroy() end

    local folder = Instance.new("Folder")
    folder.Name = "SXB_Gorilla_Local"
    folder.Parent = Workspace

    local alive = true
    local connections = {}
    local touches = {}
    local hands = {}
    local yaw = math.rad(root.Orientation.Y)
    local pitch = 0
    local launchVelocity = Vector3.zero
    local lastRootPosition = root.Position

    local shoulderWidth = isR6 and CFG.ShoulderWidthR6 or CFG.ShoulderWidthR15
    local shoulderHeight = isR6 and CFG.ShoulderHeightR6 or CFG.ShoulderHeightR15

    local function connect(signal, callback)
        local c = signal:Connect(callback)
        table.insert(connections, c)
        return c
    end

    local function cleanup()
        if not alive then return end
        alive = false
        for _, c in ipairs(connections) do c:Disconnect() end
        if folder.Parent then folder:Destroy() end
        local currentCamera = Workspace.CurrentCamera
        if currentCamera then
            currentCamera.CameraType = Enum.CameraType.Custom
            currentCamera.CameraSubject = humanoid
        end
    end

    -- Only the custom hand spherecasts participate in locomotion.
    -- Keep the original arms visible; hide the rest of the avatar.
    for _, obj in ipairs(character:GetDescendants()) do
        if obj:IsA("BasePart") then
            obj.CanCollide = false
            obj.LocalTransparencyModifier = isArmPart(obj) and 0 or 1
        end
    end

    humanoid.WalkSpeed = 0
    humanoid.JumpPower = 0
    humanoid.JumpHeight = 0
    humanoid.AutoRotate = false
    humanoid:ChangeState(Enum.HumanoidStateType.Physics)

    local rayParams = RaycastParams.new()
    rayParams.FilterType = Enum.RaycastFilterType.Exclude
    rayParams.FilterDescendantsInstances = {character, folder}
    rayParams.IgnoreWater = true

    local function shoulderPosition(side)
        return root.CFrame:PointToWorldSpace(Vector3.new(side * shoulderWidth, shoulderHeight, 0))
    end

    local function makeVisual(name, size)
        local p = Instance.new("Part")
        p.Name = name
        p.Anchored = true
        p.CanCollide = false
        p.CanTouch = false
        p.CanQuery = false
        p.CastShadow = false
        p.Material = Enum.Material.SmoothPlastic
        p.Color = CFG.HandColor
        p.Size = size
        p.Parent = folder
        return p
    end

    local function createHand(name, side)
        local initial = shoulderPosition(side)
        return {
            name = name,
            side = side,
            active = false,
            position = initial,
            target = initial,
            hit = false,
            upper = makeVisual(name .. "_UpperArm", Vector3.new(CFG.ArmWidth, 1, CFG.ArmWidth)),
            lower = makeVisual(name .. "_LowerArm", Vector3.new(CFG.ArmWidth, 1, CFG.ArmWidth)),
            palm = makeVisual(name .. "_Hand", Vector3.one * CFG.HandRadius * 2),
        }
    end

    hands.Left = createHand("Left", -1)
    hands.Right = createHand("Right", 1)

    local function updateCamera()
        camera = Workspace.CurrentCamera
        if not camera then return end
        camera.CameraType = Enum.CameraType.Scriptable
        camera.CFrame = CFrame.new(head.Position)
            * CFrame.Angles(0, yaw, 0)
            * CFrame.Angles(pitch, 0, 0)
    end

    local function updateBodyYaw(dt)
        local alpha = 1 - math.exp(-CFG.BodyTurnResponsiveness * dt)
        local currentYaw = math.atan2(-root.CFrame.LookVector.X, -root.CFrame.LookVector.Z)
        local difference = math.atan2(math.sin(yaw - currentYaw), math.cos(yaw - currentYaw))
        local nextYaw = currentYaw + difference * alpha
        root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, nextYaw, 0)
    end

    local function targetFromScreen(hand, screenPosition)
        camera = Workspace.CurrentCamera or camera
        local ray = camera:ViewportPointToRay(screenPosition.X, screenPosition.Y)
        local direction = ray.Direction.Unit
        local shoulder = shoulderPosition(hand.side)
        return shoulder + direction * CFG.Reach
    end

    local function activateHand(name, screenPosition)
        local hand = hands[name]
        if not hand then return end
        hand.active = true
        hand.target = targetFromScreen(hand, screenPosition)
        if not hand.hit then hand.position = shoulderPosition(hand.side) end
    end

    local function releaseHand(name)
        local hand = hands[name]
        if not hand or not hand.active then return end
        hand.active = false
        hand.hit = false
        -- Keep the last locomotion velocity; do not zero it in midair.
        local v = root.AssemblyLinearVelocity
        if launchVelocity.Magnitude > v.Magnitude then
            root.AssemblyLinearVelocity = launchVelocity
        end
    end

    connect(UIS.InputBegan, function(input, processed)
        if processed or not alive then return end
        if input.UserInputType == Enum.UserInputType.Touch then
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
        elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
            activateHand("Left", UIS:GetMouseLocation())
        elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
            activateHand("Right", UIS:GetMouseLocation())
        end
    end)

    connect(UIS.TouchMoved, function(input)
        local kind = touches[input]
        if not kind then return end
        if kind == "Camera" then
            local delta = input.Delta
            yaw = yaw - math.rad(delta.X * CFG.CameraSensitivity)
            pitch = math.clamp(
                pitch - math.rad(delta.Y * CFG.CameraSensitivity),
                math.rad(-CFG.CameraPitchLimit),
                math.rad(CFG.CameraPitchLimit)
            )
        else
            hands[kind].target = targetFromScreen(hands[kind], input.Position)
        end
    end)

    connect(UIS.InputEnded, function(input)
        local kind = touches[input]
        if kind then
            touches[input] = nil
            if kind == "Left" or kind == "Right" then releaseHand(kind) end
        end
        if input.UserInputType == Enum.UserInputType.MouseButton1 then releaseHand("Left") end
        if input.UserInputType == Enum.UserInputType.MouseButton2 then releaseHand("Right") end
    end)

    connect(UIS.InputChanged, function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseMovement then return end
        local pos = UIS:GetMouseLocation()
        for _, hand in pairs(hands) do
            if hand.active then hand.target = targetFromScreen(hand, pos) end
        end
    end)

    local function drawSegment(part, a, b)
        local delta = b - a
        local length = delta.Magnitude
        if length < 0.025 then
            part.Transparency = 1
            return
        end
        part.Transparency = 0
        part.Size = Vector3.new(CFG.ArmWidth, length, CFG.ArmWidth)
        part.CFrame = CFrame.lookAt((a + b) * 0.5, b) * CFrame.Angles(math.rad(90), 0, 0)
    end

    local function solveHand(hand)
        local oldPosition = hand.position
        local desired = hand.target
        local travel = desired - oldPosition
        if travel.Magnitude > CFG.Reach * 1.8 then
            desired = oldPosition + travel.Unit * (CFG.Reach * 1.8)
            travel = desired - oldPosition
        end

        if travel.Magnitude > 0.001 then
            local result = Workspace:Spherecast(oldPosition, CFG.HandRadius, travel, rayParams)
            if result then
                local corrected = result.Position + result.Normal * (CFG.HandRadius + 0.025)
                local correction = oldPosition - corrected
                if correction.Magnitude > CFG.MaxPushPerFrame then
                    correction = correction.Unit * CFG.MaxPushPerFrame
                end
                hand.position = corrected
                hand.hit = true
                return correction * CFG.PushMultiplier
            end
        end

        hand.position = desired
        hand.hit = false
        return Vector3.zero
    end

    connect(RunService.PreSimulation, function(dt)
        if not alive or not character.Parent then return end

        local totalCorrection = Vector3.zero
        for _, hand in pairs(hands) do
            if hand.active then
                totalCorrection += solveHand(hand)
            end
        end

        if totalCorrection.Magnitude > CFG.MaxPushPerFrame then
            totalCorrection = totalCorrection.Unit * CFG.MaxPushPerFrame
        end

        if totalCorrection.Magnitude > 0.0001 then
            local before = root.Position
            root.CFrame = root.CFrame + totalCorrection
            local actualDelta = root.Position - before
            if dt > 0 then
                launchVelocity = actualDelta / dt
                if launchVelocity.Magnitude > CFG.MaxLaunchSpeed then
                    launchVelocity = launchVelocity.Unit * CFG.MaxLaunchSpeed
                end
                root.AssemblyLinearVelocity = launchVelocity
            end

            -- The planted hand remains at its world contact point.
            -- The free hand follows the body displacement.
            for _, hand in pairs(hands) do
                if hand.active and not hand.hit then
                    hand.position += actualDelta
                end
            end
        else
            local velocity = root.AssemblyLinearVelocity
            if velocity.Magnitude > CFG.MaxLaunchSpeed then
                root.AssemblyLinearVelocity = velocity.Unit * CFG.MaxLaunchSpeed
            end
            launchVelocity = root.AssemblyLinearVelocity
        end
    end)

    connect(RunService.RenderStepped, function(dt)
        if not alive or not character.Parent then return end
        updateBodyYaw(dt)
        updateCamera()

        for _, hand in pairs(hands) do
            local shoulder = shoulderPosition(hand.side)
            local wrist = hand.active and hand.position or shoulder
            local elbow = shoulder:Lerp(wrist, 0.52)
            drawSegment(hand.upper, shoulder, elbow)
            drawSegment(hand.lower, elbow, wrist)
            hand.palm.Position = wrist
            hand.palm.Transparency = hand.active and 0 or 1
        end
    end)

    connect(character.AncestryChanged, function(_, parent)
        if not parent then cleanup() end
    end)

    print("[SXB] V14 READY |", isR6 and "R6" or "R15", "| arm-push locomotion")
end

local function onCharacter(character)
    local ok, err = xpcall(function() startCharacter(character) end, debug.traceback)
    if not ok then warn("[SXB V14 ERROR]\n" .. tostring(err)) end
end

Player.CharacterAdded:Connect(onCharacter)
if Player.Character then task.spawn(onCharacter, Player.Character) end
