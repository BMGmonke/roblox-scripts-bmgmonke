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
local pendingConsciousness = nil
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
                local oldWalkSpeed = humanoid and humanoid.WalkSpeed
                local oldJumpPower = humanoid and humanoid.JumpPower
                local oldJumpHeight = humanoid and humanoid.JumpHeight
                if humanoid then
                    humanoid.AutoRotate = false
                    humanoid.WalkSpeed = 0
                    humanoid.JumpPower = 0
                    humanoid.JumpHeight = 0
                end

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
                local cameraFocus = shellCenter
                local occupant = nearest.occupant
                local occupantRoot = occupant and getRoot(occupant)

                -- Hand-authored frame stepping: 18 updates per second.
                -- No TweenService tracks; each transform is assigned at the authored frame rate.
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
                    local dissolveRows={
                        0.035,0.075,0.12,0.17,0.23,0.29,0.36,
                        0.43,0.50,0.57,0.64,0.70,0.76,0.82,
                        0.87,0.91,0.95,0.975,0.99,0.998,1.00
                    }
                    for _,alpha in ipairs(dissolveRows) do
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
                        task.wait(FRAME)
                    end
                    for _, item in ipairs(motes) do if item.part.Parent then item.part:Destroy() end end
                end

                local recoveryPivot=char:GetPivot()
                local blackoutGui=nil
                local cinematicOk,cinematicError=pcall(function()
                -- DELETE CINEMATIC V4: full frame-authored choreography with geometric floor-contact solving.
                -- The shell is never cloned; its occupant follows the same rigid transform until pulled free.
                local sideDirection = shellStart.RightVector
                local forwardDirection = shellStart.LookVector
                local startPivot = recoveryPivot
                local startPosition = startPivot.Position
                local stagingPosition = shellCenter + sideDirection * 5.3
                stagingPosition = Vector3.new(stagingPosition.X, startPosition.Y, stagingPosition.Z)
                local stagingRotation = CFrame.lookAt(stagingPosition, shellCenter + Vector3.new(0,2.4,0)).Rotation
                local stagingPivot = CFrame.new(stagingPosition) * stagingRotation
                local function cameraAt(side, height, depth, targetSide, targetHeight, targetDepth, fov)
                    local pos = cameraFocus + sideDirection*side + Vector3.new(0,height,0) + forwardDirection*depth
                    local target = cameraFocus + sideDirection*targetSide + Vector3.new(0,targetHeight,0) + forwardDirection*targetDepth
                    deleteCamera.CFrame = CFrame.lookAt(pos,target)
                    deleteCamera.FieldOfView = fov
                end
                local function playRows(rows, callback)
                    for i,row in ipairs(rows) do
                        callback(row,i)
                        task.wait(FRAME)
                    end
                end
                local function posePunch(rs,re,waist,neck,ls,le)
                    setPose({
                        RightShoulder={r=Vector3.new(rs,0,0)},
                        RightElbow={r=Vector3.new(0,0,re)},
                        LeftShoulder={r=Vector3.new(ls or 0,0,0)},
                        LeftElbow={r=Vector3.new(0,0,le or 0)},
                        Waist={r=Vector3.new(waist,0,0)},
                        Neck={r=Vector3.new(neck,0,0)}
                    })
                end

                -- 01 / APPROACH: 18 authored positions, ending at a fixed mark beside the pod.
                -- Each row is {travel distance, leg swing, right knee, left knee}.
                local walk = {
                    {0.035,-8,0,0},{0.11,-16,0,10},{0.22,-23,0,24},
                    {0.36,-18,0,16},{0.52,-5,0,4},{0.70,12,8,0},
                    {0.91,22,22,0},{1.13,20,18,0},{1.36,8,4,0},
                    {1.60,-10,0,6},{1.84,-22,0,22},{2.08,-20,0,18},
                    {2.31,-8,0,6},{2.53,10,6,0},{2.74,20,18,0},
                    {2.94,18,14,0},{3.10,7,4,0},{3.20,0,0,0}
                }
                for _,row in ipairs(walk) do
                    local alpha=row[1]/3.20
                    local p=startPosition:Lerp(stagingPosition,alpha)
                    local swing=row[2]
                    setPose({
                        RightHip={r=Vector3.new(-swing,0,0)},
                        LeftHip={r=Vector3.new(swing,0,0)},
                        RightKnee={r=Vector3.new(row[3],0,0)},
                        LeftKnee={r=Vector3.new(row[4],0,0)},
                        RightShoulder={r=Vector3.new(swing*0.6,0,0)},
                        LeftShoulder={r=Vector3.new(-swing*0.6,0,0)},
                        Waist={r=Vector3.new(2,0,0)}
                    })
                    char:PivotTo(CFrame.new(p)*CFrame.lookAt(p,shellCenter+Vector3.new(0,2.4,0)).Rotation)
                    cameraAt(8.8-alpha*1.4,3.4-alpha*0.4,7.8-alpha*1.1,0,2.2,0,59-alpha*3)
                    task.wait(FRAME)
                end
                clearPose()
                char:PivotTo(stagingPivot)
                root.AssemblyLinearVelocity=Vector3.zero
                root.AssemblyAngularVelocity=Vector3.zero
                local strikeForward=stagingPivot.LookVector

                -- 02 / FACE REVEAL: a short, deliberate push toward the face, then hold.
                local facePart=char:FindFirstChild("Head")
                local faceTarget=facePart and facePart.Position or (root.Position+Vector3.new(0,2.2,0))
                local faceStart=faceTarget+strikeForward*2.35+Vector3.new(0,0.10,0)
                local faceEnd=faceTarget+strikeForward*1.85+Vector3.new(0,0.06,0)
                local faceRows={
                    {0.00,47},{0.06,46},{0.14,45},{0.24,44},{0.36,43},{0.49,42},
                    {0.62,42},{0.74,42},{0.84,43},{0.91,43},{0.96,43},{1.00,43}
                }
                playRows(faceRows,function(r)
                    local p=faceStart:Lerp(faceEnd,r[1])
                    deleteCamera.CFrame=CFrame.lookAt(p,faceTarget)
                    deleteCamera.FieldOfView=r[2]
                end)
                task.wait(0.10)

                -- 03 / WIND-UP AND SMASH: weight shifts back, arm chambers, then the whole body drives forward.
                local punchRows = {
                    {-58,-92,-20,12,26,-34,0.00,8.0,3.7,7.0,52},
                    {-58,-92,-20,12,26,-34,0.00,8.0,3.7,7.0,52},
                    {-54,-88,-18,11,24,-32,0.01,7.8,3.6,6.8,52},
                    {-48,-82,-16,10,22,-29,0.03,7.6,3.5,6.6,51},
                    {-39,-72,-12,8,18,-25,0.07,7.3,3.3,6.3,50},
                    {-27,-59,-8,6,14,-21,0.14,7.0,3.1,6.0,49},
                    {-12,-43,-3,3,9,-16,0.25,6.6,2.9,5.7,48},
                    {8,-27,3,0,3,-11,0.40,6.1,2.7,5.3,47},
                    {34,-15,9,-3,-3,-8,0.58,5.6,2.5,4.9,46},
                    {64,-7,16,-6,-9,-5,0.76,5.0,2.3,4.5,44},
                    {94,-1,22,-9,-15,-2,0.90,4.4,2.2,4.0,43},
                    {105,3,26,-11,-18,1,0.94,4.1,2.1,3.8,42},
                    {82,-8,19,-7,-13,-7,0.72,4.6,2.4,4.2,44},
                    {51,-24,11,-3,-7,-13,0.42,5.3,2.7,4.8,47},
                    {24,-39,5,1,-1,-19,0.16,6.1,3.0,5.5,50},
                    {10,-48,2,3,2,-22,0.04,6.7,3.2,6.0,52}
                }
                local punchOrigin=char:GetPivot()
                playRows(punchRows,function(r,i)
                    posePunch(r[1],r[2],r[3],r[4],r[5],r[6])
                    char:PivotTo(CFrame.new(punchOrigin.Position+strikeForward*r[7])*punchOrigin.Rotation)
                    local shake=(i>=10 and i<=12) and ((i%2==0) and 0.14 or -0.14) or 0
                    cameraAt(r[8],r[9],r[10],0,2.7,0,r[11])
                    if shake~=0 then
                        deleteCamera.CFrame=deleteCamera.CFrame*CFrame.new(shake,0,0)
                    end
                end)
                dustBurst(shellCenter+sideDirection*2.8+Vector3.new(0,2.5,0),18)
                task.wait(0.08)

                -- 04 / TOPPLE: accelerate from the hit, pass the balance point, then settle onto its side.
                -- The pivot is the outer bottom edge of the base; the base itself therefore lands on the floor.
                -- Rotate around the lower outer edge, then solve the lowest world-space
                -- corner of every machine part on every authored frame. This keeps the
                -- entire case above the floor instead of relying on a guessed pivot height.
                local tipPivot=shellStart*CFrame.new(-3,-0.25,0)
                local shellLocalOccupant=nil
                if occupant and occupant.Parent then
                    shellLocalOccupant=shellStart:ToObjectSpace(occupant:GetPivot())
                end
                local shellGeometry={}
                for _,part in ipairs(shellModel:GetDescendants()) do
                    if part:IsA("BasePart") and not (occupant and part:IsDescendantOf(occupant)) then
                        table.insert(shellGeometry,{
                            localCF=shellStart:ToObjectSpace(part.CFrame),
                            size=part.Size
                        })
                    end
                end
                local floorY=shellStart.Position.Y-0.25
                local function groundedFallTransform(degrees)
                    local rotation=tipPivot*CFrame.Angles(0,0,math.rad(degrees))*tipPivot:Inverse()
                    local lowest=math.huge
                    for _,shape in ipairs(shellGeometry) do
                        local partCF=rotation*shellStart*shape.localCF
                        local half=shape.size*0.5
                        for sx=-1,1,2 do
                            for sy=-1,1,2 do
                                for sz=-1,1,2 do
                                    local corner=partCF:PointToWorldSpace(Vector3.new(
                                        half.X*sx,half.Y*sy,half.Z*sz
                                    ))
                                    if corner.Y<lowest then lowest=corner.Y end
                                end
                            end
                        end
                    end
                    local correction=floorY-lowest
                    return CFrame.new(0,correction,0)*rotation
                end
                local fallRows = {
                    {0,0.00,0.00},{1,0.00,0.00},{3,0.01,0.02},{6,0.03,0.05},
                    {10,0.07,0.10},{15,0.13,0.16},{22,0.22,0.23},{30,0.34,0.31},
                    {39,0.48,0.39},{49,0.64,0.48},{59,0.81,0.57},{68,0.98,0.65},
                    {76,1.12,0.72},{82,1.23,0.77},{87,1.30,0.80},{92,1.34,0.82},
                    {94,1.36,0.84},{93,1.36,0.84},{91,1.36,0.84},{90,1.36,0.84},
                    {90,1.36,0.84},{90,1.36,0.84}
                }
                local fallPlayerOrigin=char:GetPivot()
                local finalFallTransform
                playRows(fallRows,function(r,i)
                    local shellTransform=groundedFallTransform(r[1])
                    finalFallTransform=shellTransform
                    shellModel:PivotTo(shellTransform*shellStart)
                    local currentBoundsCF=shellModel:GetBoundingBox()
                    cameraFocus=currentBoundsCF.Position
                    if shellLocalOccupant and occupant and occupant.Parent then
                        occupant:PivotTo(shellTransform*shellStart*shellLocalOccupant)
                    end
                    char:PivotTo(CFrame.new(fallPlayerOrigin.Position+sideDirection*r[2])*fallPlayerOrigin.Rotation)
                    local recoil=r[3]
                    setPose({
                        RightShoulder={r=Vector3.new(18+recoil*20,0,60)},
                        LeftShoulder={r=Vector3.new(12+recoil*24,0,-60)},
                        RightElbow={r=Vector3.new(0,0,35*recoil)},
                        LeftElbow={r=Vector3.new(0,0,-35*recoil)},
                        RightHip={r=Vector3.new(-8*recoil,0,0)},
                        LeftHip={r=Vector3.new(-12*recoil,0,0)},
                        Waist={r=Vector3.new(-10*recoil,0,0)},
                        Neck={r=Vector3.new(8*recoil,0,0)}
                    })
                    local progress=math.clamp(r[1]/90,0,1)
                    local camSide=10.8-progress*3.4
                    local camHeight=4.9-progress*3.0
                    local camDepth=8.0-progress*3.0
                    cameraAt(camSide,camHeight,camDepth,0,2.0,0,58-progress*10)
                end)
                local fallenCF=finalFallTransform*shellStart
                shellModel:PivotTo(fallenCF)
                cameraFocus=shellModel:GetBoundingBox().Position
                if shellLocalOccupant and occupant and occupant.Parent then
                    occupant:PivotTo(fallenCF*shellLocalOccupant)
                end
                local impactPoint=tipPivot.Position+Vector3.new(0,0.18,0)
                dustBurst(impactPoint,18)
                dustBurst(impactPoint+forwardDirection*2.0,10)
                dustBurst(impactPoint-forwardDirection*2.0,10)
                -- A short hand-authored camera jolt sells the weight of the landing.
                local impactCameraCF=deleteCamera.CFrame
                local impactFOV=deleteCamera.FieldOfView
                for _,shake in ipairs({0.22,-0.16,0.10,0}) do
                    deleteCamera.CFrame=impactCameraCF*CFrame.new(shake,math.abs(shake)*0.3,0)
                    deleteCamera.FieldOfView=impactFOV+math.abs(shake)*7
                    task.wait(FRAME*0.45)
                end
                deleteCamera.CFrame=impactCameraCF
                deleteCamera.FieldOfView=impactFOV
                task.wait(0.12)

                -- 05 / FIRE AND SMOKE: only starts once the machine has fully landed.
                local fireSources={
                    shellModel:FindFirstChild("Back"),shellModel:FindFirstChild("LeftRail"),
                    shellModel:FindFirstChild("RightRail"),shellModel:FindFirstChild("Top"),
                    shellModel:FindFirstChild("Glass")
                }
                -- Smoke appears first while the camera holds on the wreck.
                for _,part in ipairs(fireSources) do
                    if part and part:IsA("BasePart") then
                        local smoke=Instance.new("Smoke")
                        smoke.Name="SXB_WreckSmoke"
                        smoke.Color=Color3.fromRGB(65,68,75)
                        smoke.Opacity=0.28
                        smoke.RiseVelocity=4
                        smoke.Size=4.5
                        smoke.Parent=part
                    end
                end
                local fireRows={
                    {7.8,2.2,6.4,0,1.6,0,54},{7.6,2.0,6.2,0,1.6,0,53},
                    {7.4,1.8,6.0,0,1.5,0,52},{7.2,1.6,5.8,0,1.5,0,51},
                    {7.0,1.5,5.6,0,1.5,0,50},{6.8,1.4,5.4,0,1.5,0,49},
                    {6.7,1.35,5.3,0,1.5,0,49},{6.6,1.3,5.2,0,1.5,0,49}
                }
                playRows(fireRows,function(r)
                    cameraAt(r[1],r[2],r[3],r[4],r[5],r[6],r[7])
                end)
                -- A delayed ignition gives the smoke a visible beat before flames catch.
                for _,part in ipairs(fireSources) do
                    if part and part:IsA("BasePart") then
                        local fire=Instance.new("Fire")
                        fire.Name="SXB_WreckFire"
                        fire.Color=Color3.fromRGB(255,135,45)
                        fire.SecondaryColor=Color3.fromRGB(255,220,125)
                        fire.Heat=6
                        fire.Size=3.5
                        fire.Parent=part
                    end
                end

                -- 06 / FLINCH: first a sharp involuntary recoil, then arms lower as balance returns.
                local flinchRows={
                    {0.12,20,28,-20,7.0,3.0,6.0,52},
                    {0.28,34,44,-34,6.8,3.1,5.8,51},
                    {0.48,45,58,-48,6.5,3.2,5.5,50},
                    {0.68,42,55,-45,6.2,3.1,5.2,49},
                    {0.86,34,44,-36,6.0,3.0,5.0,49},
                    {1.02,25,32,-27,5.9,2.9,4.9,50},
                    {1.16,17,22,-18,5.9,2.8,4.8,51},
                    {1.26,10,13,-10,6.0,2.8,4.8,52},
                    {1.32,4,5,-4,6.1,2.8,4.9,53},
                    {1.34,0,0,0,6.2,2.9,5.0,54},
                    {1.34,0,0,0,6.2,2.9,5.0,54},
                    {1.34,0,0,0,6.2,2.9,5.0,54}
                }
                local flinchOrigin=char:GetPivot()
                playRows(flinchRows,function(r)
                    char:PivotTo(CFrame.new(flinchOrigin.Position+sideDirection*r[1])*flinchOrigin.Rotation)
                    setPose({
                        RightShoulder={r=Vector3.new(r[2],0,62)},
                        LeftShoulder={r=Vector3.new(r[2],0,-62)},
                        RightElbow={r=Vector3.new(0,0,r[3])},
                        LeftElbow={r=Vector3.new(0,0,-r[3])},
                        RightHip={r=Vector3.new(-r[2]*0.25,0,0)},
                        LeftHip={r=Vector3.new(-r[2]*0.18,0,0)},
                        RightKnee={r=Vector3.new(r[2]*0.35,0,0)},
                        LeftKnee={r=Vector3.new(r[2]*0.20,0,0)},
                        Waist={r=Vector3.new(r[4],0,0)},
                        Neck={r=Vector3.new(r[4]*0.65,0,0)}
                    })
                    cameraAt(r[5],r[6],r[7],0,1.8,0,r[8])
                end)
                task.wait(0.10)

                -- The blackout layer is ready before the leap so the blast can trigger it immediately.
                blackoutGui=Instance.new("ScreenGui")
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

                -- 07 / LEAP: crouch, launch away from the burning wreck, and clear the blast.
                local leapOrigin=char:GetPivot()
                local leapRows={
                    {0.00,0.00, -8,22, 5.9,2.7,5.0,55},
                    {0.02,0.05,-16,28, 5.8,2.6,4.9,55},
                    {0.06,0.16,-28,35, 5.7,2.6,4.8,54},
                    {0.16,0.38,-42,42, 5.6,2.7,4.8,53},
                    {0.32,0.72,-54,48, 5.6,2.8,4.9,52},
                    {0.55,1.12,-62,52, 5.7,2.9,5.0,51},
                    {0.82,1.58,-66,54, 5.9,3.0,5.2,50},
                    {1.12,1.98,-60,48, 6.2,3.2,5.5,50},
                    {1.45,2.28,-48,38, 6.5,3.4,5.8,51},
                    {1.78,2.42,-30,25, 7.0,3.7,6.2,54},
                    {2.10,2.38,-14,12, 7.5,4.0,6.7,58},
                    {2.38,2.18,-4,4, 8.0,4.3,7.2,60},
                    {2.62,1.84,0,0, 8.3,4.5,7.5,60},
                    {2.82,1.42,0,0, 8.5,4.6,7.7,60},
                    {2.98,0.98,0,0, 8.6,4.7,7.8,60},
                    {3.08,0.54,0,0, 8.7,4.8,7.9,60},
                    {3.14,0.18,0,0, 8.8,4.8,8.0,60},
                    {3.16,0.00,0,0, 8.8,4.8,8.0,60}
                }
                playRows(leapRows,function(r,i)
                    char:PivotTo(CFrame.new(leapOrigin.Position+sideDirection*r[1]+Vector3.new(0,r[2],0))*leapOrigin.Rotation)
                    setPose({
                        RightShoulder={r=Vector3.new(r[3],0,55)},
                        LeftShoulder={r=Vector3.new(r[3],0,-55)},
                        RightHip={r=Vector3.new(-r[4],0,0)},
                        LeftHip={r=Vector3.new(-r[4],0,0)},
                        RightKnee={r=Vector3.new(r[4]*0.65,0,0)},
                        LeftKnee={r=Vector3.new(r[4]*0.65,0,0)},
                        Waist={r=Vector3.new(-r[4]*0.25,0,0)}
                    })
                    cameraAt(r[5],r[6],r[7],0,2.0,0,r[8])
                    if i==10 then
                        local blast=Instance.new("Explosion")
                        blast.Position=cameraFocus+Vector3.new(0,0.8,0)
                        blast.BlastRadius=8
                        blast.BlastPressure=0
                        blast.DestroyJointRadiusPercent=0
                        blast.Parent=Workspace
                        dustBurst(blast.Position,28)
                        task.spawn(function()
                            playRows({0.72,0.44,0.18,0,0},function(v)
                                blackout.BackgroundTransparency=v
                            end)
                        end)
                    end
                end)
                root.AssemblyLinearVelocity=Vector3.zero
                root.AssemblyAngularVelocity=Vector3.zero

                -- 08 / REVEAL: the blast-triggered blackout has already completed; hold, then reveal.
                task.wait(0.42)
                cameraAt(9.0,3.8,7.0,2.5,1.0,0,57)
                playRows({0,0.08,0.20,0.36,0.54,0.72,0.88,1},function(v)
                    blackout.BackgroundTransparency=v
                end)
                blackoutGui:Destroy()

                -- 09 / RETURN: circle around the safe side of the wreck, then approach the occupant.
                local returnOrigin=char:GetPivot()
                local function returnWalk(fromPosition,toPosition,rows,faceDirection)
                    local flatFace=Vector3.new(faceDirection.X,0,faceDirection.Z).Unit
                    for _,row in ipairs(rows) do
                        local p=fromPosition:Lerp(toPosition,row[1])
                        local swing=row[2]
                        setPose({
                            RightShoulder={r=Vector3.new(swing*0.6,0,0)},
                            LeftShoulder={r=Vector3.new(-swing*0.6,0,0)},
                            RightHip={r=Vector3.new(-swing,0,0)},
                            LeftHip={r=Vector3.new(swing,0,0)},
                            RightKnee={r=Vector3.new(row[3],0,0)},
                            LeftKnee={r=Vector3.new(row[4],0,0)},
                            Waist={r=Vector3.new(2,0,0)}
                        })
                        char:PivotTo(CFrame.new(p)*CFrame.lookAt(p,p+flatFace).Rotation)
                        local cameraPosition=p-flatFace*7.0+Vector3.new(0,3.0,0)+sideDirection*1.8
                        deleteCamera.CFrame=CFrame.lookAt(cameraPosition,p+Vector3.new(0,2.0,0))
                        deleteCamera.FieldOfView=56
                        task.wait(FRAME)
                    end
                end
                if occupantRoot and occupantRoot.Parent then
                    -- Go around the end of the fallen case; never walk through its parts or fire.
                    local routeWaypoint=shellCenter+sideDirection*11.2+forwardDirection*5.5
                    routeWaypoint=Vector3.new(routeWaypoint.X,returnOrigin.Position.Y,routeWaypoint.Z)
                    local rescueXZ=occupantRoot.Position+forwardDirection*5.8
                    local rescueTarget=Vector3.new(rescueXZ.X,returnOrigin.Position.Y,rescueXZ.Z)
                    local firstRouteRows={
                        {0.00,0,0,0},{0.08,12,0,8},{0.22,20,0,18},{0.38,14,0,12},
                        {0.52,0,0,0},{0.66,-12,8,0},{0.80,-18,16,0},{0.91,-10,8,0},
                        {0.97,0,0,0},{1.00,0,0,0}
                    }
                    local secondRouteRows={
                        {0.000,0,0,0},{0.015,10,0,6},{0.040,18,0,14},{0.080,22,0,20},
                        {0.130,18,0,16},{0.190,8,0,6},{0.260,-8,6,0},{0.340,-18,14,0},
                        {0.420,-22,20,0},{0.500,-18,16,0},{0.580,-8,6,0},{0.660,8,0,6},
                        {0.730,18,0,14},{0.800,22,0,20},{0.860,16,0,14},{0.910,6,0,4},
                        {0.950,-8,6,0},{0.975,-16,12,0},{0.990,-10,8,0},{0.995,0,0,0},
                        {0.998,0,0,0},{1.000,0,0,0}
                    }
                    local turnRows={{0.969,0.249},{0.861,0.509},{0.649,0.760},{0.339,0.941},{0,1}}
                    -- Turn away from the wreck before moving along its clear front edge.
                    for _,row in ipairs(turnRows) do
                        local facing=-sideDirection*row[1]+forwardDirection*row[2]
                        char:PivotTo(CFrame.new(returnOrigin.Position)*CFrame.lookAt(
                            returnOrigin.Position,returnOrigin.Position+facing
                        ).Rotation)
                        local turnCamera=returnOrigin.Position-facing*7.0+Vector3.new(0,3.0,0)+sideDirection*1.8
                        deleteCamera.CFrame=CFrame.lookAt(turnCamera,returnOrigin.Position+Vector3.new(0,2.0,0))
                        deleteCamera.FieldOfView=56
                        task.wait(FRAME)
                    end
                    returnWalk(returnOrigin.Position,routeWaypoint,firstRouteRows,forwardDirection)
                    for _,row in ipairs(turnRows) do
                        local facing=forwardDirection*row[1]-sideDirection*row[2]
                        char:PivotTo(CFrame.new(routeWaypoint)*CFrame.lookAt(
                            routeWaypoint,routeWaypoint+facing
                        ).Rotation)
                        local turnCamera=routeWaypoint-facing*7.0+Vector3.new(0,3.0,0)+sideDirection*1.8
                        deleteCamera.CFrame=CFrame.lookAt(turnCamera,routeWaypoint+Vector3.new(0,2.0,0))
                        deleteCamera.FieldOfView=56
                        task.wait(FRAME)
                    end
                    returnWalk(routeWaypoint,rescueTarget,secondRouteRows,-sideDirection)
                    for _,row in ipairs(turnRows) do
                        local facing=-sideDirection*row[1]-forwardDirection*row[2]
                        char:PivotTo(CFrame.new(rescueTarget)*CFrame.lookAt(
                            rescueTarget,rescueTarget+facing
                        ).Rotation)
                        local turnCamera=rescueTarget-facing*6.5+Vector3.new(0,3.0,0)+sideDirection*1.8
                        local target=occupantRoot.Position+Vector3.new(0,1.0,0)
                        deleteCamera.CFrame=CFrame.lookAt(turnCamera,target)
                        deleteCamera.FieldOfView=54
                        task.wait(FRAME)
                    end
                else
                    local returnRows={
                        {0.00,0,0,0},{0.03,10,0,6},{0.08,18,0,14},{0.15,22,0,20},
                        {0.23,18,0,16},{0.32,8,0,6},{0.41,-8,6,0},{0.50,-18,14,0},
                        {0.59,-22,20,0},{0.68,-18,16,0},{0.77,-8,6,0},{0.84,8,0,6},
                        {0.90,18,0,14},{0.95,22,0,20},{0.98,14,0,12},{0.995,6,0,4},
                        {1.00,0,0,0},{1.00,0,0,0}
                    }
                    returnWalk(returnOrigin.Position,stagingPosition,returnRows,-sideDirection)
                end
                root.AssemblyLinearVelocity=Vector3.zero
                root.AssemblyAngularVelocity=Vector3.zero

                -- 10 / KNEEL AND REACH: lower the body before extending toward the parked clone.
                local crouchRows={
                    {18,-20, -38,20},{26,-30,-48,24},{34,-42,-58,29},
                    {42,-54,-68,34},{48,-62,-76,38},{50,-66,-80,40},
                    {50,-66,-80,40},{48,-64,-78,38}
                }
                playRows(crouchRows,function(r)
                    setPose({
                        RightShoulder={r=Vector3.new(r[1],0,-68)},
                        LeftShoulder={r=Vector3.new(22,0,42)},
                        RightElbow={r=Vector3.new(0,0,r[2])},
                        LeftElbow={r=Vector3.new(0,0,52)},
                        RightHip={r=Vector3.new(-48,0,0)},
                        LeftHip={r=Vector3.new(-48,0,0)},
                        RightKnee={r=Vector3.new(72,0,0)},
                        LeftKnee={r=Vector3.new(72,0,0)},
                        Waist={r=Vector3.new(r[4],0,0)},
                        Neck={r=Vector3.new(-12,0,0)}
                    })
                    local rescueCameraPosition=root.Position+forwardDirection*6.2+sideDirection*1.6+Vector3.new(0,3.0,0)
                    local rescueLook=occupantRoot and occupantRoot.Parent
                        and occupantRoot.Position+Vector3.new(0,1.0,0) or cameraFocus
                    deleteCamera.CFrame=CFrame.lookAt(rescueCameraPosition,rescueLook)
                    deleteCamera.FieldOfView=52
                end)

                -- 11 / PULL THE CLONE FREE: the parked body slides out through the smoke, then dissolves.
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
                    local pullStart=occupant:GetPivot()
                    local pullRotation=pullStart.Rotation
                    local uprightRotation=shellStart.Rotation
                    local occupantGeometry={}
                    for _,part in ipairs(occupant:GetDescendants()) do
                        if part:IsA("BasePart") then
                            table.insert(occupantGeometry,{
                                localCF=pullStart:ToObjectSpace(part.CFrame),
                                size=part.Size
                            })
                        end
                    end
                    local pullRows={
                        {0.12,0.00,-18,0.00},{0.26,0.00,-24,0.00},
                        {0.44,0.01,-30,0.00},{0.68,0.02,-36,0.00},
                        {0.96,0.03,-42,0.02},{1.28,0.04,-48,0.08},
                        {1.64,0.06,-54,0.18},{2.02,0.08,-60,0.32},
                        {2.40,0.10,-66,0.48},{2.76,0.12,-72,0.64},
                        {3.10,0.14,-78,0.78},{3.40,0.16,-84,0.90},
                        {3.64,0.18,-90,0.96},{3.82,0.22,-94,0.99},
                        {3.94,0.26,-98,1.00},{4.00,0.30,-100,1.00}
                    }
                    local pullPlayerOrigin=char:GetPivot()
                    playRows(pullRows,function(r)
                        -- First drag the body clear of the wreck, then roll it upright
                        -- as it reaches open ground instead of leaving it sideways.
                        local uprightAlpha=r[4]
                        local pullPosition=pullStart.Position+forwardDirection*r[1]+Vector3.new(0,r[2],0)
                        local pullPose=pullRotation:Lerp(uprightRotation,uprightAlpha)
                        -- As the body turns upright, solve its lowest corner against the floor.
                        -- This avoids the clone clipping through the ground during extraction.
                        if uprightAlpha>0 then
                            local lowest=math.huge
                            local targetPivot=CFrame.new(pullPosition)*pullPose
                            for _,shape in ipairs(occupantGeometry) do
                                local partCF=targetPivot*shape.localCF
                                local half=shape.size*0.5
                                for sx=-1,1,2 do
                                    for sy=-1,1,2 do
                                        for sz=-1,1,2 do
                                            local corner=partCF:PointToWorldSpace(Vector3.new(
                                                half.X*sx,half.Y*sy,half.Z*sz
                                            ))
                                            if corner.Y<lowest then lowest=corner.Y end
                                        end
                                    end
                                end
                            end
                            pullPosition+=Vector3.new(0,(floorY-lowest)*uprightAlpha,0)
                        end
                        occupant:PivotTo(CFrame.new(pullPosition)*pullPose)
                        local effort=r[1]/4.0
                        char:PivotTo(CFrame.new(
                            pullPlayerOrigin.Position+forwardDirection*(0.24*effort)
                        )*pullPlayerOrigin.Rotation)
                        setPose({
                            RightShoulder={r=Vector3.new(48+12*effort,0,-68)},
                            LeftShoulder={r=Vector3.new(22,0,42)},
                            RightElbow={r=Vector3.new(0,0,-20-20*effort)},
                            LeftElbow={r=Vector3.new(0,0,52)},
                            RightHip={r=Vector3.new(-48,0,0)},
                            LeftHip={r=Vector3.new(-48,0,0)},
                            RightKnee={r=Vector3.new(72,0,0)},
                            LeftKnee={r=Vector3.new(72,0,0)},
                            Waist={r=Vector3.new(40+8*effort,0,0)},
                            Neck={r=Vector3.new(-12,0,0)}
                        })
                        if armJoint and armJoint.Parent then
                            armJoint.C0=armBase*CFrame.Angles(math.rad(r[3]),0,math.rad(-30))
                        end
                        deleteCamera.CFrame=CFrame.lookAt(
                            root.Position+forwardDirection*4.8+sideDirection*2.5+Vector3.new(0,2.2,0),
                            occupant:GetPivot().Position+Vector3.new(0,1.0,0)
                        )
                        deleteCamera.FieldOfView=49
                    end)
                    if armJoint and armJoint.Parent then armJoint.C0=armBase end
                    task.wait(0.28)
                    animateDissolve(occupant,occupant:GetPivot().Position)
                    occupant:Destroy()
                end

                -- Stand back up gradually after the clone has dissolved; no crouch snap.
                local standRows={0.88,0.76,0.63,0.50,0.38,0.27,0.17,0.09,0.03,0}
                playRows(standRows,function(alpha)
                    setPose({
                        RightShoulder={r=Vector3.new(48*alpha,0,-68*alpha)},
                        LeftShoulder={r=Vector3.new(22*alpha,0,42*alpha)},
                        RightElbow={r=Vector3.new(0,0,-64*alpha)},
                        LeftElbow={r=Vector3.new(0,0,52*alpha)},
                        RightHip={r=Vector3.new(-48*alpha,0,0)},
                        LeftHip={r=Vector3.new(-48*alpha,0,0)},
                        RightKnee={r=Vector3.new(72*alpha,0,0)},
                        LeftKnee={r=Vector3.new(72*alpha,0,0)},
                        Waist={r=Vector3.new(40*alpha,0,0)},
                        Neck={r=Vector3.new(-12*alpha,0,0)}
                    })
                    local standCameraPosition=root.Position+forwardDirection*7.0+Vector3.new(0,3.0,0)
                    deleteCamera.CFrame=CFrame.lookAt(standCameraPosition,cameraFocus+Vector3.new(0,1.0,0))
                    deleteCamera.FieldOfView=56
                end)
                clearPose()

                -- Let the burning wreck remain visible briefly, then clear it.
                closeShot(
                    cameraFocus + sideDirection * 8.0 + Vector3.new(0, 3.2, 5.5),
                    cameraFocus + sideDirection * 3.0 + Vector3.new(0, 1.0, 0),
                    58
                )
                task.wait(0.65)
                end)

                -- Always restore player, camera, joints, and transient effects, even if a frame errors.
                if not cinematicOk then
                    warn("[SXB Shells] Delete cinematic recovered from error:",cinematicError)
                    if char and char.Parent then char:PivotTo(recoveryPivot) end
                    if root and root.Parent then
                        root.AssemblyLinearVelocity=Vector3.zero
                        root.AssemblyAngularVelocity=Vector3.zero
                    end
                end
                if shellModel and shellModel.Parent then shellModel:Destroy() end
                if blackoutGui and blackoutGui.Parent then blackoutGui:Destroy() end
                for _,effect in ipairs(Workspace:GetDescendants()) do
                    if effect.Name=="SXB_DustPuff" or effect.Name=="SXB_DisassemblyMote" then
                        effect:Destroy()
                    end
                end
                for name, joint in pairs(joints) do
                    if joint.Parent and bases[name] then joint.C0 = bases[name] end
                end
                if humanoid and humanoid.Parent then
                    humanoid.AutoRotate = oldAutoRotate
                    humanoid.WalkSpeed = oldWalkSpeed
                    humanoid.JumpPower = oldJumpPower
                    humanoid.JumpHeight = oldJumpHeight
                end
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

local function makeConsciousnessEcho(source, targetCF)
    local echo=cloneBody(source,targetCF,true)
    if not echo then return nil end

    -- Turn the echo into six independently positioned pieces. Save each
    -- piece's original offset before removing the character's joint network.
    for _,item in ipairs(echo:GetDescendants()) do
        if item:IsA("Shirt") or item:IsA("Pants") or item:IsA("ShirtGraphic")
            or item:IsA("Accessory") or item:IsA("CharacterMesh")
            or item:IsA("Decal") or item:IsA("Texture") then
            item:Destroy()
        elseif item:IsA("BasePart") then
            item:SetAttribute("SXB_BaseOffset",targetCF:ToObjectSpace(item.CFrame))
            item.Anchored=true
            item.CanCollide=false
            item.CanTouch=false
            item.CanQuery=false
            item.Material=Enum.Material.SmoothPlastic
            item.Color=Color3.fromRGB(63,166,255)
            item.Transparency=item.Name=="HumanoidRootPart" and 1 or 0.38
        end
    end
    for _,item in ipairs(echo:GetDescendants()) do
        if item:IsA("Motor6D") or item:IsA("Weld") or item:IsA("WeldConstraint") or item:IsA("BallSocketConstraint") then
            item:Destroy()
        end
    end
    local echoHumanoid=echo:FindFirstChildOfClass("Humanoid")
    if echoHumanoid then
        echoHumanoid.DisplayDistanceType=Enum.HumanoidDisplayDistanceType.None
        echoHumanoid.PlatformStand=true
        echoHumanoid.AutoRotate=false
    end
    local highlight=Instance.new("Highlight")
    highlight.Name="SXB_ConsciousnessGlow"
    highlight.Adornee=echo
    highlight.FillColor=Color3.fromRGB(48,151,255)
    highlight.FillTransparency=0.62
    highlight.OutlineColor=Color3.fromRGB(143,213,255)
    highlight.OutlineTransparency=0.12
    highlight.DepthMode=Enum.HighlightDepthMode.Occluded
    highlight.Parent=echo
    echo.Name="SXB_ConsciousnessEcho"
    echo.Parent=shellFolder
    return echo
end

local function poseConsciousnessEcho(echo, phase, t)
    -- Every limb is positioned separately; the head and torso also get
    -- independent offsets. No Motor6D chain can pull the pieces back together.
    local root=echo:FindFirstChild("HumanoidRootPart")
    local base=root and root.CFrame or echo:GetPivot()
    for _,part in ipairs(echo:GetDescendants()) do
        if part:IsA("BasePart") and part.Name~="HumanoidRootPart" then
            local saved=part:GetAttribute("SXB_BaseOffset")
            if typeof(saved)=="CFrame" then
                local n=string.lower(part.Name)
                local left=string.find(n,"left")~=nil
                local side=left and -1 or 1
                local arm=string.find(n,"arm") or string.find(n,"hand")
                local leg=string.find(n,"leg") or string.find(n,"foot")
                local head=string.find(n,"head")~=nil
                local beat=math.sin(t*7+(left and 0 or 1.7)+(leg and 1.1 or 0))
                local x,y,z=0,0,0
                local gap=0
                if phase=="rise" then
                    if arm then x=-0.55+0.22*beat; z=side*(0.32+0.18*beat); gap=0.16
                    elseif leg then x=0.30+0.25*beat; z=side*0.08; gap=0.18
                    elseif head then x=-0.10+0.08*beat; gap=0.08
                    else x=0.06*beat; gap=0.12 end
                elseif phase=="float" then
                    if arm then x=-0.30+0.42*beat; z=side*(0.42+0.18*beat); gap=0.22
                    elseif leg then x=0.18+0.34*beat; z=side*0.12; gap=0.24
                    elseif head then x=-0.14+0.10*beat; y=0.08*math.sin(t*1.4)
                    else x=0.08*math.sin(t*2.4); z=0.10*math.sin(t*1.8) end
                elseif phase=="dive" then
                    local snap=math.clamp(t*1.8,0,1)
                    if arm then x=-1.05*snap+0.25*beat; z=side*(0.55+0.18*beat); gap=0.32
                    elseif leg then x=0.65*snap+0.28*beat; z=side*0.14; gap=0.30
                    elseif head then x=-0.20+0.12*beat; gap=0.10
                    else x=-0.20*snap+0.05*beat end
                end
                local drift=base:VectorToWorldSpace(Vector3.new(side*gap,0,0))
                part.CFrame=base*saved*CFrame.new(drift)*CFrame.Angles(x,y,z)
            end
        end
    end
end

local function cancelPendingConsciousness()
    local st=pendingConsciousness
    if not st then return end
    if st.echo and st.echo.Parent then st.echo:Destroy() end
    if st.character and st.character.Parent then
        st.character:PivotTo(st.originalPivot)
        for part,v in pairs(st.partStates) do
            if part and part.Parent then part.Anchored=v.anchored; part.LocalTransparencyModifier=v.localTransparency end
        end
        st.humanoid.AutoRotate=st.originalAutoRotate
        st.humanoid.PlatformStand=st.originalPlatformStand
    end
    camera.CameraType=st.oldCameraType==Enum.CameraType.Scriptable and Enum.CameraType.Custom or st.oldCameraType
    camera.CameraSubject=st.humanoid
    camera.CFrame=st.oldCameraCF
    camera.FieldOfView=st.oldCameraFOV
    pendingConsciousness=nil
    transferBusy=false
    clearWheel()
end

local function transferTo(sourceShell, destination)
    local st=pendingConsciousness
    if not st or not destination or destination==sourceShell or not destination.model or not destination.model.Parent then return end
    clearWheel()
    local ok,err=pcall(function()
        local echo=st.echo
        local destinationPivot=shellStandingPivot(st.character,destination.cf)
        local p0=echo:GetPivot().Position
        local p3=destinationPivot.Position
        local delta=p3-p0
        local direction=delta.Magnitude>0.01 and delta.Unit or -Vector3.yAxis
        local frames=34
        for frame=1,frames do
            local t=frame/frames
            local eased=t*t
            local pos=p0:Lerp(p3,eased)+Vector3.new(0,18*math.sin(t*math.pi)*(1-t),0)
            echo:PivotTo(CFrame.lookAt(pos,pos+direction)*CFrame.Angles(math.rad(-16+22*t),0,math.rad(5*math.sin(t*math.pi))))
            poseConsciousnessEcho(echo,"dive",t)
            camera.CFrame=CFrame.lookAt(pos-direction*11+Vector3.new(0,3,0),pos)
            camera.FieldOfView=54+23*t
            task.wait(1/60)
        end
        echo:PivotTo(destinationPivot)
        for frame=1,7 do
            local alpha=frame/7
            for _,part in ipairs(echo:GetDescendants()) do
                if part:IsA("BasePart") and part.Name~="HumanoidRootPart" then part.Transparency=0.38+0.62*alpha end
            end
            task.wait(1/60)
        end
        echo:Destroy()
        st.echo=nil
        st.character:PivotTo(destinationPivot)
        st.root.AssemblyLinearVelocity=Vector3.zero
        st.root.AssemblyAngularVelocity=Vector3.zero
        for part,v in pairs(st.partStates) do
            if part and part.Parent then part.Anchored=v.anchored; part.LocalTransparencyModifier=v.localTransparency end
        end
        st.humanoid.AutoRotate=st.originalAutoRotate
        st.humanoid.PlatformStand=st.originalPlatformStand
        if destination.occupant then destination.occupant:Destroy() end
        destination.occupant=nil
        destination.occupantHumanoid=nil
        currentShell=destination
        camera.CameraType=Enum.CameraType.Custom
        camera.CameraSubject=st.humanoid
        camera.FieldOfView=st.oldCameraFOV
        pendingConsciousness=nil
        transferBusy=false
    end)
    if not ok then
        warn("[SXB Shells] Consciousness dive recovered:",err)
        cancelPendingConsciousness()
    end
end

function openWheel(sourceShell)
    if transferBusy or not sourceShell or not sourceShell.model or not sourceShell.model.Parent then return end
    local available={}
    for _,record in ipairs(shells) do
        if record.model and record.model.Parent then table.insert(available,record) end
    end
    if #available==0 then return end

    local character=getCharacter()
    local root=getRoot(character)
    local humanoid=character and character:FindFirstChildOfClass("Humanoid")
    if not character or not root or not humanoid then return end

    transferBusy=true
    clearWheel()
    local oldCameraType=camera.CameraType
    local oldCameraSubject=camera.CameraSubject
    local oldCameraCF=camera.CFrame
    local oldCameraFOV=camera.FieldOfView
    local originalPivot=character:GetPivot()
    local originalAutoRotate=humanoid.AutoRotate
    local originalPlatformStand=humanoid.PlatformStand
    local originalWalkSpeed=humanoid.WalkSpeed
    local originalJumpPower=humanoid.JumpPower
    local originalJumpHeight=humanoid.JumpHeight
    local partStates={}
    local motorStates={}
    for _,item in ipairs(character:GetDescendants()) do
        if item:IsA("BasePart") then
            partStates[item]={anchored=item.Anchored,localTransparency=item.LocalTransparencyModifier}
        elseif item:IsA("Motor6D") then
            motorStates[item]={transform=item.Transform}
        end
    end

    local entry=shellStandingPivot(character,sourceShell.cf)
    local echo=nil
    local function restoreCharacter()
        if not character.Parent then return end
        character:PivotTo(originalPivot)
        for part,state in pairs(partStates) do
            if part and part.Parent then
                part.Anchored=state.anchored
                part.LocalTransparencyModifier=state.localTransparency
            end
        end
        for joint,state in pairs(motorStates) do
            if joint and joint.Parent then joint.Transform=state.transform end
        end
        humanoid.AutoRotate=originalAutoRotate
        humanoid.PlatformStand=originalPlatformStand
        humanoid.WalkSpeed=originalWalkSpeed
        humanoid.JumpPower=originalJumpPower
        humanoid.JumpHeight=originalJumpHeight
    end

    local function setPose(phase,beat,amount)
        for joint,state in pairs(motorStates) do
            if joint and joint.Parent then
                local n=string.lower(joint.Name)
                local p=string.lower(joint.Part1 and joint.Part1.Name or "")
                local left=string.find(n,"left") or string.find(p,"left")
                local side=left and -1 or 1
                local arm=string.find(n,"shoulder") or string.find(p,"arm") or string.find(p,"hand")
                local leg=string.find(n,"hip") or string.find(p,"leg") or string.find(p,"foot")
                local x,y,z=0,0,0
                if phase=="walk" then
                    local swing=math.sin(beat+(left and 0 or math.pi))
                    if arm then
                        x=0.48*swing*amount
                        z=side*0.06*amount
                    elseif leg then
                        x=-0.72*swing*amount
                        z=side*0.025*amount
                    elseif string.find(n,"waist") or string.find(n,"root") then
                        y=0.035*math.sin(beat*2)*amount
                        z=0.025*math.cos(beat)*amount
                    elseif string.find(n,"neck") then
                        x=-0.025*math.sin(beat)*amount
                    end
                elseif phase=="brace" then
                    if arm then x=-0.62*amount; z=side*0.18*amount
                    elseif leg then x=0.35*amount
                    elseif string.find(n,"waist") then x=0.18*amount end
                elseif phase=="jump" then
                    if arm then x=-1.0*amount; z=side*0.34*amount
                    elseif leg then x=0.52*amount
                    elseif string.find(n,"waist") then x=-0.12*amount end
                end
                joint.Transform=state.transform*CFrame.Angles(x,y,z)
            end
        end
    end

    local ok,err=pcall(function()
        -- FULL REBUILT ENTRY SEQUENCE. The real avatar is visibly animated
        -- across the floor and through the opening; there is no MoveToFinished
        -- wait, instant chamber placement, or hidden pre-staging teleport.
        camera.CameraType=Enum.CameraType.Scriptable
        camera.FieldOfView=64
        humanoid.AutoRotate=false
        humanoid.WalkSpeed=0
        humanoid.PlatformStand=true
        root.Anchored=true

        local shellCF=sourceShell.cf
        local front=shellCF.LookVector
        local right=shellCF.RightVector
        local startPivot=character:GetPivot()
        local startPos=startPivot.Position
        local outside=shellCF:PointToWorldSpace(Vector3.new(0,0,-6.1))
        outside=Vector3.new(outside.X,startPos.Y,outside.Z)
        local distance=(outside-startPos).Magnitude
        local duration=math.clamp(distance/5.3,1.15,3.6)
        local elapsed=0
        local walkPhase=0
        local lastPos=startPos

        -- Establish a camera angle that sees the player's face and the
        -- machine opening in the same shot, then track the actual walk.
        camera.CFrame=CFrame.lookAt(
            startPos+front*8+Vector3.new(0,3.0,0),
            startPos+front*1.4+Vector3.new(0,2.0,0)
        )
        while elapsed<duration do
            local dt=RunService.RenderStepped:Wait()
            elapsed+=dt
            local a=math.clamp(elapsed/duration,0,1)
            local eased=a*a*(3-2*a)
            local pos=startPos:Lerp(outside,eased)
            local delta=pos-lastPos
            if delta.Magnitude>0.001 then walkPhase+=delta.Magnitude*2.9 end
            local travel=outside-startPos
            local facing=travel.Magnitude>0.05 and travel.Unit or -front
            character:PivotTo(CFrame.lookAt(pos,pos+facing))
            setPose("walk",walkPhase,math.min(1,math.sin(math.pi*a)*2.1+0.25))
            local cameraShake=math.sin(walkPhase*2)*0.035
            local camPos=pos+front*(8.0-0.8*a)+right*0.55+Vector3.new(0,3.0+cameraShake,0)
            local look=pos+front*1.55+Vector3.new(0,2.05,0)
            camera.CFrame=CFrame.lookAt(camPos,look)
            camera.FieldOfView=64-3*a
            lastPos=pos
        end

        -- Short, individually visible steps through the open front panel.
        if sourceShell.glass then sourceShell.glass.CanCollide=false end
        local inside=shellCF:PointToWorldSpace(Vector3.new(0,0,-0.68))
        inside=Vector3.new(inside.X,outside.Y,inside.Z)
        local entryStart=outside
        local entryDuration=0.82
        elapsed=0
        while elapsed<entryDuration do
            local dt=RunService.RenderStepped:Wait()
            elapsed+=dt
            local a=math.clamp(elapsed/entryDuration,0,1)
            local eased=a*a*(3-2*a)
            local pos=entryStart:Lerp(inside,eased)
            character:PivotTo(CFrame.lookAt(pos,pos-front))
            setPose("walk",walkPhase+elapsed*8,math.sin(math.pi*a)*0.9)
            camera.CFrame=CFrame.lookAt(
                pos+front*6.6+Vector3.new(0,2.8,0),
                pos+front*1.0+Vector3.new(0,2.0,0)
            )
            camera.FieldOfView=60
        end

        -- Settle inside the chamber: knees bend, shoulders tense, then the
        -- character straightens into the jump-ready pose.
        local settlePivot=entry
        for frame=1,18 do
            local a=frame/18
            local dip=0.16*math.sin(math.pi*a)
            character:PivotTo(settlePivot*CFrame.new(0,-dip,0))
            setPose("brace",a*math.pi,math.sin(math.pi*a))
            camera.CFrame=CFrame.lookAt(
                settlePivot.Position+front*6.2+Vector3.new(0,2.65,0),
                settlePivot.Position+front*0.8+Vector3.new(0,1.8,0)
            )
            task.wait(1/60)
        end
        character:PivotTo(entry)
        for joint,state in pairs(motorStates) do
            if joint and joint.Parent then joint.Transform=state.transform end
        end
        camera.FieldOfView=58
        camera.CFrame=CFrame.lookAt(
            entry.Position+front*6.4+Vector3.new(0,2.7,0),
            entry.Position+front*0.9+Vector3.new(0,1.9,0)
        )

        -- The player's existing Roblox jump control is the launch cue.
        UserInputService.JumpRequest:Wait()

        -- A readable anticipation beat, followed by a fast, forceful jump.
        for frame=1,10 do
            local a=frame/10
            character:PivotTo(entry*CFrame.new(0,-0.22*math.sin(math.pi*a),0))
            setPose("brace",a*math.pi,math.sin(math.pi*a))
            camera.FieldOfView=58+2*a
            task.wait(1/60)
        end
        for frame=1,26 do
            local a=frame/26
            local height=5.4*(a*a*(3-2*a))
            character:PivotTo(entry*CFrame.new(0,height,0)*CFrame.Angles(math.rad(-9*math.sin(math.pi*a)),0,0))
            setPose("jump",a*math.pi,math.sin(math.pi*a))
            local pos=entry.Position+Vector3.new(0,height,0)
            camera.CFrame=CFrame.lookAt(
                pos+front*(6.4-0.8*a)+Vector3.new(0,2.5,0),
                pos+front*0.75+Vector3.new(0,1.8,0)
            )
            camera.FieldOfView=60+8*math.sin(math.pi*a)
            task.wait(1/60)
        end
        character:PivotTo(entry)
        for joint,state in pairs(motorStates) do
            if joint and joint.Parent then joint.Transform=state.transform end
        end

        local parked=cloneBody(character,entry,true)
        if parked then
            parked.Name="ParkedCopy_"..player.UserId
            if sourceShell.occupant then sourceShell.occupant:Destroy() end
            parked.Parent=sourceShell.model
            sourceShell.occupant=parked
            sourceShell.occupantHumanoid=parked:FindFirstChildOfClass("Humanoid")
        end

        echo=makeConsciousnessEcho(character,entry)
        if not echo then error("Could not create consciousness echo") end

        -- Extraction is staged in front of the still-visible avatar. The
        -- independent pieces peel away first; only then does the body fade.
        local extractionFrames=42
        local launchOrigin=entry.Position+Vector3.new(0,1.15,0)
        for frame=1,extractionFrames do
            local a=frame/extractionFrames
            local lift=9*(a*a*(3-2*a))
            local peel=math.sin(a*math.pi*0.5)
            local pos=launchOrigin+Vector3.new(0,lift,0)
            local pitch=math.rad(-7+10*a)
            local roll=math.rad(9*math.sin(a*math.pi*2))
            echo:PivotTo(CFrame.new(pos)*entry.Rotation*CFrame.Angles(pitch,0,roll))
            poseConsciousnessEcho(echo,"rise",a)
            for part,state in pairs(partStates) do
                if part and part.Parent then
                    part.Anchored=true
                    part.LocalTransparencyModifier=math.clamp((a-0.18)/0.82,0,1)
                end
            end
            local camPos=entry.Position+front*(10-2*a)+Vector3.new(0,3.1+lift*0.22,0)
            camera.CFrame=CFrame.lookAt(camPos,pos+Vector3.new(0,1.0,0))
            camera.FieldOfView=61+5*peel
            task.wait(1/60)
        end

        -- Once fully clear of the body, the separated consciousness accelerates
        -- upward in three beats, overshoots, then struggles to stabilize.
        local launchHeight=72
        for frame=1,66 do
            local a=frame/66
            local eased=a*a*(2-a)
            local height=9+launchHeight*eased
            local sideDrift=math.sin(a*math.pi*3)*1.1
            local pos=launchOrigin+Vector3.new(sideDrift,height,0)
            local pitch=math.rad(8*math.sin(a*math.pi*5))
            local roll=math.rad(13*math.sin(a*math.pi*7)*(1-a*0.45))
            echo:PivotTo(CFrame.new(pos)*entry.Rotation*CFrame.Angles(pitch,0,roll))
            poseConsciousnessEcho(echo,"rise",a+1)
            local camPos=pos+front*(15-5*a)+Vector3.new(0,3.5,0)
            camera.CFrame=CFrame.lookAt(camPos,pos+Vector3.new(0,1.3,0))
            camera.FieldOfView=68-13*a
            task.wait(1/60)
        end
        pendingConsciousness={
            character=character,root=root,humanoid=humanoid,echo=echo,
            originalPivot=originalPivot,partStates=partStates,
            originalAutoRotate=originalAutoRotate,originalPlatformStand=originalPlatformStand,
            oldCameraType=oldCameraType,oldCameraCF=oldCameraCF,oldCameraFOV=oldCameraFOV
        }
    end)

    if not ok then
        warn("[SXB Shells] Rebuilt entry sequence recovered:",err)
        if echo and echo.Parent then echo:Destroy() end
        restoreCharacter()
        camera.CameraType=oldCameraType
        camera.CameraSubject=oldCameraSubject or humanoid
        camera.CFrame=oldCameraCF
        camera.FieldOfView=oldCameraFOV
        transferBusy=false
        return
    end

    -- Hover shot: keep the consciousness on the LEFT, facing the lens.
    task.spawn(function()
        local tick=0
        while pendingConsciousness and pendingConsciousness.echo do
            tick+=1
            local st=pendingConsciousness
            local t=tick/60
            local center=st.echo:GetPivot().Position
            local camPos=center+Vector3.new(0,1.25,22)
            local camCF=CFrame.lookAt(camPos,center+Vector3.new(0,1.2,0))
            local rightVector=camCF.RightVector
            local bob=Vector3.new(math.sin(t*1.35)*0.10,math.sin(t*2.0)*0.18,math.cos(t*1.1)*0.08)
            local echoPos=center-rightVector*5+bob
            local facing=CFrame.lookAt(echoPos,camPos)
            local balance=CFrame.Angles(
                math.rad(3.5*math.sin(t*1.7)),
                math.rad(2.5*math.sin(t*0.9)),
                math.rad(6*math.sin(t*1.45))
            )
            st.echo:PivotTo(facing*balance)
            poseConsciousnessEcho(st.echo,"float",t)
            camera.CFrame=camCF
            camera.FieldOfView=58
            task.wait(1/60)
        end
    end)

    wheelGui=Instance.new("ScreenGui")
    wheelGui.Name="SXB_ShellWheel"
    wheelGui.IgnoreGuiInset=true
    wheelGui.ResetOnSpawn=false
    wheelGui.Parent=playerGui

    wheelFrame=Instance.new("Frame")
    wheelFrame.Name="ActualShellWheel"
    wheelFrame.AnchorPoint=Vector2.new(0.5,0.5)
    wheelFrame.Size=UDim2.fromOffset(300,320)
    wheelFrame.Position=UDim2.new(1.25,0,0.5,0)
    wheelFrame.BackgroundTransparency=1
    wheelFrame.Parent=wheelGui
    local wheelScale=Instance.new("UIScale")
    wheelScale.Scale=math.max(0.48,math.min(0.68,camera.ViewportSize.X/1100))
    wheelScale.Parent=wheelFrame
    local wheelTargetX=camera.ViewportSize.X<700 and 0.70 or 0.78

    local heading=Instance.new("TextLabel")
    heading.BackgroundTransparency=1
    heading.Position=UDim2.new(0,0,0,0)
    heading.Size=UDim2.new(1,0,0,38)
    heading.Font=Enum.Font.GothamBold
    heading.Text="SHELL SELECTOR"
    heading.TextColor3=Color3.fromRGB(220,245,255)
    heading.TextSize=22
    heading.Parent=wheelFrame

    local subtitle=Instance.new("TextLabel")
    subtitle.BackgroundTransparency=1
    subtitle.Position=UDim2.new(0,0,0,38)
    subtitle.Size=UDim2.new(1,0,0,22)
    subtitle.Font=Enum.Font.Gotham
    subtitle.Text="CHOOSE A DESTINATION"
    subtitle.TextColor3=Color3.fromRGB(105,195,225)
    subtitle.TextSize=11
    subtitle.Parent=wheelFrame

    local disc=Instance.new("Frame")
    disc.Name="WheelDisc"
    disc.AnchorPoint=Vector2.new(0.5,0.5)
    disc.Position=UDim2.fromScale(0.5,0.56)
    disc.Size=UDim2.fromOffset(240,240)
    disc.BackgroundTransparency=1
    disc.BorderSizePixel=0
    disc.ClipsDescendants=false
    disc.Parent=wheelFrame

    -- Each sector is rasterized as a stack of narrow scanline strips. This
    -- produces filled pie wedges, not spokes painted over a full circle.
    local sliceCount=#available
    local radius=116
    local center=120
    local rowStep=3
    local sliceColors={
        Color3.fromRGB(18,55,78),Color3.fromRGB(20,67,88),
        Color3.fromRGB(22,57,91),Color3.fromRGB(25,72,96),
        Color3.fromRGB(18,62,82),Color3.fromRGB(26,61,83)
    }
    for sliceIndex,record in ipairs(available) do
        local angleStart=-math.pi/2+(sliceIndex-1)*(2*math.pi/sliceCount)
        local angleEnd=-math.pi/2+sliceIndex*(2*math.pi/sliceCount)
        local mid=(angleStart+angleEnd)*0.5
        local sliceColor=sliceColors[((sliceIndex-1)%#sliceColors)+1]
        for py=-radius,radius,rowStep do
            local runStart=nil
            local runEnd=nil
            local function flushRun()
                if runStart and runEnd then
                    local strip=Instance.new("TextButton")
                    strip.Name="Slice_"..sliceIndex
                    strip.AutoButtonColor=false
                    strip.Text=""
                    strip.BorderSizePixel=0
                    strip.BackgroundColor3=sliceColor
                    strip.Position=UDim2.fromOffset(center+runStart,center+py)
                    strip.Size=UDim2.fromOffset(math.max(1,runEnd-runStart+1),rowStep+1)
                    strip.ZIndex=1
                    strip.Parent=disc
                    strip.Activated:Connect(function()
                        if record~=sourceShell then transferTo(sourceShell,record)
                        else cancelPendingConsciousness() end
                    end)
                end
                runStart=nil
                runEnd=nil
            end
            for px=-radius,radius do
                local inside=(px*px+py*py)<=radius*radius
                local angle=math.atan2(py,px)
                local normalized=(angle-angleStart)%(2*math.pi)
                local span=(angleEnd-angleStart)%(2*math.pi)
                local inSlice=inside and normalized<=span
                if inSlice then
                    if not runStart then runStart=px end
                    runEnd=px
                elseif runStart then
                    flushRun()
                end
            end
            flushRun()
        end

        -- The preview sits within its own wedge, rather than on a separate
        -- circular button that hides the slice geometry.
        local previewRadius=76
        local px=center+math.cos(mid)*previewRadius
        local py=center+math.sin(mid)*previewRadius
        local node=Instance.new("Frame")
        node.Name="WheelPreview_"..record.id
        node.AnchorPoint=Vector2.new(0.5,0.5)
        node.Position=UDim2.fromOffset(px,py)
        node.Size=UDim2.fromOffset(54,48)
        node.BackgroundColor3=Color3.fromRGB(7,19,31)
        node.BackgroundTransparency=0.08
        node.BorderSizePixel=0
        node.ZIndex=3
        node.Parent=disc
        local nodeCorner=Instance.new("UICorner")
        nodeCorner.CornerRadius=UDim.new(0,7)
        nodeCorner.Parent=node
        local nodeStroke=Instance.new("UIStroke")
        nodeStroke.Color=record==sourceShell and Color3.fromRGB(255,190,90) or Color3.fromRGB(75,180,215)
        nodeStroke.Thickness=1.5
        nodeStroke.Parent=node

        local viewport=Instance.new("ViewportFrame")
        viewport.Name="ShellPreview"
        viewport.Position=UDim2.fromOffset(3,3)
        viewport.Size=UDim2.new(1,-6,0,29)
        viewport.BackgroundColor3=Color3.fromRGB(8,16,27)
        viewport.BackgroundTransparency=0.08
        viewport.BorderSizePixel=0
        viewport.ZIndex=4
        viewport.Parent=node
        makePreview(viewport,record)

        local label=Instance.new("TextLabel")
        label.BackgroundTransparency=1
        label.Position=UDim2.fromOffset(0,32)
        label.Size=UDim2.new(1,0,0,13)
        label.Font=Enum.Font.GothamBold
        label.Text=("S%03d"):format(record.id)
        label.TextColor3=Color3.fromRGB(235,247,255)
        label.TextSize=8
        label.ZIndex=5
        label.Parent=node
    end

    local inner=Instance.new("Frame")
    inner.Name="WheelHub"
    inner.AnchorPoint=Vector2.new(0.5,0.5)
    inner.Position=UDim2.fromOffset(center,center)
    inner.Size=UDim2.fromOffset(54,54)
    inner.BackgroundColor3=Color3.fromRGB(5,13,24)
    inner.BorderSizePixel=0
    inner.ZIndex=6
    inner.Parent=disc
    local innerCorner=Instance.new("UICorner")
    innerCorner.CornerRadius=UDim.new(1,0)
    innerCorner.Parent=inner
    local innerStroke=Instance.new("UIStroke")
    innerStroke.Color=Color3.fromRGB(75,190,225)
    innerStroke.Thickness=2
    innerStroke.Parent=inner
    local hub=Instance.new("TextLabel")
    hub.BackgroundTransparency=1
    hub.Size=UDim2.fromScale(1,1)
    hub.Font=Enum.Font.GothamBold
    hub.Text="SXB"
    hub.TextColor3=Color3.fromRGB(160,225,255)
    hub.TextSize=13
    hub.ZIndex=7
    hub.Parent=inner

    local returnButton=Instance.new("TextButton")
    returnButton.AnchorPoint=Vector2.new(0.5,1)
    returnButton.Position=UDim2.new(0.5,0,1,0)
    returnButton.Size=UDim2.fromOffset(128,34)
    returnButton.BackgroundColor3=Color3.fromRGB(40,57,75)
    returnButton.BorderSizePixel=0
    returnButton.Font=Enum.Font.GothamBold
    returnButton.Text="RETURN"
    returnButton.TextColor3=Color3.new(1,1,1)
    returnButton.TextSize=12
    returnButton.Parent=wheelFrame
    local returnCorner=Instance.new("UICorner")
    returnCorner.CornerRadius=UDim.new(0,8)
    returnCorner.Parent=returnButton
    returnButton.Activated:Connect(cancelPendingConsciousness)

    TweenService:Create(wheelFrame,TweenInfo.new(0.72,Enum.EasingStyle.Back,Enum.EasingDirection.Out),{
        Position=UDim2.new(wheelTargetX,0,0.5,0)
    }):Play()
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
