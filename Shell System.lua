-- SXB Shell System
-- LocalScript. All shells, previews, clones, and transfers are client-local.
-- Place in StarterPlayerScripts or execute as a LocalScript.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")
local mouse = player:GetMouse()
local camera = Workspace.CurrentCamera

local SHELL_FOLDER_NAME = "SXB_LocalShells"
local TOOL_NAMES = {"Full Shell", "Empty Shell", "Delete Shell"}
local SHELL_RADIUS = 5
local INTERACT_DISTANCE = 14
local PREVIEW_RADIUS = 34

local oldFolder = Workspace:FindFirstChild(SHELL_FOLDER_NAME)
if oldFolder then oldFolder:Destroy() end
local shellFolder = Instance.new("Folder")
shellFolder.Name = SHELL_FOLDER_NAME
shellFolder.Parent = Workspace

local shells = {}
local shellCounter = 0
local currentShell = nil
local transferBusy = false
local wheelGui
local wheelFrame
local wheelItems = {}

local function getCharacter()
    return player.Character
end

local function getRoot(model)
    return model and (model:FindFirstChild("HumanoidRootPart") or model.PrimaryPart)
end

local function getGroundCFrame()
    local char = getCharacter()
    local root = getRoot(char)
    if not root then return nil end
    local origin = root.Position + root.CFrame.LookVector * 10 + Vector3.new(0, 8, 0)
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = {char, shellFolder}
    local result = Workspace:Raycast(origin, Vector3.new(0, -80, 0), params)
    local position = result and result.Position or (root.Position + root.CFrame.LookVector * 9)
    local shellPosition = position + Vector3.new(0, 0.1, 0)
    -- Calculate yaw only. Never inherit pitch or roll from the character/camera.
    local towardBuilder = Vector3.new(root.Position.X - shellPosition.X, 0, root.Position.Z - shellPosition.Z)
    if towardBuilder.Magnitude < 0.01 then
        towardBuilder = Vector3.new(0, 0, -1)
    end
    towardBuilder = towardBuilder.Unit
    local yaw = math.atan2(-towardBuilder.X, -towardBuilder.Z)
    return CFrame.new(shellPosition) * CFrame.Angles(0, yaw, 0)
end

local function makePart(parent, name, size, cf, color, material, transparency)
    local part = Instance.new("Part")
    part.Name = name
    part.Size = size
    part.CFrame = cf
    part.Color = color
    part.Material = material or Enum.Material.Metal
    part.Transparency = transparency or 0
    part.Anchored = true
    part.CanCollide = true
    part.TopSurface = Enum.SurfaceType.Smooth
    part.BottomSurface = Enum.SurfaceType.Smooth
    part.Parent = parent
    return part
end

local function stripCloneScripts(model)
    for _, d in ipairs(model:GetDescendants()) do
        if d:IsA("Script") or d:IsA("LocalScript") or d:IsA("ModuleScript")
            or d:IsA("Tool") or d:IsA("ForceField") then
            d:Destroy()
        end
    end
end

local function cloneBody(source, targetCF, anchored)
    if not source then return nil end
    local wasArchivable = source.Archivable
    local clone
    local ok, err = pcall(function()
        source.Archivable = true
        clone = source:Clone()
        source.Archivable = wasArchivable
        if not clone then error("Character clone returned nil") end
        stripCloneScripts(clone)
        clone.Name = "ShellOccupant_" .. player.UserId
        local hum = clone:FindFirstChildOfClass("Humanoid")
        local root = getRoot(clone)
        if not hum or not root then error("Character clone has no HumanoidRootPart/Humanoid") end
        clone.PrimaryPart = root
        clone:PivotTo(targetCF)
        for _, d in ipairs(clone:GetDescendants()) do
            if d:IsA("BasePart") then
                d.Anchored = anchored
                d.CanTouch = false
                d.CanQuery = false
                d.AssemblyLinearVelocity = Vector3.zero
                d.AssemblyAngularVelocity = Vector3.zero
                d.CanCollide = (d.Name == "HumanoidRootPart")
            end
        end
        hum.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
        hum.PlatformStand = false
        hum.Sit = false
        hum.AutoRotate = true
    end)
    source.Archivable = wasArchivable
    if not ok then
        if clone then clone:Destroy() end
        warn("[SXB Shells] Could not clone character:", err)
        return nil
    end
    return clone
end

local function shellLabel(record)
    local state = record.occupant and "OCCUPIED" or "EMPTY"
    return ("%s  •  %s"):format(record.kind, state)
end

local function getShellFit(character)
    if not character then return 7.2 end
    local _, bounds = character:GetBoundingBox()
    return math.max(7.2, bounds.Y + 1.8)
end

local function shellStandingPivot(character, cf)
    if not character then return cf * CFrame.new(0, 1.2, 0) end
    local boundsCF, boundsSize = character:GetBoundingBox()
    local pivot = character:GetPivot()
    local centerOffsetY = boundsCF.Position.Y - pivot.Position.Y
    local footTop = 0.755
    local pivotY = footTop + 0.06 - centerOffsetY + boundsSize.Y / 2
    -- Put the whole character inside the pod, behind the front glass, facing out.
    -- Multiplying by cf also gives the character the shell's exact upright yaw.
    return cf * CFrame.new(0, pivotY, -0.35)
end

local function buildShell(kind, cf)
    shellCounter += 1
    local model = Instance.new("Model")
    model.Name = ("Shell_%03d"):format(shellCounter)
    model.Parent = shellFolder

    local builder = getCharacter()
    local wallHeight = getShellFit(builder)
    local baseCF = cf * CFrame.new(0, 0.15, 0)
    local base = makePart(model, "Base", Vector3.new(6, 0.5, 6), baseCF, Color3.fromRGB(35, 42, 55), Enum.Material.Metal)
    local foot = makePart(model, "Foot", Vector3.new(3.8, 0.35, 3.8), cf * CFrame.new(0, 0.58, 0), Color3.fromRGB(70, 105, 130), Enum.Material.Neon)
    local wallCenter = 0.755 + wallHeight / 2
    local topY = 0.755 + wallHeight + 0.18
    local back = makePart(model, "Back", Vector3.new(3.6, wallHeight, 0.45), cf * CFrame.new(0, wallCenter, 1.65), Color3.fromRGB(42, 54, 72), Enum.Material.Metal)
    local left = makePart(model, "LeftRail", Vector3.new(0.35, wallHeight, 0.35), cf * CFrame.new(-1.9, wallCenter, 0), Color3.fromRGB(75, 175, 205), Enum.Material.Neon)
    local right = makePart(model, "RightRail", Vector3.new(0.35, wallHeight, 0.35), cf * CFrame.new(1.9, wallCenter, 0), Color3.fromRGB(75, 175, 205), Enum.Material.Neon)
    local top = makePart(model, "Top", Vector3.new(4.1, 0.35, 3.8), cf * CFrame.new(0, topY, 0), Color3.fromRGB(42, 54, 72), Enum.Material.Metal)
    local glass = makePart(model, "Glass", Vector3.new(3.55, wallHeight - 0.5, 0.12), cf * CFrame.new(0, wallCenter, -1.25), Color3.fromRGB(105, 220, 255), Enum.Material.Glass, 0.72)
    glass.CanCollide = false
    local promptPart = makePart(model, "Interaction", Vector3.new(1, 1, 1), cf * CFrame.new(0, 2, -3.1), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic, 1)
    promptPart.CanCollide = false
    model.PrimaryPart = base

    local prompt = Instance.new("ProximityPrompt")
    prompt.Name = "EnterShell"
    prompt.ActionText = "Open shell wheel"
    prompt.ObjectText = kind .. " #" .. shellCounter
    prompt.KeyboardKeyCode = Enum.KeyCode.E
    prompt.HoldDuration = 0
    prompt.MaxActivationDistance = INTERACT_DISTANCE
    prompt.RequiresLineOfSight = false
    prompt.Parent = promptPart

    local record = {
        id = shellCounter,
        kind = kind,
        model = model,
        cf = cf,
        prompt = prompt,
        glass = glass,
        occupant = nil,
        occupantHumanoid = nil,
    }
    table.insert(shells, record)

    prompt.Triggered:Connect(function(who)
        if who == player then openWheel(record) end
    end)

    local buildParts = {base, foot, back, left, right, top, glass}
    for _, part in ipairs(buildParts) do
        local finalSize = part.Size
        part.Size = Vector3.new(finalSize.X, 0.05, finalSize.Z)
        part.Transparency = 1
        TweenService:Create(part, TweenInfo.new(0.55, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
            Size = finalSize,
            Transparency = part == glass and 0.72 or 0
        }):Play()
    end

    if kind == "Full Shell" then
        task.spawn(function()
            task.wait(0.25)
            local source = getCharacter()
            local occupant = cloneBody(source, shellStandingPivot(source, cf), true)
            if occupant and model.Parent then
                occupant.Parent = model
                record.occupant = occupant
                record.occupantHumanoid = occupant:FindFirstChildOfClass("Humanoid")
                for _, d in ipairs(occupant:GetDescendants()) do
                    if d:IsA("BasePart") then
                        local original = d.Transparency
                        d.Transparency = 1
                        TweenService:Create(d, TweenInfo.new(0.8, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                            Transparency = original
                        }):Play()
                    end
                end
            end
        end)
    end
    return record
end

local function makeTool(name, color)
    local backpack = player:WaitForChild("Backpack")
    local existing = backpack:FindFirstChild(name) or (getCharacter() and getCharacter():FindFirstChild(name))
    if existing then existing:Destroy() end
    local tool = Instance.new("Tool")
    tool.Name = name
    tool.RequiresHandle = false
    tool.CanBeDropped = false
    tool.ToolTip = name
    tool.Parent = backpack
    tool.Activated:Connect(function()
        if transferBusy then return end
        if name == "Delete Shell" then
            local char = getCharacter()
            local root = getRoot(char)
            if not root then return end
            local nearest, best = nil, 18
            for _, record in ipairs(shells) do
                local shellRoot = record.model.PrimaryPart
                local distance = shellRoot and (shellRoot.Position - root.Position).Magnitude
                if distance and distance < best then nearest, best = record, distance end
            end
            if nearest then
                transferBusy = true
                local humanoid = char:FindFirstChildOfClass("Humanoid")
                local oldAutoRotate = humanoid and humanoid.AutoRotate
                if humanoid then humanoid.AutoRotate = false end

                local deleteCamera = Workspace.CurrentCamera
                local savedCameraType = deleteCamera.CameraType
                local savedCameraSubject = deleteCamera.CameraSubject
                local savedCameraCF = deleteCamera.CFrame
                deleteCamera.CameraType = Enum.CameraType.Scriptable

                local shellModel = nearest.model
                local shellStart = shellModel:GetPivot()
                local shellCenter = shellStart.Position
                local occupant = nearest.occupant
                local occupantHumanoid = occupant and occupant:FindFirstChildOfClass("Humanoid")
                local occupantRoot = occupant and getRoot(occupant)

                local joints = {}
                for _, joint in ipairs(char:GetDescendants()) do
                    if joint:IsA("Motor6D") then
                        joints[joint.Name] = joint
                    end
                end
                local bases = {}
                for name, joint in pairs(joints) do bases[name] = joint.C0 end

                -- Resolve both R6 and R15 joint names. Each joint gets its own
                -- tween; no repeated overlapping tweens or spring/back easing.
                local aliases = {
                    RightShoulder = {"RightShoulder", "Right Shoulder"},
                    LeftShoulder = {"LeftShoulder", "Left Shoulder"},
                    RightElbow = {"RightElbow", "Right Elbow"},
                    LeftElbow = {"LeftElbow", "Left Elbow"},
                    RightWrist = {"RightWrist", "Right Wrist"},
                    LeftWrist = {"LeftWrist", "Left Wrist"},
                    RightHip = {"RightHip", "Right Hip"},
                    LeftHip = {"LeftHip", "Left Hip"},
                    RightKnee = {"RightKnee", "Right Knee"},
                    LeftKnee = {"LeftKnee", "Left Knee"},
                    Waist = {"Waist"},
                    Neck = {"Neck"},
                    Root = {"Root", "RootJoint"}
                }
                local function resolveJoint(key)
                    for _, name in ipairs(aliases[key] or {key}) do
                        if joints[name] then return joints[name], bases[name] end
                    end
                end
                local function animatePose(entries, duration, style)
                    local tweens = {}
                    for key, data in pairs(entries) do
                        local joint, base = resolveJoint(key)
                        if joint and joint.Parent then
                            local rotation = data.r or Vector3.zero
                            local offset = data.p or Vector3.zero
                            local goal = base * CFrame.new(offset)
                                * CFrame.Angles(math.rad(rotation.X), math.rad(rotation.Y), math.rad(rotation.Z))
                            local tween = TweenService:Create(joint,
                                TweenInfo.new(data.t or duration, style or Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
                                {C0 = goal})
                            table.insert(tweens, tween)
                            tween:Play()
                        end
                    end
                    for _, tween in ipairs(tweens) do tween.Completed:Wait() end
                end
                local function resetPose(duration)
                    local tweens = {}
                    for name, joint in pairs(joints) do
                        if joint.Parent and bases[name] then
                            local tween = TweenService:Create(joint,
                                TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                                {C0 = bases[name]})
                            table.insert(tweens, tween)
                            tween:Play()
                        end
                    end
                    for _, tween in ipairs(tweens) do tween.Completed:Wait() end
                end
                local function poseOccupant(name, base, rotation, duration)
                    if not occupant then return end
                    local joint
                    for _, item in ipairs(occupant:GetDescendants()) do
                        if item:IsA("Motor6D") and item.Name == name then joint = item break end
                    end
                    if joint then
                        local tween = TweenService:Create(joint,
                            TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
                            {C0 = base * CFrame.Angles(math.rad(rotation.X), math.rad(rotation.Y), math.rad(rotation.Z))})
                        tween:Play()
                        return tween
                    end
                end
                local function shot(position, target, duration, style, fov)
                    local goals = {CFrame = CFrame.lookAt(position, target)}
                    if fov then goals.FieldOfView = fov end
                    local tween = TweenService:Create(deleteCamera,
                        TweenInfo.new(duration, style or Enum.EasingStyle.Quart, Enum.EasingDirection.InOut), goals)
                    tween:Play()
                    tween.Completed:Wait()
                end
                local function dustBurst(position, amount)
                    for i = 1, amount do
                        local angle = (math.pi * 2) * (i / amount)
                        local puff = Instance.new("Part")
                        puff.Name = "SXB_DustPuff"
                        puff.Shape = Enum.PartType.Ball
                        puff.Size = Vector3.new(0.3, 0.3, 0.3)
                        puff.Material = Enum.Material.SmoothPlastic
                        puff.Color = Color3.fromRGB(155, 155, 145)
                        puff.Transparency = 0.2
                        puff.Anchored = true
                        puff.CanCollide = false
                        puff.CanTouch = false
                        puff.CanQuery = false
                        puff.CFrame = CFrame.new(position)
                        puff.Parent = Workspace
                        local goal = {
                            CFrame = CFrame.new(position + Vector3.new(math.cos(angle) * 3.4, 0.35 + (i % 3) * 0.25, math.sin(angle) * 3.4)),
                            Size = Vector3.new(1.35, 0.75, 1.35),
                            Transparency = 1
                        }
                        TweenService:Create(puff, TweenInfo.new(1.0, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal):Play()
                        task.delay(1.1, function() if puff.Parent then puff:Destroy() end end)
                    end
                end
                local function moveShell(target, duration, style)
                    local value = Instance.new("CFrameValue")
                    value.Value = shellModel:GetPivot()
                    local connection = value:GetPropertyChangedSignal("Value"):Connect(function()
                        if shellModel.Parent then shellModel:PivotTo(value.Value) end
                    end)
                    local tween = TweenService:Create(value,
                        TweenInfo.new(duration, style or Enum.EasingStyle.Quad, Enum.EasingDirection.In), {Value = target})
                    tween:Play()
                    tween.Completed:Wait()
                    connection:Disconnect()
                    value:Destroy()
                end
                local function moveOccupant(target, duration, style)
                    if not occupant or not occupant.Parent then return end
                    local value = Instance.new("CFrameValue")
                    value.Value = occupant:GetPivot()
                    local connection = value:GetPropertyChangedSignal("Value"):Connect(function()
                        if occupant.Parent then occupant:PivotTo(value.Value) end
                    end)
                    local tween = TweenService:Create(value,
                        TweenInfo.new(duration, style or Enum.EasingStyle.Quart, Enum.EasingDirection.InOut), {Value = target})
                    tween:Play()
                    tween.Completed:Wait()
                    connection:Disconnect()
                    value:Destroy()
                end

                -- Close, character-level framing: show the face, striking arm,
                -- and the machine in the same shot rather than distant wide shots.
                local sideDirection = shellStart.RightVector
                local sideSpot = shellCenter + sideDirection * 5.2
                local sideCF = CFrame.lookAt(Vector3.new(sideSpot.X, root.Position.Y, sideSpot.Z), shellCenter)
                char:PivotTo(sideCF)
                root.AssemblyLinearVelocity = Vector3.zero
                deleteCamera.FieldOfView = 52
                shot(root.Position + sideDirection * 3.2 + Vector3.new(0, 2.6, 4.4),
                    root.Position + Vector3.new(0, 1.5, 0), 0.75, Enum.EasingStyle.Quart, 48)

                -- Wind-up: shoulders, elbows, wrists, torso, and head are
                -- independently posed with controlled, non-elastic easing.
                animatePose({
                    RightShoulder = {r = Vector3.new(-42, 8, 58)},
                    RightElbow = {r = Vector3.new(0, 0, -92)},
                    RightWrist = {r = Vector3.new(0, 0, 12)},
                    LeftShoulder = {r = Vector3.new(18, -8, -28)},
                    LeftElbow = {r = Vector3.new(0, 0, -24)},
                    Waist = {r = Vector3.new(0, -12, -14)},
                    Neck = {r = Vector3.new(0, 8, 5)}
                }, 0.48)
                task.wait(0.12)

                -- One committed step and a straight punch; arm joints lead,
                -- torso follows slightly, then everything settles.
                char:PivotTo(CFrame.lookAt(
                    Vector3.new((shellCenter + sideDirection * 3.25).X, root.Position.Y,
                        (shellCenter + sideDirection * 3.25).Z), shellCenter))
                animatePose({
                    RightShoulder = {r = Vector3.new(72, 0, -8), t = 0.13},
                    RightElbow = {r = Vector3.new(0, 0, -8), t = 0.13},
                    RightWrist = {r = Vector3.new(0, 0, 4), t = 0.13},
                    LeftShoulder = {r = Vector3.new(-12, 0, -18), t = 0.18},
                    Waist = {r = Vector3.new(0, 18, 8), t = 0.16},
                    Neck = {r = Vector3.new(0, -5, 0), t = 0.16}
                }, 0.18, Enum.EasingStyle.Quad)
                local sidePanel = shellModel:FindFirstChild("LeftRail") or shellModel:FindFirstChild("RightRail")
                if sidePanel and sidePanel:IsA("BasePart") then
                    TweenService:Create(sidePanel, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                        CFrame = sidePanel.CFrame * CFrame.new(-0.8, 0, 0) * CFrame.Angles(0, 0, math.rad(12))
                    }):Play()
                end
                dustBurst(shellCenter + Vector3.new(0, 0.9, 0), 14)
                shot(root.Position + sideDirection * 2.1 + Vector3.new(0, 1.9, 3.0),
                    shellCenter + Vector3.new(0, 2.5, 0), 0.38, Enum.EasingStyle.Quad, 44)
                task.wait(0.28)

                -- The chamber rotates around its far bottom edge, so its top
                -- travels all the way toward the player and stays on the floor.
                -- No Back/Bounce easing: it cannot wobble upright afterward.
                local fallAngle = math.rad(82)
                local farEdgePivot = shellStart * CFrame.new(-3, 0.25, 0)
                local tipRotation = CFrame.Angles(0, 0, -fallAngle)
                local tipCF = farEdgePivot * tipRotation * farEdgePivot:Inverse() * shellStart
                local playerWasHere = root.Position
                local jumpStart = char:GetPivot()
                local jumpEnd = jumpStart + sideDirection * 5.0 + Vector3.new(0, 0.35, 0)
                local jumpValue = Instance.new("CFrameValue")
                jumpValue.Value = jumpStart
                local jumpConnection = jumpValue:GetPropertyChangedSignal("Value"):Connect(function()
                    if char.Parent then char:PivotTo(jumpValue.Value) end
                end)
                local jumpTween = TweenService:Create(jumpValue,
                    TweenInfo.new(0.58, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
                    {Value = jumpEnd})
                shot(root.Position + sideDirection * 2.5 + Vector3.new(0, 2.3, 3.1),
                    shellCenter + Vector3.new(0, 3.0, 0), 0.28, Enum.EasingStyle.Quad, 42)
                local fallTask = task.spawn(function()
                    moveShell(tipCF, 0.72, Enum.EasingStyle.Quad)
                end)
                animatePose({
                    RightShoulder = {r = Vector3.new(-20, 0, 38), t = 0.2},
                    LeftShoulder = {r = Vector3.new(42, 0, -52), t = 0.2},
                    RightHip = {r = Vector3.new(-28, 0, 0), t = 0.2},
                    LeftHip = {r = Vector3.new(38, 0, 0), t = 0.2},
                    RightKnee = {r = Vector3.new(42, 0, 0), t = 0.2},
                    LeftKnee = {r = Vector3.new(48, 0, 0), t = 0.2},
                    Waist = {r = Vector3.new(-8, 0, -12), t = 0.2},
                    Neck = {r = Vector3.new(8, 0, 0), t = 0.2}
                }, 0.2)
                jumpTween:Play()
                jumpTween.Completed:Wait()
                jumpConnection:Disconnect()
                jumpValue:Destroy()
                root.AssemblyLinearVelocity = Vector3.zero
                task.wait(0.25)
                dustBurst(shellCenter + Vector3.new(0, 0.35, 0), 22)
                shot(shellCenter + sideDirection * 4.0 + Vector3.new(0, 2.0, 3.0),
                    shellCenter + Vector3.new(0, 2.0, 0), 0.42, Enum.EasingStyle.Quad, 46)
                resetPose(0.28)
                task.wait(0.25)

                -- 5-7s: pull the stored clone out and settle it safely in front of you.
                if occupant and occupantRoot then
                    for _, part in ipairs(occupant:GetDescendants()) do
                        if part:IsA("BasePart") then
                            part.Anchored = true
                            part.CanCollide = false
                            part.CanTouch = false
                        end
                    end
                    local pullCF = CFrame.lookAt(root.Position + root.CFrame.LookVector * 2.4 - Vector3.new(0, 1.2, 0), root.Position + root.CFrame.LookVector * 5)
                    shot(root.Position + Vector3.new(5, 3.5, 7), occupantRoot.Position, 0.55)
                    moveOccupant(pullCF, 0.85)
                    pose("RightShoulder", Vector3.new(-30, 0, -55), 0.3)
                    pose("Right Shoulder", Vector3.new(-30, 0, -55), 0.3)
                    pose("LeftShoulder", Vector3.new(-20, 0, 35), 0.3)
                    pose("Left Shoulder", Vector3.new(-20, 0, 35), 0.3)
                    task.wait(0.45)

                    -- 7-9s: a gentle tap; the clone responds with a clear arm wave.
                    pose("RightShoulder", Vector3.new(5, 0, -85), 0.28)
                    pose("Right Shoulder", Vector3.new(5, 0, -85), 0.28)
                    pose("RightElbow", Vector3.new(0, 0, -30), 0.28)
                    task.wait(0.3)
                    local waveJoint
                    local waveBase
                    for _, joint in ipairs(occupant:GetDescendants()) do
                        if joint:IsA("Motor6D") and (joint.Name == "RightShoulder" or joint.Name == "Right Shoulder") then
                            waveJoint = joint
                            waveBase = joint.C0
                            break
                        end
                    end
                    shot(occupantRoot.Position + Vector3.new(3.8, 2.2, 5.2), occupantRoot.Position + Vector3.new(0, 1.2, 0), 0.7)
                    if waveJoint then
                        local waveA = TweenService:Create(waveJoint, TweenInfo.new(0.32, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {C0 = waveBase * CFrame.Angles(math.rad(-75), 0, math.rad(-35))})
                        waveA:Play()
                        waveA.Completed:Wait()
                        for _ = 1, 3 do
                            local waveB = TweenService:Create(waveJoint, TweenInfo.new(0.28, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {C0 = waveBase * CFrame.Angles(math.rad(-75), 0, math.rad(35))})
                            waveB:Play()
                            waveB.Completed:Wait()
                            local waveC = TweenService:Create(waveJoint, TweenInfo.new(0.28, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {C0 = waveBase * CFrame.Angles(math.rad(-75), 0, math.rad(-35))})
                            waveC:Play()
                            waveC.Completed:Wait()
                        end
                    end

                    -- 9-11s: stylized disintegration into floating motes, no graphic effects.
                    shot(occupantRoot.Position + Vector3.new(-4, 2.5, 6), occupantRoot.Position, 0.65)
                    local motes = {}
                    for i = 1, 20 do
                        local angle = (math.pi * 2) * i / 20
                        local mote = Instance.new("Part")
                        mote.Name = "SXB_DisassemblyMote"
                        mote.Shape = Enum.PartType.Ball
                        mote.Size = Vector3.new(0.18, 0.18, 0.18)
                        mote.Material = Enum.Material.Neon
                        mote.Color = Color3.fromRGB(100, 220, 255)
                        mote.Anchored = true
                        mote.CanCollide = false
                        mote.CanTouch = false
                        mote.CanQuery = false
                        mote.CFrame = CFrame.new(occupantRoot.Position)
                        mote.Parent = Workspace
                        table.insert(motes, mote)
                        TweenService:Create(mote, TweenInfo.new(1.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                            CFrame = CFrame.new(occupantRoot.Position + Vector3.new(math.cos(angle) * 3, (i % 5) * 0.7 + 1.5, math.sin(angle) * 3)),
                            Transparency = 1,
                            Size = Vector3.new(0.04, 0.04, 0.04)
                        }):Play()
                    end
                    for _, part in ipairs(occupant:GetDescendants()) do
                        if part:IsA("BasePart") then
                            TweenService:Create(part, TweenInfo.new(1.0, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                                Transparency = 1,
                                Size = part.Size * 0.2
                            }):Play()
                        end
                    end
                    task.wait(1.15)
                    for _, mote in ipairs(motes) do if mote.Parent then mote:Destroy() end end
                    occupant:Destroy()
                end

                -- Finish with the machine collapsing out of frame.
                shot(shellCenter + Vector3.new(0, 5, 9), shellCenter, 0.6)
                for _, part in ipairs(shellModel:GetDescendants()) do
                    if part:IsA("BasePart") then
                        local direction = part.Position - shellModel:GetPivot().Position
                        if direction.Magnitude < 0.05 then direction = Vector3.new(0, 1, 0) end
                        TweenService:Create(part, TweenInfo.new(0.65, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
                            CFrame = part.CFrame + direction.Unit * 2.2,
                            Transparency = 1,
                            Size = part.Size * 0.25
                        }):Play()
                    end
                end
                task.wait(0.7)
                shellModel:Destroy()
                if occupant and occupant.Parent then occupant:Destroy() end
                for name, joint in pairs(joints) do
                    if joint.Parent and bases[name] then joint.C0 = bases[name] end
                end
                if humanoid then humanoid.AutoRotate = oldAutoRotate end
                if currentShell == nearest then currentShell = nil end
                for i = #shells, 1, -1 do
                    if shells[i] == nearest then table.remove(shells, i) end
                end
                deleteCamera.CameraType = savedCameraType
                deleteCamera.CameraSubject = savedCameraSubject
                if savedCameraType == Enum.CameraType.Scriptable then deleteCamera.CFrame = savedCameraCF end
                transferBusy = false
            end

            return
        end
        local cf = getGroundCFrame()
        if not cf then return end
        buildShell(name, cf)
    end)
end

local function clearWheel()
    if wheelGui then wheelGui:Destroy() end
    wheelGui, wheelFrame = nil, nil
    table.clear(wheelItems)
end

local function makePreview(viewport, record)
    local world = Instance.new("WorldModel")
    world.Parent = viewport
    local preview = record.model:Clone()
    stripCloneScripts(preview)
    for _, d in ipairs(preview:GetDescendants()) do
        if d:IsA("BasePart") then
            d.Anchored = true
            d.CanCollide = false
            d.CanTouch = false
            d.CanQuery = false
        elseif d:IsA("ProximityPrompt") then
            d:Destroy()
        end
    end
    preview.Parent = world
    local center = preview:GetPivot().Position
    -- Add a small sample of nearby scenery so each VPF previews the shell in its setting.
    local count = 0
    for _, part in ipairs(Workspace:GetPartBoundsInRadius(record.cf.Position, PREVIEW_RADIUS)) do
        if count >= 24 then break end
        if part:IsA("BasePart") and not part:IsDescendantOf(shellFolder)
            and not (getCharacter() and part:IsDescendantOf(getCharacter())) then
            local copy = part:Clone()
            if copy then
                stripCloneScripts(copy)
                copy.Anchored = true
                copy.CanCollide = false
                copy.Parent = world
                count += 1
            end
        end
    end
    local cam = Instance.new("Camera")
    cam.FieldOfView = 42
    cam.CFrame = CFrame.lookAt(center + Vector3.new(10, 8, 13), center + Vector3.new(0, 3.2, 0))
    cam.Parent = viewport
    viewport.CurrentCamera = cam
end

local function transferTo(sourceShell, destination)
    if transferBusy or not destination or not destination.model.Parent then return end
    transferBusy = true
    clearWheel()

    local character = getCharacter()
    local characterRoot = getRoot(character)
    local characterHumanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not character or not characterRoot or not characterHumanoid then
        transferBusy = false
        return
    end

    -- Cinematic transfer: enter the source chamber, soar high above the map,
    -- look straight down, then descend and push back into the destination chamber.
    local oldCameraType = camera.CameraType
    local oldCameraSubject = camera.CameraSubject
    local oldCameraCF = camera.CFrame
    local transferrerPivot = sourceShell and sourceShell.model.Parent
        and shellStandingPivot(character, sourceShell.cf) or character:GetPivot()
    local destinationPivot = shellStandingPivot(character, destination.cf)

    camera.CameraType = Enum.CameraType.Scriptable
    local approachCF = CFrame.lookAt(
        transferrerPivot.Position + transferrerPivot.LookVector * 9 + Vector3.new(0, 4, 0),
        transferrerPivot.Position + Vector3.new(0, 3, 0)
    )
    camera.CFrame = oldCameraCF
    local enterTween = TweenService:Create(camera, TweenInfo.new(0.9, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut), {
        CFrame = approachCF
    })
    enterTween:Play()
    enterTween.Completed:Wait()

    -- Physically enter the transferrer chamber before the swap begins.
    character:PivotTo(transferrerPivot)
    characterRoot.AssemblyLinearVelocity = Vector3.zero
    characterRoot.AssemblyAngularVelocity = Vector3.zero
    task.wait(0.55)

    -- Leave the old body inside the transferrer, then move the real character.
    local parkedCopy = cloneBody(character, transferrerPivot, true)
    if parkedCopy then
        parkedCopy.Name = "ParkedCopy_" .. player.UserId
        if sourceShell and sourceShell.model.Parent then
            if sourceShell.occupant then sourceShell.occupant:Destroy() end
            parkedCopy.Parent = sourceShell.model
            sourceShell.occupant = parkedCopy
            sourceShell.occupantHumanoid = parkedCopy:FindFirstChildOfClass("Humanoid")
        else
            parkedCopy.Parent = shellFolder
        end
    end

    local skyPoint = transferrerPivot.Position + Vector3.new(0, 180, 0)
    local skyLook = CFrame.lookAt(skyPoint, skyPoint - Vector3.new(0, 180, 0))
    local riseTween = TweenService:Create(camera, TweenInfo.new(2.0, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), {
        CFrame = skyLook
    })
    riseTween:Play()
    riseTween.Completed:Wait()
    task.wait(0.35)

    -- Move the actual character as the camera begins its long downward return.
    character:PivotTo(destinationPivot)
    characterRoot.AssemblyLinearVelocity = Vector3.zero
    characterRoot.AssemblyAngularVelocity = Vector3.zero
    for _, d in ipairs(character:GetDescendants()) do
        if d:IsA("BasePart") then
            d.LocalTransparencyModifier = 0
            d.Anchored = false
        end
    end

    local destinationSky = destinationPivot.Position + Vector3.new(0, 180, 0)
    local descendTween = TweenService:Create(camera, TweenInfo.new(2.0, Enum.EasingStyle.Quint, Enum.EasingDirection.InOut), {
        CFrame = CFrame.lookAt(destinationSky, destinationPivot.Position + Vector3.new(0, 1, 0))
    })
    descendTween:Play()
    descendTween.Completed:Wait()

    local destinationCamCF = CFrame.lookAt(
        destinationPivot.Position + destinationPivot.LookVector * 8 + Vector3.new(0, 3.5, 0),
        destinationPivot.Position + Vector3.new(0, 2.5, 0)
    )
    local returnTween = TweenService:Create(camera, TweenInfo.new(1.35, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut), {
        CFrame = destinationCamCF
    })
    returnTween:Play()
    returnTween.Completed:Wait()

    if destination.occupant then
        destination.occupant:Destroy()
        destination.occupant = nil
        destination.occupantHumanoid = nil
    end

    camera.CameraType = oldCameraType == Enum.CameraType.Scriptable and Enum.CameraType.Custom or oldCameraType
    camera.CameraSubject = characterHumanoid
    camera.CameraType = Enum.CameraType.Custom
    currentShell = destination
    transferBusy = false
end

function openWheel(sourceShell)
    if transferBusy then return end
    local available = {}
    for _, record in ipairs(shells) do
        if record.model.Parent then table.insert(available, record) end
    end
    if #available == 0 then return end

    clearWheel()
    wheelGui = Instance.new("ScreenGui")
    wheelGui.Name = "SXB_ShellWheel"
    wheelGui.IgnoreGuiInset = true
    wheelGui.ResetOnSpawn = false
    wheelGui.Parent = playerGui

    local dim = Instance.new("TextButton")
    dim.Name = "Backdrop"
    dim.Size = UDim2.fromScale(1, 1)
    dim.BackgroundColor3 = Color3.fromRGB(5, 9, 17)
    dim.BackgroundTransparency = 0.25
    dim.Text = ""
    dim.AutoButtonColor = false
    dim.Parent = wheelGui
    dim.Activated:Connect(clearWheel)

    local title = Instance.new("TextLabel")
    title.BackgroundTransparency = 1
    title.Size = UDim2.new(1, -30, 0, 48)
    title.Position = UDim2.fromOffset(15, 22)
    title.Font = Enum.Font.GothamBold
    title.Text = "SHELL NETWORK"
    title.TextColor3 = Color3.fromRGB(220, 245, 255)
    title.TextSize = 25
    title.Parent = wheelGui

    local subtitle = Instance.new("TextLabel")
    subtitle.BackgroundTransparency = 1
    subtitle.Size = UDim2.new(1, -30, 0, 25)
    subtitle.Position = UDim2.fromOffset(15, 66)
    subtitle.Font = Enum.Font.Gotham
    subtitle.Text = "SELECT A BODY DESTINATION"
    subtitle.TextColor3 = Color3.fromRGB(110, 195, 220)
    subtitle.TextSize = 13
    subtitle.Parent = wheelGui

    local scroll = Instance.new("ScrollingFrame")
    scroll.Name = "ShellChoices"
    scroll.AnchorPoint = Vector2.new(0.5, 0.5)
    scroll.Position = UDim2.fromScale(0.5, 0.55)
    scroll.Size = UDim2.new(1, -24, 0, 290)
    scroll.BackgroundTransparency = 1
    scroll.BorderSizePixel = 0
    scroll.ScrollBarThickness = 5
    scroll.ScrollingDirection = Enum.ScrollingDirection.X
    scroll.CanvasSize = UDim2.fromOffset(#available * 218, 0)
    scroll.Parent = wheelGui

    local layout = Instance.new("UIListLayout")
    layout.FillDirection = Enum.FillDirection.Horizontal
    layout.Padding = UDim.new(0, 12)
    layout.SortOrder = Enum.SortOrder.LayoutOrder
    layout.Parent = scroll

    for index, record in ipairs(available) do
        local card = Instance.new("Frame")
        card.Name = "ShellCard_" .. record.id
        card.Size = UDim2.fromOffset(204, 258)
        card.BackgroundColor3 = Color3.fromRGB(18, 28, 42)
        card.BorderSizePixel = 0
        card.LayoutOrder = index
        card.Parent = scroll
        local corner = Instance.new("UICorner")
        corner.CornerRadius = UDim.new(0, 12)
        corner.Parent = card
        local stroke = Instance.new("UIStroke")
        stroke.Color = record == sourceShell and Color3.fromRGB(255, 190, 85) or Color3.fromRGB(65, 145, 175)
        stroke.Thickness = 1.5
        stroke.Parent = card

        local viewport = Instance.new("ViewportFrame")
        viewport.Name = "ShellPreview"
        viewport.Position = UDim2.fromOffset(8, 8)
        viewport.Size = UDim2.new(1, -16, 0, 166)
        viewport.BackgroundColor3 = Color3.fromRGB(10, 17, 27)
        viewport.BorderSizePixel = 0
        viewport.Parent = card
        makePreview(viewport, record)

        local label = Instance.new("TextLabel")
        label.BackgroundTransparency = 1
        label.Position = UDim2.fromOffset(8, 180)
        label.Size = UDim2.new(1, -16, 0, 26)
        label.Font = Enum.Font.GothamBold
        label.Text = ("SHELL %03d"):format(record.id)
        label.TextColor3 = Color3.fromRGB(235, 245, 255)
        label.TextSize = 16
        label.Parent = card

        local state = Instance.new("TextLabel")
        state.BackgroundTransparency = 1
        state.Position = UDim2.fromOffset(8, 205)
        state.Size = UDim2.new(1, -16, 0, 18)
        state.Font = Enum.Font.Gotham
        state.Text = record.occupant and "BODY STORED" or "EMPTY VESSEL"
        state.TextColor3 = record.occupant and Color3.fromRGB(100, 230, 185) or Color3.fromRGB(160, 175, 190)
        state.TextSize = 11
        state.Parent = card

        local selectButton = Instance.new("TextButton")
        selectButton.Position = UDim2.fromOffset(8, 228)
        selectButton.Size = UDim2.new(1, -16, 0, 25)
        selectButton.BackgroundColor3 = Color3.fromRGB(35, 115, 145)
        selectButton.BorderSizePixel = 0
        selectButton.Font = Enum.Font.GothamBold
        selectButton.Text = record == sourceShell and "CURRENT SHELL" or "TRANSFER"
        selectButton.TextColor3 = Color3.new(1, 1, 1)
        selectButton.TextSize = 12
        selectButton.Parent = card
        local buttonCorner = Instance.new("UICorner")
        buttonCorner.CornerRadius = UDim.new(0, 7)
        buttonCorner.Parent = selectButton
        selectButton.Activated:Connect(function()
            if record ~= sourceShell then
                transferTo(sourceShell, record)
            end
        end)
        table.insert(wheelItems, card)
    end

    local close = Instance.new("TextButton")
    close.AnchorPoint = Vector2.new(0.5, 1)
    close.Position = UDim2.new(0.5, 0, 1, -20)
    close.Size = UDim2.fromOffset(130, 36)
    close.BackgroundColor3 = Color3.fromRGB(50, 60, 75)
    close.BorderSizePixel = 0
    close.Font = Enum.Font.GothamBold
    close.Text = "CLOSE"
    close.TextColor3 = Color3.new(1, 1, 1)
    close.TextSize = 13
    close.Parent = wheelGui
    close.Activated:Connect(clearWheel)
end

-- Re-create the tools after respawn; the active shell body remains client-side.
local function giveTools()
    makeTool("Full Shell", Color3.fromRGB(70, 180, 220))
    makeTool("Empty Shell", Color3.fromRGB(120, 135, 155))
    makeTool("Delete Shell", Color3.fromRGB(220, 85, 85))
end

giveTools()
player.CharacterAdded:Connect(function()
    task.wait(1)
    giveTools()
end)

print("[SXB Shells] Full Shell, Empty Shell, and Delete Shell are ready.")
