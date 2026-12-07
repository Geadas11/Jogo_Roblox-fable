-- Props used in more than one area of the map.

local Kit = require("./Kit")
local P = require("./Palette")

local Color3 = Kit.Color3

local Props = {}

-- Shopping cart standing on height `ground`, pointing along X or Z (handle at the + end):
-- a chrome wire basket on a chassis with four castors. One invisible box is its body
-- (collision, the navigation grid); the wires are decoration.
local WIRE = Kit.decor(Kit.style(196, 200, 206, "Metal", { reflect = 0.2 }))
local CHASSIS = Kit.decor(Kit.style(120, 124, 130, "Metal"))
function Props.cart(k, parent, x, z, alongX, ground)
	ground = ground or 0
	local model = k:model(parent, "ShoppingCart")
	local L, W, t = 3.6, 2.2, 0.06
	-- (u along the cart, v across it, both from its centre.)
	local function bar(name, u1, y1, v1, u2, y2, v2, style)
		if alongX then
			return k:span(model, name, x + u1, ground + y1, z + v1, x + u2, ground + y2, z + v2, style)
		end
		return k:span(model, name, x + v1, ground + y1, z + u1, x + v2, ground + y2, z + u2, style)
	end
	local u0, u1, v0, v1 = -L / 2, L / 2, -W / 2, W / 2
	local bottom, top = 1.3, 3.0
	bar("Body", u0, 0.3, v0, u1, top, v1, Kit.style(0, 0, 0, "SmoothPlastic", { alpha = 1 }))
	-- Basket floor and rails.
	for v = v0, v1 + 0.01, 0.3 do
		bar("Wire", u0, bottom, v - t / 2, u1, bottom + t, v + t / 2, WIRE)
	end
	for _, y in { bottom, (bottom + top) / 2, top - t } do
		for _, v in { v0, v1 - t } do
			bar("Wire", u0, y, v, u1, y + t, v + t, WIRE)
		end
		for _, u in { u0, u1 - t } do
			bar("Wire", u, y, v0, u + t, y + t, v1, WIRE)
		end
	end
	-- Upright wires on the sides and the ends.
	for u = u0, u1 + 0.01, 0.3 do
		for _, v in { v0, v1 - t } do
			bar("Wire", u - t / 2, bottom, v, u + t / 2, top, v + t, WIRE)
		end
	end
	for v = v0 + 0.3, v1 - 0.29, 0.3 do
		for _, u in { u0, u1 - t } do
			bar("Wire", u, bottom, v - t / 2, u + t, top, v + t / 2, WIRE)
		end
	end
	-- Chassis: two rails, a lower tray and the legs.
	for _, v in { v0 + 0.3, v1 - 0.4 } do
		bar("Chassis", u0 + 0.2, 0.45, v, u1 - 0.2, 0.55, v + 0.1, CHASSIS)
		for _, u in { u0 + 0.35, u1 - 0.45 } do
			bar("Chassis", u, 0.45, v, u + 0.1, bottom, v + 0.1, CHASSIS)
		end
	end
	for u = u0 + 0.5, u1 - 0.5, 0.4 do
		bar("Wire", u - t / 2, 0.55, v0 + 0.3, u + t / 2, 0.55 + t, v1 - 0.3, WIRE)
	end
	-- Red handle on two posts at the + end.
	for _, v in { v0 + 0.1, v1 - 0.18 } do
		bar("Chassis", u1, top - 0.2, v, u1 + 0.3, top + 0.35, v + 0.08, CHASSIS)
	end
	bar("Handle", u1 + 0.22, top + 0.3, v0, u1 + 0.38, top + 0.46, v1, P.dRed)
	-- Castors.
	for _, u in { u0 + 0.4, u1 - 0.4 } do
		for _, v in { v0 + 0.35, v1 - 0.35 } do
			local wx, wz = if alongX then x + u else x + v, if alongX then z + v else z + u
			k:cyl(model, "Wheel", wx, ground, wz, 0.45, 0.15, P.dBlack, if alongX then "z" else "x")
		end
	end
	return model
end

-- Parked car, nose towards -Z when `facingNorth`, standing on height `ground`.
function Props.car(k, parent, x, z, facingNorth, ground)
	local model = k:model(parent, "ParkedCar")
	local paint = Kit.style(0, 0, 0, "SmoothPlastic")
	paint.color = Color3.fromHSV(k:rand(), k:range(0.05, 0.5), k:range(0.2, 0.6))
	local nose = if facingNorth then -1 else 1

	k:span(model, "Body", x - 3.5, ground + 1.1, z - 8, x + 3.5, ground + 3.4, z + 8, paint)
	k:span(
		model,
		"Cabin",
		x - 3.1,
		ground + 3.4,
		z - 3.5 - nose * 0.8,
		x + 3.1,
		ground + 5.4,
		z + 3.5 - nose * 0.8,
		Kit.style(20, 24, 30, "SmoothPlastic")
	)
	for _, wx in { x - 3.2, x + 3.2 } do
		for _, wz in { z - 5.2, z + 5.2 } do
			k:cyl(model, "Wheel", wx, ground, wz, 2.6, 1, P.dBlack, "x")
		end
	end
	for _, lx in { x - 2.9, x + 1.9 } do
		k:span(
			model,
			"Headlight",
			lx,
			ground + 2.2,
			z + nose * 8,
			lx + 1,
			ground + 2.8,
			z + nose * 8.05,
			Kit.decor(Kit.style(210, 214, 200, "Glass"))
		)
		k:span(
			model,
			"TailLight",
			lx,
			ground + 2.4,
			z - nose * 8,
			lx + 1,
			ground + 2.9,
			z - nose * 8.05,
			Kit.decor(Kit.style(120, 20, 20, "Glass"))
		)
	end
	return model
end

return Props
