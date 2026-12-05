local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local API_URL = "http://127.0.0.1:8000"
local MODE = "ppo" -- "ppo", "rule", or "random"
local edgeX, landingX, finishX, goalEndX = 8, 11, 15, 27
local origin = Vector3.new(0, 12, 0)
local direction = Vector3.xAxis
local markerWidth = 10
local STEP_SECONDS = 0.1
local MAX_STEPS = 60
local WALK_SPEED, JUMP_SPEED, GRAVITY = 12, 50, 196.2
local SUBSTEPS = 10

local start = workspace:FindFirstChild("Start")
local goal = workspace:FindFirstChild("Goal")
local useCustomParts = start ~= nil or goal ~= nil
if useCustomParts then
    assert(start and start:IsA("Part") and start.Shape == Enum.PartType.Block
        and goal and goal:IsA("Part") and goal.Shape == Enum.PartType.Block,
        "Place two block Parts named Start and Goal directly in Workspace.")
    assert(start.Anchored and goal.Anchored
        and start.CFrame.Rotation == CFrame.identity and goal.CFrame.Rotation == CFrame.identity,
        "Anchor Start and Goal and set both Orientations to (0, 0, 0).")

    local offset = goal.Position - start.Position
    local alongX = math.abs(offset.X) >= math.abs(offset.Z)
    local axis = if alongX then Vector3.xAxis else Vector3.zAxis
    direction = axis * (if offset:Dot(axis) >= 0 then 1 else -1)
    local startLength = start.Size:Dot(axis)
    local goalLength = goal.Size:Dot(axis)
    local side = if alongX then Vector3.zAxis else Vector3.xAxis
    local sideOffset = math.abs(offset:Dot(side))
    local startTop = start.Position.Y + start.Size.Y / 2
    local goalTop = goal.Position.Y + goal.Size.Y / 2
    assert(math.abs(startTop - goalTop) < 0.01, "Start and Goal must have level tops.")
    assert(sideOffset < goal.Size:Dot(side) / 2, "Line up Start and Goal along X or Z.")

    local gap = offset:Dot(direction) - (startLength + goalLength) / 2
    assert(gap > 0, "Leave a gap between Start and Goal.")
    local spawnClearance = math.min(1, startLength / 2)
    edgeX = math.min(8, startLength - spawnClearance)
    landingX = edgeX + gap
    finishX = landingX + math.min(4, goalLength / 2)
    goalEndX = landingX + goalLength
    markerWidth = math.min(start.Size:Dot(side), goal.Size:Dot(side) - 2 * sideOffset)
    origin = Vector3.new(start.Position.X, startTop, start.Position.Z)
        + direction * (startLength / 2 - edgeX)

    if MODE == "ppo" and (math.abs(gap - 3) > 0.01 or edgeX < 8) then
        warn("PPO trained with a 3-stud gap and 8 studs of runway. This layout may need retraining.")
    end
end

local course = Instance.new("Folder")
course.Name = "OneGapDemo"
course.Parent = workspace

local function platform(name, left, right, color)
    local part = Instance.new("Part")
    part.Name = name
    part.Anchored = true
    part.Size = Vector3.new(right - left, 1, 10)
    part.Position = origin + Vector3.new((left + right) / 2, -0.5, 0)
    part.Color = color
    part.Parent = course
end

if not useCustomParts then
    platform("Start", -8, edgeX, Color3.fromRGB(63, 111, 167))
    platform("Landing", landingX, goalEndX, Color3.fromRGB(66, 152, 108))
end

local marker = Instance.new("Part")
marker.Name = "FinishLine"
marker.Anchored = true
marker.CanCollide = false
marker.CanTouch = false
marker.CanQuery = false
marker.Size = Vector3.new(0.15, 0.04, markerWidth)
local finishPosition = origin + direction * finishX + Vector3.yAxis * 0.02
marker.CFrame = CFrame.lookAt(finishPosition, finishPosition + direction)
    * CFrame.Angles(0, math.pi / 2, 0)
marker.Color = Color3.fromRGB(255, 236, 118)
marker.Parent = course

local description = Instance.new("HumanoidDescription")
local npc = Players:CreateHumanoidModelFromDescriptionAsync(description, Enum.HumanoidRigType.R15)
description:Destroy()
npc.Name = "ObbyNPC"
local humanoid = npc:WaitForChild("Humanoid")
local root = npc:WaitForChild("HumanoidRootPart")
root.Anchored = true
local rootHeight = humanoid.HipHeight + root.Size.Y / 2
local rootToPivot = root.CFrame:ToObjectSpace(npc:GetPivot())
local function drawPosition(x, height)
    local position = origin + direction * x + Vector3.yAxis * (rootHeight + height)
    npc:PivotTo(CFrame.lookAt(position, position + direction) * rootToPivot)
end

local x, height, vx, vy = 0, 0, 0, 0
local grounded = true
drawPosition(x, height)
npc.Parent = course

local random = Random.new(42)
local actions = {"stop", "walk", "jump"}
local function chooseAction()
    if MODE == "random" then
        return actions[random:NextInteger(1, #actions)]
    end

    local observation = {
        distance_to_edge = edgeX - x,
        grounded = grounded,
    }
    local route = "/action"
    if MODE == "ppo" then
        observation.height = height
        observation.horizontal_speed = vx
        observation.vertical_speed = vy
        route = "/policy"
    end
    local response = HttpService:PostAsync(
        API_URL .. route,
        HttpService:JSONEncode(observation),
        Enum.HttpContentType.ApplicationJson
    )
    return HttpService:JSONDecode(response).action
end

local function advance(action)
    local startX, startHeight = x, height
    vx = if action == "stop" then 0 else WALK_SPEED
    if action == "jump" and grounded then
        vy = JUMP_SPEED
        grounded = false
    end

    -- Match obby_env.py so each API decision advances the same amount of simulated time.
    local dt = STEP_SECONDS / SUBSTEPS
    for _ = 1, SUBSTEPS do
        x += vx * dt
        local onPlatform = x <= edgeX or (x >= landingX and x <= goalEndX)
        if grounded and onPlatform then
            continue
        end
        grounded = false
        local previousHeight = height
        height += vy * dt - 0.5 * GRAVITY * dt ^ 2
        vy -= GRAVITY * dt
        if previousHeight >= 0 and height <= 0 and onPlatform then
            height, vy = 0, 0
            grounded = true
        end
    end

    local elapsed = 0
    repeat
        elapsed += RunService.Heartbeat:Wait()
        local alpha = math.min(1, elapsed / STEP_SECONDS)
        drawPosition(startX + (x - startX) * alpha, startHeight + (height - startHeight) * alpha)
    until elapsed >= STEP_SECONDS
end

local outcome = "timed out"
for step = 0, MAX_STEPS do
    if height < -5 then
        outcome = "fell"
        break
    end
    if x >= finishX and grounded then
        outcome = "finished in " .. step .. " steps"
        break
    end
    if step == MAX_STEPS then
        break
    end

    local ok, action = pcall(chooseAction)
    if not ok then
        outcome = "API request failed"
        warn(action)
        break
    end
    if action ~= "stop" and action ~= "walk" and action ~= "jump" then
        outcome = "API returned an invalid action"
        break
    end

    advance(action)
end

print("Obby NPC (" .. MODE .. "): " .. outcome)
