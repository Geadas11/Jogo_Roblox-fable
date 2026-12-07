--!strict
-- The automatic sliding doors at the entrance (map: Structure, tag EntranceDoor). Each
-- door has two framed glass leaves that meet in the middle. When anyone walks up to it
-- (a player, a customer, or whatever else is in the store tonight) the motion sensor
-- turns green and the leaves slide apart; a moment after the last one has gone through
-- they slide shut again.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local SlidingDoorService = {}

-- How near (studs, across the doorway and in front of or behind it) someone has to be.
local REACH_ALONG = 8
local REACH_ACROSS = 6
-- How far each leaf slides (to the side, and a little inwards past the fixed glass).
local SLIDE = Vector3.new(5.7, 0, -0.45)
-- Seconds to open or close fully; and how long it stays open after the last one leaves.
local TRAVEL = 0.9
local HOLD_OPEN = 1.5

type Leaf = { Parts: { BasePart }, Closed: { CFrame }, Direction: number }
type Door = {
	Leaves: { Leaf },
	Centre: Vector3,
	Lights: { BasePart },
	Amount: number,
	OpenUntil: number,
}

local doors: { [string]: Door } = {}

-- Everything that can walk up to a door: players, customers, the monster.
local function walkers(): { Vector3 }
	local list = {}
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			table.insert(list, root.Position)
		end
	end
	local customers = Workspace:FindFirstChild("Customers")
	for _, model in (if customers then customers:GetChildren() else {}) do
		local root = model:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			table.insert(list, root.Position)
		end
	end
	for _, monster in CollectionService:GetTagged("Monster") do
		if monster:IsA("BasePart") and monster:GetAttribute("Present") == true then
			table.insert(list, monster.Position)
		end
	end
	return list
end

local function load()
	for _, panel in CollectionService:GetTagged("EntranceDoor") do
		if not panel:IsA("BasePart") then
			continue
		end
		local set = tostring(panel:GetAttribute("Set"))
		local door = doors[set]
		if not door then
			door = { Leaves = {}, Centre = Vector3.zero, Lights = {}, Amount = 0, OpenUntil = 0 }
			doors[set] = door
		end
		local parts: { BasePart } = { panel }
		for _, child in panel:GetDescendants() do
			if child:IsA("BasePart") then
				table.insert(parts, child)
			end
		end
		local closed = {}
		for index, part in parts do
			closed[index] = part.CFrame
		end
		-- (The west leaf slides west, the east one east.)
		local direction = if panel:GetAttribute("Side") == "West" then -1 else 1
		table.insert((door :: Door).Leaves, { Parts = parts, Closed = closed, Direction = direction })
	end
	for _, door in doors do
		local sum = Vector3.zero
		for _, leaf in door.Leaves do
			sum += leaf.Parts[1].Position
		end
		door.Centre = sum / math.max(#door.Leaves, 1)
	end
	local map = Workspace:FindFirstChild("Map")
	for _, light in (if map then map:GetDescendants() else {}) do
		local set = light:IsA("BasePart") and light.Name == "SensorLight" and light:GetAttribute("Set")
		local door = if type(set) == "string" then doors[set] else nil
		if door then
			table.insert(door.Lights, light :: BasePart)
		end
	end
end

local function step(dt: number)
	local now = os.clock()
	local positions = walkers()
	for _, door in doors do
		for _, position in positions do
			local offset = position - door.Centre
			if math.abs(offset.X) < REACH_ALONG and math.abs(offset.Z) < REACH_ACROSS and offset.Y < 8 then
				door.OpenUntil = now + HOLD_OPEN
				break
			end
		end
		local wanted = if now < door.OpenUntil then 1 else 0
		if door.Amount == wanted then
			continue
		end
		local before = door.Amount
		door.Amount = math.clamp(door.Amount + (if wanted > before then 1 else -1) * dt / TRAVEL, 0, 1)
		if (before == 0) ~= (door.Amount == 0) then
			for _, light in door.Lights do
				light.Color = if door.Amount > 0
					then Color3.fromRGB(60, 255, 90)
					else Color3.fromRGB(255, 60, 40)
			end
		end
		-- Eased: they start and stop gently, like the real thing.
		local t = door.Amount * door.Amount * (3 - 2 * door.Amount)
		for _, leaf in door.Leaves do
			local shift = Vector3.new(SLIDE.X * leaf.Direction, 0, SLIDE.Z) * t
			for index, part in leaf.Parts do
				part.CFrame = leaf.Closed[index] + shift
			end
		end
	end
end

function SlidingDoorService.Start()
	load()
	local count = 0
	for _ in doors do
		count += 1
	end
	if count > 0 then
		RunService.Heartbeat:Connect(step)
	end
end

return SlidingDoorService
