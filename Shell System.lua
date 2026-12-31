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
local previewWorlds = {}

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

                -- Kill any open viewport previews before the real shell animation.
                -- Those previews are intentional model clones inside a ViewportFrame;
                -- leaving the wheel alive makes them look like a second machine.
                -- Explicitly destroy every viewport's WorldModel and its machine
                -- preview before starting the in-place wreck animation.
                for _, previewWorld in ipairs(previewWorlds) do
                    if previewWorld and previewWorld.Parent then
                        previewWorld:Destroy()
                    end
                end
                table.clear(previewWorlds)
                if wheelGui then wheelGui:Destroy() end
                wheelGui = nil
                wheelFrame = nil
                table.clear(wheelItems)
                -- The real shell is the only model allowed to remain in the world.
                local shellModel = nearest.model
                for _, child in ipairs(shellFolder:GetChildren()) do
                    if child ~= shellModel and child.Name == shellModel.Name .. "_Preview" then
                        child:Destroy()
                    end
                end

                -- Animate the existing shell instance in place. Do not Clone() it.
                shellModel.Archivable = false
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

                -- REBUILT DELETE CINEMATIC: each track row controls a distinct camera
                -- composition and character pose. Direct 18fps frame stepping; no tweens.
                local sideDirection = shellStart.RightVector
                local forwardDirection = shellStart.LookVector
                local startPivot = char:GetPivot()
                local sideSpot = shellCenter + sideDirection * 7.2
                local stagingPosition = Vector3.new(sideSpot.X, root.Position.Y, sideSpot.Z)
                local stagingCF = CFrame.lookAt(stagingPosition, shellCenter + Vector3.new(0,2.6,0))
                local approachCameraStart = startPivot.Position + Vector3.new(0,3.2,8)
                local approachTarget = shellCenter + Vector3.new(0,2.4,0)
                -- The player walks into position instead of appearing beside the pod.
                for step=1,20 do
                    local alpha=step/20
                    local eased=alpha*alpha*(3-2*alpha)
                    local position=startPivot.Position:Lerp(stagingPosition,eased)
                    local facing=CFrame.lookAt(position, shellCenter+Vector3.new(0,2.4,0)).Rotation
                    char:PivotTo(CFrame.new(position)*facing)
                    local cameraPosition=position+Vector3.new(0,3.0,7.0)
                    deleteCamera.CFrame=CFrame.lookAt(cameraPosition,approachTarget)
                    deleteCamera.FieldOfView=58-(alpha*5)
                    task.wait(FRAME)
                end
                char:PivotTo(stagingCF)
                root.AssemblyLinearVelocity=Vector3.zero
                root.AssemblyAngularVelocity=Vector3.zero
                local strikeForward=stagingCF.LookVector
                local function frameTrack(track, apply)
                    for frameIndex, frameData in ipairs(track) do
                        apply(frameData, frameIndex)
                        task.wait(FRAME)
                    end
                end
                local function aimCamera(offset, targetOffset, fov)
                    local position = shellCenter + sideDirection * offset.X
                        + forwardDirection * offset.Z + Vector3.new(0, offset.Y, 0)
                    local target = shellCenter + sideDirection * targetOffset.X
                        + forwardDirection * targetOffset.Z + Vector3.new(0, targetOffset.Y, 0)
                    deleteCamera.CFrame = CFrame.lookAt(position, target)
                    deleteCamera.FieldOfView = fov
                end
                local function setDeletePose(rs, re, waist, neck, ls, le)
                    setPose({
                        RightShoulder={r=Vector3.new(rs,0,0)},
                        RightElbow={r=Vector3.new(0,0,re)},
                        Waist={r=Vector3.new(0,waist,0)},
                        Neck={r=Vector3.new(0,neck,0)},
                        LeftShoulder={r=Vector3.new(ls or 0,0,0)},
                        LeftElbow={r=Vector3.new(0,0,le or 0)}
                    })
                end

                -- SHOT 1 — FACE REVEAL. Camera begins tight, then pulls just
                -- enough to show the player's expression and the chamber behind.
                local faceTarget = root.Position + Vector3.new(0,1.45,0)
                local faceBase = root.Position + root.CFrame.LookVector*3.7 + Vector3.new(0,1.55,0)
                local faceTrack = {
                    {0,0,0,0,48},{0,0,0,0,48},{0.04,0,0,0,47},
                    {0.08,0,0,0,47},{0.12,0,0,0,46},{0.18,0,0,0,46},
                    {0.24,0,0,0,47},{0.3,0,0,0,48},{0.36,0,0,0,49},
                    {0.42,0,0,0,50},{0.48,0,0,0,50},{0.52,0,0,0,50},
                    {0.55,0,0,0,50},{0.58,0,0,0,50}
                }
                frameTrack(faceTrack,function(f)
                    local offset = Vector3.new(f[1],f[2],f[3])
                    deleteCamera.CFrame=CFrame.lookAt(faceBase+offset,faceTarget)
                    deleteCamera.FieldOfView=f[5]
                end)
                task.wait(0.12)

                -- SHOT 2 — THE SMASH. A low three-quarter angle follows the
                -- wind-up, the forward strike, and the recoil from the impact.
                local impactTarget=shellCenter+Vector3.new(0,2.7,0)
                local punchTrack={
                    {-52,-88,-16,10,22,-28, 7.8,3.4,6.8, 0,2.8,0,52},
                    {-52,-88,-16,10,22,-28, 7.8,3.4,6.8, 0,2.8,0,52},
                    {-46,-82,-14,9,20,-26, 7.6,3.3,6.7, 0,2.8,0,52},
                    {-36,-70,-11,7,17,-23, 7.4,3.2,6.5, 0,2.8,0,51},
                    {-22,-56,-7,5,13,-19, 7.1,3.0,6.2, 0,2.8,0,50},
                    {-4,-38,-2,2,8,-14, 6.8,2.9,5.9, 0,2.8,0,49},
                    {18,-22,4,0,2,-10, 6.5,2.8,5.6, 0,2.8,0,48},
                    {44,-12,11,-3,-5,-7, 6.1,2.7,5.2, 0,2.8,0,47},
                    {70,-6,17,-5,-10,-5, 5.6,2.6,4.8, 0,2.8,0,46},
                    {92,-2,22,-7,-15,-3, 4.9,2.5,4.3, 0,2.8,0,44},
                    {98,-1,24,-8,-17,-2, 4.3,2.4,3.9, 0,2.8,0,43},
                    {78,-8,19,-5,-13,-7, 4.8,2.6,4.2, 0,2.8,0,45},
                    {48,-20,12,-2,-8,-12, 5.6,2.9,4.8, 0,2.8,0,48},
                    {24,-34,6,1,-2,-17, 6.4,3.2,5.5, 0,2.8,0,51}
                }
                local punchBody={0,0,0.02,0.05,0.1,0.18,0.3,0.44,0.58,0.72,0.82,0.66,0.38,0.12}
                local punchStartPivot=char:GetPivot()
                frameTrack(punchTrack,function(p,i)
                    setDeletePose(p[1],p[2],p[3],p[4],p[5],p[6])
                    -- Every punch pose is measured from one fixed origin; offsets must not accumulate.
                    char:PivotTo(CFrame.new(punchStartPivot.Position+strikeForward*punchBody[i])*punchStartPivot.Rotation)
                    local cameraShake = (i>=9 and i<=11) and Vector3.new((i%2==0) and 0.12 or -0.12,0.06,0) or Vector3.zero
                    aimCamera(Vector3.new(p[7],p[8],p[9])+cameraShake,Vector3.new(p[10],p[11],p[12]),p[13])
                end)
                dustBurst(shellCenter+Vector3.new(0,1.2,0),22)
                task.wait(0.12)

                -- SHOT 3 — MACHINE TOPPLES. The camera starts wide enough to
                -- read the whole pod, drops to floor level as it tips, then
                -- pulls out as it lands on its side.
                local tipPivot=shellStart*CFrame.new(3,-0.25,0)
                local fallenCF=tipPivot*CFrame.Angles(0,0,-math.rad(90))*tipPivot:Inverse()*shellStart
                local fallTrack={
                    {3,0.04, 10.5,4.8,8.2, 0,2.4,0,58},
                    {6,0.08, 10.5,4.8,8.2, 0,2.4,0,58},
                    {10,0.14, 10.2,4.6,8.0, 0,2.4,0,58},
                    {15,0.21, 9.9,4.4,7.8, 0,2.4,0,57},
                    {21,0.29, 9.6,4.2,7.6, 0,2.4,0,57},
                    {28,0.39, 9.3,3.9,7.4, 0,2.4,0,56},
                    {35,0.5, 9.0,3.6,7.2, 0,2.4,0,55},
                    {42,0.62, 8.6,3.3,6.9, 0,2.4,0,54},
                    {49,0.75, 6.4,1.35,4.1, 0,2.2,0,48},
                    {56,0.88, 6.1,1.2,3.9, 0,2.2,0,46},
                    {63,1.02, 6.0,1.15,3.8, 0,2.2,0,45},
                    {70,1.16, 6.4,1.35,4.1, 0,2.2,0,47},
                    {76,1.29, 9.5,3.8,7.4, 0,2.3,0,54},
                    {81,1.4, 9.8,4.0,7.6, 0,2.3,0,56},
                    {85,1.48, 10.0,4.1,7.8, 0,2.3,0,57},
                    {88,1.53, 10.2,4.2,8.0, 0,2.3,0,58},
                    {90,1.56, 10.3,4.2,8.1, 0,2.3,0,58},
                    {90,1.56, 10.3,4.2,8.1, 0,2.3,0,58},
                    {90,1.56, 10.3,4.2,8.1, 0,2.3,0,58},
                    {90,1.56, 10.3,4.2,8.1, 0,2.3,0,58}
                }
                local fallPlayerStartPivot=char:GetPivot()
                frameTrack(fallTrack,function(f,i)
                    local transform=tipPivot*CFrame.Angles(0,0,-math.rad(f[1]))*tipPivot:Inverse()
                    shellModel:PivotTo(transform*shellStart)
                    -- The stumble track is an absolute offset from its start, not a per-frame delta.
                    char:PivotTo(CFrame.new(fallPlayerStartPivot.Position+sideDirection*f[2])*fallPlayerStartPivot.Rotation)
                    -- Camera arcs around the falling pod instead of staying on a rail.
                    local orbit = math.sin(i/20*math.pi)*0.85
                    local cameraOffset=Vector3.new(f[3]+orbit,f[4],f[5]-orbit*0.45)
                    aimCamera(cameraOffset,Vector3.new(f[6],f[7],f[8]),f[9])
                end)
                shellModel:PivotTo(fallenCF)
                dustBurst(shellCenter+sideDirection*3+Vector3.new(0,0.3,0),28)
                task.wait(0.16)

                -- SHOT 4 — FIRE CATCHES. Flame and smoke are added only after
                -- the machine has settled; a slow low-angle insert establishes it.
                local fireSources={shellModel:FindFirstChild("Back"),shellModel:FindFirstChild("LeftRail"),shellModel:FindFirstChild("RightRail"),shellModel:FindFirstChild("Top"),shellModel:FindFirstChild("Glass")}
                for _,source in ipairs(fireSources) do
                    if source and source:IsA("BasePart") then
                        local fire=Instance.new("Fire")
                        fire.Name="SXB_WreckFire"
                        fire.Color=Color3.fromRGB(255,145,55)
                        fire.SecondaryColor=Color3.fromRGB(255,220,115)
                        fire.Heat=7
                        fire.Size=4
                        fire.Parent=source
                        local smoke=Instance.new("Smoke")
                        smoke.Name="SXB_WreckSmoke"
                        smoke.Color=Color3.fromRGB(75,78,85)
                        smoke.Opacity=0.32
                        smoke.RiseVelocity=5
                        smoke.Size=5
                        smoke.Parent=source
                    end
                end
                local fireTrack={
                    {5.8,1.4,3.8, 0,1.6,0,44},{5.8,1.4,3.8, 0,1.6,0,44},
                    {5.9,1.45,3.9, 0,1.6,0,44},{6.0,1.5,4.0, 0,1.6,0,45},
                    {6.1,1.55,4.1, 0,1.6,0,46},{6.2,1.6,4.2, 0,1.6,0,47},
                    {6.3,1.7,4.3, 0,1.6,0,48},{6.4,1.8,4.4, 0,1.6,0,49},
                    {6.5,1.9,4.5, 0,1.6,0,50},{6.6,2.0,4.6, 0,1.6,0,51}
                }
                frameTrack(fireTrack,function(f)
                    aimCamera(Vector3.new(f[1],f[2],f[3]),Vector3.new(f[4],f[5],f[6]),f[7])
                end)

                -- SHOT 5 — THE FLINCH. The player recoils, throws both arms
                -- up, stumbles back, then catches balance while glancing at fire.
                local flinchTrack={
                    {0.06,14,20,-18, 6.8,2.8,5.6, 0,1.8,0,52},
                    {0.14,25,34,-30, 6.7,2.9,5.5, 0,1.8,0,52},
                    {0.24,36,48,-42, 6.5,3.0,5.3, 0,1.8,0,51},
                    {0.34,42,54,-48, 6.2,3.0,5.1, 0,1.8,0,50},
                    {0.44,38,49,-44, 6.0,2.9,4.9, 0,1.8,0,50},
                    {0.54,30,40,-36, 5.8,2.8,4.7, 0,1.8,0,51},
                    {0.64,20,29,-26, 5.7,2.7,4.6, 0,1.8,0,52},
                    {0.72,10,17,-15, 5.7,2.7,4.6, 0,1.8,0,53},
                    {0.78,2,7,-6, 5.8,2.8,4.7, 0,1.8,0,54},
                    {0.8,-4,1,0, 5.9,2.9,4.8, 0,1.8,0,54},
                    {0.8,-4,1,0, 6.0,3.0,4.9, 0,1.8,0,54},
                    {0.8,-4,1,0, 6.1,3.1,5.0, 0,1.8,0,54}
                }
                local flinchStartPivot=char:GetPivot()
                frameTrack(flinchTrack,function(p)
                    -- Keep the recoil centered on its start so each frame doesn't add another full offset.
                    char:PivotTo(CFrame.new(flinchStartPivot.Position+sideDirection*p[1])*flinchStartPivot.Rotation)
                    setPose({
                        RightShoulder={r=Vector3.new(p[2],0,64)},
                        LeftShoulder={r=Vector3.new(p[2],0,-64)},
                        RightElbow={r=Vector3.new(0,0,p[3])},
                        LeftElbow={r=Vector3.new(0,0,-p[3])},
                        Waist={r=Vector3.new(p[4],0,0)},
                        Neck={r=Vector3.new(p[4]*0.7,0,0)}
                    })
                    aimCamera(Vector3.new(p[5],p[6],p[7]),Vector3.new(p[8],p[9],p[10]),p[11])
                end)
                task.wait(0.12)

                -- SHOT 6 — LEAP AND BLAST. A low tracking shot follows the
                -- crouch and jump; at frame 9 (half a second) the wreck erupts,
                -- then the camera snaps wide to hold the blast in the composition.
                local leapStart=char:GetPivot()
                local leapRotation=leapStart.Rotation
                local leapTrack={
                    {0.12,0.08,4.6,2.8,5.8,0,2.0,0,58},
                    {0.26,0.2,4.6,2.8,5.8,0,2.0,0,58},
                    {0.48,0.42,4.7,2.9,5.9,0,2.0,0,57},
                    {0.76,0.72,4.7,3.0,6.0,0,2.0,0,56},
                    {1.08,1.04,4.8,3.0,6.1,0,2.0,0,55},
                    {1.44,1.38,4.9,3.1,6.2,0,2.0,0,54},
                    {1.82,1.7,5.0,3.2,6.3,0,2.0,0,54},
                    {2.2,1.96,5.1,3.3,6.4,0,2.0,0,54},
                    {2.58,2.12,5.2,3.4,6.5,0,2.0,0,54},
                    {2.96,2.14,8.8,4.8,10.5,0,2.0,0,62},
                    {3.34,2.04,8.9,4.9,10.6,0,2.0,0,62},
                    {3.7,1.84,9.0,5.0,10.7,0,2.0,0,62},
                    {4.02,1.56,9.1,5.0,10.8,0,2.0,0,62},
                    {4.3,1.22,9.2,5.1,10.9,0,2.0,0,62},
                    {4.54,0.86,9.3,5.2,11.0,0,2.0,0,62},
                    {4.74,0.52,9.4,5.3,11.1,0,2.0,0,62},
                    {4.9,0.24,9.5,5.4,11.2,0,2.0,0,62},
                    {5.02,0.06,9.6,5.5,11.3,0,2.0,0,62}
                }
                frameTrack(leapTrack,function(p,i)
                    char:PivotTo(CFrame.new(leapStart.Position+sideDirection*p[1]+Vector3.new(0,p[2],0))*leapRotation)
                    local orbit = i<=9 and (i*0.12) or (1.08-(i-9)*0.035)
                    aimCamera(Vector3.new(p[3]+orbit,p[4]+(i<=9 and 0.15 or 0),p[5]-orbit*0.35),Vector3.new(p[6],p[7],p[8]),p[9])
                    if i==9 then
                        local blast=Instance.new("Explosion")
                        blast.Position=shellCenter+sideDirection*3+Vector3.new(0,2,0)
                        blast.BlastRadius=9
                        blast.BlastPressure=0
                        blast.DestroyJointRadiusPercent=0
                        blast.Parent=Workspace
                        dustBurst(blast.Position,32)
                    end
                end)

                -- SHOT 7 — HARD CUT TO BLACK, hold, then reveal the wreck.
                local blackoutGui=Instance.new("ScreenGui")
                blackoutGui.Name="SXB_DeleteBlackout"
                blackoutGui.IgnoreGuiInset=true
                blackoutGui.DisplayOrder=100000
                blackoutGui.ResetOnSpawn=false
                blackoutGui.Parent=playerGui
                local blackout=Instance.new("Frame")
                blackout.Name="Black"
                blackout.Size=UDim2.fromScale(1,1)
                blackout.BackgroundColor3=Color3.new(0,0,0)
                blackout.BackgroundTransparency=1
                blackout.BorderSizePixel=0
                blackout.Parent=blackoutGui
                frameTrack({0.72,0.38,0.08,0,0,0,0,0,0,0,0,0},function(value)
                    blackout.BackgroundTransparency=value
                end)
                task.wait(0.32)
                local wreckCameraPos=shellCenter+sideDirection*9+Vector3.new(0,4,7)
                local wreckTarget=shellCenter+sideDirection*3+Vector3.new(0,1,0)
                closeShot(wreckCameraPos,wreckTarget,58)
                char:PivotTo(char:GetPivot()+sideDirection*0.35)
                frameTrack({0.08,0.2,0.36,0.54,0.72,0.88,1},function(value)
                    blackout.BackgroundTransparency=value
                end)
                blackoutGui:Destroy()

                -- SHOT 8 — RETURN THROUGH THE SMOKE. Wide follow shot moves
                -- behind the player, then settles into an over-shoulder rescue.
                local approachStart=char:GetPivot()
                local approachTrack={
                    {-0.16,9.8,3.4,6.8,0,1.3,0,56},
                    {-0.34,9.6,3.3,6.6,0,1.3,0,56},
                    {-0.55,9.3,3.2,6.4,0,1.3,0,55},
                    {-0.78,9.0,3.0,6.2,0,1.3,0,54},
                    {-1.02,8.7,2.8,6.0,0,1.3,0,53},
                    {-1.25,8.4,2.6,5.8,0,1.3,0,52},
                    {-1.46,8.1,2.5,5.6,0,1.3,0,52},
                    {-1.64,7.8,2.4,5.4,0,1.3,0,52},
                    {-1.78,7.5,2.3,5.2,0,1.3,0,52},
                    {-1.88,7.2,2.2,5.0,0,1.3,0,52},
                    {-1.94,7.0,2.1,4.8,0,1.3,0,52},
                    {-1.96,6.8,2.0,4.6,0,1.3,0,52}
                }
                frameTrack(approachTrack,function(p)
                    char:PivotTo(approachStart+sideDirection*p[1])
                    aimCamera(Vector3.new(p[2],p[3],p[4]),Vector3.new(p[5],p[6],p[7]),p[8])
                end)
                task.wait(0.12)

                -- The player drops into a low crouch before reaching into the pod.
                local crouchTrack={
                    {28,-48,-65,22, -7,6.8,2.0,4.6},
                    {34,-54,-70,25, -8,6.7,1.9,4.5},
                    {40,-60,-74,28, -9,6.6,1.8,4.4},
                    {46,-64,-78,30, -10,6.5,1.8,4.3},
                    {50,-68,-82,32, -10,6.4,1.8,4.2},
                    {50,-68,-82,32, -10,6.4,1.8,4.2}
                }
                frameTrack(crouchTrack,function(p)
                    setPose({
                        RightShoulder={r=Vector3.new(p[1],0,p[2])},
                        LeftShoulder={r=Vector3.new(22,0,42)},
                        RightElbow={r=Vector3.new(0,0,p[3])},
                        LeftElbow={r=Vector3.new(0,0,55)},
                        RightHip={r=Vector3.new(-52,0,0)},
                        LeftHip={r=Vector3.new(-52,0,0)},
                        RightKnee={r=Vector3.new(78,0,0)},
                        LeftKnee={r=Vector3.new(78,0,0)},
                        Waist={r=Vector3.new(p[4],0,0)},
                        Neck={r=Vector3.new(-8,0,0)}
                    })
                    aimCamera(Vector3.new(p[6],p[7],p[8]),Vector3.new(0,1.4,0),54)
                end)

                -- SHOT 9 — PULL THE PARKED BODY OUT THROUGH THE FIRE.
                if occupant and occupant.Parent and occupantRoot then
                    for _,part in ipairs(occupant:GetDescendants()) do
                        if part:IsA("BasePart") then
                            part.Anchored=true
                            part.CanCollide=false
                            part.CanTouch=false
                            part.CanQuery=false
                        end
                    end
                    local armJoint,armBase
                    for _,joint in ipairs(occupant:GetDescendants()) do
                        if joint:IsA("Motor6D") and (joint.Name=="RightShoulder" or joint.Name=="Right Shoulder") then
                            armJoint,armBase=joint,joint.C0
                            break
                        end
                    end
                    local reachTarget=occupantRoot.Position+Vector3.new(0,1,0)
                    local reachTrack={
                        {16,-16, 6.1,2.4,4.2},
                        {22,-24, 5.9,2.3,4.0},
                        {28,-32, 5.7,2.2,3.8},
                        {34,-40, 5.5,2.1,3.6},
                        {40,-48, 5.3,2.0,3.4},
                        {46,-56, 5.1,1.9,3.2},
                        {52,-64, 4.9,1.8,3.0},
                        {58,-72, 4.7,1.7,2.8},
                        {62,-78, 4.5,1.6,2.6},
                        {60,-82, 4.4,1.6,2.5},
                        {56,-84, 4.3,1.6,2.4},
                        {52,-84, 4.2,1.6,2.3}
                    }
                    frameTrack(reachTrack,function(p)
                        setPose({
                            RightShoulder={r=Vector3.new(p[1],0,-78)},
                            RightElbow={r=Vector3.new(0,0,p[2])},
                            LeftShoulder={r=Vector3.new(18,0,32)},
                            LeftElbow={r=Vector3.new(0,0,35)}
                        })
                        local camPos=root.Position+sideDirection*p[3]+Vector3.new(0,p[4],p[5])
                        deleteCamera.CFrame=CFrame.lookAt(camPos,reachTarget)
                        deleteCamera.FieldOfView=50
                    end)

                    local pullStart=occupant:GetPivot()
                    local pullRotation=pullStart.Rotation
                    local pullTrack={
                        {0.16,0.00,-28},{0.34,0.00,-32},{0.56,0.01,-36},
                        {0.82,0.02,-40},{1.12,0.03,-44},{1.44,0.04,-48},
                        {1.78,0.05,-52},{2.12,0.07,-56},{2.46,0.09,-60},
                        {2.78,0.11,-64},{3.08,0.13,-68},{3.36,0.15,-72},
                        {3.62,0.17,-76},{3.84,0.19,-80},{4.02,0.21,-84},
                        {4.16,0.22,-86},{4.28,0.22,-88},{4.38,0.22,-90}
                    }
                    frameTrack(pullTrack,function(p)
                        occupant:PivotTo(CFrame.new(pullStart.Position+sideDirection*p[1]+Vector3.new(0,p[2],0))*pullRotation)
                        if armJoint and armJoint.Parent then
                            armJoint.C0=armBase*CFrame.Angles(math.rad(p[3]),0,math.rad(-34))
                        end
                        deleteCamera.CFrame=CFrame.lookAt(root.Position+sideDirection*4.4+Vector3.new(0,2.1,3.2),occupantRoot.Position+Vector3.new(0,1,0))
                        deleteCamera.FieldOfView=48
                    end)
                    if armJoint and armJoint.Parent then armJoint.C0=armBase end
                    task.wait(0.36)
                    animateDissolve(occupant,occupantRoot.Position)
                    occupant:Destroy()
                end
                clearPose()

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
    -- Destroy preview WorldModels explicitly before the wheel UI goes away.
    -- This prevents ViewportFrame machine copies surviving a delete cinematic.
    for _, world in ipairs(previewWorlds) do
        if world and world.Parent then world:Destroy() end
    end
    table.clear(previewWorlds)
    if wheelGui then wheelGui:Destroy() end
    wheelGui, wheelFrame = nil, nil
    table.clear(wheelItems)
end

local function makePreview(viewport, record)
    local world = Instance.new("WorldModel")
    table.insert(previewWorlds, world)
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
