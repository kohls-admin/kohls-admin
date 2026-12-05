local UI = require(script.Parent.Parent:WaitForChild("UI"))
local ItemCard = require(script.Parent:WaitForChild("ItemCard"))

local HostPerks = {}

type HostPerk = {
	kind: "gamepass" | "asset" | "subscription",
	id: any,
	roleName: string,
	roleColor: string,
	rank: number,
}

function HostPerks.createPriceUpdaters(ctx: any)
	local _K = ctx._K
	local debugShowPrices = ctx.DEBUG_SHOW_PRICES
	local assetPriceConnections: { [TextLabel]: () -> () } = {}

	ctx.addCleanup(function()
		for _, disconnect in table.clone(assetPriceConnections) do
			disconnect()
		end
		table.clear(assetPriceConnections)
	end)

	local function updateAssetPriceText(label: TextLabel, assetId: number, ownedText: string?, highlightGreen: boolean?)
		if ctx.isDestroyed() then
			return
		end
		if assetPriceConnections[label] then
			assetPriceConnections[label]()
			assetPriceConnections[label] = nil
		end

		local success, owned = _K.Util.Retry(function()
			return _K.Service.Marketplace:PlayerOwnsAssetAsync(_K.LocalPlayer, assetId)
		end)
		if ctx.isDestroyed() then
			return
		end

		if success then
			if owned and not debugShowPrices then
				label.Text = ownedText or "<b>OWNED</b>"
				label.TextTransparency = 0.5
				return
			end

			if assetPriceConnections[label] then
				assetPriceConnections[label]()
			end
			local stopBulk: (() -> ())?
			local stopPurchase: (() -> ())?
			local function disconnectListeners()
				if stopBulk then
					stopBulk()
					stopBulk = nil
				end
				if stopPurchase then
					stopPurchase()
					stopPurchase = nil
				end
				if assetPriceConnections[label] == disconnectListeners then
					assetPriceConnections[label] = nil
				end
			end
			local function markOwned()
				disconnectListeners()
				owned = true
				label.Text = ownedText or "<b>OWNED</b>"
				label.TextTransparency = 0.5
			end
			stopBulk = ctx.watchBulk(assetId, function(purchased)
				if purchased then
					markOwned()
				end
			end)
			stopPurchase = ctx.watchAssetPurchase(assetId, markOwned)
			assetPriceConnections[label] = disconnectListeners

			local ok, result = _K.Util.Retry(function()
				return _K.Service.Marketplace:GetProductInfoAsync(assetId, Enum.InfoType.Asset).PriceInRobux
			end)
			if ctx.isDestroyed() then
				return
			end
			if ok then
				if type(result) == "number" then
					ctx.priceQueue.seedPrice(assetId, result)
				end
				if not owned or debugShowPrices then
					local priceText = tostring(result or "?")
					label.Text = if highlightGreen
						then `<font color="#0f0"><b>{priceText}</b></font>`
						else `<b>{priceText}</b>`
				end
			end
		end
	end

	local function updatePassPriceText(label: TextLabel, gamePassId: number, ownedText: string?)
		if ctx.isDestroyed() then
			return
		end
		local success, owned = _K.Util.Retry(function()
			return _K.Service.Marketplace:UserOwnsGamePassAsync(_K.LocalPlayer.UserId, gamePassId)
		end)
		if ctx.isDestroyed() then
			return
		end

		if success then
			if owned and not debugShowPrices then
				label.Text = ownedText or "<b>OWNED</b>"
				label.TextTransparency = 0.5
				return
			end

			local conn: RBXScriptConnection?
			conn = _K.Service.Marketplace.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
				if
					purchased
					and passId == gamePassId
					and (player == _K.LocalPlayer or player == _K.LocalPlayer.UserId)
				then
					if conn then
						conn:Disconnect()
						conn = nil
					end
					owned = true
					label.Text = ownedText or "<b>OWNED</b>"
					label.TextTransparency = 0.5
				end
			end)
			ctx.addCleanup(function()
				if conn then
					conn:Disconnect()
					conn = nil
				end
			end)

			local ok, result = _K.Util.Retry(function()
				return _K.Service.Marketplace:GetProductInfoAsync(gamePassId, Enum.InfoType.GamePass).PriceInRobux
			end)
			if ctx.isDestroyed() then
				return
			end
			if ok then
				if not owned or debugShowPrices then
					label.Text = `<b>{result or "?"}</b>`
				end
			end
		end
	end

	local function updateSubPriceText(label: TextLabel, subscriptionId: string, ownedText: string?)
		if ctx.isDestroyed() then
			return
		end
		local okStatus, subStatus = pcall(function()
			return _K.Service.Marketplace:GetUserSubscriptionStatusAsync(_K.LocalPlayer, subscriptionId)
		end)
		if ctx.isDestroyed() then
			return
		end
		if okStatus and type(subStatus) == "table" and subStatus.IsSubscribed and not debugShowPrices then
			label.Text = ownedText or "<b>ACTIVE</b>"
			label.TextTransparency = 0.5
			return
		end

		local subscribed = false
		local subFinished = _K.Service.Marketplace.PromptSubscriptionPurchaseFinished
		if subFinished then
			local conn: RBXScriptConnection?
			conn = subFinished:Connect(function(player, subId, didTryPurchasing)
				if
					didTryPurchasing
					and subId == subscriptionId
					and (player == _K.LocalPlayer or player == _K.LocalPlayer.UserId)
				then
					local okRecheck, latest = pcall(function()
						return _K.Service.Marketplace:GetUserSubscriptionStatusAsync(_K.LocalPlayer, subscriptionId)
					end)
					if
						not ctx.isDestroyed()
						and okRecheck
						and type(latest) == "table"
						and latest.IsSubscribed
						and not debugShowPrices
					then
						subscribed = true
						if conn then
							conn:Disconnect()
							conn = nil
						end
						label.Text = ownedText or "<b>ACTIVE</b>"
						label.TextTransparency = 0.5
					end
				end
			end)
			ctx.addCleanup(function()
				if conn then
					conn:Disconnect()
					conn = nil
				end
			end)
		end

		local okInfo, info = pcall(function()
			return _K.Service.Marketplace:GetSubscriptionProductInfoAsync(subscriptionId)
		end)
		if ctx.isDestroyed() or subscribed then
			return
		end
		if okInfo and type(info) == "table" and info.DisplayPrice then
			label.Text = `<b>{_K.Util.String.escapeRichText(tostring(info.DisplayPrice))}</b>`
		else
			label.Text = "<b>SUB</b>"
		end
	end

	return {
		updateAssetPriceText = updateAssetPriceText,
		updatePassPriceText = updatePassPriceText,
		updateSubPriceText = updateSubPriceText,
	}
end

function HostPerks.buildSection(ctx: any, vipDeveloperPassId: number?, priceUpdaters: any)
	local _K = ctx._K
	local hostPerks: { HostPerk } = {}
	local seenHostPerk: { [string]: true } = {}
	local rolesSource = _K.Data.rolesList or {}
	for _, role in rolesSource do
		if type(role) ~= "table" then
			continue
		end
		local roleName = tostring(role.name or role._key or "Role")
		local roleColor = tostring(role.color or "#ffffff")
		local rank = if type(role._rank) == "number" then role._rank else 0
		if type(role.gamepasses) == "table" then
			for _, passId in role.gamepasses do
				if type(passId) == "number" and passId ~= vipDeveloperPassId then
					local k = "gp:" .. tostring(passId)
					if not seenHostPerk[k] then
						seenHostPerk[k] = true
						table.insert(hostPerks, {
							kind = "gamepass",
							id = passId,
							roleName = roleName,
							roleColor = roleColor,
							rank = rank,
						})
					end
				end
			end
		end
		if type(role.assets) == "table" then
			for _, assetId in role.assets do
				if type(assetId) == "number" then
					local k = "as:" .. tostring(assetId)
					if not seenHostPerk[k] then
						seenHostPerk[k] = true
						table.insert(hostPerks, {
							kind = "asset",
							id = assetId,
							roleName = roleName,
							roleColor = roleColor,
							rank = rank,
						})
					end
				end
			end
		end
		if type(role.subscriptions) == "table" then
			for _, subId in role.subscriptions do
				if type(subId) == "string" and subId ~= "" then
					local k = "sub:" .. subId
					if not seenHostPerk[k] then
						seenHostPerk[k] = true
						table.insert(hostPerks, {
							kind = "subscription",
							id = subId,
							roleName = roleName,
							roleColor = roleColor,
							rank = rank,
						})
					end
				end
			end
		end
	end
	table.sort(hostPerks, function(a, b)
		return a.rank < b.rank
	end)

	local gamePerksGrid = UI.new "Frame" {
		Name = "PerksGrid",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 0),

		UI.edit(UI.list {
			direction = "x",
			gap = UI.Theme.PaddingHalf,
			wraps = true,
		})({ HorizontalAlignment = Enum.HorizontalAlignment.Center }),
	}

	for idx, perk in hostPerks do
		local kindTag = if perk.kind == "gamepass" then "Pass" elseif perk.kind == "asset" then "Item" else "Sub"
		local perkBtn = UI.new "Button" {
			Parent = gamePerksGrid,
			LayoutOrder = idx,
			Icon = if perk.kind == "subscription" then "" else "rbxasset://textures/ui/common/robux.png",
			IconProperties = { ImageColor3 = UI.Theme.PrimaryText },
			IconRightAlign = true,
			Label = `<font color='{perk.roleColor}'><b>{_K.Util.String.escapeRichText(perk.roleName)}</b></font> <font transparency='0.5'>({kindTag})</font>`,
			LabelProperties = { RichText = true },
			TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.fromOffset(148, 32),

			ItemCard.makePriceLabel({
				TextSize = UI.Theme.FontSize,
				TextWrapped = false,
				Size = UDim2.fromScale(0, 1),
			}),

			Activated = function()
				if perk.kind == "gamepass" then
					_K.Service.Marketplace:PromptGamePassPurchase(_K.LocalPlayer, perk.id)
				elseif perk.kind == "asset" then
					_K.Service.Marketplace:PromptPurchase(_K.LocalPlayer, perk.id)
				else
					pcall(function()
						_K.Service.Marketplace:PromptSubscriptionPurchase(_K.LocalPlayer, perk.id)
					end)
				end
			end,
		}
		UI.flex("fill").Parent = perkBtn._instance
		if perk.kind == "gamepass" then
			task.defer(priceUpdaters.updatePassPriceText, perkBtn._content.Price, perk.id)
		elseif perk.kind == "asset" then
			task.defer(priceUpdaters.updateAssetPriceText, perkBtn._content.Price, perk.id)
		else
			task.defer(priceUpdaters.updateSubPriceText, perkBtn._content.Price, perk.id)
		end
	end

	return UI.new "Frame" {
		Name = "GamePerks",
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -2, 0, 0),
		Visible = #hostPerks > 0,

		UI.list { gap = UI.Theme.PaddingHalf },

		UI.new "TextLabel" {
			LayoutOrder = 1,
			AutoLocalize = false,
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			FontFace = UI.Theme.Font,
			TextSize = UI.Theme.FontSizeSmall,
			TextColor3 = UI.Theme.PrimaryText,
			TextTransparency = 0.25,
			TextXAlignment = Enum.TextXAlignment.Left,
			Size = UDim2.fromScale(1, 0),
			Text = "<b>This Game's Perks</b>",
			RichText = true,
		},

		gamePerksGrid,
	}
end

return HostPerks
