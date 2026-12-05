local UI = require(script.Parent.Parent:WaitForChild("UI"))

local ItemCard = {}

local CARD = 96
ItemCard.CARD = CARD

export type SlotEntry = {
	key: string,
	mode: "wear" | "try",
	reset: () -> (),
	trialId: number?,
}

export type CardController = {
	itemKey: string,
	equipSlot: string,
	setEquipped: (boolean) -> (),
	setTrying: (boolean) -> (),
	isEquipped: () -> boolean,
	isTrying: () -> boolean,
}

local NON_WEARABLE_ASSET_TYPES: { [number]: true } = {}
do
	local avatarBackground = Enum.AvatarAssetType:FromName("AvatarBackground")
	if avatarBackground then
		NON_WEARABLE_ASSET_TYPES[avatarBackground.Value] = true
	end
end

function ItemCard.makePriceLabel(opts: { Size: any?, TextSize: any?, TextWrapped: boolean? }?)
	local config = opts or {}
	return UI.new "TextLabel" {
		Name = "Price",
		LayoutOrder = 8,
		AutoLocalize = false,
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
		FontFace = UI.Theme.FontMono,
		TextSize = config.TextSize or UI.Theme.FontSizeLarge,
		TextColor3 = UI.Theme.PrimaryText,
		TextStrokeColor3 = UI.Theme.Primary,
		TextStrokeTransparency = UI.Theme.TextStrokeTransparency,
		TextWrapped = if config.TextWrapped ~= nil then config.TextWrapped else true,
		Size = config.Size or function()
			return UDim2.fromOffset(UI.Theme.FontSizeLarge(), 32)
		end,
		Text = "?",
		RichText = true,
	}
end

function ItemCard.makeSectionHeader(name: string, titleText: any, rightChild: any?, extraBeforeSpacer: any?)
	local children: { any } = {
		Name = name,
		LayoutOrder = 1,
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 0),
		UI.list { direction = "x", gap = UI.Theme.PaddingHalf, verticalAlign = "center" },

		UI.new "TextLabel" {
			LayoutOrder = 1,
			AutoLocalize = false,
			AutomaticSize = Enum.AutomaticSize.XY,
			BackgroundTransparency = 1,
			FontFace = UI.Theme.Font,
			TextSize = UI.Theme.FontSizeSmall,
			TextColor3 = UI.Theme.PrimaryText,
			TextTransparency = 0.2,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = titleText,
			RichText = true,
		},
	}
	if extraBeforeSpacer then
		table.insert(children, extraBeforeSpacer)
	end
	table.insert(children, UI.new "Spacer" { LayoutOrder = if extraBeforeSpacer then 3 else 2 })
	if rightChild then
		table.insert(children, rightChild)
	end
	return UI.new("Frame")(children)
end

local function makeFavoriteOverlay(_K: any, id: number, isBundle: boolean)
	return UI.new "ImageLabel" {
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(28, 28),
		Position = UDim2.fromOffset(2, 2),
		Image = "rbxasset://textures/ui/InspectMenu/ico_favorite@2x.png",
		ImageColor3 = Color3.new(0, 0, 0),
		ImageTransparency = 0.875,
	},
		UI.new "ImageButton" {
			Name = "FavoriteButton",
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.fromOffset(24, 24),
			Image = "rbxasset://textures/ui/InspectMenu/ico_favorite@2x.png",
			ImageColor3 = Color3.new(1, 0.8, 0),
			Activated = function()
				local _ = pcall(function()
					_K.Service.AvatarEditor:PromptSetFavorite(id, if isBundle then 2 else 1, true)
				end)
			end,
			UI.new "Tooltip" {
				Text = "Add to Favorites",
			},
		}
end

local function makeBadge(name: string, richText: string)
	return UI.new "TextLabel" {
		Name = name,
		AutoLocalize = false,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 4, 1, -4),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 16),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.25,
		FontFace = UI.Theme.FontMono,
		TextSize = 10,
		TextColor3 = Color3.new(1, 1, 1),
		Text = richText,
		RichText = true,
		UI.corner(UI.Theme.CornerPadded),
		UI.padding { x = UDim.new(0, 5) },
	}
end

local function makeCardFrame(opts: {
	_K: any,
	parent: Instance?,
	id: number,
	isBundle: boolean,
	name: string,
	order: number,
	visible: any,
	thumbnail: string,
	topRightControl: any?,
	badge: any?,
	thumbActivated: (() -> ())?,
	thumbTooltip: string?,
})
	local favShadow, favBtn = makeFavoriteOverlay(opts._K, opts.id, opts.isBundle)

	local thumbOverlay = UI.new "ImageLabel" {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		Image = opts.thumbnail,

		favShadow,
		favBtn,
		opts.topRightControl,
		opts.badge,
	}

	local thumbContainer
	if opts.thumbActivated then
		thumbContainer = UI.new "ImageButton" {
			Name = "PreviewThumb",
			LayoutOrder = 1,
			AutoButtonColor = false,
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.875,
			Size = UDim2.fromOffset(CARD, CARD),
			Image = "rbxasset://textures/meshPartFallback.png",
			ImageTransparency = 0.75,
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(16, 16),
			Activated = opts.thumbActivated,

			UI.corner(UI.Theme.CornerPadded),
			UI.new "Stroke" {},
			if opts.thumbTooltip then UI.new "Tooltip" { Text = opts.thumbTooltip } else nil,
			thumbOverlay,
		}
	else
		thumbContainer = UI.new "ImageLabel" {
			LayoutOrder = 1,
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = 0.875,
			Size = UDim2.fromOffset(CARD, CARD),
			Image = "rbxasset://textures/meshPartFallback.png",
			ImageTransparency = 0.75,
			ScaleType = Enum.ScaleType.Tile,
			TileSize = UDim2.fromOffset(16, 16),

			UI.corner(UI.Theme.CornerPadded),
			UI.new "Stroke" {},
			thumbOverlay,
		}
	end

	return UI.new "Frame" {
		Parent = opts.parent,
		Name = tostring(opts.id),
		LayoutOrder = opts.order,
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(CARD, 0),
		Visible = opts.visible,

		UI.list { gap = UI.Theme.PaddingHalf },

		thumbContainer,

		UI.new "TextLabel" {
			Name = "ItemName",
			LayoutOrder = 2,
			AutoLocalize = false,
			BackgroundTransparency = 1,
			FontFace = UI.Theme.Font,
			TextSize = UI.Theme.FontSizeSmall,
			TextColor3 = UI.Theme.PrimaryText,
			TextStrokeColor3 = UI.Theme.Primary,
			TextStrokeTransparency = UI.Theme.TextStrokeTransparency,
			TextTruncate = Enum.TextTruncate.AtEnd,
			TextWrapped = false,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Center,
			Size = function()
				return UDim2.fromOffset(CARD, UI.Theme.FontSizeSmall() + 4)
			end,
			Text = opts.name,

			UI.new "Tooltip" {
				Text = opts._K.Util.String.escapeRichText(opts.name),
			},
		},
	}
end

function ItemCard.makeCard(
	ctx: any,
	item: any,
	order: number,
	parentFrame: Instance?,
	bucket: { () -> () }?,
	visibleSignal: any?,
	persistent: boolean?
)
	local _K = ctx._K
	local state = ctx.state
	local bulkKey = state.bulkKey
	local itemKey = bulkKey(item.id, item.bundle)
	local wearable = item.bundle or not (item.assetType and NON_WEARABLE_ASSET_TYPES[item.assetType])
	local scripted = if not item.bundle then ctx.scriptedById[item.id] else nil
	local setDef = if not item.bundle then ctx.setByAssetId[item.id] else nil
	local equipSlot = if scripted and scripted.equip then scripted.equip else itemKey
	local remoteMatch = if scripted and scripted.equip then scripted.equip else "catalog"
	local unlockedByDonation = scripted ~= nil and (ctx.getDonationLevelValue() or 0) >= (scripted.level or 3)
	local owned = unlockedByDonation or state.ownedCache[itemKey] == true
	local initialSlot = ctx.activeSlot[equipSlot]
	local equipped = initialSlot ~= nil and initialSlot.mode == "wear" and initialSlot.key == itemKey
	local initialTrying = initialSlot ~= nil and initialSlot.mode == "try" and initialSlot.key == itemKey
	local destroyed = false

	local isOwned = UI.signal(owned)
	local isEquipped = UI.signal(equipped)
	local isTrying = UI.signal(initialTrying)
	local tryUsed = UI.signal(ctx.triedItems[itemKey] == true)
	local priceSignal
	if item.bundle then
		priceSignal = UI.signal(item.price)
	else
		if type(item.price) == "number" then
			ctx.priceQueue.seedPrice(item.id, item.price)
		end
		priceSignal = ctx.priceQueue.getPriceSignal(item.id)
		if not owned and priceSignal:peek() == nil then
			ctx.priceQueue.requestPrice(item.id)
		end
	end
	local button

	local function setCardEquipped(value: boolean)
		equipped = value
		isEquipped(value)
	end

	local function resetEquipped()
		setCardEquipped(false)
	end

	local function setCardTrying(value: boolean)
		isTrying(value)
	end

	local function resetTrying()
		setCardTrying(false)
	end

	if equipped then
		ctx.activeSlot[equipSlot] = { key = itemKey, mode = "wear", reset = resetEquipped }
	elseif initialTrying then
		ctx.activeSlot[equipSlot] = { key = itemKey, mode = "try", reset = resetTrying, trialId = initialSlot.trialId }
	end

	local controller: CardController? = nil
	if persistent and not item.bundle then
		local createdController: CardController = {
			itemKey = itemKey,
			equipSlot = equipSlot,
			setEquipped = setCardEquipped,
			setTrying = setCardTrying,
			isEquipped = function()
				return equipped
			end,
			isTrying = function()
				return isTrying:peek()
			end,
		}
		controller = createdController
		ctx.cardControllers[item.id] = createdController
	end

	local tryButton = if wearable
		then UI.new "TextButton" {
			Name = "TryButton",
			AutoLocalize = false,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -4, 0, 4),
			AutomaticSize = Enum.AutomaticSize.X,
			Size = UDim2.fromOffset(0, 20),
			BackgroundColor3 = function()
				return if isTrying() then Color3.fromRGB(200, 0, 0) else Color3.new(0, 0, 0)
			end,
			BackgroundTransparency = function()
				return if isTrying() then 0.25 else 0.35
			end,
			FontFace = UI.Theme.FontMono,
			TextSize = UI.Theme.FontSizeSmall,
			TextColor3 = Color3.new(1, 1, 1),
			Text = function()
				return if isTrying() then "<b>HIDE</b>" else "<b>TRY</b>"
			end,
			RichText = true,
			Visible = function()
				return not isOwned() and (isTrying() or not tryUsed())
			end,

			UI.corner(UI.Theme.CornerPadded),
			UI.padding { x = UDim.new(0, 6) },
			UI.new "Tooltip" {
				Text = "Try on (15s)",
			},

			Activated = function()
				if isOwned:peek() then
					return
				end
				if isTrying:peek() then
					setCardTrying(false)
					ctx.releaseSlot(equipSlot, itemKey, "try")
					ctx.refreshSetStates()
					_K.Remote.VIPUGCMethod:Fire(item.id, remoteMatch, false, item.name, item.bundle)
					return
				end
				if tryUsed:peek() then
					return
				end
				local myTrialId = ctx.nextTrialId()
				tryUsed(true)
				ctx.triedItems[itemKey] = true
				setCardTrying(true)
				ctx.claimSlot(equipSlot, itemKey, "try", resetTrying, myTrialId)
				ctx.refreshSetStates()
				_K.Remote.VIPUGCMethod:Fire(item.id, remoteMatch, true, item.name, item.bundle)
				_K.Notify({
					From = "_K",
					Text = `Trying <b>{_K.Util.String.escapeRichText(item.name)}</b> (15s).\n<i>Click to buy!</i>`,
					Duration = 15,
					Activated = function()
						if ctx.isItemOwned(item, itemKey) then
							return
						end
						ctx.promptBuyItems(item.id, item.bundle)
					end,
				})
				task.delay(15, function()
					local current = ctx.activeSlot[equipSlot]
					if current and current.trialId == myTrialId then
						ctx.activeSlot[equipSlot] = nil
						current.reset()
						if not ctx.isDestroyed() then
							ctx.refreshSetStates()
							ctx.firePostTryToast(item, function()
								return ctx.isItemOwned(item, itemKey)
							end)
						end
					end
				end)
			end,
		}
		else nil

	local vfxBadgeColor = if setDef and setDef.accent then setDef.accent else "#5eead4"
	local vfxBadge = if scripted then makeBadge("VFXBadge", `<font color='{vfxBadgeColor}'><b>VFX</b></font>`) else nil

	local frame = makeCardFrame({
		_K = _K,
		parent = parentFrame or ctx.catalogGrid,
		id = item.id,
		isBundle = item.bundle == true,
		name = item.name,
		order = order,
		visible = if visibleSignal ~= nil then visibleSignal else true,
		thumbnail = ctx.catalog.thumbnail(item.id, item.bundle),
		topRightControl = tryButton,
		badge = vfxBadge,
	})

	local function setOwned()
		if owned or destroyed then
			return
		end
		owned = true
		isOwned(true)
		state.setOwned(itemKey, true)
		if isTrying:peek() then
			setCardTrying(false)
			ctx.releaseSlot(equipSlot, itemKey, "try")
			ctx.refreshSetStates()
		end
	end

	button = UI.new "Button" {
		Parent = frame,
		LayoutOrder = 3,
		BackgroundColor3 = function()
			if isOwned() and wearable then
				return if isEquipped() then Color3.fromRGB(200, 0, 0) else Color3.fromRGB(0, 200, 0)
			end
			return UI.Theme.Secondary()
		end,
		BackgroundTransparency = function()
			if isOwned() then
				return if wearable then 0.5 else UI.Theme.TransparencyHeavy()
			end
			return UI.Theme.TransparencyHeavy()
		end,
		Icon = function()
			return if isOwned() then "" else "rbxasset://textures/ui/common/robux.png"
		end,
		IconProperties = { ImageColor3 = UI.Theme.PrimaryText },
		Label = function()
			if isOwned() then
				if not wearable then
					return "<b>OWNED</b>"
				end
				return if isEquipped() then "<b>HIDE</b>" else "<b>WEAR</b>"
			end
			local p = priceSignal()
			return if p then `<b>{p}</b>` else "<b>Buy</b>"
		end,
		LabelProperties = {
			FontFace = UI.Theme.FontMono,
			TextTruncate = Enum.TextTruncate.None,
		},
		TextSize = UI.Theme.FontSizeLarge,
		TextXAlignment = function()
			return if isOwned() then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
		end,
		Size = UDim2.fromOffset(CARD, 32),

		Activated = function()
			if owned then
				if not wearable then
					return
				end
				local nextEquipped = not equipped
				if nextEquipped then
					ctx.claimSlot(equipSlot, itemKey, "wear", resetEquipped)
					setCardEquipped(true)
				else
					ctx.releaseSlot(equipSlot, itemKey, "wear")
					setCardEquipped(false)
				end
				ctx.refreshSetStates()
				_K.Remote.VIPUGCMethod:Fire(item.id, remoteMatch, equipped, item.name, item.bundle)
				return
			end
			ctx.promptBuyItems(item.id, item.bundle)
		end,
	}

	if scripted and scripted.tip then
		UI.new "Tooltip" {
			Parent = button._instance,
			Text = scripted.tip,
			Hovering = button._hovering,
		}
	end

	local stopBulk = ctx.watchBulk(item.id, function(purchased)
		if purchased then
			setOwned()
		end
	end, item.bundle)

	local stopPurchase
	if not item.bundle then
		stopPurchase = ctx.watchAssetPurchase(item.id, function()
			setOwned()
			_K.Remote.VIPCheck:Fire(item.id, false)
		end)
	end

	local stopOwnedChanged = state.onOwnedChanged(function(changedKey: string, value: boolean)
		if changedKey == itemKey and value then
			setOwned()
		end
	end)

	local donationWatcher
	if scripted and not owned then
		donationWatcher = function(level: number)
			if level >= (scripted.level or 3) then
				setOwned()
			end
		end
		table.insert(ctx.donationLevelWatchers, donationWatcher)
	end

	if not owned then
		state.checkOwned(item, if persistent then nil else state.getSearchToken(), setOwned)
	end

	table.insert(bucket or ctx.catalogCards, function()
		destroyed = true
		if controller and ctx.cardControllers[item.id] == controller then
			ctx.cardControllers[item.id] = nil
		end
		stopBulk()
		if stopPurchase then
			stopPurchase()
		end
		stopOwnedChanged()
		if donationWatcher then
			local idx = table.find(ctx.donationLevelWatchers, donationWatcher)
			if idx then
				table.remove(ctx.donationLevelWatchers, idx)
			end
		end
		button:Destroy()
		frame:Destroy()
	end)
	return frame
end

function ItemCard.makeEmoteCard(ctx: any, emote: any, order: number, visibleSignal: any)
	local _K = ctx._K
	local state = ctx.state
	local id: number = emote.emoteId
	local itemKey = state.bulkKey(id, false)
	local emoteEnv = ctx.getEmoteEnv()
	local playingEmoteId = if emoteEnv and emoteEnv.emoteId then emoteEnv.emoteId else nil
	local owned = emote.owned == true or state.ownedCache[itemKey] == true
	local destroyed = false

	local isOwned = UI.signal(owned)
	local priceSignal = ctx.priceQueue.getPriceSignal(id)
	if not owned and priceSignal:peek() == nil then
		ctx.priceQueue.requestPrice(id)
	end
	local button

	local function canPlay(): boolean
		return isOwned() or ctx.hasEmoteAccessSignal()
	end

	local previewButton = UI.new "TextButton" {
		Name = "PreviewButton",
		AutoLocalize = false,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -4, 0, 4),
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 20),
		BackgroundColor3 = Color3.fromRGB(51, 95, 255),
		BackgroundTransparency = 0.15,
		FontFace = UI.Theme.FontMono,
		TextSize = UI.Theme.FontSizeSmall,
		TextColor3 = Color3.new(1, 1, 1),
		Text = "<b>3D</b>",
		RichText = true,
		UI.corner(UI.Theme.CornerPadded),
		UI.padding { x = UDim.new(0, 6) },
		UI.new "Tooltip" {
			Text = "Preview in 3D",
		},
		Activated = function()
			ctx.openEmotePreview(id)
		end,
	}

	local emoteBadge = makeBadge("EmoteBadge", `<font color='#7dd3fc'><b>EMOTE</b></font>`)

	local frame = makeCardFrame({
		_K = _K,
		parent = ctx.emotesGrid,
		id = id,
		isBundle = false,
		name = emote.name,
		order = order,
		visible = visibleSignal,
		thumbnail = ctx.catalog.thumbnail(id, false),
		topRightControl = previewButton,
		badge = emoteBadge,
		thumbActivated = function()
			ctx.openEmotePreview(id)
		end,
		thumbTooltip = `Preview <b>{_K.Util.String.escapeRichText(emote.name)}</b> in 3D`,
	})

	local function setEmoteOwned()
		if owned or destroyed then
			return
		end
		owned = true
		emote.owned = true
		isOwned(true)
		state.setOwned(itemKey, true)
	end

	button = UI.new "Button" {
		Parent = frame,
		LayoutOrder = 3,
		BackgroundColor3 = function()
			if canPlay() then
				local playing = playingEmoteId ~= nil and playingEmoteId() == id
				return if playing then Color3.fromRGB(200, 0, 0) else Color3.fromRGB(0, 200, 0)
			end
			return UI.Theme.Secondary()
		end,
		BackgroundTransparency = function()
			if canPlay() then
				return 0.5
			end
			return UI.Theme.TransparencyHeavy()
		end,
		Icon = function()
			return if canPlay() then "" else "rbxasset://textures/ui/common/robux.png"
		end,
		IconProperties = { ImageColor3 = UI.Theme.PrimaryText },
		Label = function()
			if canPlay() then
				local playing = playingEmoteId ~= nil and playingEmoteId() == id
				return if playing then "<b>STOP</b>" else "<b>PLAY</b>"
			end
			local p = priceSignal()
			return if p then `<b>{p}</b>` else "<b>Buy</b>"
		end,
		LabelProperties = {
			FontFace = UI.Theme.FontMono,
			TextTruncate = Enum.TextTruncate.None,
		},
		TextSize = UI.Theme.FontSizeLarge,
		TextXAlignment = function()
			return if canPlay() then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left
		end,
		Size = UDim2.fromOffset(CARD, 32),

		Activated = function()
			if isOwned:peek() or ctx.hasEmoteAccessSignal:peek() then
				local envNow = ctx.getEmoteEnv()
				if envNow and type(envNow.playEmoteItem) == "function" then
					envNow.playEmoteItem(emote)
				elseif _K.Process and _K.Process.runCommands and _K.getCommandPrefix then
					_K.Process.runCommands(_K, _K.LocalPlayer.UserId, `{_K.getCommandPrefix()}emote me {id}`)
				end
				return
			end
			if emote.canSell == false then
				if _K.Data.settings and _K.Data.settings.vip and _K.PromptPurchaseVIP then
					_K.PromptPurchaseVIP()
				end
				return
			end
			ctx.promptBuyItems(id, false)
		end,
	}

	local stopBulk = ctx.watchBulk(id, function(purchased)
		if purchased then
			setEmoteOwned()
		end
	end, false)

	local stopPurchase = ctx.watchAssetPurchase(id, setEmoteOwned)

	local stopOwnedChanged = state.onOwnedChanged(function(changedKey: string, value: boolean)
		if changedKey == itemKey and value then
			setEmoteOwned()
		end
	end)

	if not owned then
		state.checkOwned({ id = id, bundle = false }, nil, setEmoteOwned)
	end

	table.insert(ctx.emoteCards, function()
		destroyed = true
		stopBulk()
		if stopPurchase then
			stopPurchase()
		end
		stopOwnedChanged()
		button:Destroy()
		frame:Destroy()
	end)
end

return ItemCard
