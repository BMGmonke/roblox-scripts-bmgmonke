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

                -- Eight-second cinematic camera sequence: side establishing shot, impact,
                -- shell turn, pull-out, overhead toss follow, and a low floor-level finish.
                local deleteCamera = Workspace.CurrentCamera
                local savedCameraType = deleteCamera.CameraType
                local savedCameraSubject = deleteCamera.CameraSubject
                local savedCameraCF = deleteCamera.CFrame
                deleteCamera.CameraType = Enum.CameraType.Scriptable
                local shellFocus = nearest.model:GetPivot().Position + Vector3.new(0, 3.2, 0)
                local function cameraShot(offset, lookAt, duration, style)
                    local goal = CFrame.lookAt(shellFocus + offset, lookAt or shellFocus)
                    local tween = TweenService:Create(deleteCamera, TweenInfo.new(duration, style or Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), {
                        CFrame = goal
                    })
                    tween:Play()
                    tween.Completed:Wait()
                end
                local cameraFinished = false
                task.spawn(function()
                    cameraShot(Vector3.new(8, 3.5, 10), shellFocus, 0.9)
                    cameraShot(Vector3.new(4.5, 2.2, 5.5), shellFocus, 0.65, Enum.EasingStyle.Quart)
                    cameraShot(Vector3.new(-5, 3.2, 6), shellFocus, 0.8)
                    cameraShot(Vector3.new(-3, 2.1, 4.5), shellFocus + Vector3.new(0, 1, 0), 1.0)
                    cameraShot(Vector3.new(2, 5.5, 7), shellFocus, 1.0)
                    cameraShot(Vector3.new(0, 10, 3), shellFocus, 1.15)
                    cameraShot(Vector3.new(-4, 1.2, 5), shellFocus - Vector3.new(0, 1.5, 0), 1.1)
                    cameraShot(Vector3.new(0, 2.2, 8), shellFocus, 1.0)
                    cameraFinished = true
                end)

                -- Procedural right-arm smash animation (works without an uploaded animation asset).
                local shoulder
                for _, joint in ipairs(char:GetDescendants()) do
                    if joint:IsA("Motor6D") and (joint.Name == "RightShoulder" or joint.Name == "Right Shoulder") then
                        shoulder = joint
                        break
                    end
                end
                local originalC0 = shoulder and shoulder.C0
                if shoulder then
                    local windup = TweenService:Create(shoulder, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                        C0 = originalC0 * CFrame.Angles(math.rad(-105), 0, math.rad(25))
                    })
                    windup:Play()
                    windup.Completed:Wait()
                    local smash = TweenService:Create(shoulder, TweenInfo.new(0.13, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
                        C0 = originalC0 * CFrame.Angles(math.rad(65), 0, math.rad(-12))
                    })
                    smash:Play()
                    smash.Completed:Wait()
                    local recover = TweenService:Create(shoulder, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                        C0 = originalC0
                    })
                    recover:Play()
                end

                -- Side impact: knock a panel loose, then turn the chamber toward the player.
                local sidePanel = nearest.model:FindFirstChild("LeftRail")
                if sidePanel and sidePanel:IsA("BasePart") then
                    TweenService:Create(sidePanel, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
                        CFrame = sidePanel.CFrame * CFrame.new(-1.25, 0, 0) * CFrame.Angles(0, 0, math.rad(18))
                    }):Play()
                end
                local shellPivot = nearest.model:GetPivot()
                local towardPlayer = Vector3.new(root.Position.X, shellPivot.Position.Y, root.Position.Z)
                local turnedPivot = CFrame.lookAt(shellPivot.Position, towardPlayer)
                local shellMotion = Instance.new("CFrameValue")
                shellMotion.Value = shellPivot
                local shellMotionConnection = shellMotion:GetPropertyChangedSignal("Value"):Connect(function()
                    if nearest.model.Parent then nearest.model:PivotTo(shellMotion.Value) end
                end)
                local turnTween = TweenService:Create(shellMotion, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
                    Value = turnedPivot
                })
                turnTween:Play()
                turnTween.Completed:Wait()
                shellMotionConnection:Disconnect()
                shellMotion:Destroy()

                -- Pull the stored occupant out in a stylized grab/takedown beat.
                local occupant = nearest.occupant
                if occupant then
                    local occupantHumanoid = occupant:FindFirstChildOfClass("Humanoid")
                    local occupantRoot = getRoot(occupant)
                    if occupantRoot then
                        local pullStart = occupant:GetPivot()
                        local pullEnd = CFrame.lookAt(
                            root.Position + root.CFrame.LookVector * 2.1 + Vector3.new(0, -0.15, 0),
                            root.Position + root.CFrame.LookVector * 5
                        )
                        for _, part in ipairs(occupant:GetDescendants()) do
                            if part:IsA("BasePart") then
                                part.Anchored = true
                                part.CanCollide = false
                                part.CanTouch = false
                            end
                        end
                        local pullMotion = Instance.new("CFrameValue")
                        pullMotion.Value = pullStart
                        local pullConnection = pullMotion:GetPropertyChangedSignal("Value"):Connect(function()
                            if occupant.Parent then occupant:PivotTo(pullMotion.Value) end
                        end)
                        local pullTween = TweenService:Create(pullMotion, TweenInfo.new(0.42, Enum.EasingStyle.Quart, Enum.EasingDirection.In), {
                            Value = pullEnd
                        })
                        pullTween:Play()
                        pullTween.Completed:Wait()
                        pullConnection:Disconnect()
                        pullMotion:Destroy()

                        -- A forceful, non-graphic takedown followed by a toss.
                        if shoulder then
                            local grabPose = TweenService:Create(shoulder, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                                C0 = originalC0 * CFrame.Angles(math.rad(-35), 0, math.rad(-75))
                            })
                            grabPose:Play()
                            grabPose.Completed:Wait()
                        end
                        local floorPosition = root.Position + root.CFrame.LookVector * 3 + Vector3.new(0, -2.4, 0)
                        local fallPivot = CFrame.lookAt(floorPosition, floorPosition + root.CFrame.LookVector)
                        local fallMotion = Instance.new("CFrameValue")
                        fallMotion.Value = occupant:GetPivot()
                        local fallConnection = fallMotion:GetPropertyChangedSignal("Value"):Connect(function()
                            if occupant.Parent then occupant:PivotTo(fallMotion.Value) end
                        end)
                        local takedownTween = TweenService:Create(fallMotion, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
                            Value = fallPivot * CFrame.Angles(math.rad(75), 0, math.rad(12))
                        })
                        takedownTween:Play()
                        takedownTween.Completed:Wait()
                        fallConnection:Disconnect()
                        fallMotion:Destroy()

                        if occupantHumanoid then
                            occupantHumanoid.BreakJointsOnDeath = false
                            occupantHumanoid.AutoRotate = false
                            occupantHumanoid.PlatformStand = true
                            occupantHumanoid.Health = 0
                        end
                        for _, part in ipairs(occupant:GetDescendants()) do
                            if part:IsA("BasePart") then
                                part.Anchored = false
                                part.CanCollide = part.Name ~= "HumanoidRootPart"
                                part.CanTouch = false
                            end
                        end
                        if occupantRoot and occupantRoot.Parent then
                            occupantRoot.AssemblyLinearVelocity = root.CFrame.LookVector * 17 + Vector3.new(0, 7, 0)
                            occupantRoot.AssemblyAngularVelocity = Vector3.new(0, 5, 0)
                        end
                        task.wait(0.85)
                        for _, part in ipairs(occupant:GetDescendants()) do
                            if part:IsA("BasePart") then
                                TweenService:Create(part, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
                                    Transparency = 1
                                }):Play()
                            end
                        end
                        task.wait(0.5)
                        occupant:Destroy()
                    end
                end

                -- After the occupant is tossed and fades, burst the remaining shell panels outward.
                local panelTweens = {}
                for _, part in ipairs(nearest.model:GetDescendants()) do
                    if part:IsA("BasePart") then
                        local direction = (part.Position - nearest.model:GetPivot().Position)
                        if direction.Magnitude < 0.05 then direction = Vector3.new(0, 1, 0) end
                        local goal = {
                            CFrame = part.CFrame + direction.Unit * 1.8,
                            Transparency = 1,
                            Size = part.Size * 0.35
                        }
                        local tween = TweenService:Create(part, TweenInfo.new(0.38, Enum.EasingStyle.Back, Enum.EasingDirection.In), goal)
                        table.insert(panelTweens, tween)
                        tween:Play()
                    end
                end
                task.wait(0.4)
                if occupant then occupant:Destroy() end
                nearest.model:Destroy()
                if shoulder and shoulder.Parent then shoulder.C0 = originalC0 end
                if humanoid then humanoid.AutoRotate = oldAutoRotate end
                if currentShell == nearest then currentShell = nil end
                for i = #shells, 1, -1 do
                    if shells[i] == nearest then table.remove(shells, i) end
                end
                -- Keep the final floor-level shot long enough to complete the full 8-second beat.
                while not cameraFinished do task.wait(0.05) end
                deleteCamera.CameraType = savedCameraType
                deleteCamera.CameraSubject = savedCameraSubject
                if savedCameraType == Enum.CameraType.Scriptable then
                    deleteCamera.CFrame = savedCameraCF
                end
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
