local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Debris = game:GetService("Debris")
local HttpService = game:GetService("HttpService")
local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

-- Safe helper: parse numbers (supports scientific notation)
local function parseNumber(s)
    if type(s) == "number" then return s end
    if type(s) ~= "string" then return nil end
    local n = tonumber(s)
    if n then return n end
    local mant, exp = s:match("^([+-]?%d*%.?%d+)[eE]([+-]?%d+)$")
    if mant and exp then
        local mn = tonumber(mant)
        local e = tonumber(exp)
        if mn and e then return mn * (10 ^ e) end
    end
    return nil
end

-- DEFAULTS
local DEFAULTS = {
    mode = "Velocity",
    speed = 90,
    duration = 0.18,
    smoothing = 8,
    rampTime = 0.06,
    airControl = 0.6,
    strafeStrength = 60,
    cs2Mode = false,
    acceleration = 400,
    maxForce = 1e5,
    impulseStrength = 60,
    maxAirSpeed = 150,
    enableMaxAirSpeed = true,
    alignResponsiveness = 50,
    alignMaxForce = 1e5,
    playerESP = false,
    gravity = (workspace and workspace.Gravity) or 196.2,
    gravityHelper = false,
}

local settings = {}
for k,v in pairs(DEFAULTS) do settings[k] = v end

-- Aim defaults
settings.aimHelper = false
settings.aimTargetPart = "HumanoidRootPart"
settings.aimStrength = 0.9
settings.aimSpeed = 10
settings.aimFOV = 90
settings.aimBindMode = "Hold" -- Hold, Toggle, None
settings.aimBind = nil
settings.aimWallCheck = true

-- Pull bind defaults
settings.pullBindMode = "Hold" -- Hold, Toggle, None
settings.pullBind = nil

-- AutoJump defaults
settings.autoJump = false
settings.autoJumpInterval = 0.18

-- ModeActive states (added Advanced)
local modeActiveStates = {"Basic", "IdleDelayed", "Smart", "Advanced"}
local modeActiveIndex = 1
local modeActive = modeActiveStates[modeActiveIndex]
local idleDelay = 0.5 -- seconds for IdleDelayed
local lastMoveTime = 0
local moveThreshold = 0.5 -- movement threshold

-- Runtime flags
local enabled = false
local originalGravityGlobal = nil

-- Owner exclude for ESP (if available)
local ownerUserId = nil
pcall(function()
    if type(game.CreatorId) == "number" and game.CreatorId > 0 then ownerUserId = game.CreatorId end
end)

-- UI root
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "JumpPullGui"
screenGui.ResetOnSpawn = false
screenGui.Parent = playerGui

local root = Instance.new("Frame")
root.Name = "JP_Root"
root.AnchorPoint = Vector2.new(0.5, 0)
root.Position = UDim2.new(0.5,0,0.04,0)
root.Size = UDim2.new(0.36,0,0.28,0)
root.BackgroundTransparency = 0.12
root.BackgroundColor3 = Color3.fromRGB(28,28,28)
root.BorderSizePixel = 0
root.Active = true
root.Draggable = true
root.Parent = screenGui

local UIS = Instance.new("UIScale", root)
UIS.Scale = 1
local function updateUIScale()
    local cam = workspace.CurrentCamera
    local view = (cam and cam.ViewportSize) or Vector2.new(1280,720)
    local minSide = math.min(view.X, view.Y)
    UIS.Scale = math.clamp(minSide / 1000, 0.62, 1.15)
end
updateUIScale()
if workspace.CurrentCamera then
    workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateUIScale)
end

local padding = Instance.new("UIPadding", root)
padding.PaddingLeft = UDim.new(0,8)
padding.PaddingTop = UDim.new(0,8)
padding.PaddingRight = UDim.new(0,8)
padding.PaddingBottom = UDim.new(0,8)

local layout = Instance.new("UIListLayout", root)
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0,4)

local function newRow(h)
    local f = Instance.new("Frame")
    f.Size = UDim2.new(1,0,0,h or 28)
    f.BackgroundTransparency = 1
    f.Parent = root
    return f
end

local function newLabel(parent, txt)
    local lbl = Instance.new("TextLabel")
    lbl.Size = UDim2.new(0.56,0,1,0)
    lbl.BackgroundTransparency = 1
    lbl.Font = Enum.Font.SourceSans
    lbl.TextSize = 14
    lbl.TextScaled = true
    lbl.TextXAlignment = Enum.TextXAlignment.Left
    lbl.TextColor3 = Color3.fromRGB(230,230,230)
    lbl.Text = txt
    lbl.Parent = parent
    return lbl
end

local function newBox(parent, default)
    local b = Instance.new("TextBox")
    b.AnchorPoint = Vector2.new(1,0.5)
    b.Position = UDim2.new(1,0,0.5,0)
    b.Size = UDim2.new(0.40,0,0.78,0)
    b.BackgroundTransparency = 0.12
    b.BackgroundColor3 = Color3.fromRGB(20,20,20)
    b.Font = Enum.Font.SourceSans
    b.TextSize = 14
    b.TextScaled = true
    b.ClearTextOnFocus = false
    b.TextColor3 = Color3.fromRGB(240,240,240)
    b.Text = tostring(default)
    b.PlaceholderText = tostring(default)
    b.Parent = parent
    return b
end

-- Header & status
local title = Instance.new("TextLabel", root)
title.Size = UDim2.new(1,0,0,20)
title.BackgroundTransparency = 1
title.Font = Enum.Font.SourceSansBold
title.TextSize = 16
title.TextScaled = true
title.Text = "JumpPull — Modified (fixed)"
title.TextColor3 = Color3.fromRGB(240,240,240)

local statusRow = newRow(28)
local statusLabel = newLabel(statusRow, "Enabled: OFF")
local toggleBtn = Instance.new("TextButton")
toggleBtn.AnchorPoint = Vector2.new(1,0.5)
toggleBtn.Position = UDim2.new(1,0,0.5,0)
toggleBtn.Size = UDim2.new(0.36,0,0.9,0)
toggleBtn.Font = Enum.Font.SourceSansBold
toggleBtn.TextScaled = true
toggleBtn.BackgroundColor3 = Color3.fromRGB(180,40,40)
toggleBtn.TextColor3 = Color3.new(1,1,1)
toggleBtn.Text = "OFF"
toggleBtn.Parent = statusRow

local function updateToggleUI()
    if enabled then
        statusLabel.Text = "Enabled: ON"
        toggleBtn.Text = "ON"
        toggleBtn.BackgroundColor3 = Color3.fromRGB(40,160,40)
    else
        statusLabel.Text = "Enabled: OFF"
        toggleBtn.Text = "OFF"
        toggleBtn.BackgroundColor3 = Color3.fromRGB(170,40,40)
    end
end

-- Mode selection
local modeRow = newRow()
newLabel(modeRow, "Mode")
local modeBtn = Instance.new("TextButton")
modeBtn.AnchorPoint = Vector2.new(1,0.5)
modeBtn.Position = UDim2.new(1,0,0.5,0)
modeBtn.Size = UDim2.new(0.36,0,0.84,0)
modeBtn.Font = Enum.Font.SourceSansBold
modeBtn.TextScaled = true
modeBtn.Parent = modeRow
local MODES = {
    "Velocity","VectorForce","LinearVelocity",
    "AlignPosition","AlignOrientation","AttachmentForce",
    "AirAccel","MouseBoost","Impulse","RelativeForce",
    "OrbitBoost","BurstForce","WorkspaceGravity"
}
local function updateModeUI()
    modeBtn.Text = settings.mode
end
updateModeUI()
modeBtn.MouseButton1Click:Connect(function()
    local idx = 1
    for i,v in ipairs(MODES) do if v == settings.mode then idx = i; break end end
    local nextIdx = (idx % #MODES) + 1
    settings.mode = MODES[nextIdx]
    updateModeUI()
end)

-- ModeActive UI
local modeActiveRow = newRow()
local mLabel = newLabel(modeActiveRow, "ModeActive")
local modeActiveBtn = Instance.new("TextButton")
modeActiveBtn.AnchorPoint = Vector2.new(1,0.5)
modeActiveBtn.Position = UDim2.new(1,0,0.5,0)
modeActiveBtn.Size = UDim2.new(0.36,0,0.84,0)
modeActiveBtn.Font = Enum.Font.SourceSansBold
modeActiveBtn.TextScaled = true
modeActiveBtn.Parent = modeActiveRow

local idleDelayRow = newRow()
newLabel(idleDelayRow, "IdleDelay (s)")
local idleDelayBox = newBox(idleDelayRow, idleDelay)

local function updateModeActiveUI()
    modeActive = modeActiveStates[modeActiveIndex]
    modeActiveBtn.Text = modeActive
end
updateModeActiveUI()
modeActiveBtn.MouseButton1Click:Connect(function()
    modeActiveIndex = (modeActiveIndex % #modeActiveStates) + 1
    updateModeActiveUI()
end)
idleDelayBox.FocusLost:Connect(function()
    local v = parseNumber(idleDelayBox.Text)
    if v and v >= 0 then idleDelay = v; idleDelayBox.Text = tostring(idleDelay)
    else idleDelayBox.Text = tostring(idleDelay) end
end)

local controlSpecs = {
    {key="speed", label="Speed", d=DEFAULTS.speed},
    {key="duration", label="Duration", d=DEFAULTS.duration},
    {key="smoothing", label="Smoothing", d=DEFAULTS.smoothing},
    {key="rampTime", label="RampTime", d=DEFAULTS.rampTime},
    {key="airControl", label="AirControl", d=DEFAULTS.airControl},
    {key="strafeStrength", label="CS2 Strafe", d=DEFAULTS.strafeStrength},
    {key="acceleration", label="Acceleration", d=DEFAULTS.acceleration},
    {key="maxForce", label="MaxForce", d=DEFAULTS.maxForce},
    {key="impulseStrength", label="ImpulseStrength", d=DEFAULTS.impulseStrength},
    {key="maxAirSpeed", label="MaxAirSpeed", d=DEFAULTS.maxAirSpeed},
    {key="alignResponsiveness", label="AlignResponsiveness", d=DEFAULTS.alignResponsiveness},
    {key="alignMaxForce", label="AlignMaxForce", d=DEFAULTS.alignMaxForce},
    {key="gravity", label="Gravity", d=DEFAULTS.gravity},
}
local controls = {}
for _, spec in ipairs(controlSpecs) do
    local r = newRow()
    local lbl = newLabel(r, spec.label)
    local box = newBox(r, spec.d)
    controls[spec.key] = {row = r, box = box}
    r.Visible = false
end

-- Toggles row
local cs2Row = newRow(); newLabel(cs2Row, "CS2-Mode")
local cs2Btn = Instance.new("TextButton"); cs2Btn.AnchorPoint = Vector2.new(1,0.5)
cs2Btn.Position = UDim2.new(1,0,0.5,0); cs2Btn.Size = UDim2.new(0.36,0,0.84,0)
cs2Btn.Font = Enum.Font.SourceSansBold; cs2Btn.TextScaled = true; cs2Btn.Parent = cs2Row

local maxAirRow = newRow(); newLabel(maxAirRow, "Clamp MaxAir")
local maxAirBtn = Instance.new("TextButton"); maxAirBtn.AnchorPoint = Vector2.new(1,0.5)
maxAirBtn.Position = UDim2.new(1,0,0.5,0); maxAirBtn.Size = UDim2.new(0.36,0,0.84,0)
maxAirBtn.Font = Enum.Font.SourceSansBold; maxAirBtn.TextScaled = true; maxAirBtn.Parent = maxAirRow

local espRow = newRow(); newLabel(espRow, "PlayerESP")
local espBtn = Instance.new("TextButton"); espBtn.AnchorPoint = Vector2.new(1,0.5)
espBtn.Position = UDim2.new(1,0,0.5,0); espBtn.Size = UDim2.new(0.36,0,0.84,0)
espBtn.Font = Enum.Font.SourceSansBold; espBtn.TextScaled = true; espBtn.Parent = espRow

local gravityRow = newRow(); newLabel(gravityRow, "Gravity Helper")
local gravityBtn = Instance.new("TextButton"); gravityBtn.AnchorPoint = Vector2.new(1,0.5)
gravityBtn.Position = UDim2.new(1,0,0.5,0); gravityBtn.Size = UDim2.new(0.36,0,0.84,0)
gravityBtn.Font = Enum.Font.SourceSansBold; gravityBtn.TextScaled = true; gravityBtn.Parent = gravityRow

local function updateCS2UI() cs2Btn.Text = (settings.cs2Mode and "ON") or "OFF"; cs2Btn.BackgroundColor3 = settings.cs2Mode and Color3.fromRGB(40,160,40) or Color3.fromRGB(170,40,40) end
local function updateMaxAirUI() maxAirBtn.Text = (settings.enableMaxAirSpeed and "ON") or "OFF"; maxAirBtn.BackgroundColor3 = settings.enableMaxAirSpeed and Color3.fromRGB(40,160,40) or Color3.fromRGB(170,40,40) end
local function updateESPUI() espBtn.Text = (settings.playerESP and "ON") or "OFF"; espBtn.BackgroundColor3 = settings.playerESP and Color3.fromRGB(40,160,40) or Color3.fromRGB(170,40,40) end

cs2Btn.MouseButton1Click:Connect(function() settings.cs2Mode = not settings.cs2Mode; updateCS2UI() end)
maxAirBtn.MouseButton1Click:Connect(function() settings.enableMaxAirSpeed = not settings.enableMaxAirSpeed; updateMaxAirUI() end)
espBtn.MouseButton1Click:Connect(function() settings.playerESP = not settings.playerESP; updateESPUI() end)

-- AutoJump UI
local autoJumpRow = newRow()
newLabel(autoJumpRow, "AutoJump")
local autoJumpBtn = Instance.new("TextButton")
autoJumpBtn.AnchorPoint = Vector2.new(1,0.5)
autoJumpBtn.Position = UDim2.new(1,0,0.5,0)
autoJumpBtn.Size = UDim2.new(0.28,0,0.84,0)
autoJumpBtn.Font = Enum.Font.SourceSansBold
autoJumpBtn.TextScaled = true
autoJumpBtn.Parent = autoJumpRow
local autoJumpIntervalBox = newBox(autoJumpRow, settings.autoJumpInterval)
local autoJumpRunning = false

local function updateAutoJumpUI()
    autoJumpBtn.Text = settings.autoJump and "ON" or "OFF"
    autoJumpBtn.BackgroundColor3 = settings.autoJump and Color3.fromRGB(40,160,40) or Color3.fromRGB(170,40,40)
end
updateAutoJumpUI()

autoJumpBtn.MouseButton1Click:Connect(function()
    settings.autoJump = not settings.autoJump
    pcall(function() player:SetAttribute("JP_AutoJump", settings.autoJump) end)
    updateAutoJumpUI()
    if settings.autoJump and not autoJumpRunning then
        autoJumpRunning = true
        task.spawn(function()
            while settings.autoJump do
                local char = player.Character
                local humanoid = char and char:FindFirstChild("Humanoid")
                if humanoid and humanoid.Health > 0 then
                    if humanoid.FloorMaterial ~= Enum.Material.Air then
                        humanoid.Jump = true
                    end
                end
                local inter = parseNumber(autoJumpIntervalBox.Text) or settings.autoJumpInterval
                task.wait(math.max(0.05, inter))
            end
            autoJumpRunning = false
        end)
    end
end)

autoJumpIntervalBox.FocusLost:Connect(function()
    local v = parseNumber(autoJumpIntervalBox.Text)
    if v and v > 0 then settings.autoJumpInterval = v; autoJumpIntervalBox.Text = tostring(v)
    else autoJumpIntervalBox.Text = tostring(settings.autoJumpInterval) end
end)

-- Highlights for ESP
local highlights = {}
local function createHighlightForPlayer(p)
    if not p or p == player then return end
    if ownerUserId and p.UserId == ownerUserId then return end
    local uid = p.UserId
    local existing = highlights[uid]
    if existing and existing.hl and existing.hl.Parent == workspace then
        local ch = p.Character
        pcall(function() existing.hl.Adornee = ch end)
        existing.player = p
        return
    end
    local ok, hl = pcall(function()
        local h = Instance.new("Highlight")
        h.Name = "_JP_Highlight_"..tostring(uid)
        h.Parent = workspace
        h.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
        h.FillTransparency = 0.6
        h.OutlineTransparency = 0.4
        return h
    end)
    if not ok or not hl then return end
    highlights[uid] = {hl = hl, player = p}
    local ch = p.Character
    if ch then pcall(function() hl.Adornee = ch end) end
end

local function removeHighlightForPlayer(p)
    if not p then return end
    local uid = p.UserId
    local rec = highlights[uid]
    if rec and rec.hl then pcall(function() rec.hl:Destroy() end) end
    highlights[uid] = nil
end

local espLoopRunning = false
local function startESPLoop()
    if espLoopRunning then return end
    espLoopRunning = true
    task.spawn(function()
        while espLoopRunning do
            if settings.playerESP then
                for _,p in ipairs(Players:GetPlayers()) do
                    if p ~= player and (not ownerUserId or p.UserId ~= ownerUserId) then
                        createHighlightForPlayer(p)
                        local rec = highlights[p.UserId]
                        if rec and rec.hl then
                            local ch = p.Character
                            if ch and rec.hl.Adornee ~= ch then pcall(function() rec.hl.Adornee = ch end) end
                        end
                    end
                end
            else
                for uid,rec in pairs(highlights) do
                    pcall(function() if rec.hl then rec.hl.Adornee = nil end end)
                end
            end
            task.wait(0.5)
        end
    end)
end

local function stopESPLoop()
    espLoopRunning = false
end

local function managePlayerESP()
    if settings.playerESP then startESPLoop() else stopESPLoop() for uid,_ in pairs(highlights) do local rec = highlights[uid] if rec and rec.player then removeHighlightForPlayer(rec.player) end end end
end

-- Character attach & burst logic
local charState = {}
local function cleanupCharState(st)
    if not st then return end
    pcall(function()
        if st.vAttach and st.vAttach.Parent then st.vAttach:Destroy() end
        if st.vForce and st.vForce.Parent then st.vForce:Destroy() end
        if st.lv and st.lv.Parent then st.lv:Destroy() end
        if st.alignTarget and st.alignTarget.Parent then st.alignTarget:Destroy() end
        if st.align and st.align.Parent then st.align:Destroy() end
        if st._continuousToggleConn then
            pcall(function() st._continuousToggleConn:Disconnect() end)
            st._continuousToggleConn = nil
        end
    end)
end

local gravityEnabled = settings.gravityHelper
local function applyGlobalGravityOnIfNeeded()
    if gravityEnabled then
        pcall(function() workspace.Gravity = tonumber(settings.gravity) or DEFAULTS.gravity end)
    end
end

local function toggleGravityEnabled(val)
    gravityEnabled = (val ~= nil) and val or not gravityEnabled
    if gravityEnabled then
        if not originalGravityGlobal then pcall(function() originalGravityGlobal = workspace.Gravity end) end
        pcall(function() workspace.Gravity = tonumber(settings.gravity) or DEFAULTS.gravity end)
    else
        if originalGravityGlobal then pcall(function() workspace.Gravity = originalGravityGlobal end) originalGravityGlobal = nil end
    end
    pcall(function() player:SetAttribute("JP_GravityHelper", gravityEnabled) end)
    gravityBtn.Text = gravityEnabled and "ON" or "OFF"
    gravityBtn.BackgroundColor3 = gravityEnabled and Color3.fromRGB(40,160,40) or Color3.fromRGB(170,40,40)
end

local function trackMovement(hrp, humanoid)
    if not hrp then return end
    lastMoveTime = tick()
    local conn
    conn = RunService.Heartbeat:Connect(function()
        if not hrp or not hrp.Parent then conn:Disconnect(); return end
        local v = hrp.Velocity and hrp.Velocity.Magnitude or 0
        if v > moveThreshold then lastMoveTime = tick() end
    end)
    return conn
end

-- Bind flags
local aimActiveToggle = false
local pullActiveToggle = false
local pullHoldActive = false
local waitingForAimBind = false
local waitingForPullBind = false

-- Attach to character (major function)
local function attachToCharacter(character)
    if not character then return end
    cleanupCharState(charState[character])
    local humanoid = character:FindFirstChild("Humanoid") or character:WaitForChild("Humanoid", 2)
    local hrp = character:FindFirstChild("HumanoidRootPart") or character:WaitForChild("HumanoidRootPart", 2)
    if not humanoid or not hrp then return end

    local state = { hrp = hrp, humanoid = humanoid }
    charState[character] = state

    -- reattach ESP highlights
    for uid,rec in pairs(highlights) do
        if rec.player and rec.player.Character == character then pcall(function() rec.hl.Adornee = character end) end
    end

    local function createAttach()
        local a = Instance.new("Attachment")
        a.Name = "_JP_Att"
        a.Parent = hrp
        return a
    end

    -- applyBurst: performs the pull impulse based on selected mode
    local function applyBurst()
        -- ModeActive gating logic:
        if modeActive == "IdleDelayed" then
            local now = tick()
            if now - lastMoveTime >= idleDelay then return end
        elseif modeActive == "Smart" then
            local now = tick()
            local movingNow = false
            pcall(function()
                if humanoid.MoveDirection and humanoid.MoveDirection.Magnitude > 0.1 then movingNow = true end
                if hrp.Velocity and hrp.Velocity.Magnitude > moveThreshold then movingNow = true end
            end)
            if not movingNow and (now - lastMoveTime >= idleDelay) then return end
        elseif modeActive == "Advanced" then
            -- Advanced: allow even while idle, but require enabled and no other constraints
            -- (This mode exists so Smart doesn't replace Advanced)
        elseif modeActive == "Basic" then
            -- Basic: default behaviour (allow on jump if enabled)
        end

        if not enabled then return end
        if state._debounce then return end
        state._debounce = true

        local startTime = tick()
        local okMass, mass = pcall(function() return hrp:GetMass() end)
        if not okMass then mass = 1 end

        local mode = settings.mode

        if (mode == "VectorForce" or mode == "AttachmentForce" or mode == "AirAccel" or mode == "RelativeForce" or mode == "BurstForce") and not state.vForce then
            local attach = createAttach()
            local vf = Instance.new("VectorForce")
            vf.Name = "_JP_VectorForce"
            vf.Attachment0 = attach
            vf.RelativeTo = Enum.ActuatorRelativeTo.World
            vf.ApplyAtCenterOfMass = true
            vf.Parent = hrp
            state.vAttach = attach
            state.vForce = vf
        end

        if mode == "LinearVelocity" and not state.lv then
            local a = createAttach()
            local lv = Instance.new("LinearVelocity")
            lv.Name = "_JP_LinearVelocity"
            lv.Attachment0 = a
            lv.RelativeTo = Enum.ActuatorRelativeTo.World
            lv.VectorVelocity = Vector3.new(0,0,0)
            pcall(function() lv.MaxForce = Vector3.new(settings.maxForce, settings.maxForce, settings.maxForce) end)
            lv.Parent = hrp
            state.lv = lv
            state.vAttach = a
        end

        if (mode == "AlignPosition" or mode == "AlignOrientation") and not state.align then
            local a = createAttach()
            local target = Instance.new("Part")
            target.Size = Vector3.new(1,1,1)
            target.Transparency = 1
            target.CanCollide = false
            target.Anchored = true
            target.CFrame = hrp.CFrame
            target.Parent = workspace
            Debris:AddItem(target, (parseNumber(settings.duration) or settings.duration) + 1)
            local a2 = Instance.new("Attachment", target)
            if mode == "AlignPosition" then
                local ap = Instance.new("AlignPosition")
                ap.Attachment0 = a
                ap.Attachment1 = a2
                ap.Responsiveness = settings.alignResponsiveness
                ap.MaxForce = settings.alignMaxForce
                ap.Parent = hrp
                state.align = ap
            else
                local ao = Instance.new("AlignOrientation")
                ao.Attachment0 = a
                ao.Attachment1 = a2
                ao.Responsiveness = settings.alignResponsiveness
                ao.MaxTorque = settings.alignMaxForce
                ao.Parent = hrp
                state.align = ao
            end
            state.alignTarget = target
            state.vAttach = a
        end

        -- WorkspaceGravity temporary change
        local originalGravity = nil
        if mode == "WorkspaceGravity" then
            pcall(function() originalGravity = workspace.Gravity end)
            pcall(function() workspace.Gravity = tonumber(settings.gravity) or DEFAULTS.gravity end)
        end

        applyGlobalGravityOnIfNeeded()

        -- Main runner
        local conn
        conn = RunService.Heartbeat:Connect(function(dt)
            if not hrp or not hrp.Parent then
                if conn then conn:Disconnect() end
                state._debounce = false
                return
            end

            local now = tick()
            local elapsed = now - startTime
            local progress = (settings.rampTime > 0) and math.clamp(elapsed / settings.rampTime, 0, 1) or 1
            local look = hrp.CFrame.LookVector
            local forward = Vector3.new(look.X, 0, look.Z)
            if forward.Magnitude == 0 then forward = Vector3.new(0,0,1) end
            forward = forward.Unit
            local desired = forward * (parseNumber(settings.speed) or settings.speed)
            local curVel = hrp.Velocity

            -- CS2-style strafing in-air
            if settings.cs2Mode and humanoid and humanoid.FloorMaterial == Enum.Material.Air then
                local right = hrp.CFrame.RightVector
                local lateral = Vector3.new(0,0,0)
                if UserInputService:IsKeyDown(Enum.KeyCode.A) then lateral = lateral - right end
                if UserInputService:IsKeyDown(Enum.KeyCode.D) then lateral = lateral + right end
                local ok, delta = pcall(function() return UserInputService:GetMouseDelta() end)
                local mdx = (ok and delta and type(delta.X) == "number") and delta.X or 0
                if math.abs(mdx) > 0 then lateral = lateral + right * (mdx * 0.12) end
                if lateral.Magnitude > 0 then
                    lateral = lateral.Unit * (parseNumber(settings.strafeStrength) or settings.strafeStrength)
                    desired = desired + lateral
                end
            end

            -- Air control / preserve vertical velocity
            if humanoid and humanoid.FloorMaterial == Enum.Material.Air then
                local airCtrl = parseNumber(settings.airControl) or settings.airControl
                desired = Vector3.new(desired.X * airCtrl, curVel.Y, desired.Z * airCtrl)
            else
                desired = Vector3.new(desired.X, curVel.Y, desired.Z)
            end

            local function clampHorizontal(vec, maxSpeed)
                local h = Vector3.new(vec.X, 0, vec.Z)
                local mag = h.Magnitude
                if mag <= maxSpeed then return vec end
                local u = h.Unit * maxSpeed
                return Vector3.new(u.X, vec.Y, u.Z)
            end

            -- Mode-specific handling
            if settings.mode == "Velocity" then
                local smooth = parseNumber(settings.smoothing) or settings.smoothing
                local t = math.clamp(dt * smooth + progress * 0.5, 0, 1)
                local nv = curVel:Lerp(desired, t)
                if settings.enableMaxAirSpeed then nv = clampHorizontal(nv, parseNumber(settings.maxAirSpeed) or settings.maxAirSpeed) end
                pcall(function() hrp.Velocity = Vector3.new(nv.X, desired.Y, nv.Z) end)

            elseif settings.mode == "VectorForce" and state.vForce then
                local dv = (desired - curVel)
                local f = Vector3.new(dv.X * mass / math.max(dt,1e-6), dv.Y * mass / math.max(dt,1e-6), dv.Z * mass / math.max(dt,1e-6))
                local mf = parseNumber(settings.maxForce) or settings.maxForce
                if f.Magnitude > mf then f = f.Unit * mf end
                pcall(function() state.vForce.Force = f end)

            elseif settings.mode == "AttachmentForce" and state.vForce then
                local dv = (desired - curVel)
                local f = Vector3.new(dv.X * mass * 0.8 / math.max(dt,1e-6), dv.Y * mass * 0.8 / math.max(dt,1e-6), dv.Z * mass * 0.8 / math.max(dt,1e-6))
                local mf = parseNumber(settings.maxForce) or settings.maxForce
                if f.Magnitude > mf then f = f.Unit * mf end
                pcall(function() state.vForce.Force = f end)

            elseif settings.mode == "LinearVelocity" and state.lv then
                pcall(function() state.lv.VectorVelocity = Vector3.new(desired.X, desired.Y, desired.Z) end)
                if settings.enableMaxAirSpeed then
                    local cl = clampHorizontal(hrp.Velocity, parseNumber(settings.maxAirSpeed) or settings.maxAirSpeed)
                    pcall(function() hrp.Velocity = Vector3.new(cl.X, hrp.Velocity.Y, cl.Z) end)
                end

            elseif (settings.mode == "AlignPosition" or settings.mode == "AlignOrientation") and state.align and state.alignTarget then
                state.alignTarget.CFrame = hrp.CFrame * CFrame.new(forward * ((parseNumber(settings.speed) or settings.speed) * (parseNumber(settings.duration) or settings.duration)))

            elseif settings.mode == "AirAccel" and state.vForce then
                local curFlat = Vector3.new(curVel.X,0,curVel.Z)
                local need = Vector3.new(desired.X,0,desired.Z) - curFlat
                local accel = (need.Magnitude > 0) and need.Unit * math.min(parseNumber(settings.acceleration) or settings.acceleration, need.Magnitude / math.max((parseNumber(settings.duration) or settings.duration) - elapsed, 1e-6)) or Vector3.new(0,0,0)
                local force = Vector3.new(accel.X * mass, 0, accel.Z * mass)
                local mf = parseNumber(settings.maxForce) or settings.maxForce
                if force.Magnitude > mf then force = force.Unit * mf end
                pcall(function() state.vForce.Force = Vector3.new(force.X,0,force.Z) end)

            elseif settings.mode == "MouseBoost" then
                local ok, delta = pcall(function() return UserInputService:GetMouseDelta() end)
                local mdx = (ok and delta and type(delta.X) == "number") and delta.X or 0
                if math.abs(mdx) > 0 then
                    local boost = hrp.CFrame.RightVector * (mdx * (parseNumber(settings.impulseStrength) or settings.impulseStrength) * 0.01 * mass)
                    pcall(function() if hrp and hrp:IsA("BasePart") then hrp:ApplyImpulse(boost) end end)
                end

            elseif settings.mode == "Impulse" then
                if elapsed < math.max(dt,1/60) then
                    local imp = forward * ((parseNumber(settings.impulseStrength) or settings.impulseStrength) * mass)
                    pcall(function() if hrp and hrp:IsA("BasePart") then hrp:ApplyImpulse(imp) end end)
                end

            elseif settings.mode == "RelativeForce" and state.vForce then
                local worldTarget = hrp.CFrame:VectorToWorldSpace(Vector3.new(forward.X * (parseNumber(settings.speed) or settings.speed), 0, forward.Z * (parseNumber(settings.speed) or settings.speed)))
                local dv = worldTarget - curVel
                local f = Vector3.new(dv.X * mass / math.max(dt,1e-6), dv.Y * mass / math.max(dt,1e-6), dv.Z * mass / math.max(dt,1e-6))
                local mf = parseNumber(settings.maxForce) or settings.maxForce
                if f.Magnitude > mf then f = f.Unit * mf end
                pcall(function() state.vForce.Force = f end)

            elseif settings.mode == "OrbitBoost" then
                local right = hrp.CFrame.RightVector
                local orbit = right * ((parseNumber(settings.impulseStrength) or settings.impulseStrength) * 0.5 * mass)
                pcall(function() if hrp and hrp:IsA("BasePart") then hrp:ApplyImpulse(orbit) end end)

            elseif settings.mode == "BurstForce" and state.vForce then
                if elapsed < math.max(dt,1/60) then
                    local burst = forward * ((parseNumber(settings.impulseStrength) or settings.impulseStrength) * 3 * mass)
                    pcall(function() state.vForce.Force = burst end)
                else
                    pcall(function() state.vForce.Force = Vector3.new(0,0,0) end)
                end

            elseif settings.mode == "WorkspaceGravity" then
                -- handled earlier
            end

            if elapsed >= (parseNumber(settings.duration) or settings.duration) then
                if conn then conn:Disconnect() end
                if state.vForce then pcall(function() state.vForce.Force = Vector3.new(0,0,0) end) end
                if state.lv then pcall(function() state.lv.VectorVelocity = Vector3.new(0, hrp.Velocity.Y, 0) end) end
                if mode == "WorkspaceGravity" and originalGravity then pcall(function() workspace.Gravity = originalGravity end) end
                state._debounce = false
                return
            end
        end)
    end

    -- Expose applyBurst
    state.applyBurst = applyBurst

    -- Jump event
    local connJump
    connJump = humanoid.Jumping:Connect(function(active)
        if active and enabled then
            pcall(function() applyBurst() end)
        end
    end)

    -- Track movement for IdleDelayed/Smart
    local moveConn = trackMovement(hrp, humanoid)
    state.moveConn = moveConn

    -- Continuous runner for pull toggle mode
    state._continuousToggleConn = RunService.Heartbeat:Connect(function()
        if pullActiveToggle and enabled then
            if character == player.Character and state and not state._debounce then
                pcall(function() state.applyBurst() end)
                task.wait((parseNumber(settings.duration) or settings.duration) + 0.05)
            end
        end
    end)

    humanoid.Died:Connect(function()
        if connJump then connJump:Disconnect() end
        if state.moveConn then state.moveConn:Disconnect() end
        cleanupCharState(state)
        charState[character] = nil
    end)
end

Players.PlayerAdded:Connect(function(p)
    p.CharacterAdded:Connect(function(ch)
        task.delay(0.05, function()
            if settings.playerESP and p ~= player and (not ownerUserId or p.UserId ~= ownerUserId) then
                createHighlightForPlayer(p)
                local rec = highlights[p.UserId]
                if rec and rec.hl then pcall(function() rec.hl.Adornee = ch end) end
            end
        end)
    end)
    p.CharacterRemoving:Connect(function(ch)
        local rec = highlights[p.UserId]
        if rec and rec.hl then pcall(function() rec.hl.Adornee = nil end) end
    end)
end)

Players.PlayerRemoving:Connect(function(p) removeHighlightForPlayer(p) end)

-- Attach local player character
player.CharacterAdded:Connect(function(c) task.wait(0.05); attachToCharacter(c) end)
if player.Character then task.spawn(function() task.wait(0.05); attachToCharacter(player.Character) end) end

-- Save/Load/Reset UI
local rowSave = newRow()
local saveBtn = Instance.new("TextButton"); saveBtn.Size = UDim2.new(0.32,0,1,0); saveBtn.Text = "Save"; saveBtn.Font = Enum.Font.SourceSansBold; saveBtn.TextScaled = true; saveBtn.Parent = rowSave
local loadBtn = Instance.new("TextButton"); loadBtn.Size = UDim2.new(0.32,0,1,0); loadBtn.Position = UDim2.new(0.34,0,0,0); loadBtn.Text = "Load"; loadBtn.Font = Enum.Font.SourceSansBold; loadBtn.TextScaled = true; loadBtn.Parent = rowSave
local resetBtn = Instance.new("TextButton"); resetBtn.Size = UDim2.new(0.32,0,1,0); resetBtn.Position = UDim2.new(0.68,0,0,0); resetBtn.Text = "Reset"; resetBtn.Font = Enum.Font.SourceSansBold; resetBtn.TextScaled = true; resetBtn.Parent = rowSave

local infoRow = newRow(18)
local infoLabel = Instance.new("TextLabel", infoRow)
infoLabel.Size = UDim2.new(1,0,1,0)
infoLabel.BackgroundTransparency = 1
infoLabel.Font = Enum.Font.SourceSans
infoLabel.TextScaled = true
infoLabel.TextColor3 = Color3.fromRGB(200,200,200)
infoLabel.Text = ""

local applyRow = newRow()
local applyBtn = Instance.new("TextButton", applyRow)
applyBtn.Size = UDim2.new(1,0,1,0)
applyBtn.Text = "Apply"
applyBtn.Font = Enum.Font.SourceSansBold
applyBtn.TextScaled = true

local function updateModeControlsVisibility()
    for _,v in pairs(controls) do v.row.Visible = false end
    maxAirRow.Visible = false; espRow.Visible = false
    controls["strafeStrength"].row.Visible = true
    controls["smoothing"].row.Visible = true
    controls["gravity"].row.Visible = true
    controls["speed"].row.Visible = true
    controls["duration"].row.Visible = true
    local m = settings.mode
    if m=="Velocity" or m=="VectorForce" or m=="AttachmentForce" or m=="BurstForce" then
        controls["smoothing"].row.Visible = true
        controls["rampTime"].row.Visible = true
    elseif m=="LinearVelocity" then
        controls["smoothing"].row.Visible = true
        controls["maxAirSpeed"].row.Visible = true
        maxAirRow.Visible = true
    elseif m=="AlignPosition" or m=="AlignOrientation" then
        controls["alignResponsiveness"].row.Visible = true
        controls["alignMaxForce"].row.Visible = true
    elseif m=="AirAccel" then
        controls["acceleration"].row.Visible = true
        controls["maxForce"].row.Visible = true
    elseif m=="MouseBoost" or m=="Impulse" or m=="OrbitBoost" or m=="BurstForce" then
        controls["impulseStrength"].row.Visible = true
    elseif m=="WorkspaceGravity" then
        controls["gravity"].row.Visible = true
    end
    cs2Row.Visible = true; espRow.Visible = true; gravityRow.Visible = true
end

local function saveSettings()
    local ok, err = pcall(function() player:SetAttribute("JumpPullSettings", HttpService:JSONEncode(settings)) end)
    infoLabel.Text = ok and "Saved" or ("Save failed: "..tostring(err))
end

local function loadSettings()
    local enc = player:GetAttribute("JumpPullSettings")
    if not enc then infoLabel.Text = "No saved settings"; return end
    local ok, dec = pcall(function() return HttpService:JSONDecode(enc) end)
    if not ok or type(dec) ~= "table" then infoLabel.Text = "Invalid saved"; return end
    for k,v in pairs(dec) do settings[k] = v end
    for key,ctl in pairs(controls) do if settings[key] ~= nil then ctl.box.Text = tostring(settings[key]) end end
    local gh = player:GetAttribute("JP_GravityHelper")
    if type(gh) == "boolean" then gravityEnabled = gh end
    updateCS2UI(); updateMaxAirUI(); updateESPUI(); updateModeUI(); updateModeControlsVisibility(); applyGlobalGravityOnIfNeeded()
    infoLabel.Text = "Loaded"
end

local function resetSettings()
    for k,v in pairs(DEFAULTS) do settings[k] = v end
    settings.aimHelper = false
    settings.aimTargetPart = "HumanoidRootPart"
    settings.aimStrength = 0.9
    settings.aimSpeed = 10
    settings.aimFOV = 90
    settings.aimBindMode = "Hold"
    settings.aimBind = nil
    settings.aimWallCheck = true
    settings.pullBindMode = "Hold"
    settings.pullBind = nil
    settings.autoJump = false
    settings.autoJumpInterval = DEFAULTS.duration
    for key,ctl in pairs(controls) do if settings[key] ~= nil then ctl.box.Text = tostring(settings[key]) end end
    updateCS2UI(); updateMaxAirUI(); updateESPUI(); updateModeUI(); updateModeControlsVisibility()
    infoLabel.Text = "Reset"
end

saveBtn.MouseButton1Click:Connect(saveSettings)
loadBtn.MouseButton1Click:Connect(loadSettings)
resetBtn.MouseButton1Click:Connect(resetSettings)

applyBtn.MouseButton1Click:Connect(function()
    for key,ctl in pairs(controls) do
        if settings[key] ~= nil then
            local val = ctl.box.Text
            local num = parseNumber(val)
            if num ~= nil then settings[key] = num else settings[key] = val end
        end
    end
    local ss = parseNumber(controls["strafeStrength"].box.Text)
    if ss then settings.strafeStrength = ss end
    settings.mode = settings.mode or DEFAULTS.mode
    updateModeUI()
    updateModeControlsVisibility()
    infoLabel.Text = string.format("Mode=%s Speed=%.1f Dur=%.2f", settings.mode, tonumber(settings.speed) or settings.speed, tonumber(settings.duration) or settings.duration)
end)

-- main toggle
toggleBtn.MouseButton1Click:Connect(function()
    enabled = not enabled
    updateToggleUI()
end)

UserInputService.InputBegan:Connect(function(i, gp)
    if gp then return end
    if i.KeyCode == Enum.KeyCode.T then
        enabled = not enabled; updateToggleUI()
    end
end)

espBtn.MouseButton1Click:Connect(function()
    settings.playerESP = not settings.playerESP
    updateESPUI()
    managePlayerESP()
    pcall(function() player:SetAttribute("JP_PlayerESP", settings.playerESP) end)
end)

gravityBtn.MouseButton1Click:Connect(function() toggleGravityEnabled() end)
updateCS2UI(); updateMaxAirUI(); updateESPUI(); updateModeControlsVisibility()

-- AIM HELPER
local cameraRef = workspace.CurrentCamera
local aimRenderConn = nil
local function getCamera()
    local cam = workspace.CurrentCamera
    if cam then cameraRef = cam end
    return cameraReference or cameraRef
end

local function getCandidates()
    local res = {}
    for _,p in ipairs(Players:GetPlayers()) do
        if p ~= player then
            local ch = p.Character
            if ch and ch.Parent then
                local part = ch:FindFirstChild(settings.aimTargetPart)
                local humanoid = ch:FindFirstChild("Humanoid")
                if part and humanoid and humanoid.Health > 0 then
                    if not (ownerUserId and p.UserId == ownerUserId) then
                        table.insert(res, {player = p, part = part, humanoid = humanoid})
                    end
                end
            end
        end
    end
    return res
end

local function wallCheck(targetPart)
    if not settings.aimWallCheck then return true end
    local cam = workspace.CurrentCamera
    if not cam then return true end
    local origin = cam.CFrame.Position
    local targetPos = targetPart.Position
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Blacklist
    local ignore = {}
    if player.Character then table.insert(ignore, player.Character) end
    if targetPart and targetPart.Parent then table.insert(ignore, targetPart.Parent) end
    params.FilterDescendantsInstances = ignore
    local dir = (targetPos - origin)
    local result = workspace:Raycast(origin, dir, params)
    if not result then return true end
    if result.Instance and result.Instance:IsDescendantOf(targetPart.Parent) then return true end
    return false
end

local function angleToTarget(targetPos)
    local cam = workspace.CurrentCamera
    if not cam then return 180 end
    local look = cam.CFrame.LookVector
    local dir = (targetPos - cam.CFrame.Position)
    if dir.Magnitude == 0 then return 0 end
    local unit = dir.Unit
    local dot = math.clamp(look:Dot(unit), -1, 1)
    return math.deg(math.acos(dot))
end

local function pickTarget()
    local cand = getCandidates()
    local best, bestScore, bestPart = nil, math.huge, nil
    local cam = workspace.CurrentCamera
    if not cam then return nil end
    for _,entry in ipairs(cand) do
        local p = entry.player
        local part = entry.part
        local ang = angleToTarget(part.Position)
        if ang <= (settings.aimFOV or 180) then
            local dist = (part.Position - cam.CFrame.Position).Magnitude
            if settings.aimWallCheck and not wallCheck(part) then
                -- blocked
            else
                local score = ang + dist * 0.01
                if score < bestScore then best = p; bestScore = score; bestPart = part end
            end
        end
    end
    return best, bestPart
end

local function startAimingLoop()
    if aimRenderConn then return end
    aimRenderConn = RunService.RenderStepped:Connect(function(dt)
        if not settings.aimHelper then return end
        local cam = workspace.CurrentCamera
        if not cam then return end
        local aimShouldRun = false
        if settings.aimBindMode == "None" then aimShouldRun = settings.aimHelper
        elseif settings.aimBindMode == "Hold" then if settings.aimBind then aimShouldRun = UserInputService:IsKeyDown(settings.aimBind) end
        elseif settings.aimBindMode == "Toggle" then aimShouldRun = aimActiveToggle end
        if not aimShouldRun then return end
        local targetPlayer, targetPart = pickTarget()
        if not targetPlayer or not targetPart then return end
        local camPos = cam.CFrame.Position
        local desired = CFrame.lookAt(camPos, targetPart.Position)
        local aimStrength = tonumber(settings.aimStrength) or settings.aimStrength or 0.9
        aimStrength = math.clamp(aimStrength, 0, 1)
        local aimSpeed = tonumber(settings.aimSpeed) or settings.aimSpeed or 10
        local t = math.clamp(1 - math.exp(-aimSpeed * dt), 0, 1)
        local mix = t * aimStrength
        if mix <= 0 then return end
        local newCFrame = cam.CFrame:Lerp(desired, mix)
        local final = CFrame.new(camPos, newCFrame.LookVector + camPos)
        pcall(function() cam.CFrame = final end)
    end)
end

local function stopAimingLoop()
    if aimRenderConn then aimRenderConn:Disconnect(); aimRenderConn = nil end
end

-- Bind capture
local function captureBindFor(which)
    if which == "aim" then
        if waitingForAimBind then return end
        waitingForAimBind = true
        infoLabel.Text = "Press key for Aim bind (Esc to clear)"
        local conn
        conn = UserInputService.InputBegan:Connect(function(inp, gp)
            if gp then return end
            if not waitingForAimBind then if conn then conn:Disconnect() end return end
            waitingForAimBind = false
            if inp.KeyCode == Enum.KeyCode.Escape then settings.aimBind = nil
            else settings.aimBind = inp.KeyCode end
            infoLabel.Text = "Aim bind set: "..(settings.aimBind and settings.aimBind.Name or "none")
            if conn then conn:Disconnect() end
        end)
    elseif which == "pull" then
        if waitingForPullBind then return end
        waitingForPullBind = true
        infoLabel.Text = "Press key for Pull bind (Esc to clear)"
        local conn
        conn = UserInputService.InputBegan:Connect(function(inp, gp)
            if gp then return end
            if not waitingForPullBind then if conn then conn:Disconnect() end return end
            waitingForPullBind = false
            if inp.KeyCode == Enum.KeyCode.Escape then settings.pullBind = nil
            else settings.pullBind = inp.KeyCode end
            infoLabel.Text = "Pull bind set: "..(settings.pullBind and settings.pullBind.Name or "none")
            if conn then conn:Disconnect() end
        end)
    end
end

-- Global input handling
UserInputService.InputBegan:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    -- Aim bind toggle
    if settings.aimBind and input.KeyCode == settings.aimBind then
        if settings.aimBindMode == "Toggle" then aimActiveToggle = not aimActiveToggle end
    end
    -- Pull bind handling
    if settings.pullBind and input.KeyCode == settings.pullBind then
        if settings.pullBindMode == "Toggle" then
            pullActiveToggle = not pullActiveToggle
        elseif settings.pullBindMode == "Hold" then
            pullHoldActive = true
            local ch = player.Character
            if ch and charState[ch] and charState[ch].applyBurst then
                pcall(function() charState[ch].applyBurst() end)
            end
        end
    end
end)

UserInputService.InputEnded:Connect(function(input, gameProcessed)
    if gameProcessed then return end
    if settings.pullBind and input.KeyCode == settings.pullBind then
        if settings.pullBindMode == "Hold" then pullHoldActive = false end
    end
end)

-- Aim monitor
task.spawn(function()
    while true do
        if settings.aimHelper then startAimingLoop() else stopAimingLoop() end
        task.wait(0.2)
    end
end)

-- BINDINGS FRAME (small movable)
local bindFrame = Instance.new("Frame")
bindFrame.Name = "BindingsConfig"
bindFrame.Size = UDim2.new(0,300,0,220)
bindFrame.Position = UDim2.new(0.65,0,0.12,0)
bindFrame.AnchorPoint = Vector2.new(0,0)
bindFrame.BackgroundColor3 = Color3.fromRGB(26,26,26)
bindFrame.BorderSizePixel = 0
bindFrame.Visible = false
bindFrame.Parent = screenGui

local bfPad = Instance.new("UIPadding", bindFrame)
bfPad.PaddingTop = UDim.new(0,8)
bfPad.PaddingLeft = UDim.new(0,8)
local bfLayout = Instance.new("UIListLayout", bindFrame)
bfLayout.SortOrder = Enum.SortOrder.LayoutOrder
bfLayout.Padding = UDim.new(0,6)

local bfTitle = Instance.new("TextLabel", bindFrame)
bfTitle.Size = UDim2.new(1,0,0,20)
bfTitle.BackgroundTransparency = 1
bfTitle.Font = Enum.Font.SourceSansBold
bfTitle.TextSize = 14
bfTitle.Text = "Bindings / Controls"
bfTitle.TextColor3 = Color3.fromRGB(230,230,230)

local function bfRow(text)
    local r = Instance.new("Frame"); r.Size = UDim2.new(1,0,0,28); r.BackgroundTransparency = 1; r.Parent = bindFrame
    local l = Instance.new("TextLabel", r)
    l.Size = UDim2.new(0.56,0,1,0)
    l.BackgroundTransparency = 1
    l.Font = Enum.Font.SourceSans
    l.TextScaled = true
    l.TextXAlignment = Enum.TextXAlignment.Left
    l.Text = text
    l.TextColor3 = Color3.fromRGB(220,220,220)
    return r
end

-- Pull bind UI in bindFrame
local pbRow = bfRow("Pull Bind")
local pullBindBtn = Instance.new("TextButton", pbRow)
pullBindBtn.AnchorPoint = Vector2.new(1,0.5)
pullBindBtn.Position = UDim2.new(1,0,0.5,0)
pullBindBtn.Size = UDim2.new(0.36,0,0.84,0)
pullBindBtn.Font = Enum.Font.SourceSans; pullBindBtn.TextScaled = true

local pullBindModeBtn = Instance.new("TextButton", pbRow)
pullBindModeBtn.AnchorPoint = Vector2.new(1,0.5)
pullBindModeBtn.Position = UDim2.new(0.66,0,0.5,0)
pullBindModeBtn.Size = UDim2.new(0.28,0,0.84,0)
pullBindModeBtn.Font = Enum.Font.SourceSans; pullBindModeBtn.TextScaled = true

local function updatePullUI()
    pullBindBtn.Text = settings.pullBind and tostring(settings.pullBind.Name) or "Not bound"
    pullBindModeBtn.Text = settings.pullBindMode or "Hold"
    pullBindBtn.BackgroundColor3 = Color3.fromRGB(50,50,50)
    pullBindModeBtn.BackgroundColor3 = Color3.fromRGB(50,50,50)
end
updatePullUI()
pullBindBtn.MouseButton1Click:Connect(function() captureBindFor("pull"); updatePullUI() end)
pullBindModeBtn.MouseButton1Click:Connect(function()
    if settings.pullBindMode == "Hold" then settings.pullBindMode = "Toggle"
    elseif settings.pullBindMode == "Toggle" then settings.pullBindMode = "None"
    else settings.pullBindMode = "Hold" end
    updatePullUI()
end)

-- Aim bind UI
local abRow = bfRow("Aim Bind")
local aimBindBtn = Instance.new("TextButton", abRow)
aimBindBtn.AnchorPoint = Vector2.new(1,0.5)
aimBindBtn.Position = UDim2.new(1,0,0.5,0)
aimBindBtn.Size = UDim2.new(0.36,0,0.84,0)
aimBindBtn.Font = Enum.Font.SourceSans; aimBindBtn.TextScaled = true

local aimBindModeBtn = Instance.new("TextButton", abRow)
aimBindModeBtn.AnchorPoint = Vector2.new(1,0.5)
aimBindModeBtn.Position = UDim2.new(0.66,0,0.5,0)
aimBindModeBtn.Size = UDim2.new(0.28,0,0.84,0)
aimBindModeBtn.Font = Enum.Font.SourceSans; aimBindModeBtn.TextScaled = true

local function updateAimBindUI()
    aimBindBtn.Text = settings.aimBind and tostring(settings.aimBind.Name) or "Not bound"
    aimBindModeBtn.Text = settings.aimBindMode or "Hold"
    aimBindBtn.BackgroundColor3 = Color3.fromRGB(50,50,50)
    aimBindModeBtn.BackgroundColor3 = Color3.fromRGB(50,50,50)
end
updateAimBindUI()
aimBindBtn.MouseButton1Click:Connect(function() captureBindFor("aim"); updateAimBindUI() end)
aimBindModeBtn.MouseButton1Click:Connect(function()
    if settings.aimBindMode == "Hold" then settings.aimBindMode = "Toggle"
    elseif settings.aimBindMode == "Toggle" then settings.aimBindMode = "None"
    else settings.aimBindMode = "Hold" end
    updateAimBindUI()
end)

-- Bindings toggle button in main UI
local bindsRow = newRow()
newLabel(bindsRow, "Bindings")
local bindsBtn = Instance.new("TextButton", bindsRow)
bindsBtn.AnchorPoint = Vector2.new(1,0.5)
bindsBtn.Position = UDim2.new(1,0,0.5,0)
bindsBtn.Size = UDim2.new(0.28,0,0.84,0)
bindsBtn.Font = Enum.Font.SourceSansBold
bindsBtn.TextScaled = true
bindsBtn.Text = "Open"
bindsBtn.Parent = bindsRow
bindsBtn.MouseButton1Click:Connect(function()
    bindFrame.Visible = not bindFrame.Visible
    bindsBtn.Text = bindFrame.Visible and "Close" or "Open"
end)

-- Save aim/bind settings
local function saveAimSettings()
    local t = {
        aimHelper = settings.aimHelper,
        aimTargetPart = settings.aimTargetPart,
        aimStrength = settings.aimStrength,
        aimSpeed = settings.aimSpeed,
        aimFOV = settings.aimFOV,
        aimBindMode = settings.aimBindMode,
        aimBind = settings.aimBind and settings.aimBind.Name or nil,
        aimWallCheck = settings.aimWallCheck,
        pullBindMode = settings.pullBindMode,
        pullBind = settings.pullBind and settings.pullBind.Name or nil,
        autoJump = settings.autoJump,
        autoJumpInterval = settings.autoJumpInterval,
    }
    pcall(function() player:SetAttribute("JP_AimSettings", HttpService:JSONEncode(t)) end)
    infoLabel.Text = "Aim+binds saved"
end

local function loadAimSettings()
    local enc = player:GetAttribute("JP_AimSettings")
    if not enc then infoLabel.Text = "No aim saved"; return end
    local ok, dec = pcall(function() return HttpService:JSONDecode(enc) end)
    if not ok or type(dec) ~= "table" then infoLabel.Text = "Invalid aim saved"; return end
    for k,v in pairs(dec) do
        if k == "aimBind" and type(v) == "string" then
            for _,kcode in pairs(Enum.KeyCode:GetEnumItems()) do if kcode.Name == v then settings.aimBind = kcode; break end end
        elseif k == "pullBind" and type(v) == "string" then
            for _,kcode in pairs(Enum.KeyCode:GetEnumItems()) do if kcode.Name == v then settings.pullBind = kcode; break end end
        else
            settings[k] = v
        end
    end
    -- update UI boxes if added earlier
    autoJumpIntervalBox.Text = tostring(settings.autoJumpInterval)
    updateAutoJumpUI()
    updatePullUI()
    updateAimBindUI()
    infoLabel.Text = "Aim+binds loaded"
end

saveBtn.MouseButton1Click:Connect(function() saveSettings(); saveAimSettings() end)
local savedAim = player:GetAttribute("JP_AimSettings")
if savedAim then pcall(loadAimSettings) end

-- initial UI fill
for key,ctl in pairs(controls) do if settings[key] ~= nil then ctl.box.Text = tostring(settings[key]) end end
updateModeControlsVisibility()
updateToggleUI()
updateCS2UI()
updateMaxAirUI()
updateESPUI()
if settings.playerESP then startESPLoop() end

-- cleanup
local function cleanupAll()
    stopAimingLoop(); stopESPLoop()
    for uid,rec in pairs(highlights) do pcall(function() if rec.hl then rec.hl:Destroy() end end) end
    for ch,st in pairs(charState) do cleanupCharState(st) end
end

screenGui.AncestryChanged:Connect(function(_, parent)
    if not parent then cleanupAll() end
end)

-- end of script
