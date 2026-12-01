--!strict
-- Swaps block-built products for sculpted meshes kept in ServerStorage.PropMeshes (made
-- in Studio with Roblox's mesh generator). The map marks a product's body with
-- Mesh = template name and MeshHeight = the item's full height. The body stays (hidden)
-- for the events; its detail parts go; the mesh becomes a "ProductDetail" of the bay, so
-- the restock task shows and hides it like the rest. Runs before TaskManager empties
-- bays. Without the meshes (a place built from the source alone) nothing changes.

local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local ProductMeshService = {}

local function swap(body: BasePart, template: BasePart)
	local height = body:GetAttribute("MeshHeight")
	local bay = body.Parent
	if type(height) ~= "number" or not bay then
		return
	end
	-- An upright cylinder has its height along X; a box along Y.
	local round = body:IsA("Part") and body.Shape == Enum.PartType.Cylinder
	local bodyHeight = if round then body.Size.X else body.Size.Y
	local width = if round then body.Size.Y else math.max(body.Size.X, body.Size.Z)
	-- (MeshBase: how far the body sits above the item's bottom, e.g. a bag's seal.)
	local base = body:GetAttribute("MeshBase")
	local bottom = body.Position
		- Vector3.new(0, bodyHeight / 2 + (if type(base) == "number" then base else 0), 0)
	-- The item's own parts (cap, label, handle...) stand over its footprint, from its
	-- bottom to its top; the neighbours' are further than half a width away.
	for _, child in bay:GetChildren() do
		if child ~= body and child:IsA("BasePart") and child.Name == "ProductDetail" then
			local offset = child.Position - bottom
			if
				Vector3.new(offset.X, 0, offset.Z).Magnitude < width * 0.45
				and offset.Y > 0
				and offset.Y < height
			then
				child:Destroy()
			end
		end
	end
	for _, child in body:GetChildren() do
		if child:IsA("SurfaceGui") then
			child:Destroy()
		end
	end
	body:SetAttribute("Alpha", 1)
	body.Transparency = 1

	local mesh = template:Clone()
	mesh.Name = "ProductDetail"
	-- As tall as the item, but never wider than its footprint (a generated mesh can come
	-- out squat or wide).
	local depth = if round then width else math.min(body.Size.X, body.Size.Z)
	local scale = math.min(
		height / template.Size.Y,
		width * 1.1 / math.max(template.Size.X, 0.01),
		math.max(width, depth) * 1.1 / math.max(template.Size.Z, 0.01)
	)
	mesh.Size = template.Size * scale
	mesh.Anchored = true
	mesh.CanCollide = false
	mesh.CanTouch = false
	local look = body.CFrame.LookVector * Vector3.new(1, 0, 1)
	look = if look.Magnitude > 0.01 then look.Unit else Vector3.new(0, 0, -1)
	local centre = bottom + Vector3.new(0, mesh.Size.Y / 2, 0)
	-- (The generated meshes have their front on their -Z side, the LookVector.)
	mesh.CFrame = CFrame.lookAt(centre, centre + look)
	mesh.Parent = bay
end

function ProductMeshService.Start()
	local folder = ServerStorage:FindFirstChild("PropMeshes")
	local map = Workspace:FindFirstChild("Map")
	if not folder or not map then
		return
	end
	for _, part in map:GetDescendants() do
		local name = part:IsA("BasePart") and part:GetAttribute("Mesh")
		local template = if type(name) == "string" then folder:FindFirstChild(name) else nil
		if template and template:IsA("BasePart") then
			swap(part :: BasePart, template)
		end
	end
end

return ProductMeshService
