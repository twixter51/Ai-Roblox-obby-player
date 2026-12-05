local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local API_URL = "http://127.0.0.1:8000"
local MODE = "ppo" -- "ppo", "rule", or "random"
local EDGE_X, LANDING_X, FINISH_X = 8, 11, 15
local COURSE_Y = 12
local STEP_SECONDS = 0.1
local MAX_STEPS = 60
local WALK_SPEED, JUMP_SPEED, GRAVITY = 12, 50, 196.2
local SUBSTEPS = 10

local course = Instance.new("Folder")
course.Name = "OneGapDemo"
course.Parent = workspace

local function platform(name, left, right, color)
    local part = Instance.new("Part")
    part.Name = name
    part.Anchored = true
    part.Size = Vector3.new(right - left, 1, 10)
    part.Position = Vector3.new((left + right) / 2, COURSE_Y - 0.5, 0)
    part.Color = color
    part.Parent = course
end

platform("Start", -8, EDGE_X, Color3.fromRGB(63, 111, 167))
platform("Landing", LANDING_X, 27, Color3.fromRGB(66, 152, 108))

local marker = Instance.new("Part")
marker.Name = "FinishLine"
marker.Anchored = true
marker.CanCollide = false
marker.CanTouch = false
marker.CanQuery = false
marker.Size = Vector3.new(0.15, 0.04, 10)
marker.Position = Vector3.new(FINISH_X, COURSE_Y + 0.02, 0)
marker.Color = Color3.fromRGB(255, 236, 118)
marker.Parent = course

local description = Instance.new("HumanoidDescription")
local npc = Players:CreateHumanoidModelFromDescriptionAsync(description, Enum.HumanoidRigType.R15)
description:Destroy()
npc.Name = "ObbyNPC"
local humanoid = npc:WaitForChild("Humanoid")
local root = npc:WaitForChild("HumanoidRootPart")
root.Anchored = true
local groundRootY = COURSE_Y + humanoid.HipHeight + root.Size.Y / 2
local rootToPivot = root.CFrame:ToObjectSpace(npc:GetPivot())
local function drawPosition(x, height)
    local position = Vector3.new(x, groundRootY + height, 0)
    npc:PivotTo(CFrame.lookAt(position, position + Vector3.xAxis) * rootToPivot)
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
        distance_to_edge = EDGE_X - x,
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
        local onPlatform = x <= EDGE_X or x >= LANDING_X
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
    if x >= FINISH_X and grounded then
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
