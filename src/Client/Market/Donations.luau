local UI = require(script.Parent.Parent:WaitForChild("UI"))
local ItemCard = require(script.Parent:WaitForChild("ItemCard"))

local Donations = {}

local function updateTitleLabel(button: any, name: string, display: string?)
	local titleRef = string.lower(name)
	local definition = shared._KVIPTitle.definition[titleRef]
	local label = button._content.Label

	UI.new "Spacer" {
		Parent = button._content,
		LayoutOrder = 3,
	}
	UI.edit(label)({
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromScale(0, 1),
		FontFace = Font.fromEnum(Enum.Font.FredokaOne),
		TextSize = UI.Theme.FontSizeLarge,
		TextColor3 = Color3.new(1, 1, 1),
	})
	label.UIFlexItem.FlexMode = Enum.UIFlexMode.Shrink

	if definition then
		label.Name = "Title"
		button.Label(`<stroke thickness="1">{name}</stroke>{display or ""}`)
		UI.flush()

		UI.gradient({
			color = ColorSequence.new(
				definition.topColor or Color3.new(1, 1, 1),
				definition.color or Color3.new(1, 1, 1)
			),
			rotation = definition.rotation or 90,
		}).Parent =
			label
		button._content:AddTag("_K" .. titleRef)
	else
		UI.new "UIStroke" {
			Parent = label,
			Thickness = 1,
		}
	end
end

function Donations.build(ctx: any, priceUpdaters: any)
	local _K = ctx._K
	local debugShowPrices = ctx.DEBUG_SHOW_PRICES

	local gamePasses = UI.new "Frame" {
		Name = "GamePasses",
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -2, 0, 0),

		UI.edit(UI.list {
			direction = "x",
			horizontalAlign = "evenly",
			gap = UI.Theme.PaddingWithStroke,
			wraps = true,
		})({ HorizontalAlignment = Enum.HorizontalAlignment.Center }),
	}

	local remoteEquipped = {}
	local function donorEquip(name, button, remote)
		local equipped = remoteEquipped[remote]
		if equipped then
			equipped._content.Price.Text = `<b>SHOW</b>`
			equipped._content.Price.TextTransparency = 0.5
		end
		if equipped ~= button then
			remoteEquipped[remote] = button
			button._content.Price.Text = `<b>HIDE</b>`
			button._content.Price.TextTransparency = 0
			remote:Fire(name)
		else
			remoteEquipped[remote] = nil
			remote:Fire()
		end
	end

	local function generateDonationButtons(parent: Instance, yieldBetween: boolean?)
		for i, pass in _K.VIP.purchasables.donations do
			if yieldBetween then
				ctx.deferWait()
				if ctx.isDestroyed() then
					return
				end
			end
			local button
			UI.batch(function()
				button = UI.new "Button" {
					Parent = parent,
					LayoutOrder = i,
					Icon = "rbxasset://textures/ui/common/robux.png",
					IconProperties = { ImageColor3 = UI.Theme.PrimaryText },
					IconRightAlign = true,
					Label = `<font color='{pass.color}'><b>{pass.name}</b></font>`,
					TextXAlignment = Enum.TextXAlignment.Left,
					Size = UDim2.fromOffset(128, 32),

					ItemCard.makePriceLabel(),

					Activated = function()
						if
							button._content.Price.Text == `<b>SHOW</b>`
							or button._content.Price.Text == `<b>HIDE</b>`
						then
							local vipEnabled = if _K.client
									and _K.client.settings
									and _K.client.settings.vip
								then _K.client.settings.vip:peek()
								else _K.Data.settings.vip
							local remote = if vipEnabled and i > 4 then _K.Remote.Title else _K.Remote.DonorTrail
							donorEquip(pass.name, button, remote)
						else
							_K.PromptBulkPurchase(pass.assetId)
						end
					end,
				}
				UI.flex("fill").Parent = button._instance

				local perkText = if i > 5
					then "Unlocks:</b></font>\n💬 Chat commands\n👑 All animated accessories\n✨ Custom particle effects\n😎 Exclusive title"
					elseif
						i > 4
					then "Unlocks:</b></font>\n💬 Chat commands\n👑 Floating crown\n✨ Custom particle effects\n😎 Exclusive title"
					elseif i > 3 then "Unlocks:</b></font>\n💬 Chat commands\n✨ Custom particle effects"
					else "Unlocks a particle effect!</b></font>"

				UI.new "Tooltip" {
					Parent = button._instance,
					Text = `We've poured thousands of hours into Kohl's Admin.\nIf you enjoy it, please donate! ❤️\n\n<font color='#0f0'><b>{perkText}`,
					Hovering = button._hovering,
				}

				updateTitleLabel(button, pass.name)
			end)

			task.spawn(function()
				if ctx.isDestroyed() then
					return
				end
				if not debugShowPrices then
					local success, owned = _K.Util.Retry(function()
						return _K.Service.Marketplace:UserOwnsGamePassAsync(_K.LocalPlayer.UserId, pass.id)
					end)
					if ctx.isDestroyed() then
						return
					end
					if success and owned then
						button._content.Price.Text = `<b>SHOW</b>`
						button._content.Price.TextTransparency = 0.5
						return
					end
				end
				priceUpdaters.updateAssetPriceText(button._content.Price, pass.assetId, `<b>SHOW</b>`)
			end)
		end
	end

	-- TOP VIP BAR
	local vipList = UI.new "Frame" {
		Name = "VIP",
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -2, 0, 0),

		UI.list {
			direction = "x",
			horizontalAlign = "center",
			gap = UI.Theme.PaddingWithStroke,
			wraps = true,
		},
	}

	local vipDeveloperPassId = if _K.Data.roles.vip and _K.Data.roles.vip.gamepasses
		then _K.Data.roles.vip.gamepasses[1]
		else nil

	local vipButtonSize = UI.computed(function()
		if vipDeveloperPassId then
			return UDim2.new(0.5, -UI.Theme.Padding().Offset, 0, 32)
		end
		return UDim2.new(1, 0, 0, 32)
	end)
	ctx.addCleanup(vipButtonSize)

	local vipButtonGlobal
	vipButtonGlobal = UI.new "Button" {
		Parent = vipList,
		LayoutOrder = 3,
		Icon = "rbxasset://textures/ui/common/robux.png",
		IconProperties = { ImageColor3 = UI.Theme.PrimaryText },
		IconRightAlign = true,
		Label = "VIP",
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = vipButtonSize,

		ItemCard.makePriceLabel(),
		Activated = function()
			if
				vipButtonGlobal._content.Price.Text == `<b>SHOW</b>`
				or vipButtonGlobal._content.Price.Text == `<b>HIDE</b>`
			then
				donorEquip("VIP", vipButtonGlobal, _K.Remote.Title)
			else
				_K.PromptPurchaseVIP()
			end
		end,
	}

	local vipSaleActive = UI.signal(_K.VIP.isOnSale and _K.VIP.isOnSale() or false)
	UI.new "Tooltip" {
		Parent = vipButtonGlobal,
		Text = function()
			local saleLine = if vipSaleActive()
				then "\n<font color='#0f0'><b>40% OFF active right now!</b></font>"
				else ""
			return `✨ <b>Become a VIP</b>{saleLine}\n\n<font color='#0f0'>Unlock <b>VIP commands</b> &amp; <b>all animated accessories</b> globally!</font>`
		end,
		Hovering = vipButtonGlobal._hovering,
	}

	updateTitleLabel(
		vipButtonGlobal,
		"VIP",
		`  <font transparency="0.75"><stroke thickness="1" transparency="0.75">(Global)</stroke></font>`
	)

	local vipButtonDeveloper = UI.new "Button" {
		Parent = vipList,
		LayoutOrder = 4,
		Icon = "rbxasset://textures/ui/common/robux.png",
		IconProperties = { ImageColor3 = UI.Theme.PrimaryText },
		IconRightAlign = true,
		Label = "VIP",
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = vipButtonSize,
		Visible = if vipDeveloperPassId then true else false,

		ItemCard.makePriceLabel(),
		Activated = function()
			_K.Service.Marketplace:PromptGamePassPurchase(_K.LocalPlayer, vipDeveloperPassId)
		end,
	}

	updateTitleLabel(
		vipButtonDeveloper,
		"VIP",
		`  <font transparency="0.75"><stroke thickness="1" transparency="0.75">(Game)</stroke></font>`
	)

	local vipPriceRequested = false
	local function applyVipButtonState()
		if ctx.getDonationLevelValue() >= 3 and not debugShowPrices then
			if
				remoteEquipped[_K.Remote.Title] ~= vipButtonGlobal
				and vipButtonGlobal._content.Price.Text ~= `<b>HIDE</b>`
			then
				vipButtonGlobal._content.Price.Text = `<b>SHOW</b>`
				vipButtonGlobal._content.Price.TextTransparency = 0.5
			end
			return true
		end
		return false
	end

	local function initVipButtonPrice()
		if ctx.isDestroyed() or applyVipButtonState() or vipPriceRequested then
			return
		end
		if ctx.state.getDonationLevel() == nil and not debugShowPrices then
			return
		end
		vipPriceRequested = true
		local onSale = _K.VIP.isOnSale and _K.VIP.isOnSale() or false
		vipSaleActive(onSale)
		local activeId = if _K.VIP.getActiveAssetId
			then _K.VIP.getActiveAssetId()
			elseif onSale then _K.VIP.SALE_ASSET_ID
			else _K.VIP.ORIGINAL_ASSET_ID
		task.defer(priceUpdaters.updateAssetPriceText, vipButtonGlobal._content.Price, activeId, `<b>SHOW</b>`, onSale)
	end

	task.defer(initVipButtonPrice)
	if _K.VIP.saleStateChanged then
		ctx.addCleanup(_K.VIP.saleStateChanged:Connect(function(saleOn: boolean, newId: number)
			if ctx.isDestroyed() then
				return
			end
			vipSaleActive(saleOn)
			if
				(ctx.state.getDonationLevel() ~= nil or debugShowPrices)
				and not (ctx.getDonationLevelValue() >= 3 and not debugShowPrices)
				and vipButtonGlobal._content.Price.Text ~= `<b>SHOW</b>`
				and vipButtonGlobal._content.Price.Text ~= `<b>HIDE</b>`
			then
				vipPriceRequested = true
				task.defer(
					priceUpdaters.updateAssetPriceText,
					vipButtonGlobal._content.Price,
					newId or (if saleOn then _K.VIP.SALE_ASSET_ID else _K.VIP.ORIGINAL_ASSET_ID),
					`<b>SHOW</b>`,
					saleOn
				)
			end
		end))
	end

	if vipDeveloperPassId then
		task.defer(priceUpdaters.updatePassPriceText, vipButtonDeveloper._content.Price, vipDeveloperPassId)
	end

	return {
		gamePasses = gamePasses,
		vipList = vipList,
		vipDeveloperPassId = vipDeveloperPassId,
		initVipButtonPrice = initVipButtonPrice,
		generateDonationButtons = generateDonationButtons,
	}
end

return Donations
