--========================================================
-- SXB GORILLA LOCOMOTION V15
-- REAL R6/R15 LIMBS | 2X ARM LENGTH | ARM-ONLY COLLISION
-- LocalScript: StarterPlayerScripts
--
-- No replacement arm Parts or hand colliders are created.
-- The character's own arm/hand parts are used.
--========================================================

local Players = game:GetService("Players")
local UIS = game:GetService("UserInputService")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer

local CFG = {
    ArmLengthMultiplier = 2,
    Reach = 3.2,
    CameraSensitivity = 0.30,
    MaxPitch = 78,
    TurnResponsiveness = 18,
    MaxLaunchSpeed = 55,
    PushStrength = 1,
    ArmCollisionGroup = "Default",
}

local function isArmPart(part)
    local n = part.Name
    return n == "Left Arm" or n == "Right Arm"
        or n == "LeftUpperArm" or n == "LeftLowerArm" or n == "LeftHand"
        or n == "RightUpperArm" or n == "RightLowerArm" or n == "RightHand"
end

local function getArmParts(character)
    local result = {Left = {}, Right = {}}
    for _, obj in ipairs(character:GetDescendants()) do
        if obj:IsA("BasePart") then
            local n = obj.Name
            if n == "Left Arm" or n == "LeftUpperArm" or n == "LeftLowerArm" or n == "LeftHand" then
                table.insert(result.Left, obj)
            elseif n == "Right Arm" or n == "RightUpperArm" or n == "RightLowerArm" or n == "RightHand" then
                table.insert(result.Right, obj)
            end
        end
    end
    return result
end

local function startCharacter(character)
    local humanoid = character:WaitForChild("Humanoid")
    local root = character:WaitForChild("HumanoidRootPart")
    local head = character:WaitForChild("Head")
    local camera = Workspace.CurrentCamera
    if not camera then return end

    local isR6 = humanoid.RigType == Enum.HumanoidRigType.R6
    local arms = getArmParts(character)
    if #arms.Left == 0 or #arms.Right == 0 then
        warn("[SXB V15] Could not find both real character arms.")
        return
    end

    local alive = true
    local connections = {}
    local touchMap = {}
    local yaw = math.rad(root.Orientation.Y)
    local pitch = 0
    local launchVelocity = root.AssemblyLinearVelocity
    local handTargets = {}
    local armMotors = {}

    local function connect(signal, fn)
        local c = signal:Connect(fn)
        table.insert(connections, c)
        return c
    end

    local function cleanup()
        if not alive then return end
        alive = false
        for _, c in ipairs(connections) do c:Disconnect() end
        for _, item in ipairs(handTargets) do
            if item.ik then item.ik:Destroy() end
            if item.target then item.target:Destroy() end
        end
        local cam = Workspace.CurrentCamera
        if cam then
            cam.CameraType = Enum.CameraType.Custom
            cam.CameraSubject = humanoid
        end
    end

    -- Save and stretch the REAL arm parts. Length is along local Y.
    local originalSizes = {}
    for _, side in ipairs({"Left", "Right"}) do
        for _, part in ipairs(arms[side]) do
            originalSizes[part] = part.Size
            part.Size = Vector3.new(part.Size.X, part.Size.Y * CFG.ArmLengthMultiplier, part.Size.Z)
        end
    end

    -- Every character part is non-collidable except the real arm parts.
    local function applyCollisionRules()
        for _, obj in ipairs(character:GetDescendants()) do
            if obj:IsA("BasePart") then
                obj.CanCollide = isArmPart(obj)
                obj.CanTouch = isArmPart(obj)
                obj.CanQuery = true
                obj.Massless = not isArmPart(obj)
            end
        end
    end
    applyCollisionRules()

    -- Re-apply if Roblox inserts accessories or character parts after spawn.
    connect(character.DescendantAdded, function(obj)
        if obj:IsA("BasePart") then
            task.defer(function()
                if obj.Parent and alive then
                    obj.CanCollide = isArmPart(obj)
                    obj.CanTouch = isArmPart(obj)
                    obj.Massless = not isArmPart(obj)
                end
            end)
        end
    end)

    humanoid.WalkSpeed = 0
    humanoid.JumpPower = 0
    humanoid.JumpHeight = 0
    humanoid.AutoRotate = false
    humanoid:ChangeState(Enum.HumanoidStateType.Physics)

    -- IK targets are Attachments on the root, not replacement limbs.
    local function makeArmIK(side)
        local upper = character:FindFirstChild(side .. "UpperArm")
        local hand = character:FindFirstChild(side .. "Hand")
        local endPart = hand or character:FindFirstChild(side .. " Arm")
        local chainRoot = upper or character:FindFirstChild("Torso")
        if not chainRoot or not endPart then return nil end

        local target = Instance.new("Attachment")
        target.Name = "SXB_" .. side .. "_ArmTarget"
        target.Parent = root

        local ik = Instance.new("IKControl")
        ik.Name = "SXB_" .. side .. "_ArmIK"
        ik.Type = Enum.IKControlType.Position
        ik.ChainRoot = chainRoot
        ik.EndEffector = endPart
        ik.Target = target
        ik.Weight = 1
        ik.SmoothTime = 0.04
        ik.Parent = humanoid

        local item = {side = side, target = target, ik = ik, active = false, planted = false, world = nil}
        table.insert(handTargets, item)
        return item
    end

    local left = makeArmIK("Left")
    local right = makeArmIK("Right")

    local function shoulderWorld(side)
        local offset = side == "Left" and -0.65 or 0.65
        return root.CFrame:PointToWorldSpace(Vector3.new(offset, 0.65, 0))
    end

    local function targetFromScreen(item, screenPos)
        camera = Workspace.CurrentCamera or camera
        local ray = camera:ViewportPointToRay(screenPos.X, screenPos.Y)
        return shoulderWorld(item.side) + ray.Direction.Unit * CFG.Reach
    end

    local function setTargetWorld(item, worldPos)
        item.target.Position = root.CFrame:PointToObjectSpace(worldPos)
    end

    local function activate(item, pos)
        if not item then return end
        item.active = true
        item.planted = false
        item.world = targetFromScreen(item, pos)
        setTargetWorld(item, item.world)
    end

    local function release(item)
        if not item then return end
        item.active = false
        item.planted = false
        local v = root.AssemblyLinearVelocity
        if launchVelocity.Magnitude > v.Magnitude then
            root.AssemblyLinearVelocity = launchVelocity
        end
    end

    connect(UIS.InputBegan, function(input, processed)
        if processed or not alive then return end
        if input.UserInputType == Enum.UserInputType.Touch then
            local p = input.Position
            local view = camera.ViewportSize
            if p.Y < view.Y / 3 then
                touchMap[input] = "Camera"
            elseif p.X < view.X / 2 then
                touchMap[input] = "Left"
                activate(left, p)
            else
                touchMap[input] = "Right"
                activate(right, p)
            end
        elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
            activate(left, UIS:GetMouseLocation())
        elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
            activate(right, UIS:GetMouseLocation())
        end
    end)

    connect(UIS.TouchMoved, function(input)
        local mode = touchMap[input]
        if mode == "Camera" then
            yaw -= math.rad(input.Delta.X * CFG.CameraSensitivity)
            pitch = math.clamp(pitch - math.rad(input.Delta.Y * CFG.CameraSensitivity),
                math.rad(-CFG.MaxPitch), math.rad(CFG.MaxPitch))
        elseif mode == "Left" and left and left.active then
            left.world = targetFromScreen(left, input.Position)
            setTargetWorld(left, left.world)
        elseif mode == "Right" and right and right.active then
            right.world = targetFromScreen(right, input.Position)
            setTargetWorld(right, right.world)
        end
    end)

    connect(UIS.InputChanged, function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement then
            local p = UIS:GetMouseLocation()
            for _, item in ipairs(handTargets) do
                if item.active then
                    item.world = targetFromScreen(item, p)
                    setTargetWorld(item, item.world)
                end
            end
        end
    end)

    connect(UIS.InputEnded, function(input)
        local mode = touchMap[input]
        touchMap[input] = nil
        if mode == "Left" then release(left)
        elseif mode == "Right" then release(right) end
        if input.UserInputType == Enum.UserInputType.MouseButton1 then release(left) end
        if input.UserInputType == Enum.UserInputType.MouseButton2 then release(right) end
    end)

    -- Real arm collisions transfer physical contact forces to the character assembly.
    -- Keep the last launch velocity while airborne; never apply a midair brake.
    for _, side in ipairs({"Left", "Right"}) do
        for _, part in ipairs(arms[side]) do
            connect(part.Touched, function(hit)
                if not alive or not hit or not hit:IsA("BasePart") then return end
                if hit:IsDescendantOf(character) then return end
                local velocity = root.AssemblyLinearVelocity
                if velocity.Magnitude > CFG.MaxLaunchSpeed then
                    root.AssemblyLinearVelocity = velocity.Unit * CFG.MaxLaunchSpeed
                else
                    launchVelocity = velocity
                end
            end)
        end
    end

    connect(RunService.PreSimulation, function()
        if not alive or not character.Parent then return end
        applyCollisionRules()
        local v = root.AssemblyLinearVelocity
        if v.Magnitude > CFG.MaxLaunchSpeed then
            root.AssemblyLinearVelocity = v.Unit * CFG.MaxLaunchSpeed
        end
        if v.Y < -1 or v.Y > 1 then
            launchVelocity = root.AssemblyLinearVelocity
        end
    end)

    connect(RunService.RenderStepped, function(dt)
        if not alive or not character.Parent then return end
        camera = Workspace.CurrentCamera or camera
        if camera then
            camera.CameraType = Enum.CameraType.Scriptable
            camera.CFrame = CFrame.new(head.Position)
                * CFrame.Angles(0, yaw, 0)
                * CFrame.Angles(pitch, 0, 0)
        end

        local currentYaw = math.atan2(-root.CFrame.LookVector.X, -root.CFrame.LookVector.Z)
        local diff = math.atan2(math.sin(yaw - currentYaw), math.cos(yaw - currentYaw))
        local nextYaw = currentYaw + diff * (1 - math.exp(-CFG.TurnResponsiveness * dt))
        root.CFrame = CFrame.new(root.Position) * CFrame.Angles(0, nextYaw, 0)
    end)

    connect(character.AncestryChanged, function(_, parent)
        if not parent then cleanup() end
    end)

    print("[SXB] V15 initialized |", isR6 and "R6" or "R15", "| real arms | 2x length | arm-only collision")
end

local function onCharacter(character)
    local ok, err = xpcall(function() startCharacter(character) end, debug.traceback)
    if not ok then warn("[SXB V15 ERROR]\n" .. tostring(err)) end
end

player.CharacterAdded:Connect(onCharacter)
if player.Character then task.spawn(onCharacter, player.Character) end
