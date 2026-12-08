--!strict
-- Return the carts: customers left some carts in the aisles. Each one is pushed back to
-- the row by the entrance (hold the prompt to take the handle, walk it back; it slots
-- in when it gets there).

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Cart = require(Shared.Util.Cart)
local Tags = require(Shared.Config.Tags)
local Services = script.Parent.Parent
local CartRow = require(Services.Parent.Props.CartRow)
local MapGrid = require(Services.Parent.Monster.MapGrid)
local InteractionService = require(Services.InteractionService)

local ReturnCarts = {}

-- How close (studs) to its place in the row a cart has to come to slot in.
local HOME_RADIUS = 6

type Left = {
	Slot: CartRow.Slot,
	Prompt: ProximityPrompt,
	Pusher: Model?,
	Push: RBXScriptConnection?,
}

-- Square to the aisle and clear of the shelves on both sides.
local function fits(grid: any, x: number, z: number, look: Vector3): boolean
	local side = Vector3.new(-look.Z, 0, look.X)
	for _, offset in { 0, 1.3, -1.3 } do
		local a = Vector3.new(x, 0, z) + side * offset - look * 2.4
		local b = Vector3.new(x, 0, z) + side * offset + look * 2.4
		if not grid:CanWalkLine(a.X, a.Z, b.X, b.Z) then
			return false
		end
	end
	return true
end

local function letGo(left: Left)
	if left.Push then
		left.Push:Disconnect()
		left.Push = nil
	end
	if left.Pusher then
		left.Pusher:SetAttribute("Pushing", nil)
		left.Pusher = nil
	end
	Cart.SetSolid(left.Slot.Cart, true)
	left.Prompt.Enabled = true
end

function ReturnCarts.Begin(job: any, count: number, context: any): number
	local grid = MapGrid.Get()
	local free = {}
	for _, slot in CartRow.Slots() do
		if slot.Holder == nil then
			table.insert(free, slot)
		end
	end
	local spots = {}
	for _, node in CollectionService:GetTagged(Tags.CustomerNode) do
		if node:IsA("BasePart") and node:GetAttribute("Kind") == "Browse" then
			table.insert(spots, node)
		end
	end

	local state: { Left } = {}
	job.State = state
	for _, node in context.Rng:Sample(spots, #spots) do
		local slot = free[#state + 1]
		if #state >= count or not slot then
			break
		end
		local x, z = node.Position.X, node.Position.Z
		-- Left at an angle a customer would leave it: along the aisle or across it.
		local turn = context.Rng:Int(0, 3)
		for step = 0, 3 do
			local angle = (turn + step) * math.pi / 2 + (context.Rng:Next() - 0.5) * 0.4
			local look = Vector3.new(math.sin(angle), 0, math.cos(angle))
			-- (Without the walking grid - a bare test world - anywhere will do.)
			if not grid or fits(grid, x, z, look) then
				slot.Holder = job
				local floor = Vector3.new(x, slot.Home.Position.Y, z)
				Cart.Place(slot.Cart, CFrame.lookAt(floor, floor + look))
				local left: Left
				local body = slot.Cart:FindFirstChild("Body") :: BasePart
				local prompt = InteractionService.AddPrompt(body, {
					action = "Push",
					object = "Shopping cart",
					hold = 0.4,
				}, function(player: Player)
					local character = player.Character
					local root = character and character:FindFirstChild("HumanoidRootPart")
					if left.Pusher or not character or not root or not root:IsA("BasePart") then
						return
					end
					left.Prompt.Enabled = false
					left.Pusher = character
					character:SetAttribute("Pushing", true)
					left.Push = CartRow.Push(slot, root)
					-- Slots into the row once it is back; let go if the pusher is gone.
					while left.Push and table.find(state, left) do
						local frame = Cart.Frame(slot.Cart)
						if not character.Parent or not root.Parent then
							letGo(left)
							return
						end
						if frame and (frame.Position - slot.Home.Position).Magnitude < HOME_RADIUS then
							letGo(left)
							left.Prompt:Destroy()
							table.remove(state, table.find(state, left) :: number)
							CartRow.Home(slot)
							context.Progress(1, player)
							return
						end
						task.wait(0.2)
					end
				end)
				left = { Slot = slot, Prompt = prompt }
				table.insert(state, left)
				break
			end
		end
	end
	job.Detail = "Customers left carts in the aisles. Push them back to the row by the entrance."
	return #state
end

function ReturnCarts.Cleanup(job: any)
	local state = job.State
	if not state then
		return
	end
	for _, left in state do
		letGo(left)
		left.Prompt:Destroy()
		CartRow.Home(left.Slot)
	end
	job.State = nil
end

return ReturnCarts
