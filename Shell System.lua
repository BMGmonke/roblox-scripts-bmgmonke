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
                local savedCameraFOV = deleteCamera.FieldOfView
                deleteCamera.CameraType = Enum.CameraType.Scriptable

                local shellModel = nearest.model
                local shellStart = shellModel:GetPivot()
                local shellCenter = shellStart.Position
                local occupant = nearest.occupant
                local occupantHumanoid = occupant and occupant:FindFirstChildOfClass("Humanoid")
                local occupantRoot = occupant and getRoot(occupant)

                -- Hand-authored frame stepping: 18 updates per second.
                -- No TweenService animation, spring easing, or engine interpolation.
                local FPS = 18
                local FRAME = 1 / FPS
                local joints, bases = {}, {}
                for _, joint in ipairs(char:GetDescendants()) do
                    if joint:IsA("Motor6D") then
                        joints[joint.Name] = joint
                        bases[joint.Name] = joint.C0
                    end
                end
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
                    Waist = {"Waist"}, Neck = {"Neck"}, Root = {"Root", "RootJoint"}
                }
                local function jointFor(key)
                    for _, name in ipairs(aliases[key] or {key}) do
                        if joints[name] then return joints[name], bases[name] end
                    end
                end
                local function setPose(poseData)
                    for key, data in pairs(poseData) do
                        local joint, base = jointFor(key)
                        if joint and joint.Parent then
                            local r = data.r or Vector3.zero
                            local p = data.p or Vector3.zero
                            joint.C0 = base * CFrame.new(p) *
                                CFrame.Angles(math.rad(r.X), math.rad(r.Y), math.rad(r.Z))
                        end
                    end
                end
                local function clearPose()
                    for name, joint in pairs(joints) do
                        if joint.Parent then joint.C0 = bases[name] end
                    end
                end
                local function frames(count, callback)
                    for frame = 1, count do
                        callback(frame, frame / count)
                        task.wait(FRAME)
                    end
                end
                local function cameraShot(fromCF, toCF, count, fovStart, fovEnd)
                    -- Explicit per-frame camera samples; CFrame is assigned directly.
                    frames(count, function(frame, alpha)
                        local smooth = alpha * alpha * (3 - 2 * alpha)
                        local position = fromCF.Position:Lerp(toCF.Position, smooth)
                        local lookFrom = fromCF.LookVector
                        local lookTo = toCF.LookVector
                        local look = (lookFrom:Lerp(lookTo, smooth)).Unit
                        deleteCamera.CFrame = CFrame.lookAt(position, position + look)
                        deleteCamera.FieldOfView = fovStart + (fovEnd - fovStart) * smooth
                    end)
                end
                local function closeShot(position, target, fov)
                    deleteCamera.FieldOfView = fov
                    deleteCamera.CFrame = CFrame.lookAt(position, target)
                end
                local function dustBurst(position, amount)
                    for i = 1, amount do
                        local angle = (math.pi * 2) * i / amount
                        local puff = Instance.new("Part")
                        puff.Name = "SXB_DustPuff"
                        puff.Shape = Enum.PartType.Ball
                        puff.Size = Vector3.new(0.25, 0.25, 0.25)
                        puff.Material = Enum.Material.SmoothPlastic
                        puff.Color = Color3.fromRGB(155, 155, 145)
                        puff.Transparency = 0.18
                        puff.Anchored = true
                        puff.CanCollide = false
                        puff.CanTouch = false
                        puff.CanQuery = false
                        puff.CFrame = CFrame.new(position)
                        puff.Parent = Workspace
                        task.spawn(function()
                            frames(12, function(frame, alpha)
                                if not puff.Parent then return end
                                puff.CFrame = CFrame.new(position + Vector3.new(
                                    math.cos(angle) * 2.5 * alpha,
                                    0.25 + alpha * (0.5 + (i % 3) * 0.2),
                                    math.sin(angle) * 2.5 * alpha))
                                puff.Size = Vector3.new(0.25, 0.25, 0.25) * (1 + alpha * 2)
                                puff.Transparency = 0.18 + alpha * 0.82
                            end)
                            if puff.Parent then puff:Destroy() end
                        end)
                    end
                end
                local function moveShellFrames(fromCF, toCF, count)
                    frames(count, function(frame, alpha)
                        -- Discrete 18fps transform samples, with no TweenService.
                        local angle = math.rad(90) * alpha
                        local pivot = shellStart * CFrame.new(-3, -0.1, 0)
                        local rotation = CFrame.Angles(0, 0, -angle)
                        shellModel:PivotTo(pivot * rotation * pivot:Inverse() * shellStart)
                    end)
                    shellModel:PivotTo(toCF)
                end
                local function moveOccupantFrames(fromCF, toCF, count)
                    frames(count, function(frame, alpha)
                        local smooth = alpha * alpha * (3 - 2 * alpha)
                        local pos = fromCF.Position:Lerp(toCF.Position, smooth)
                        local rot = fromCF.Rotation:Lerp(toCF.Rotation, smooth)
                        occupant:PivotTo(CFrame.new(pos) * rot)
                    end)
                    occupant:PivotTo(toCF)
                end
                local function animateDissolve(model, origin)
                    local motes = {}
                    for i = 1, 18 do
                        local angle = math.pi * 2 * i / 18
                        local mote = Instance.new("Part")
                        mote.Name = "SXB_DisassemblyMote"
                        mote.Shape = Enum.PartType.Ball
                        mote.Size = Vector3.new(0.16, 0.16, 0.16)
                        mote.Material = Enum.Material.Neon
                        mote.Color = Color3.fromRGB(100, 220, 255)
                        mote.Anchored = true
                        mote.CanCollide = false
                        mote.CanTouch = false
                        mote.CanQuery = false
                        mote.CFrame = CFrame.new(origin)
                        mote.Parent = Workspace
                        motes[i] = {part = mote, angle = angle}
                    end
                    local parts = {}
                    for _, part in ipairs(model:GetDescendants()) do
                        if part:IsA("BasePart") then
                            parts[#parts + 1] = {part = part, size = part.Size, transparency = part.Transparency}
                        end
                    end
                    frames(21, function(frame, alpha)
                        for _, item in ipairs(parts) do
                            if item.part.Parent then
                                item.part.Transparency = item.transparency + (1 - item.transparency) * alpha
                                item.part.Size = item.size * (1 - 0.8 * alpha)
                            end
                        end
                        for _, item in ipairs(motes) do
                            if item.part.Parent then
                                local a = item.angle
                                item.part.CFrame = CFrame.new(origin + Vector3.new(
                                    math.cos(a) * 2.6 * alpha,
                                    1.5 * alpha + (math.sin(a * 2) + 1) * 0.45,
                                    math.sin(a) * 2.6 * alpha))
                                item.part.Transparency = alpha
                            end
                        end
                    end)
                    for _, item in ipairs(motes) do if item.part.Parent then item.part:Destroy() end end
                end

                -- Cinematic delete sequence: face close-up, impact, controlled tip,
                -- fire, recoil/leap, delayed blast, blackout, then the rescue pull.
                local sideDirection = shellStart.RightVector
                local sideSpot = shellCenter + sideDirection * 7.0
                local sideCF = CFrame.lookAt(
                    Vector3.new(sideSpot.X, root.Position.Y, sideSpot.Z),
                    shellCenter + Vector3.new(0, 2.5, 0)
                )
                char:PivotTo(sideCF)
                root.AssemblyLinearVelocity = Vector3.zero
                root.AssemblyAngularVelocity = Vector3.zero

                -- Put the player's face clearly in frame before the hit.
                local faceTarget = root.Position + Vector3.new(0, 1.45, 0)
                local faceCamera = root.Position + root.CFrame.LookVector * 4.3 + Vector3.new(0, 1.65, 0)
                closeShot(faceCamera, faceTarget, 52)
                frames(4, function(frame, alpha)
                    local p = faceCamera + Vector3.new(0, 0.12 * alpha, 0)
                    deleteCamera.CFrame = CFrame.lookAt(p, faceTarget)
                end)

                -- Pull the striking arm back, then drive the fist into the shell.
                local windup = {
                    RightShoulder = {r = Vector3.new(-48, 8, 54)},
                    RightElbow = {r = Vector3.new(0, 0, -92)},
                    RightWrist = {r = Vector3.new(0, 0, 8)},
                    LeftShoulder = {r = Vector3.new(18, 0, -24)},
                    LeftElbow = {r = Vector3.new(0, 0, -24)},
                    Waist = {r = Vector3.new(0, -14, -12)},
                    Neck = {r = Vector3.new(0, 8, 4)}
                }
                setPose(windup)
                local impactCamera = CFrame.lookAt(
                    root.Position + sideDirection * 2.0 + Vector3.new(0, 2.6, 4.8),
                    shellCenter + Vector3.new(0, 3.1, 0)
                )
                closeShot(impactCamera.Position, shellCenter + Vector3.new(0, 3.0, 0), 58)
                frames(5, function(frame, alpha)
                    local punch = {
                        RightShoulder = {r = Vector3.new(74, 0, -8)},
                        RightElbow = {r = Vector3.new(0, 0, -8)},
                        RightWrist = {r = Vector3.new(0, 0, 0)},
                        LeftShoulder = {r = Vector3.new(-12, 0, -16)},
                        Waist = {r = Vector3.new(0, 18, 8)},
                        Neck = {r = Vector3.new(0, -5, 0)}
                    }
                    local pose = {}
                    for key, goal in pairs(punch) do
                        pose[key] = {r = (windup[key] and windup[key].r or Vector3.zero):Lerp(goal.r, alpha)}
                    end
                    setPose(pose)
                end)
                root.CFrame = root.CFrame + root.CFrame.LookVector * 0.65
                dustBurst(shellCenter + Vector3.new(0, 1.2, 0), 18)
                task.wait(0.16)

                -- Tip around the near bottom edge. The base edge becomes the
                -- ground contact, so the wide base cannot rotate underneath the floor.
                local tipPivot = shellStart * CFrame.new(3, -0.25, 0)
                local tipRotation = CFrame.Angles(0, 0, -math.rad(90))
                local fallenCF = tipPivot * tipRotation * tipPivot:Inverse() * shellStart
                local originalParts = {}
                for _, part in ipairs(shellModel:GetDescendants()) do
                    if part:IsA("BasePart") and part ~= occupantRoot then
                        originalParts[#originalParts + 1] = {part = part, cf = part.CFrame}
                    end
                end
                local tipCameraFrom = CFrame.lookAt(
                    root.Position + sideDirection * 2.5 + Vector3.new(0, 2.7, 5.2),
                    shellCenter + Vector3.new(0, 4.0, 0)
                )
                local tipCameraTo = CFrame.lookAt(
                    shellCenter + sideDirection * 7.0 + Vector3.new(0, 3.0, 5.5),
                    shellCenter + sideDirection * 3.0 + Vector3.new(0, 2.5, 0)
                )
                frames(10, function(frame, alpha)
                    local angle = math.rad(90) * alpha
                    local transform = tipPivot * CFrame.Angles(0, 0, -angle) * tipPivot:Inverse()
                    shellModel:PivotTo(transform * shellStart)
                    local retreat = char:GetPivot()
                    char:PivotTo(retreat + sideDirection * (0.055 * frame))
                    local p = tipCameraFrom.Position:Lerp(tipCameraTo.Position, alpha)
                    local look = tipCameraFrom.LookVector:Lerp(tipCameraTo.LookVector, alpha).Unit
                    deleteCamera.CFrame = CFrame.lookAt(p, p + look)
                    deleteCamera.FieldOfView = 58
                end)
                shellModel:PivotTo(fallenCF)
                task.wait(0.18)
                dustBurst(shellCenter + sideDirection * 3.0 + Vector3.new(0, 0.3, 0), 24)

                -- Start fire and smoke on the fallen machine.
                local fireSources = {
                    shellModel:FindFirstChild("Back"),
                    shellModel:FindFirstChild("LeftRail"),
                    shellModel:FindFirstChild("RightRail"),
                    shellModel:FindFirstChild("Top"),
                    shellModel:FindFirstChild("Glass")
                }
                for _, source in ipairs(fireSources) do
                    if source and source:IsA("BasePart") then
                        local fire = Instance.new("Fire")
                        fire.Name = "SXB_WreckFire"
                        fire.Color = Color3.fromRGB(255, 145, 55)
                        fire.SecondaryColor = Color3.fromRGB(255, 220, 115)
                        fire.Heat = 7
                        fire.Size = 4
                        fire.Parent = source
                        local smoke = Instance.new("Smoke")
                        smoke.Name = "SXB_WreckSmoke"
                        smoke.Color = Color3.fromRGB(75, 78, 85)
                        smoke.Opacity = 0.32
                        smoke.RiseVelocity = 5
                        smoke.Size = 5
                        smoke.Parent = source
                    end
                end

                -- The player recoils from the falling wreck.
                local flinch = {
                    RightShoulder = {r = Vector3.new(-30, 0, 64)},
                    LeftShoulder = {r = Vector3.new(-30, 0, -64)},
                    RightElbow = {r = Vector3.new(0, 0, -45)},
                    LeftElbow = {r = Vector3.new(0, 0, 45)},
                    Waist = {r = Vector3.new(-20, 0, 0)},
                    Neck = {r = Vector3.new(-18, 0, 0)}
                }
                frames(4, function(frame, alpha)
                    local pose = {}
                    for key, goal in pairs(flinch) do pose[key] = {r = goal.r * alpha} end
                    setPose(pose)
                    char:PivotTo(char:GetPivot() + sideDirection * (0.08 * alpha))
                    local p = root.Position + Vector3.new(0, 0.15 * alpha, 0)
                    deleteCamera.CFrame = CFrame.lookAt(
                        p + root.CFrame.LookVector * 4.0 + Vector3.new(0, 1.7, 0),
                        root.Position + Vector3.new(0, 1.4, 0)
                    )
                end)
                task.wait(0.18)

                -- Leap away. The explosion is triggered after nine 18fps
                -- frames (half a second) have elapsed from the leap's start.
                local leapStart = char:GetPivot()
                local leapRotation = leapStart.Rotation
                local away = sideDirection
                local function leapFrames(firstFrame, count)
                    frames(count, function(frame, alpha)
                        local total = (firstFrame + frame - 1) / 18
                        local x = 4.8 * total
                        local y = math.sin(math.pi * total) * 2.3
                        char:PivotTo(CFrame.new(leapStart.Position + away * x + Vector3.new(0, y, 0)) * leapRotation)
                        local focus = root.Position + Vector3.new(0, 1.4, 0)
                        local camPos = root.Position + root.CFrame.LookVector * 4.2 + Vector3.new(0, 2.0, 0)
                        deleteCamera.CFrame = CFrame.lookAt(camPos, focus)
                        deleteCamera.FieldOfView = 58
                    end)
                end
                leapFrames(1, 9)

                -- A zero-pressure Explosion supplies the visual blast without
                -- applying blast force or breaking character joints.
                local blast = Instance.new("Explosion")
                blast.Position = shellCenter + sideDirection * 3.0 + Vector3.new(0, 2.0, 0)
                blast.BlastRadius = 9
                blast.BlastPressure = 0
                blast.DestroyJointRadiusPercent = 0
                blast.Parent = Workspace

                local blackoutGui = Instance.new("ScreenGui")
                blackoutGui.Name = "SXB_DeleteBlackout"
                blackoutGui.IgnoreGuiInset = true
                blackoutGui.DisplayOrder = 100000
                blackoutGui.ResetOnSpawn = false
                blackoutGui.Parent = playerGui
                local blackout = Instance.new("Frame")
                blackout.Name = "Black"
                blackout.Size = UDim2.fromScale(1, 1)
                blackout.BackgroundColor3 = Color3.new(0, 0, 0)
                blackout.BackgroundTransparency = 1
                blackout.BorderSizePixel = 0
                blackout.Parent = blackoutGui
                frames(4, function(frame, alpha)
                    blackout.BackgroundTransparency = 1 - alpha
                end)

                -- Finish the leap behind the black screen.
                leapFrames(10, 9)
                task.wait(0.4)
                local wreckCamera = CFrame.lookAt(
                    shellCenter + sideDirection * 9 + Vector3.new(0, 4.0, 7.0),
                    shellCenter + sideDirection * 3.0 + Vector3.new(0, 1.0, 0)
                )
                deleteCamera.CFrame = wreckCamera
                deleteCamera.FieldOfView = 58
                char:PivotTo(char:GetPivot() + sideDirection * 0.8)
                task.wait(0.22)
                frames(5, function(frame, alpha)
                    blackout.BackgroundTransparency = alpha
                end)
                blackoutGui:Destroy()

                -- The player returns to the burning wreck and crouches beside it.
                local approachStart = char:GetPivot()
                local approachEnd = CFrame.lookAt(
                    shellCenter + sideDirection * 5.2 + Vector3.new(0, 0.1, 0),
                    shellCenter + sideDirection * 2.0 + Vector3.new(0, 1.0, 0)
                )
                frames(7, function(frame, alpha)
                    local smooth = alpha * alpha * (3 - 2 * alpha)
                    local pos = approachStart.Position:Lerp(approachEnd.Position, smooth)
                    local rot = approachStart.Rotation:Lerp(approachEnd.Rotation, smooth)
                    char:PivotTo(CFrame.new(pos) * rot)
                    local camPos = pos + sideDirection * 2.8 + Vector3.new(0, 2.0, 4.0)
                    deleteCamera.CFrame = CFrame.lookAt(camPos, shellCenter + sideDirection * 2.5 + Vector3.new(0, 1.2, 0))
                end)

                local crouch = {
                    RightShoulder = {r = Vector3.new(28, 0, -48)},
                    LeftShoulder = {r = Vector3.new(22, 0, 42)},
                    RightElbow = {r = Vector3.new(0, 0, -65)},
                    LeftElbow = {r = Vector3.new(0, 0, 55)},
                    RightHip = {r = Vector3.new(-52, 0, 0)},
                    LeftHip = {r = Vector3.new(-52, 0, 0)},
                    RightKnee = {r = Vector3.new(78, 0, 0)},
                    LeftKnee = {r = Vector3.new(78, 0, 0)},
                    Waist = {r = Vector3.new(22, 0, 0)},
                    Neck = {r = Vector3.new(-8, 0, 0)}
                }
                setPose(crouch)

                -- Reach into the flames, pull the stored body through the fire,
                -- then let the visual body fade away.
                if occupant and occupant.Parent and occupantRoot then
                    for _, part in ipairs(occupant:GetDescendants()) do
                        if part:IsA("BasePart") then
                            part.Anchored = true
                            part.CanCollide = false
                            part.CanTouch = false
                            part.CanQuery = false
                        end
                    end
                    local armJoint, armBase
                    for _, joint in ipairs(occupant:GetDescendants()) do
                        if joint:IsA("Motor6D") and
                            (joint.Name == "RightShoulder" or joint.Name == "Right Shoulder") then
                            armJoint, armBase = joint, joint.C0
                            break
                        end
                    end
                    local reachPose = {
                        RightShoulder = {r = Vector3.new(48, 0, -78)},
                        RightElbow = {r = Vector3.new(0, 0, -82)},
                        RightWrist = {r = Vector3.new(0, 0, -14)},
                        LeftShoulder = {r = Vector3.new(18, 0, 32)},
                        LeftElbow = {r = Vector3.new(0, 0, 35)}
                    }
                    frames(5, function(frame, alpha)
                        local pose = {}
                        for key, goal in pairs(reachPose) do pose[key] = {r = goal.r * alpha} end
                        setPose(pose)
                        local camPos = root.Position + sideDirection * 2.5 + Vector3.new(0, 2.2, 4.0)
                        deleteCamera.CFrame = CFrame.lookAt(camPos, occupantRoot.Position + Vector3.new(0, 1.0, 0))
                    end)

                    local pullFrom = occupant:GetPivot()
                    local pullEnd = CFrame.lookAt(
                        pullFrom.Position + sideDirection * 4.8 + Vector3.new(0, 0.25, 0),
                        pullFrom.Position + sideDirection * 6.0 + Vector3.new(0, 0.25, 0)
                    )
                    local uprightRotation = pullEnd.Rotation
                    frames(12, function(frame, alpha)
                        local smooth = alpha * alpha * (3 - 2 * alpha)
                        local pos = pullFrom.Position:Lerp(pullEnd.Position, smooth)
                        local rot = pullFrom.Rotation:Lerp(uprightRotation, smooth)
                        occupant:PivotTo(CFrame.new(pos) * rot)
                        if armJoint and armJoint.Parent then
                            armJoint.C0 = armBase * CFrame.Angles(
                                math.rad(-52 - 18 * alpha), 0, math.rad(-36 + 20 * alpha))
                        end
                        local camPos = root.Position + sideDirection * 2.8 + Vector3.new(0, 2.0, 3.4)
                        deleteCamera.CFrame = CFrame.lookAt(camPos, occupantRoot.Position + Vector3.new(0, 1.0, 0))
                        deleteCamera.FieldOfView = 58
                    end)
                    occupant:PivotTo(pullEnd)
                    if armJoint and armJoint.Parent then armJoint.C0 = armBase end
                    task.wait(FRAME * 3)
                    animateDissolve(occupant, occupantRoot.Position)
                    occupant:Destroy()
                end

                -- Let the burning wreck remain visible briefly, then clear it.
                closeShot(
                    shellCenter + sideDirection * 8.0 + Vector3.new(0, 3.2, 5.5),
                    shellCenter + sideDirection * 3.0 + Vector3.new(0, 1.0, 0),
                    58
                )
                task.wait(0.65)
                shellModel:Destroy()
                if blackoutGui and blackoutGui.Parent then blackoutGui:Destroy() end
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
                deleteCamera.FieldOfView = savedCameraFOV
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
