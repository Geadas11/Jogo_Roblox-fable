--!strict
-- The row of shopping carts by the entrance (map: FrontArea, Props.cart). Customers take
-- carts from it (CustomerManager) and the ReturnCarts task leaves some in the aisles for
-- the staff to push back. A cart is at home in the row or claimed by one holder.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Cart = require(ReplicatedStorage.Shared.Util.Cart)

export type Slot = { Cart: Model, Home: CFrame, Holder: any? }

local CartRow = {}

local slots: { Slot }? = nil

-- Every cart in the row, the one at the handle end first (no other cart is nested into it).
function CartRow.Slots(): { Slot }
	if slots then
		return slots
	end
	local list: { Slot } = {}
	local map = Workspace:FindFirstChild("Map")
	for _, model in (if map then map:GetDescendants() else {}) do
		local inRow = model:IsA("Model") and model.Name == "ShoppingCart" and model.Parent.Name == "FrontArea"
		local frame = if inRow then Cart.Frame(model :: Model) else nil
		if frame then
			table.insert(list, { Cart = model :: Model, Home = frame })
		end
	end
	table.sort(list, function(a, b)
		return a.Home.Position:Dot(-a.Home.LookVector) > b.Home.Position:Dot(-b.Home.LookVector)
	end)
	slots = list
	return list
end

-- Where someone stands to take a cart out of its slot (or to put it back).
function CartRow.Stand(slot: Slot): Vector3
	return slot.Home.Position - slot.Home.LookVector * 3.6
end

-- The cart rolls along in front of `root`, with its handle at the hands, and swings
-- round after it rather than snapping. Disconnect to let go.
function CartRow.Push(slot: Slot, root: BasePart): RBXScriptConnection
	Cart.SetSolid(slot.Cart, false)
	local floor = slot.Home.Position.Y
	local start = Cart.Frame(slot.Cart)
	local heading = if start then start.LookVector else slot.Home.LookVector
	return RunService.Heartbeat:Connect(function()
		local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		if look.Magnitude < 0.01 then
			return
		end
		heading = heading:Lerp(look.Unit, 0.15).Unit
		local at = Vector3.new(root.Position.X, floor, root.Position.Z) + heading * 3.65
		Cart.Place(slot.Cart, CFrame.lookAt(at, at + heading))
	end)
end

-- Back in its place in the row, solid, free for anyone.
function CartRow.Home(slot: Slot)
	Cart.Place(slot.Cart, slot.Home)
	Cart.SetSolid(slot.Cart, true)
	slot.Holder = nil
end

return CartRow
