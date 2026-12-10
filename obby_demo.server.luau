local HttpService = game:GetService("HttpService")
local API_URL = "http://127.0.0.1:8000"
local MODE = "ppo" -- "ppo", "rule", or "random"
local STEP_SECONDS = 0.1
local MAX_STEPS = 1000

local start = workspace:WaitForChild("ObbyPlatforms"):WaitForChild("Start")
local goal =  workspace:WaitForChild("ObbyPlatforms"):WaitForChild("Goal")

local function isPlatform(part)
	return part:IsA("Part") and part.Shape == Enum.PartType.Block and part.Anchored
		and part.CanCollide and part.CFrame.Rotation == CFrame.identity
end

assert(isPlatform(start) and isPlatform(goal),
	"Start and Goal must be anchored, collidable block Parts with zero rotation.")

local offset = goal.Position - start.Position
local alongX = math.abs(offset.X) >= math.abs(offset.Z)
local axis = if alongX then Vector3.xAxis else Vector3.zAxis
local side = if alongX then Vector3.zAxis else Vector3.xAxis
local direction = axis * (if offset:Dot(axis) >= 0 then 1 else -1)
local startLength = start.Size:Dot(axis)
local goalLength = goal.Size:Dot(axis)
local sideOffset = math.abs(offset:Dot(side))
local startTop = start.Position.Y + start.Size.Y / 2
local goalTop = goal.Position.Y + goal.Size.Y / 2
assert(math.abs(startTop - goalTop) < 0.01, "Start and Goal must have level tops.")
assert(sideOffset < goal.Size:Dot(side) / 2, "Line up Start and Goal along X or Z.")

local edgeX = math.min(8, startLength - math.min(1, startLength / 2))
local origin = Vector3.new(start.Position.X, startTop, start.Position.Z)
	+ direction * (startLength / 2 - edgeX)
local goalStartX = (goal.Position - origin):Dot(direction) - goalLength / 2
assert(goalStartX > edgeX, "Place Goal beyond the end of Start.")
local finishX = goalStartX + math.min(4, goalLength / 2)
local markerWidth = math.min(start.Size:Dot(side), goal.Size:Dot(side) - 2 * sideOffset)

local spans = {{first = goalStartX, last = goalStartX + goalLength}}
local function addPlatforms(container)
	for _, part in container:GetChildren() do
		if part == start or part == goal or not isPlatform(part) then
			continue
		end
		local relative = part.Position - origin
		if math.abs(relative.Y + part.Size.Y / 2) >= 0.01
			or math.abs(relative:Dot(side)) >= part.Size:Dot(side) / 2 then
			continue
		end
		local center = relative:Dot(direction)
		local halfLength = part.Size:Dot(axis) / 2
		if center + halfLength > edgeX and center - halfLength < goalStartX then
			table.insert(spans, {first = center - halfLength, last = center + halfLength})
		end
	end
end
addPlatforms(workspace)
local platformFolder = workspace:FindFirstChild("ObbyPlatforms")
if platformFolder then
	addPlatforms(platformFolder)
end
table.sort(spans, function(a, b)
	return a.first < b.first
end)

local gaps = {}
local coveredUntil = edgeX
for _, span in spans do
	local width = span.first - coveredUntil
	if width > 0.001 then
		table.insert(gaps, {edge = coveredUntil, landing = span.first})
		if MODE == "ppo" and (width < 1 or width > 5) then
			warn(string.format("Gap %d is %.2f studs wide. PPO trained on gaps from 1 to 5 studs.", #gaps, width))
		end
	end
	coveredUntil = math.max(coveredUntil, span.last)
end
print("Obby detected " .. #gaps .. " gaps")

local course = Instance.new("Folder")
course.Name = "OneGapDemo"
course.Parent = workspace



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


local npc = game.Workspace:WaitForChild("npc"):Clone()

local humanoid = npc:WaitForChild("Humanoid")
local root = npc:WaitForChild("HumanoidRootPart")
root.Anchored = false
humanoid.WalkSpeed = 12
humanoid.UseJumpPower = true
humanoid.JumpPower = 50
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
local gapIndex = 1
local function chooseAction()
	if MODE == "random" then
		return actions[random:NextInteger(1, #actions)]
	end

	local nextEdge, gapWidth = finishX, 0
	local gap = gaps[gapIndex]
	if gap then
		nextEdge, gapWidth = gap.edge, gap.landing - gap.edge
	end
	if MODE == "rule" and gapWidth == 0 then
		return "walk"
	end
	local observation = {
		distance_to_edge = nextEdge - x,
		grounded = grounded,
	}
	local route = "/action"
	if MODE == "ppo" then
		observation.height = height
		observation.horizontal_speed = vx
		observation.vertical_speed = vy
		observation.gap_width = gapWidth
		route = "/policy"
	end
	local response = HttpService:PostAsync(
		API_URL .. route,
		HttpService:JSONEncode(observation),
		Enum.HttpContentType.ApplicationJson
	)
	return HttpService:JSONDecode(response).action
end
local function apply_action(action)
	if action == "stop" then
		humanoid:MoveTo(root.Position)
		return
	end


	humanoid:MoveTo(root.Position + direction * 4)

	if action == "jump" and humanoid.FloorMaterial ~= Enum.Material.Air then
		humanoid.Jump = true
	end
end

local reachedGoal = false
goal.CanTouch = true
local goalTouch = goal.Touched:Connect(function(hit)
	if not reachedGoal and hit:IsDescendantOf(npc) then
		reachedGoal = true
		apply_action("stop")
	end
end)

local outcome = "timed out"
for step = 0, MAX_STEPS do
	local displacement = root.Position - origin
	local velocity = root.AssemblyLinearVelocity
	x = displacement:Dot(direction)
	height = displacement.Y - rootHeight
	vx = velocity:Dot(direction)
	vy = velocity.Y
	grounded = humanoid.FloorMaterial ~= Enum.Material.Air
	while grounded and gaps[gapIndex] and x >= gaps[gapIndex].landing do
		gapIndex += 1
	end

	if reachedGoal then
		outcome = "finished in " .. step .. " steps"
		break
	end
	if height < -5 then
		outcome = "fell"
		break
	end
	if step == MAX_STEPS then
		break
	end

	local ok, action = pcall(chooseAction)
	if reachedGoal then
		outcome = "finished in " .. step .. " steps"
		break
	end
	if not ok then
		outcome = "API request failed"
		warn(action)
		break
	end
	if action ~= "stop" and action ~= "walk" and action ~= "jump" then
		outcome = "API returned an invalid action"
		break
	end

	apply_action(action)
	task.wait(STEP_SECONDS)
end

goalTouch:Disconnect()
apply_action("stop")
if reachedGoal or outcome == "fell" then
    local ok, err = pcall(function()
        HttpService:PostAsync(
            API_URL .. "/reward",
            HttpService:JSONEncode({outcome = outcome}),
            Enum.HttpContentType.ApplicationJson
        )
    end)
    if not ok then
        warn("Could not report playtest outcome:", err)
    end
end
print("Obby NPC (" .. MODE .. "): " .. outcome)
