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
local activeBody = nil
local activeHumanoid = nil
local activeMoveConnection = nil
local activeJumpConnection = nil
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
    -- The shell opening is local -Z; face it toward the player who built it.
    return CFrame.lookAt(position + Vector3.new(0, 0.1, 0), root.Position)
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
    return cf * CFrame.new(0, pivotY, 0)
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
                if nearest.occupant then nearest.occupant:Destroy() end
                nearest.model:Destroy()
                if currentShell == nearest then currentShell = nil end
                for i = #shells, 1, -1 do
                    if shells[i] == nearest then table.remove(shells, i) end
                end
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

local function startControlling(body)
    local hum = body and body:FindFirstChildOfClass("Humanoid")
    local root = getRoot(body)
    if not hum or not root then return false end

    if activeMoveConnection then activeMoveConnection:Disconnect() end
    if activeJumpConnection then activeJumpConnection:Disconnect() end

    for _, d in ipairs(body:GetDescendants()) do
        if d:IsA("BasePart") then
            d.Anchored = false
            d.CanCollide = (d.Name == "HumanoidRootPart")
            d.CanTouch = false
            d.CanQuery = false
        end
    end
    hum.PlatformStand = false
    hum.Sit = false
    hum.AutoRotate = true
    hum:ChangeState(Enum.HumanoidStateType.GettingUp)

    local playerScripts = player:WaitForChild("PlayerScripts")
    local playerModule = playerScripts:FindFirstChild("PlayerModule")
    local controls
    if playerModule then
        local ok, module = pcall(require, playerModule)
        if ok and module.GetControls then controls = module:GetControls() end
    end
    if controls then
        activeMoveConnection = RunService.RenderStepped:Connect(function()
            if hum.Parent and body.Parent then
                hum:Move(controls:GetMoveVector(), true)
            end
        end)
    end
    activeJumpConnection = UserInputService.JumpRequest:Connect(function()
        if hum.Parent and body.Parent then hum.Jump = true end
    end)
    activeBody, activeHumanoid = body, hum
    camera.CameraType = Enum.CameraType.Custom
    camera.CameraSubject = hum
    return true
end

local function storeBodyInShell(record, body)
    if not record or not body then return end
    if record.occupant and record.occupant ~= body then record.occupant:Destroy() end
    body.Parent = record.model
    local target = record.cf * CFrame.new(0, 1.2, 0)
    body:PivotTo(target)
    for _, d in ipairs(body:GetDescendants()) do
        if d:IsA("BasePart") then
            d.Anchored = true
            d.CanCollide = false
            d.CanTouch = false
            d.CanQuery = false
            d.AssemblyLinearVelocity = Vector3.zero
            d.AssemblyAngularVelocity = Vector3.zero
        end
    end
    record.occupant = body
    record.occupantHumanoid = body:FindFirstChildOfClass("Humanoid")
end

local function flyCameraToShell(destination, destinationBody)
    local target = destinationBody and getRoot(destinationBody) or destination.model.PrimaryPart
    if not target then return end
    local startCF = camera.CFrame
    local startPos = startCF.Position
    local skyPos = target.Position + Vector3.new(0, 150, 0)
    local skyCF = CFrame.lookAt(skyPos, target.Position)
    local rise = TweenService:Create(camera, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), {
        CFrame = skyCF
    })
    rise:Play()
    rise.Completed:Wait()
    local diveCF = CFrame.lookAt(target.Position + Vector3.new(0, 7, 13), target.Position + Vector3.new(0, 2, 0))
    local dive = TweenService:Create(camera, TweenInfo.new(1.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
        CFrame = diveCF
    })
    dive:Play()
    dive.Completed:Wait()
end

local function transferTo(sourceShell, destination)
    if transferBusy or not destination or not destination.model.Parent then return end
    transferBusy = true
    clearWheel()

    -- Always move the real Player.Character. Shell occupants are only parked visual copies.
    local character = getCharacter()
    local characterRoot = getRoot(character)
    local characterHumanoid = character and character:FindFirstChildOfClass("Humanoid")
    if not character or not characterRoot or not characterHumanoid then
        transferBusy = false
        return
    end

    local oldPivot = character:GetPivot()
    local parkedCopy = cloneBody(character, oldPivot, true)
    if not parkedCopy then
        transferBusy = false
        return
    end

    -- Leave a stationary copy exactly where the player was standing.
    if sourceShell and sourceShell.model.Parent then
        if sourceShell.occupant then sourceShell.occupant:Destroy() end
        parkedCopy.Name = "ParkedCopy_" .. player.UserId
        parkedCopy.Parent = sourceShell.model
        sourceShell.occupant = parkedCopy
        sourceShell.occupantHumanoid = parkedCopy:FindFirstChildOfClass("Humanoid")
    else
        parkedCopy.Name = "ParkedCopy_" .. player.UserId
        parkedCopy.Parent = shellFolder
    end

    -- The destination's old display copy is discarded; it is never possessed.
    if destination.occupant then
        destination.occupant:Destroy()
        destination.occupant = nil
        destination.occupantHumanoid = nil
    end

    local destinationPivot = shellStandingPivot(character, destination.cf)
    camera.CameraType = Enum.CameraType.Scriptable
    local target = destination.model.PrimaryPart
    if target then
        local skyCF = CFrame.lookAt(target.Position + Vector3.new(0, 150, 0), target.Position)
        local rise = TweenService:Create(camera, TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), {
            CFrame = skyCF
        })
        rise:Play()
        rise.Completed:Wait()

        local diveCF = CFrame.lookAt(target.Position + Vector3.new(0, 7, 13), target.Position + Vector3.new(0, 2, 0))
        local dive = TweenService:Create(camera, TweenInfo.new(1.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
            CFrame = diveCF
        })
        dive:Play()
        dive.Completed:Wait()
    end

    -- Reposition the actual character, then restore normal Roblox character control.
    character:PivotTo(destinationPivot)
    characterRoot.AssemblyLinearVelocity = Vector3.zero
    characterRoot.AssemblyAngularVelocity = Vector3.zero
    for _, d in ipairs(character:GetDescendants()) do
        if d:IsA("BasePart") then
            d.LocalTransparencyModifier = 0
            d.Anchored = false
        end
    end
    activeBody = nil
    activeHumanoid = nil
    if activeMoveConnection then activeMoveConnection:Disconnect(); activeMoveConnection = nil end
    if activeJumpConnection then activeJumpConnection:Disconnect(); activeJumpConnection = nil end
    camera.CameraType = Enum.CameraType.Custom
    camera.CameraSubject = characterHumanoid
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
