-- CircuitVerse MonetizationService: gamepass ownership and developer-product receipts.
--
-- ProcessReceipt is idempotent: the PurchaseId is written into the player's profile in the SAME
-- DataStore UpdateAsync that saves the grant. If that save fails we return NotProcessedYet and
-- Roblox retries; if the id is already recorded we only acknowledge. Grants never come from the
-- client. With all ids at 0 (MonetizationConfig) nothing here can be bought.
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local OW = game:GetService("ReplicatedStorage"):WaitForChild("CircuitVerse")
local Monet = require(OW.Content.MonetizationConfig)
local Log = require(OW.Shared.Log)

local log = Log.new("Monetization")
local MS = {}
local Data, Progress
local MAX_RECEIPTS = 100

function MS.Init(services)
	Data, Progress = services.Data, services.Progression
end

local function refreshPasses(player: Player)
	local d = Data.Get(player)
	if not d then return end
	for _, pass in ipairs(Monet.GamePasses) do
		if pass.id ~= 0 then
			local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, player.UserId, pass.id)
			if ok then d.passes[pass.key] = owns or nil end
		end
	end
	Data.MarkDirty(player)
	Progress.Sync(player)
end

local function processReceipt(receipt)
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	if not player then return Enum.ProductPurchaseDecision.NotProcessedYet end
	local d = Data.WaitFor(player, 15)
	if not d then return Enum.ProductPurchaseDecision.NotProcessedYet end
	d.receipts = d.receipts or {}
	local id = tostring(receipt.PurchaseId)
	if table.find(d.receipts, id) then
		return Enum.ProductPurchaseDecision.PurchaseGranted -- already granted earlier
	end
	local product = Monet.ProductById(receipt.ProductId)
	if not product then
		log:Warn("Receipt for unknown product %d", receipt.ProductId)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	-- apply in memory, then persist atomically with the receipt id
	local before = { coins = d.coins, cosmetics = table.clone(d.cosmetics) }
	if product.coins then
		d.coins += product.coins
	end
	for _, c in ipairs(product.cosmetics or {}) do
		d.cosmetics[c] = true
	end
	table.insert(d.receipts, id)
	while #d.receipts > MAX_RECEIPTS do
		table.remove(d.receipts, 1)
	end
	Data.MarkDirty(player)
	if Data.IsPersistent() and not Data.Save(player) then
		d.coins, d.cosmetics = before.coins, before.cosmetics
		table.remove(d.receipts, table.find(d.receipts, id))
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	Progress.Notify(player, "purchase", "Thank you!", product.name .. " has been added to your account.")
	Progress.Sync(player)
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function MS.Start()
	MarketplaceService.ProcessReceipt = processReceipt
	Data.ProfileLoaded:Connect(function(player)
		task.spawn(refreshPasses, player)
	end)
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, _passId, purchased)
		if purchased then refreshPasses(player) end
	end)
end

return MS
