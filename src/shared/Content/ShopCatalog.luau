-- CircuitVerse coin shop. Coins are earned only through engineering work. Nothing here is required to
-- learn or build: sandbox benches give every component for free. Career benches draw parts from
-- the player's inventory, which is what component purchases fill.
local Registry = require(script.Parent.Parent.Shared.ComponentRegistry)

local Shop = {}

Shop.Items = {}
local function item(def)
	Shop.Items[def.id] = def
	return def
end

-- component packs (5 parts per purchase)
for _, id in ipairs(Registry.Order) do
	local def = Registry.Get(id)
	item({
		id = "comp:" .. id,
		kind = "component",
		component = id,
		name = def.name,
		qty = def.offboard and 1 or 5,
		price = def.offboard and def.price * 4 or def.price * 5,
		tier = def.tier,
		category = def.category,
	})
end

-- workshop upgrades (functional convenience, never engineering capability)
item({ id = "up:second_bench", kind = "upgrade", name = "Second Workbench", desc = "A second personal breadboard bench in your workshop.", price = 600 })
item({ id = "up:big_storage", kind = "upgrade", name = "Parts Cabinet", desc = "Visual parts cabinet + 4 extra project slots.", price = 400, slots = 4 })
item({ id = "up:bench_lamp", kind = "upgrade", name = "Magnifier Lamp", desc = "Brighter bench lighting and a 3× inspection lamp.", price = 250 })
item({ id = "up:scope_stand", kind = "upgrade", name = "Scope Stand", desc = "Keeps the oscilloscope screen visible on your bench.", price = 300 })

-- cosmetics
item({ id = "cos:iron_gold", kind = "cosmetic", slot = "iron", name = "Gold Soldering Iron", desc = "Pure style.", price = 500 })
item({ id = "cos:iron_carbon", kind = "cosmetic", slot = "iron", name = "Carbon Iron", price = 350 })
item({ id = "cos:wire_neon", kind = "cosmetic", slot = "wire", name = "Neon Wire Jackets", desc = "Glowing wire insulation (visual only).", price = 300 })
item({ id = "cos:theme_paper", kind = "cosmetic", slot = "uitheme", name = "Blueprint UI Theme", price = 400 })
item({ id = "cos:plant", kind = "decor", name = "Desk Plant", price = 80 })
item({ id = "cos:poster_ohm", kind = "decor", name = "Ohm's Law Poster", price = 60 })
item({ id = "cos:neon_sign", kind = "decor", name = "Workshop Neon Sign", price = 450 })
item({ id = "cos:trophy", kind = "decor", name = "Engineering Trophy Shelf", price = 700 })

function Shop.Get(id: string)
	return Shop.Items[id]
end

return Shop
