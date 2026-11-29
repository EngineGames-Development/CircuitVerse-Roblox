-- CircuitVerse ShopService: coin purchases (parts packs, workshop upgrades, cosmetics) and
-- Robux prompts. All prices and grants are server-side; the client only names an item id.
local MarketplaceService = game:GetService("MarketplaceService")

local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Shop = require(OW.Content.ShopCatalog)
local Monet = require(OW.Content.MonetizationConfig)
local Net = require(OW.Net.Net)
local Check = require(OW.Net.Check)

local SS = {}
local Data, Progress

function SS.Init(services)
	Data, Progress = services.Data, services.Progression
end

function SS.Start()
	Net.Handle("Shop.Buy", {
		rate = 3,
		handler = function(player, itemId)
			local item = Shop.Get(Check.String(itemId, "item", 60))
			if not item then Net.Fail("Unknown item") end
			local d = Data.Get(player)
			if not d then Net.Fail("Profile not loaded") end
			if item.kind == "component" and item.tier > Progress.TierOf(d) then
				Net.Fail(item.name .. " is sold from Tier " .. item.tier .. ". Sandbox benches have it for free.")
			end
			if (item.kind == "upgrade" or item.kind == "cosmetic" or item.kind == "decor") and (d.upgrades[item.id] or d.cosmetics[item.id]) then
				Net.Fail("You already own " .. item.name)
			end
			if d.coins < item.price then Net.Fail("Not enough coins (" .. item.price .. " needed)") end
			d.coins -= item.price
			if item.kind == "component" then
				d.inventory[item.component] = (d.inventory[item.component] or 0) + item.qty
			elseif item.kind == "upgrade" then
				d.upgrades[item.id] = true
			else
				d.cosmetics[item.id] = true
			end
			Data.MarkDirty(player)
			Progress.Sync(player)
			return { coins = d.coins }
		end,
	})
	Net.Handle("Shop.Equip", {
		rate = 3,
		handler = function(player, itemId)
			local item = Shop.Get(Check.String(itemId, "item", 60))
			local d = Data.Get(player)
			if not item or not item.slot or not d.cosmetics[item.id] then Net.Fail("You don't own that") end
			d.equipped[item.slot] = d.equipped[item.slot] == item.id and nil or item.id
			Data.MarkDirty(player)
			Progress.Sync(player)
		end,
	})
	Net.Handle("Shop.PromptPass", {
		rate = 1,
		handler = function(player, key)
			local pass = Monet.PassByKey(Check.String(key, "pass", 40))
			if not pass then Net.Fail("Unknown pass") end
			if pass.id == 0 then Net.Fail(pass.name .. " is not available yet") end
			MarketplaceService:PromptGamePassPurchase(player, pass.id)
		end,
	})
	Net.Handle("Shop.PromptProduct", {
		rate = 1,
		handler = function(player, key)
			local p = Monet.ProductByKey(Check.String(key, "product", 40))
			if not p then Net.Fail("Unknown product") end
			if p.id == 0 then Net.Fail(p.name .. " is not available yet") end
			MarketplaceService:PromptProductPurchase(player, p.id)
		end,
	})
end

return SS
