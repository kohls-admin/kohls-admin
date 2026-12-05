local MarketState = require(script.Parent:WaitForChild("MarketState"))
local UI = require(script.Parent:WaitForChild("UI"))
local Donations = require(script:WaitForChild("Donations"))
local HostPerks = require(script:WaitForChild("HostPerks"))
local ItemCard = require(script:WaitForChild("ItemCard"))
local PriceQueue = require(script:WaitForChild("PriceQueue"))
local ThemeSets = require(script:WaitForChild("ThemeSets"))

local Market = {}
Market.__index = Market

local SCROLL_LOAD_MARGIN = 240
local EMOTE_ASSET_TYPE = Enum.AvatarAssetType.EmoteAnimation.Value
local LEGACY_WING_IDS: { [number]: true } = {
	[133292294488871] = true, -- Light Wings (neon)
	[110848154960799] = true, -- Dark Wings (neon)
	[92807314389236] = true, -- Gold Wings (neon)
}
local KIND_ERA_RANK: { [string]: number } = {
	aura = 1,
	mantle = 2,
	sigil = 3,
	star = 4,
	wings = 5,
	halo = 6,
	crown = 7,
}

local function getScriptedEraRank(ugc: any): number
	if ugc.kind == "wings" and LEGACY_WING_IDS[ugc.id] then
		return 8
	end
	return KIND_ERA_RANK[ugc.kind] or 9
end

local function isBulkItemPurchased(_K: any, status: Enum.MarketplaceBulkPurchasePromptStatus, item: any): boolean
	if status ~= Enum.MarketplaceBulkPurchasePromptStatus.Completed then
		return false
	end
	if _K.VIP and type(_K.VIP.isBulkItemPurchased) == "function" then
		return _K.VIP.isBulkItemPurchased(item) == true
	end
	local itemStatus = item.Status or item.status
	if itemStatus == nil then
		return true
	end
	return itemStatus == Enum.MarketplaceItemPurchaseStatus.Success
		or itemStatus == Enum.MarketplaceItemPurchaseStatus.AlreadyOwned
end

local function collectSyncedDancers(
	_K: any,
	players: { Player },
	localPlayer: Player?
): { { player: Player, emoteId: number } }
	if _K.VIP and type(_K.VIP.collectSyncedDancers) == "function" then
		return _K.VIP.collectSyncedDancers(players, localPlayer)
	end
	local dancers: { { player: Player, emoteId: number } } = {}
	for _, plr in players do
		if plr == localPlayer then
			continue
		end
		local eid = plr:GetAttribute("_KEmoteId")
		if plr:GetAttribute("_KEmoteSync") == true and type(eid) == "number" then
			table.insert(dancers, { player = plr, emoteId = eid })
		end
	end
	return dancers
end

local function disposeCleanup(item: any)
	local t = typeof(item)
	if t == "function" then
		item()
	elseif t == "RBXScriptConnection" then
		if item.Connected then
			item:Disconnect()
		end
	elseif t == "Instance" then
		item:Destroy()
	elseif UI.isNode and UI.isNode(item) then
		UI.dispose(item)
	elseif t == "table" then
		if type(item.Destroy) == "function" then
			item:Destroy()
		elseif type(item.Disconnect) == "function" then
			item:Disconnect()
		end
	end
end

function Market.new(_K)
	local state = _K.client and _K.client.marketState
	if not state then
		state = MarketState.create(_K)
		state.start()
	end

	local scroller = UI.new "Scroller" {
		Name = "Market",
	}
	local Players = (_K.Service and _K.Service.Players) or game:GetService("Players")

	-- Set while the group has a fresh item this player hasn't opened the tab to see (the dashboard dots the tab).
	scroller.news = state.news

	local bulkKey = state.bulkKey
	local isDebugShowPrices = state.isDebugShowPrices

	UI.onFirstDisplayed(scroller._instance, function()
		state.markBuilt()
		local destroyed = false
		local cleanups: { any } = {}
		local function addCleanup(item: any)
			if item ~= nil then
				table.insert(cleanups, item)
			end
			return item
		end

		local donationLevel: number = _K.LocalPlayer:GetAttribute("_KDonationLevel") or 0
		local scriptedById = _K.VIP.purchasables.scriptedById
		local setByAssetId = _K.VIP.purchasables.setByAssetId or {}
		local themeSets = _K.VIP.purchasables.sets or {}

		local priceQueue = PriceQueue.create(_K, UI)
		addCleanup(priceQueue.stop)

		-- One listener for every bulk purchase prompt, keyed by asset/bundle type + id to avoid id collisions.
		local bulkWatchers: { [string]: { (purchased: boolean) -> () } } = {}
		local function watchBulk(id: number, callback: (purchased: boolean) -> (), bundle: boolean?)
			local key = bulkKey(id, bundle)
			local watchers = bulkWatchers[key]
			if not watchers then
				watchers = {}
				bulkWatchers[key] = watchers
			end
			table.insert(watchers, callback)
			return function()
				local index = table.find(watchers, callback)
				if index then
					table.remove(watchers, index)
					if #watchers == 0 and bulkWatchers[key] == watchers then
						bulkWatchers[key] = nil
					end
				end
			end
		end
		addCleanup(_K.Service.Marketplace.PromptBulkPurchaseFinished:Connect(function(player, status, results)
			if destroyed or player ~= _K.LocalPlayer or type(results) ~= "table" or type(results.Items) ~= "table" then
				return
			end
			for _, item in results.Items do
				local id = type(item) == "table" and tonumber(item.Id or item.id)
				if id then
					local purchased = isBulkItemPurchased(_K, status, item)
					local itemType = item.Type or item.type
					local isBundle = itemType == Enum.MarketplaceProductType.AvatarBundle
					local key = bulkKey(id, isBundle)
					if purchased then
						state.setOwned(key, true)
					end
					local watchers = bulkWatchers[key]
					if watchers then
						for _, callback in table.clone(watchers) do
							task.spawn(callback, purchased)
						end
					end
				end
			end
		end))

		-- One listener for every single-asset purchase prompt, keyed by assetId (avoids ~100 per-card connections).
		local assetPurchaseWatchers: { [number]: { () -> () } } = {}
		local function watchAssetPurchase(assetId: number, callback: () -> ())
			local watchers = assetPurchaseWatchers[assetId]
			if not watchers then
				watchers = {}
				assetPurchaseWatchers[assetId] = watchers
			end
			table.insert(watchers, callback)
			return function()
				local index = table.find(watchers, callback)
				if index then
					table.remove(watchers, index)
					if #watchers == 0 and assetPurchaseWatchers[assetId] == watchers then
						assetPurchaseWatchers[assetId] = nil
					end
				end
			end
		end
		addCleanup(_K.Service.Marketplace.PromptPurchaseFinished:Connect(function(player, assetId, purchased)
			if destroyed or not purchased or player ~= _K.LocalPlayer then
				return
			end
			state.setOwned(bulkKey(assetId, false), true)
			local watchers = assetPurchaseWatchers[assetId]
			if watchers then
				for _, callback in table.clone(watchers) do
					task.spawn(callback)
				end
			end
		end))

		local deferUtil = _K.Util and _K.Util.Defer
		local function deferReset()
			if deferUtil then
				deferUtil.reset()
			end
		end
		local function deferWait()
			if deferUtil then
				deferUtil.wait()
			end
		end
		-- Serialize deferred UI build loops so concurrent coroutines don't stomp Defer's shared deadline.
		local deferQueue: { () -> () } = {}
		local deferRunning = false
		local function enqueueDeferWork(fn: () -> ())
			if destroyed then
				return
			end
			table.insert(deferQueue, fn)
			if deferRunning then
				return
			end
			deferRunning = true
			task.defer(function()
				deferReset()
				while not destroyed and #deferQueue > 0 do
					local job = table.remove(deferQueue, 1)
					if job then
						local ok, err = pcall(job)
						if not ok then
							warn(err)
						end
					end
				end
				deferRunning = false
			end)
		end

		local catalog = _K.VIP.groupCatalog
		local keyword, loaded = "", false
		local catalogError: string? = nil
		local keywordSignal = UI.signal("")
		local gridStatus = UI.signal("")
		local loadMoreStatus = UI.signal("")
		local visibleSetCount = UI.signal(#themeSets)
		local animatedCount = UI.signal(0)
		local emoteCount = UI.signal(0)
		local dancerCount = UI.signal(0)
		local catalogCount = UI.signal(0)
		local catalogLoading = UI.signal(false)
		local hasEmoteAccessSignal = UI.signal(false)

		local donationLevelWatchers: { (level: number) -> () } = {}
		local animatedCards: { () -> () } = {}
		local animatedEntries: { { ugc: any, idx: number, era: number, frame: Frame, visible: any, searchText: string } } =
			{}
		local emoteCards: { () -> () } = {}
		local emoteEntries: { { emote: any, visible: any, searchText: string } } = {}
		local catalogCards: { () -> () } = {}
		local catalogUploadOrder: { [number]: number } = {}
		local results, shown = nil, 0
		local loadingMore = false
		local triedItems: { [string]: boolean } = {}
		local activeSlot: { [string]: ItemCard.SlotEntry } = {}
		local cardControllers: { [number]: ItemCard.CardController } = {}
		local setStateUpdaters: { () -> () } = {}
		local trialCounter = 0

		local function nextTrialId(): number
			trialCounter += 1
			return trialCounter
		end

		local function refreshSetStates()
			for _, update in setStateUpdaters do
				update()
			end
		end

		local function claimSlot(slot: string, key: string, mode: "wear" | "try", reset: () -> (), trialId: number?)
			local existing = activeSlot[slot]
			if existing and (existing.key ~= key or existing.mode ~= mode or existing.reset ~= reset) then
				activeSlot[slot] = nil
				existing.reset()
			end
			activeSlot[slot] = { key = key, mode = mode, reset = reset, trialId = trialId }
		end

		local function releaseSlot(slot: string, key: string, mode: ("wear" | "try")?)
			local existing = activeSlot[slot]
			if existing and existing.key == key and (mode == nil or existing.mode == mode) then
				activeSlot[slot] = nil
			end
		end

		local function isScriptedItemOwned(assetId: number): boolean
			local scripted = scriptedById[assetId]
			if scripted and (donationLevel or 0) >= (scripted.level or 3) then
				return true
			end
			return state.ownedCache[bulkKey(assetId, false)] == true
		end

		local function isItemOwned(item: any, itemKey: string): boolean
			if not item.bundle then
				local scripted = scriptedById[item.id]
				if scripted and (donationLevel or 0) >= (scripted.level or 3) then
					return true
				end
			end
			return state.ownedCache[itemKey] == true
		end

		local function promptBuyItems(idOrCart: any, bundle: boolean?)
			if type(idOrCart) == "table" then
				_K.Remote.PromptBulkPurchase:Fire(idOrCart)
			else
				_K.Remote.PromptBulkPurchase:Fire(idOrCart, bundle)
			end
		end

		local function firePostTryToast(item: any, wasOwned: () -> boolean)
			if destroyed or wasOwned() or not _K.client.settings.vip:peek() then
				return
			end
			local setDef = if not item.bundle then setByAssetId[item.id] else nil
			local safeName = _K.Util.String.escapeRichText(item.name)
			local body = if setDef
				then `Liked <b>{safeName}</b>? Click to buy forever, or complete the <b>{setDef.name}</b> in Market.`
				else `Liked <b>{safeName}</b>? Click to keep it across every Kohl's Admin game.`
			_K.Notify({
				From = "_K",
				Image = catalog.thumbnail(item.id, item.bundle),
				Text = body,
				Duration = 10,
				Activated = function()
					if not wasOwned() then
						promptBuyItems(item.id, item.bundle)
					end
				end,
			})
		end

		local function getEmoteEnv(): any
			local registry = _K.Registry
			local cmds = registry and registry.commands
			local cmd = cmds and cmds.emote
			return cmd and cmd.env
		end

		local function openEmotePreview(id: number)
			local emoteEnv = getEmoteEnv()
			if emoteEnv and emoteEnv.updatePreview then
				emoteEnv.updatePreview(id)
			end
		end

		local function refreshEmoteAccess()
			if destroyed then
				return
			end
			local emoteEnv = getEmoteEnv()
			if emoteEnv and type(emoteEnv.hasEmoteAccess) == "function" then
				hasEmoteAccessSignal(emoteEnv.hasEmoteAccess() == true)
			else
				hasEmoteAccessSignal((donationLevel or 0) >= 1)
			end
		end
		refreshEmoteAccess()
		table.insert(donationLevelWatchers, function()
			refreshEmoteAccess()
		end)
		if _K.Hook and _K.Hook.authChanged then
			addCleanup(_K.Hook.authChanged:Connect(refreshEmoteAccess))
		end

		local updateUnifiedEmptyStatus: () -> ()
		local function filterEntries(entries: { any }, countSignal: any, extraMatch: ((kw: string) -> boolean)?)
			local kw = string.lower(keyword)
			local kwExtra = if kw ~= "" and extraMatch then extraMatch(kw) else false
			local matched = 0
			for _, entry in entries do
				local ok = kw == "" or kwExtra or string.find(entry.searchText, kw, 1, true) ~= nil
				entry.visible(ok)
				if ok then
					matched += 1
				end
			end
			countSignal(matched)
			if updateUnifiedEmptyStatus then
				updateUnifiedEmptyStatus()
			end
		end

		local catalogGrid = UI.new "Frame" {
			Name = "Grid",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 0),

			UI.edit(UI.list {
				direction = "x",
				gap = UI.Theme.PaddingWithStroke,
				wraps = true,
			})({ HorizontalAlignment = Enum.HorizontalAlignment.Center }),
		}

		local animatedGrid = UI.new "Frame" {
			Name = "AnimatedGrid",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 0),

			UI.edit(UI.list {
				direction = "x",
				gap = UI.Theme.PaddingWithStroke,
				wraps = true,
			})({ HorizontalAlignment = Enum.HorizontalAlignment.Center }),
		}

		local syncDancersRow = UI.new "Frame" {
			Name = "SyncDancers",
			LayoutOrder = 2,
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 0),
			Visible = function()
				local disc = _K.client.settings.cosmeticDiscovery
				local discoveryOn = not disc or disc() ~= false
				return discoveryOn and dancerCount() > 0
			end,

			UI.list { direction = "x", gap = UI.Theme.PaddingHalf, wraps = true },
		}

		local emotesGrid = UI.new "Frame" {
			Name = "EmotesGrid",
			LayoutOrder = 3,
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 0),
			Visible = function()
				return emoteCount() > 0
			end,

			UI.edit(UI.list {
				direction = "x",
				gap = UI.Theme.PaddingWithStroke,
				wraps = true,
			})({ HorizontalAlignment = Enum.HorizontalAlignment.Center }),
		}

		local ctx = {
			_K = _K,
			state = state,
			catalog = catalog,
			priceQueue = priceQueue,
			DEBUG_SHOW_PRICES = isDebugShowPrices(),
			scriptedById = scriptedById,
			setByAssetId = setByAssetId,
			themeSets = themeSets,
			donationLevelWatchers = donationLevelWatchers,
			activeSlot = activeSlot,
			cardControllers = cardControllers,
			setStateUpdaters = setStateUpdaters,
			triedItems = triedItems,
			catalogGrid = catalogGrid,
			emotesGrid = emotesGrid,
			catalogCards = catalogCards,
			emoteCards = emoteCards,
			visibleSetCount = visibleSetCount,
			hasEmoteAccessSignal = hasEmoteAccessSignal,
			isDestroyed = function()
				return destroyed
			end,
			addCleanup = addCleanup,
			deferWait = deferWait,
			watchBulk = watchBulk,
			watchAssetPurchase = watchAssetPurchase,
			getDonationLevelValue = function()
				return donationLevel
			end,
			getKeyword = function()
				return keyword
			end,
			filterEntries = filterEntries,
			nextTrialId = nextTrialId,
			claimSlot = claimSlot,
			releaseSlot = releaseSlot,
			refreshSetStates = refreshSetStates,
			isScriptedItemOwned = isScriptedItemOwned,
			isItemOwned = isItemOwned,
			promptBuyItems = promptBuyItems,
			firePostTryToast = firePostTryToast,
			getEmoteEnv = getEmoteEnv,
			openEmotePreview = openEmotePreview,
		}

		local priceUpdaters = HostPerks.createPriceUpdaters(ctx)
		local donationsApi = Donations.build(ctx, priceUpdaters)
		local gamePerksSection = HostPerks.buildSection(ctx, donationsApi.vipDeveloperPassId, priceUpdaters)
		local themeSetsApi = ThemeSets.build(ctx)

		local prevGenerateDonationButtons = if _K.client then _K.client.generateDonationButtons else nil
		if _K.client then
			_K.client.generateDonationButtons = donationsApi.generateDonationButtons
		end
		addCleanup(function()
			if _K.client and _K.client.generateDonationButtons == donationsApi.generateDonationButtons then
				_K.client.generateDonationButtons = prevGenerateDonationButtons
			end
		end)

		addCleanup(_K.LocalPlayer:GetAttributeChangedSignal("_KDonationLevel"):Connect(function()
			if destroyed then
				return
			end
			local updated = _K.LocalPlayer:GetAttribute("_KDonationLevel")
			if type(updated) == "number" then
				donationLevel = math.max(donationLevel, updated)
				donationsApi.initVipButtonPrice()
				for _, watcher in table.clone(donationLevelWatchers) do
					watcher(donationLevel)
				end
			end
		end))

		local maybeLoadMore: () -> ()

		local function clearBucket(bucket: { () -> () })
			for _, destroyCard in bucket do
				destroyCard()
			end
			table.clear(bucket)
		end

		local function isCatalogEmote(item: any): boolean
			if item.bundle then
				return false
			end
			if item.assetType == EMOTE_ASSET_TYPE then
				return true
			end
			local emoteMap = _K.Data and _K.Data.emoteItemFromId
			return emoteMap ~= nil and emoteMap[item.id] ~= nil and emoteMap[item.id] ~= false
		end

		local function compareAnimated(
			a: { ugc: any, idx: number, era: number },
			b: { ugc: any, idx: number, era: number }
		): boolean
			local ua, ub = catalogUploadOrder[a.ugc.id], catalogUploadOrder[b.ugc.id]
			if (ua ~= nil) ~= (ub ~= nil) then
				return ua ~= nil
			end
			if ua and ub and ua ~= ub then
				return ua < ub
			end
			if a.era ~= b.era then
				return a.era < b.era
			end
			return a.idx > b.idx
		end

		local function reapplyAnimatedOrder()
			if #animatedEntries == 0 then
				return
			end
			table.sort(animatedEntries, compareAnimated)
			for order, entry in animatedEntries do
				if entry.frame.Parent then
					entry.frame.LayoutOrder = order
				end
			end
		end

		local function filterAnimated()
			filterEntries(animatedEntries, animatedCount)
		end

		local animatedBuilt = false
		local function ensureAnimatedBuilt()
			if animatedBuilt or destroyed then
				return
			end
			animatedBuilt = true
			local ordered: { { ugc: any, idx: number, era: number } } = {}
			for idx, ugc: any in _K.VIP.purchasables.scriptedUGC do
				table.insert(ordered, {
					ugc = ugc,
					idx = idx,
					era = getScriptedEraRank(ugc),
				})
			end
			table.sort(ordered, compareAnimated)
			for order, desc in ordered do
				deferWait()
				if destroyed then
					return
				end
				local ugc = desc.ugc
				local setDef = setByAssetId[ugc.id]
				local searchParts = { string.lower(ugc.name), string.lower(ugc.kind or "") }
				if setDef and setDef.name then
					table.insert(searchParts, string.lower(setDef.name))
				end
				local searchText = table.concat(searchParts, " ")
				local kw = string.lower(keyword)
				local matches = kw == "" or string.find(searchText, kw, 1, true) ~= nil
				local cardVisible = UI.signal(matches)
				local frame = UI.batch(function()
					return ItemCard.makeCard(ctx, {
						id = ugc.id,
						name = ugc.name,
						bundle = false,
						price = priceQueue.getCached(ugc.id),
					}, order, animatedGrid, animatedCards, cardVisible, true)
				end)
				table.insert(animatedEntries, {
					ugc = ugc,
					idx = desc.idx,
					era = desc.era,
					frame = frame,
					visible = cardVisible,
					searchText = searchText,
				})
				if matches then
					animatedCount(animatedCount:peek() + 1)
				end
			end
			reapplyAnimatedOrder()
			filterAnimated()
		end

		local renderingCatalog = false
		local catalogRenderGen = 0
		local function renderCatalog(expectedToken: number?)
			if destroyed or not results then
				return
			end
			local token = expectedToken or state.getSearchToken()
			local currentResults = results
			catalogRenderGen += 1
			local gen = catalogRenderGen
			renderingCatalog = true
			local count = catalogCount:peek()
			while shown < #currentResults.items do
				deferWait()
				if
					destroyed
					or gen ~= catalogRenderGen
					or token ~= state.getSearchToken()
					or results ~= currentResults
				then
					if gen == catalogRenderGen then
						renderingCatalog = false
					end
					return
				end
				local index = shown + 1
				local item = currentResults.items[index]
				if not item then
					break
				end
				shown = index
				if not item.bundle and type(item.price) == "number" then
					priceQueue.seedPrice(item.id, item.price)
				end
				if keyword == "" and not item.bundle and catalogUploadOrder[item.id] == nil then
					catalogUploadOrder[item.id] = index
				end
				if not item.bundle and scriptedById[item.id] then
					continue
				end
				if isCatalogEmote(item) then
					continue
				end
				count += 1
				UI.batch(function()
					ItemCard.makeCard(ctx, item, count, catalogGrid, catalogCards)
				end)
				catalogCount(count)
			end
			if destroyed or gen ~= catalogRenderGen or token ~= state.getSearchToken() or results ~= currentResults then
				if gen == catalogRenderGen then
					renderingCatalog = false
				end
				return
			end
			renderingCatalog = false
			catalogCount(count)
			if keyword == "" then
				reapplyAnimatedOrder()
			end
			if updateUnifiedEmptyStatus then
				updateUnifiedEmptyStatus()
			end
			if maybeLoadMore then
				task.defer(maybeLoadMore)
			end
		end

		maybeLoadMore = function()
			local current, token = results, state.getSearchToken()
			if destroyed or not loaded or loadingMore or renderingCatalog or not current or current.finished then
				return
			end
			local frame = scroller._instance
			local windowY = frame.AbsoluteWindowSize.Y
			local canvasY = frame.AbsoluteCanvasSize.Y
			if
				windowY > 0
				and canvasY > windowY
				and frame.CanvasPosition.Y + windowY < canvasY - SCROLL_LOAD_MARGIN
			then
				return
			end
			if windowY <= 0 and frame.CanvasPosition.Y <= 0 then
				return
			end
			loadingMore = true
			loadMoreStatus("Loading more...")
			task.spawn(function()
				local ok, why = catalog.more(current)
				if destroyed or token ~= state.getSearchToken() then
					return
				end
				loadingMore = false
				if ok then
					loadMoreStatus("")
					enqueueDeferWork(function()
						renderCatalog(token)
					end)
				else
					loadMoreStatus(why or "")
				end
			end)
		end

		addCleanup(scroller._instance:GetPropertyChangedSignal("CanvasPosition"):Connect(maybeLoadMore))
		addCleanup(scroller._instance:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(maybeLoadMore))
		addCleanup(scroller._instance:GetPropertyChangedSignal("AbsoluteWindowSize"):Connect(maybeLoadMore))

		local function load(newKeyword: string)
			if destroyed then
				return
			end
			local token = state.nextSearchToken()
			catalogRenderGen += 1
			renderingCatalog = false
			clearBucket(catalogCards)
			results, shown, loadingMore = nil, 0, false
			catalogError = nil
			catalogCount(0)
			catalogLoading(true)
			loadMoreStatus("")
			gridStatus("Loading Kohl's items")
			task.spawn(function()
				local found, why = catalog.search(newKeyword)
				if destroyed or token ~= state.getSearchToken() then
					return
				end
				catalogLoading(false)
				if not found then
					catalogError = why or "The catalog didn't answer. Try again."
					gridStatus(catalogError)
					return
				end
				catalogError = nil
				results = found
				for idx, item in found.items do
					if not item.bundle and type(item.price) == "number" then
						priceQueue.seedPrice(item.id, item.price)
					end
					if newKeyword == "" and not item.bundle and catalogUploadOrder[item.id] == nil then
						catalogUploadOrder[item.id] = idx
					end
				end
				if newKeyword == "" then
					reapplyAnimatedOrder()
				end
				gridStatus("")
				enqueueDeferWork(function()
					renderCatalog(token)
				end)
			end)
		end

		local animatedSection = UI.new "Frame" {
			Name = "AnimatedSection",
			LayoutOrder = 3,
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 0),
			Visible = function()
				return animatedCount() > 0
			end,

			UI.list { gap = UI.Theme.PaddingHalf },

			ItemCard.makeSectionHeader(
				"AnimatedHeader",
				"<b>Animated Accessories</b>",
				UI.new "TextLabel" {
					LayoutOrder = 3,
					AutoLocalize = false,
					AutomaticSize = Enum.AutomaticSize.XY,
					BackgroundTransparency = 1,
					FontFace = UI.Theme.FontMono,
					TextSize = UI.Theme.FontSizeSmall,
					TextColor3 = UI.Theme.PrimaryText,
					TextTransparency = 0.5,
					TextXAlignment = Enum.TextXAlignment.Right,
					Text = function()
						return `{animatedCount()} VFX`
					end,
				}
			),

			animatedGrid,
		}

		local emotesSection = UI.new "Frame" {
			Name = "EmotesSection",
			LayoutOrder = 4,
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 0),
			Visible = function()
				local disc = _K.client.settings.cosmeticDiscovery
				local discoveryOn = not disc or disc() ~= false
				return emoteCount() > 0 or (discoveryOn and dancerCount() > 0)
			end,

			UI.list { gap = UI.Theme.PaddingHalf },

			ItemCard.makeSectionHeader(
				"EmotesHeader",
				"<b>Emotes</b>",
				UI.new "Button" {
					Name = "OpenEmotesButton",
					LayoutOrder = 4,
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 22),
					Padding = UI.Theme.PaddingHalf,
					Label = "Open ;emotes",
					LabelProperties = { TextSize = UI.Theme.FontSizeSmall },
					Activated = function()
						if _K.Process and _K.Process.runCommands and _K.getCommandPrefix then
							_K.Process.runCommands(_K, _K.LocalPlayer.UserId, `{_K.getCommandPrefix()}emotes`)
						end
					end,
				},
				UI.new "TextLabel" {
					LayoutOrder = 2,
					AutoLocalize = false,
					AutomaticSize = Enum.AutomaticSize.XY,
					BackgroundTransparency = 1,
					FontFace = UI.Theme.FontMono,
					TextSize = UI.Theme.FontSizeSmall,
					TextColor3 = UI.Theme.PrimaryText,
					TextTransparency = 0.5,
					Text = function()
						return if emoteCount() > 0 then `({emoteCount()})` else ""
					end,
				}
			),

			syncDancersRow,
			emotesGrid,
		}

		local function rebuildSyncDancers()
			if destroyed then
				return
			end
			for _, child in syncDancersRow:GetChildren() do
				if not child:IsA("UIListLayout") then
					child:Destroy()
				end
			end
			local dancers = collectSyncedDancers(_K, Players:GetPlayers(), _K.LocalPlayer)
			for count, dancer in dancers do
				local plr = dancer.player
				local eid = dancer.emoteId
				local eItem = _K.Data.emoteItemFromId and _K.Data.emoteItemFromId[eid]
				local emoteName = if eItem then eItem.name else `Emote #{eid}`
				local pill = UI.new "Button" {
					Parent = syncDancersRow,
					LayoutOrder = count,
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, 24),
					Label = `<b>Join {_K.Util.String.escapeRichText(plr.DisplayName)}</b> · {_K.Util.String.escapeRichText(
						emoteName
					)}`,
					LabelProperties = { RichText = true, TextSize = UI.Theme.FontSizeSmall },
					Activated = function()
						if _K.client.joinSyncedEmote then
							_K.client.joinSyncedEmote(plr)
						end
					end,
				}
				UI.padding { x = UDim.new(0, 8) }.Parent = pill._content
			end
			dancerCount(#dancers)
		end

		local function filterEmotes()
			filterEntries(emoteEntries, emoteCount, function(kw: string)
				return string.find("emotes", kw, 1, true) ~= nil
			end)
		end

		local emoteRenderGen = 0
		local function renderEmotesSection()
			if destroyed then
				return
			end
			emoteRenderGen += 1
			local gen = emoteRenderGen
			refreshEmoteAccess()
			clearBucket(emoteCards)
			table.clear(emoteEntries)
			local emotesList = _K.Data and _K.Data.emotes
			if type(emotesList) ~= "table" then
				emoteCount(0)
				if updateUnifiedEmptyStatus then
					updateUnifiedEmptyStatus()
				end
				return
			end
			local order = 0
			local matched = 0
			for _, emote in emotesList do
				deferWait()
				if destroyed or gen ~= emoteRenderGen then
					return
				end
				if type(emote) ~= "table" or type(emote.emoteId) ~= "number" then
					continue
				end
				order += 1
				local nameLower = emote.nameLower or string.lower(tostring(emote.name or ""))
				local kw = string.lower(keyword)
				local ok = kw == ""
					or string.find(nameLower, kw, 1, true) ~= nil
					or string.find("emotes", kw, 1, true) ~= nil
				local cardVisible = UI.signal(ok)
				table.insert(emoteEntries, {
					emote = emote,
					visible = cardVisible,
					searchText = nameLower,
				})
				UI.batch(function()
					ItemCard.makeEmoteCard(ctx, emote, order, cardVisible)
				end)
				if ok then
					matched += 1
					emoteCount(matched)
				end
			end
			if destroyed or gen ~= emoteRenderGen then
				return
			end
			filterEmotes()
		end

		local prevOnEmotesUpdated = if _K.client then _K.client.onEmotesUpdated else nil
		local myOnEmotesUpdated = function()
			if not destroyed and loaded then
				enqueueDeferWork(renderEmotesSection)
			end
		end
		if _K.client then
			_K.client.onEmotesUpdated = myOnEmotesUpdated
		end
		addCleanup(function()
			if _K.client and _K.client.onEmotesUpdated == myOnEmotesUpdated then
				_K.client.onEmotesUpdated = prevOnEmotesUpdated
			end
		end)

		local playerSyncConns: { [Player]: { RBXScriptConnection } } = {}
		local function disconnectPlayerEmoteSync(plr: Player)
			local conns = playerSyncConns[plr]
			if conns then
				playerSyncConns[plr] = nil
				for _, conn in conns do
					conn:Disconnect()
				end
			end
		end
		local function watchPlayerEmoteSync(plr: Player)
			disconnectPlayerEmoteSync(plr)
			local function onSyncChanged()
				if not destroyed then
					task.defer(rebuildSyncDancers)
				end
			end
			playerSyncConns[plr] = {
				plr:GetAttributeChangedSignal("_KEmoteSync"):Connect(onSyncChanged),
				plr:GetAttributeChangedSignal("_KEmoteId"):Connect(onSyncChanged),
			}
		end
		for _, plr in Players:GetPlayers() do
			watchPlayerEmoteSync(plr)
		end
		addCleanup(Players.PlayerAdded:Connect(function(plr)
			if destroyed then
				return
			end
			watchPlayerEmoteSync(plr)
			task.defer(rebuildSyncDancers)
		end))
		addCleanup(Players.PlayerRemoving:Connect(function(plr)
			disconnectPlayerEmoteSync(plr)
			if not destroyed then
				task.defer(rebuildSyncDancers)
			end
		end))
		addCleanup(function()
			for plr in table.clone(playerSyncConns) do
				disconnectPlayerEmoteSync(plr)
			end
		end)

		local catalogSection = UI.new "Frame" {
			Name = "CatalogSection",
			LayoutOrder = 5,
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 0),
			Visible = function()
				return catalogCount() > 0 or loadMoreStatus() ~= ""
			end,

			UI.list { gap = UI.Theme.PaddingHalf },

			ItemCard.makeSectionHeader(
				"CatalogHeader",
				function()
					return if keywordSignal() == "" then "<b>More Items</b>" else "<b>More Results</b>"
				end,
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
					Text = function()
						return if keywordSignal() == "" then "Newest first" else ""
					end,
				}
			),

			catalogGrid,

			UI.new "TextLabel" {
				Name = "GridFooter",
				LayoutOrder = 3,
				AutoLocalize = false,
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				FontFace = UI.Theme.Font,
				TextSize = UI.Theme.FontSizeSmall,
				TextColor3 = UI.Theme.PrimaryText,
				TextTransparency = 0.5,
				TextWrapped = true,
				Size = UDim2.fromScale(1, 0),
				Text = loadMoreStatus,
				Visible = function()
					return loadMoreStatus() ~= ""
				end,
			},
		}

		updateUnifiedEmptyStatus = function()
			if catalogLoading:peek() then
				return
			end
			if catalogError then
				gridStatus(catalogError)
				return
			end
			local total = visibleSetCount:peek() + animatedCount:peek() + emoteCount:peek() + catalogCount:peek()
			if total > 0 then
				gridStatus("")
			elseif keyword == "" then
				gridStatus("Nothing on sale right now.")
			else
				gridStatus("No Kohl items match that search.")
			end
		end

		local searchInput = UI.new "Input" {
			Name = "Search",
			LayoutOrder = 1,
			MaxChars = 50,
			Placeholder = "Search sets, animated, emotes & items",
			Size = UDim2.new(1, 0, 0, 32),
			Value = "",
		}
		-- searches as the player types (the Input's Value only changes when it loses focus)
		addCleanup(searchInput._input:GetPropertyChangedSignal("Text"):Connect(function()
			if destroyed then
				return
			end
			local value = _K.Util.String.trim(searchInput._input.Text)
			if value == keyword then
				return
			end
			keyword = value
			keywordSignal(value)
			themeSetsApi.filterSets()
			filterAnimated()
			filterEmotes()
			task.delay(catalog.DEBOUNCE, function()
				if not destroyed and keyword == value and loaded then
					load(value)
				end
			end)
		end))

		local groupItems = UI.new "Frame" {
			Name = "GroupItems",
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, -2, 0, 0),
			Visible = function()
				return _K.client.settings.vip()
			end,

			UI.edit(UI.list { gap = UI.Theme.PaddingWithStroke })({
				HorizontalAlignment = Enum.HorizontalAlignment.Center,
			}),

			searchInput,
			themeSetsApi.setsSection,
			animatedSection,
			emotesSection,
			catalogSection,

			UI.new "TextLabel" {
				Name = "GridStatus",
				LayoutOrder = 6,
				AutoLocalize = false,
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				FontFace = UI.Theme.Font,
				TextSize = UI.Theme.FontSizeSmall,
				TextColor3 = UI.Theme.PrimaryText,
				TextTransparency = 0.5,
				TextWrapped = true,
				Size = UDim2.fromScale(1, 0),
				Text = gridStatus,
				Visible = function()
					return gridStatus() ~= ""
				end,
			},
		}

		local initialLoadEffect = UI.effect(function()
			if _K.client.settings.vip() and not loaded and not destroyed then
				loaded = true
				enqueueDeferWork(function()
					if destroyed then
						return
					end
					load("")
					themeSetsApi.ensureSetsBuilt()
					ensureAnimatedBuilt()
					rebuildSyncDancers()
					renderEmotesSection()
				end)
			end
		end)
		initialLoadEffect:get()
		addCleanup(initialLoadEffect)

		local gamesTooltipText = "Find games using Kohl's Admin!\n\n"
			.. "<font transparency='0.5'>Check the Kohl's Admin <b>Settings</b> script in Studio to add your game to the charts.</font>\n\n"
			.. "<b>Game Creators</b> earn <font color='#0f0'><b>40%</b></font> on in-game VIP, UGC, and Emote purchases automatically while Global VIP is enabled!"

		UI.edit(scroller._instance)({

			UI.new "TextLabel" {
				Name = "Status",
				AutomaticSize = Enum.AutomaticSize.XY,
				BackgroundColor3 = Color3.new(1, 0, 0),
				BackgroundTransparency = 0.75,
				FontFace = UI.Theme.FontMono,
				TextSize = UI.Theme.FontSizeSmall,
				TextColor3 = Color3.new(1, 1, 1),
				Text = `<sc>VIP benefits are <b>disabled</b> in this game!</sc>`,
				TextStrokeTransparency = UI.Theme.TextStrokeTransparency,
				TextWrapped = true,
				RichText = true,
				Visible = function()
					return not _K.client.settings.vip()
				end,

				UI.corner(UI.Theme.CornerPadded),
				UI.padding {
					x = UI.Theme.Padding,
					y = UI.Theme.PaddingHalf,
				},
			},

			donationsApi.vipList,
			gamePerksSection,

			UI.new "Frame" {
				AutomaticSize = Enum.AutomaticSize.XY,
				BackgroundTransparency = 1,

				UI.list {
					direction = "x",
					gap = UI.Theme.PaddingWithStroke,
					verticalAlign = "center",
				},

				UI.new "ImageButton" {
					BackgroundTransparency = 1,
					Size = UDim2.fromOffset(24, 24),
					Image = "rbxasset://textures/ui/InspectMenu/ico_favorite@2x.png",
					ImageColor3 = Color3.new(1, 0.8, 0),
					Activated = function()
						local _ = pcall(function()
							_K.Service.AvatarEditor:PromptSetFavorite(17873329124, 1, true)
						end)
					end,
					UI.new "Tooltip" {
						Text = "Add to Favorites",
					},
				},
				UI.new "Link" {
					Name = "CatalogLink",
					Text = "roblox.com/games/17873329124",
					Tooltip = `<b>Copy:</b> Ctrl + C\n\n{gamesTooltipText}`,
				},
			},

			groupItems,
			donationsApi.gamePasses,
		})

		UI.edit(scroller._instance.UIListLayout)({
			Padding = UI.Theme.PaddingWithStroke,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
		})

		enqueueDeferWork(function()
			if not destroyed and #donationsApi.gamePasses:GetChildren() <= 1 then
				donationsApi.generateDonationButtons(donationsApi.gamePasses, true)
			end
		end)

		scroller._instance.Destroying:Once(function()
			if destroyed then
				return
			end
			destroyed = true
			table.clear(deferQueue)
			clearBucket(catalogCards)
			clearBucket(animatedCards)
			clearBucket(emoteCards)
			table.clear(bulkWatchers)
			table.clear(assetPurchaseWatchers)
			table.clear(donationLevelWatchers)
			table.clear(setStateUpdaters)
			for _, item in cleanups do
				disposeCleanup(item)
			end
			table.clear(cleanups)
		end)
	end)

	return scroller
end

return Market
