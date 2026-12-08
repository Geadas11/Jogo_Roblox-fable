--!strict
-- Shopping carts (map/Props.cart): where one stands and which way it points. A cart has
-- an invisible "Body" box and a "Handle" at its back.

local Cart = {}

-- On the floor under the middle of the body, looking to the cart's front (away from the
-- handle). Nil for a model that is not a cart.
function Cart.Frame(cart: Model): CFrame?
	local body = cart:FindFirstChild("Body")
	local handle = cart:FindFirstChild("Handle")
	if not body or not body:IsA("BasePart") or not handle or not handle:IsA("BasePart") then
		return nil
	end
	local back = (handle.Position - body.Position) * Vector3.new(1, 0, 1)
	if back.Magnitude < 0.01 then
		return nil
	end
	-- (The body starts 0.3 above the floor, over the castors.)
	local floor = body.Position - Vector3.new(0, body.Size.Y / 2 + 0.3, 0)
	return CFrame.lookAt(floor, floor - back)
end

-- Moves the cart so that its frame is `frame`.
function Cart.Place(cart: Model, frame: CFrame)
	local current = Cart.Frame(cart)
	if current then
		local move = frame * current:Inverse()
		for _, part in cart:GetDescendants() do
			if part:IsA("BasePart") then
				part.CFrame = move * part.CFrame
			end
		end
	end
end

-- Lets people (and the cart's pusher) walk through it, or not.
function Cart.SetSolid(cart: Model, solid: boolean)
	local body = cart:FindFirstChild("Body")
	if body and body:IsA("BasePart") then
		body.CanCollide = solid
	end
end

return Cart
