local UI = require(script.Parent.Parent:WaitForChild("UI"))
local ItemCard = require(script.Parent:WaitForChild("ItemCard"))

local ThemeSets = {}

local function collectMissingSetItems(setDef: any, isScriptedItemOwned: (number) -> boolean): { number }
	local missing: { number } = {}
	for _, assetId in setDef.items do
		if not isScriptedItemOwned(assetId) then
			table.insert(missing, assetId)
		end
	end
	return missing
end

function ThemeSets.build(ctx: any)
	local _K = ctx._K
	local state = ctx.state
	local bulkKey = state.bulkKey
	local scriptedById = ctx.scriptedById
	local themeSets = ctx.themeSets

	local setsCarouselList = UI.list {
		direction = "x",
		gap = UI.Theme.PaddingWithStroke,
		verticalAlign = "center",
	}
	local setsCarouselContentSize = UI.property(setsCarouselList, "AbsoluteContentSize")

	local setsCarousel = UI.new "ScrollingFrame" {
		Name = "SetsCarousel",
		LayoutOrder = 2,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = function()
			local contentY = setsCarouselContentSize().Y
			local cardHeight = if contentY > 0
				then math.ceil(contentY)
				else 90 + UI.Theme.FontSize() + UI.Theme.PaddingHalf().Offset * 2
			return UDim2.new(1, 0, 0, cardHeight + 14)
		end,
		CanvasSize = UDim2.fromScale(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = UI.Theme.Secondary,
		ScrollBarImageTransparency = UI.Theme.TransparencyClamped,
		TopImage = UI.Theme.ScrollTopImage,
		MidImage = UI.Theme.ScrollMidImage,
		BottomImage = UI.Theme.ScrollBottomImage,
		HorizontalScrollBarInset = Enum.ScrollBarInset.ScrollBar,

		UI.padding { x = UDim.new(0, 2), y = UDim.new(0, 4) },
		setsCarouselList,
		__CLEAN = { setsCarouselContentSize },
	}

	local setsSection = UI.new "Frame" {
		Name = "SetsSection",
		LayoutOrder = 2,
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 0),
		Visible = function()
			return ctx.visibleSetCount() > 0
		end,

		UI.list { gap = UI.Theme.PaddingHalf },

		ItemCard.makeSectionHeader(
			"SetsHeader",
			"<b>Theme Sets</b>",
			UI.new "TextLabel" {
				LayoutOrder = 3,
				AutoLocalize = false,
				AutomaticSize = Enum.AutomaticSize.XY,
				BackgroundTransparency = 1,
				FontFace = UI.Theme.Font,
				TextSize = UI.Theme.FontSizeSmall,
				TextColor3 = UI.Theme.PrimaryText,
				TextTransparency = 0.5,
				TextXAlignment = Enum.TextXAlignment.Right,
				Text = "2+ pieces boost VFX",
			}
		),

		setsCarousel,
	}

	local setFilterEntries: { { searchText: string, visible: any } } = {}
	local function filterSets()
		ctx.filterEntries(setFilterEntries, ctx.visibleSetCount)
	end

	local setsBuilt = false
	local function ensureSetsBuilt()
		if setsBuilt or ctx.isDestroyed() then
			return
		end
		setsBuilt = true
		local setTried: { [string]: boolean } = {}
		local setEquipped: { [string]: boolean } = {}

		for setIndex, setDef in themeSets do
			ctx.deferWait()
			if ctx.isDestroyed() then
				return
			end
			UI.batch(function()
				local ownedCount = UI.signal(0)
				local tryingSet = UI.signal(false)
				local usedTry = UI.signal(setTried[setDef.id] == true)
				local wearingSet = UI.signal(setEquipped[setDef.id] == true)
				local tryEntries: { { assetId: number, equip: string, name: string, key: string, mode: "wear" | "try" } } =
					{}
				local tryGen = 0

				local function syncSetState()
					local allWorn = #setDef.items > 0
					for _, assetId in setDef.items do
						local ugc = scriptedById[assetId]
						local slot = if ugc and ugc.equip then ugc.equip else bulkKey(assetId, false)
						local entry = ctx.activeSlot[slot]
						if not entry or entry.mode ~= "wear" or entry.key ~= bulkKey(assetId, false) then
							allWorn = false
							break
						end
					end
					wearingSet(allWorn)
					setEquipped[setDef.id] = allWorn
					if tryingSet:peek() then
						local anyTrying = false
						for _, entry in tryEntries do
							local current = ctx.activeSlot[entry.equip]
							if current and current.key == entry.key and current.mode == entry.mode then
								anyTrying = true
								break
							end
						end
						if not anyTrying then
							tryGen += 1
							table.clear(tryEntries)
							tryingSet(false)
						end
					end
				end
				table.insert(ctx.setStateUpdaters, syncSetState)

				local function stopSetTry(fireForTry: boolean)
					if not tryingSet:peek() then
						return
					end
					tryGen += 1
					tryingSet(false)
					local entries = table.clone(tryEntries)
					table.clear(tryEntries)
					for _, entry in entries do
						local current = ctx.activeSlot[entry.equip]
						if current and current.key == entry.key and current.mode == entry.mode then
							ctx.activeSlot[entry.equip] = nil
							local ctrl = ctx.cardControllers[entry.assetId]
							if ctrl then
								if entry.mode == "try" then
									ctrl.setTrying(false)
								else
									ctrl.setEquipped(false)
								end
							end
							if fireForTry or entry.mode == "wear" then
								_K.Remote.VIPUGCMethod:Fire(entry.assetId, entry.equip, false, entry.name, false)
							end
						end
					end
					ctx.refreshSetStates()
				end

				local searchParts = { string.lower(setDef.name), string.lower(setDef.description or "") }
				local setItemKeys: { [string]: true } = {}
				for _, assetId in setDef.items do
					setItemKeys[bulkKey(assetId, false)] = true
					local ugc = scriptedById[assetId]
					if ugc and ugc.name then
						table.insert(searchParts, string.lower(ugc.name))
					end
				end
				local searchText = table.concat(searchParts, " ")
				local kw = string.lower(ctx.getKeyword())
				local setCardVisible = UI.signal(kw == "" or string.find(searchText, kw, 1, true) ~= nil)
				table.insert(setFilterEntries, {
					searchText = searchText,
					visible = setCardVisible,
				})

				local function recountOwned()
					if ctx.isDestroyed() then
						return
					end
					local count = 0
					for _, assetId in setDef.items do
						if ctx.isScriptedItemOwned(assetId) then
							count += 1
						end
					end
					ownedCount(count)
				end
				recountOwned()

				ctx.addCleanup(state.onOwnedChanged(function(changedKey: string)
					if setItemKeys[changedKey] then
						recountOwned()
					end
				end))

				for _, assetId in setDef.items do
					if not ctx.isScriptedItemOwned(assetId) then
						state.checkOwned({ id = assetId, bundle = false }, nil, recountOwned)
					end
					ctx.addCleanup(ctx.watchBulk(assetId, function(purchased)
						if purchased then
							state.setOwned(bulkKey(assetId, false), true)
						end
					end, false))
				end
				table.insert(ctx.donationLevelWatchers, recountOwned)

				local thumbRow = UI.new "Frame" {
					LayoutOrder = 2,
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					Size = UDim2.fromScale(1, 0),
					UI.list { direction = "x", gap = 4 },
				}

				for itemOrder, assetId in setDef.items do
					local ugc = scriptedById[assetId]
					local itemName = if ugc then ugc.name else tostring(assetId)
					UI.new "ImageLabel" {
						Parent = thumbRow,
						LayoutOrder = itemOrder,
						BackgroundColor3 = Color3.new(0, 0, 0),
						BackgroundTransparency = 0.75,
						Size = UDim2.fromOffset(38, 38),
						Image = ctx.catalog.thumbnail(assetId, false),
						UI.corner(UI.Theme.CornerPadded),
						UI.new "Stroke" {},
						UI.new "Tooltip" {
							Text = if ugc and ugc.tip then ugc.tip else _K.Util.String.escapeRichText(itemName),
						},
					}
				end

				local accentColor = Color3.fromHex(setDef.accent or "#5eead4")
				local setBuyBtn = UI.new "Button" {
					LayoutOrder = 2,
					Size = UDim2.fromOffset(0, 26),
					BackgroundColor3 = function()
						if ownedCount() >= #setDef.items then
							return if wearingSet() then Color3.fromRGB(200, 0, 0) else Color3.fromRGB(0, 200, 0)
						end
						return UI.Theme.Secondary()
					end,
					BackgroundTransparency = function()
						return if ownedCount() >= #setDef.items then 0.5 else UI.Theme.TransparencyHeavy()
					end,
					Icon = function()
						return if ownedCount() >= #setDef.items then "" else "rbxasset://textures/ui/common/robux.png"
					end,
					IconProperties = { ImageColor3 = UI.Theme.PrimaryText },
					Label = function()
						local owned = ownedCount()
						local total = #setDef.items
						if owned >= total then
							return if wearingSet() then "<b>Hide Set</b>" else "<b>Wear Set</b>"
						elseif owned > 0 then
							return `<b>Complete ({total - owned})</b>`
						end
						return `<b>Buy ({total})</b>`
					end,
					LabelProperties = { RichText = true, TextSize = UI.Theme.FontSizeSmall },
					Activated = function()
						local missing = collectMissingSetItems(setDef, ctx.isScriptedItemOwned)
						if #missing == 0 then
							local nextWear = not wearingSet:peek()
							if nextWear then
								for _, assetId in setDef.items do
									local ugc = scriptedById[assetId]
									if ugc then
										local itemKey = bulkKey(assetId, false)
										local slot = ugc.equip
										local ctrl = ctx.cardControllers[assetId]
										if ctrl then
											ctx.claimSlot(slot, itemKey, "wear", function()
												ctrl.setEquipped(false)
											end)
											ctrl.setEquipped(true)
										else
											ctx.claimSlot(slot, itemKey, "wear", function() end)
										end
										_K.Remote.VIPUGCMethod:Fire(assetId, slot, true, ugc.name, false)
									end
								end
							else
								for _, assetId in setDef.items do
									local ugc = scriptedById[assetId]
									if ugc then
										local itemKey = bulkKey(assetId, false)
										local slot = ugc.equip
										local current = ctx.activeSlot[slot]
										if current and current.mode == "wear" and current.key == itemKey then
											ctx.activeSlot[slot] = nil
											local ctrl = ctx.cardControllers[assetId]
											if ctrl then
												ctrl.setEquipped(false)
											end
											_K.Remote.VIPUGCMethod:Fire(assetId, slot, false, ugc.name, false)
										end
									end
								end
							end
							ctx.refreshSetStates()
							return
						end
						ctx.promptBuyItems(missing)
					end,
				}
				UI.flex("fill").Parent = setBuyBtn._instance

				UI.new "Frame" {
					Parent = setsCarousel,
					Name = `Set_{setDef.id}`,
					LayoutOrder = setIndex,
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundColor3 = UI.Theme.Primary,
					BackgroundTransparency = 0.4,
					Size = UDim2.fromOffset(232, 0),
					Visible = setCardVisible,

					UI.corner(UI.Theme.CornerPadded),
					UI.padding(UI.Theme.PaddingHalf),
					UI.new "UIStroke" {
						Color = accentColor,
						Thickness = 1,
						Transparency = 0.45,
					},
					UI.list { gap = 4 },

					UI.new "Frame" {
						LayoutOrder = 1,
						AutomaticSize = Enum.AutomaticSize.Y,
						BackgroundTransparency = 1,
						Size = UDim2.fromScale(1, 0),
						UI.list { direction = "x", gap = 4, verticalAlign = "center" },

						UI.new "TextLabel" {
							LayoutOrder = 1,
							AutoLocalize = false,
							AutomaticSize = Enum.AutomaticSize.XY,
							BackgroundTransparency = 1,
							FontFace = UI.Theme.Font,
							TextSize = UI.Theme.FontSize,
							TextColor3 = UI.Theme.PrimaryText,
							TextXAlignment = Enum.TextXAlignment.Left,
							Text = `<font color='{setDef.accent}'><b>{setDef.name}</b></font>`,
							RichText = true,
						},

						UI.new "Spacer" { LayoutOrder = 2 },

						UI.new "TextLabel" {
							LayoutOrder = 3,
							AutoLocalize = false,
							AutomaticSize = Enum.AutomaticSize.XY,
							BackgroundTransparency = 1,
							FontFace = UI.Theme.FontMono,
							TextSize = UI.Theme.FontSizeSmall,
							TextColor3 = UI.Theme.PrimaryText,
							TextTransparency = 0.35,
							Text = function()
								return `{ownedCount()}/{#setDef.items}`
							end,
						},
					},

					thumbRow,

					UI.new "TextLabel" {
						LayoutOrder = 3,
						AutoLocalize = false,
						BackgroundTransparency = 1,
						FontFace = UI.Theme.Font,
						TextSize = 11,
						TextColor3 = UI.Theme.PrimaryText,
						TextTransparency = 0.35,
						TextTruncate = Enum.TextTruncate.AtEnd,
						TextWrapped = false,
						TextXAlignment = Enum.TextXAlignment.Left,
						Size = UDim2.new(1, 0, 0, 14),
						Text = setDef.description,
					},

					UI.new "Frame" {
						LayoutOrder = 4,
						BackgroundTransparency = 1,
						Size = UDim2.new(1, 0, 0, 26),
						UI.list { direction = "x", gap = 4, verticalAlign = "center" },

						UI.new "Button" {
							LayoutOrder = 1,
							Size = UDim2.fromOffset(92, 26),
							Visible = function()
								return ownedCount() < #setDef.items and (tryingSet() or not usedTry())
							end,
							Label = function()
								return if tryingSet() then "<b>Hide</b>" else "<b>Try (15s)</b>"
							end,
							LabelProperties = { RichText = true, TextSize = UI.Theme.FontSizeSmall },
							Activated = function()
								if tryingSet:peek() then
									stopSetTry(true)
									return
								end
								if usedTry:peek() then
									return
								end
								usedTry(true)
								setTried[setDef.id] = true
								tryingSet(true)
								tryGen += 1
								local myGen = tryGen
								table.clear(tryEntries)
								for _, assetId in setDef.items do
									local ugc = scriptedById[assetId]
									if not ugc then
										continue
									end
									local itemKey = bulkKey(assetId, false)
									local slot = ugc.equip
									local pieceOwned = ctx.isScriptedItemOwned(assetId)
									local current = ctx.activeSlot[slot]
									if pieceOwned and current and current.mode == "wear" and current.key == itemKey then
										continue
									end
									local mode: "wear" | "try" = if pieceOwned then "wear" else "try"
									local ctrl = ctx.cardControllers[assetId]
									if ctrl then
										if mode == "try" then
											ctx.claimSlot(slot, itemKey, "try", function()
												ctrl.setTrying(false)
											end)
											ctrl.setTrying(true)
										else
											ctx.claimSlot(slot, itemKey, "wear", function()
												ctrl.setEquipped(false)
											end)
											ctrl.setEquipped(true)
										end
									else
										ctx.claimSlot(slot, itemKey, mode, function() end)
									end
									table.insert(tryEntries, {
										assetId = assetId,
										equip = slot,
										name = ugc.name,
										key = itemKey,
										mode = mode,
									})
									_K.Remote.VIPUGCMethod:Fire(assetId, slot, true, ugc.name, false)
								end
								ctx.refreshSetStates()
								_K.Notify({
									From = "_K",
									Text = `Trying <b>{setDef.name}</b> (15s) with Set Synergy active.\n<i>Click to buy unowned pieces!</i>`,
									Duration = 15,
									Activated = function()
										local missing = collectMissingSetItems(setDef, ctx.isScriptedItemOwned)
										if #missing > 0 then
											ctx.promptBuyItems(missing)
										end
									end,
								})
								task.delay(15, function()
									if not ctx.isDestroyed() and myGen == tryGen and tryingSet:peek() then
										stopSetTry(false)
										local missing = collectMissingSetItems(setDef, ctx.isScriptedItemOwned)
										if #missing > 0 and _K.client.settings.vip:peek() then
											_K.Notify({
												From = "_K",
												Text = `Liked the <b>{setDef.name}</b>? Click to buy all {#missing} remaining pieces in one checkout.`,
												Duration = 10,
												Activated = function()
													ctx.promptBuyItems(missing)
												end,
											})
										end
									end
								end)
							end,
						},

						setBuyBtn,
					},
				}
			end)
		end
		filterSets()
	end

	return {
		setsSection = setsSection,
		ensureSetsBuilt = ensureSetsBuilt,
		filterSets = filterSets,
	}
end

return ThemeSets
