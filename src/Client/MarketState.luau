-- UI-free Market background controller: manages paced ownership prefetching, shared ownership cache,
-- and Kohl group new-item announcements without eagerly building Market or Dashboard UI.

local UI = require(script.Parent:WaitForChild("UI"))

local MarketState = {}

local OWNED_CHECK_INTERVAL = 0.4

function MarketState.create(_K)
	local news = UI.signal(false)
	local built = false
	local started = false

	local function bulkKey(id: number, bundle: boolean?): string
		return (if bundle then "b" else "a") .. id
	end

	local function isDebugShowPrices(): boolean
		return _K.IsStudio and _K.Service.ReplicatedStorage:GetAttribute("DonationLevel") ~= nil
	end

	local function getScriptedUnlockLevel(item): number?
		if item.bundle then
			return nil
		end
		local scripted = _K.VIP.purchasables.scriptedById[item.id]
		return if scripted then (scripted.level or 3) else nil
	end

	local function getDonationLevel(): number?
		local level = _K.LocalPlayer:GetAttribute("_KDonationLevel")
		return if type(level) == "number" then level else nil
	end

	type QueueEntry = { item: any, key: string, token: number? }
	type PendingEntry = { item: any, token: number? }

	local ownedCache: { [string]: boolean } = {}
	local ownedQueued: { [string]: QueueEntry } = {}
	local ownedCallbacks: { [string]: { { token: number?, fn: () -> () } } } = {}
	local ownedQueue: { QueueEntry } = {}
	local pendingScripted: { [string]: PendingEntry } = {}
	local ownedChangedListeners: { (key: string, value: boolean) -> () } = {}
	local checkingOwned = false
	local searchToken = 0

	local function upgradeToken(entry: { token: number? }, token: number?)
		if token == nil then
			entry.token = nil
		elseif entry.token ~= nil then
			entry.token = token
		end
	end

	local function pruneCallbacks(key: string)
		local cbs = ownedCallbacks[key]
		if not cbs then
			return
		end
		local write = 0
		for i = 1, #cbs do
			local cb = cbs[i]
			if cb.token == nil or cb.token == searchToken then
				write += 1
				cbs[write] = cb
			end
		end
		for i = write + 1, #cbs do
			cbs[i] = nil
		end
		if write == 0 then
			ownedCallbacks[key] = nil
		end
	end

	local function emitOwnedChanged(key: string, value: boolean)
		for _, fn in table.clone(ownedChangedListeners) do
			fn(key, value)
		end
	end

	local function onOwnedChanged(fn: (key: string, value: boolean) -> ()): () -> ()
		table.insert(ownedChangedListeners, fn)
		local disconnected = false
		return function()
			if disconnected then
				return
			end
			disconnected = true
			local idx = table.find(ownedChangedListeners, fn)
			if idx then
				table.remove(ownedChangedListeners, idx)
			end
		end
	end

	local function notifyOwned(key: string)
		local cbs = ownedCallbacks[key]
		ownedCallbacks[key] = nil
		if cbs then
			for _, cb in cbs do
				if cb.token == nil or cb.token == searchToken then
					cb.fn()
				end
			end
		end
	end

	local function setOwnedValue(key: string, value: boolean)
		local prev = ownedCache[key]
		ownedCache[key] = value
		if value then
			notifyOwned(key)
		else
			ownedCallbacks[key] = nil
		end
		if prev ~= value then
			emitOwnedChanged(key, value)
		end
	end

	local function pumpOwnedQueue()
		if checkingOwned then
			return
		end
		checkingOwned = true
		task.spawn(function()
			while ownedQueue[1] do
				local entry = table.remove(ownedQueue, 1) :: QueueEntry
				local key = entry.key
				ownedQueued[key] = nil
				if entry.token ~= nil and entry.token ~= searchToken then
					pruneCallbacks(key)
					continue
				end
				if ownedCache[key] ~= nil then
					if ownedCache[key] == true then
						notifyOwned(key)
					else
						ownedCallbacks[key] = nil
					end
					continue
				end
				local nextItem = entry.item
				local unlockLevel = getScriptedUnlockLevel(nextItem)
				if unlockLevel ~= nil then
					local currentLevel = getDonationLevel()
					if currentLevel == nil then
						local existingPending = pendingScripted[key]
						if existingPending then
							upgradeToken(existingPending, entry.token)
						else
							pendingScripted[key] = { item = nextItem, token = entry.token }
						end
						continue
					elseif currentLevel >= unlockLevel then
						notifyOwned(key)
						continue
					end
				end
				local ok, owned = pcall(function()
					if nextItem.bundle then
						return _K.Service.Marketplace:PlayerOwnsBundleAsync(_K.LocalPlayer, nextItem.id)
					end
					return _K.Service.Marketplace:PlayerOwnsAssetAsync(_K.LocalPlayer, nextItem.id)
				end)
				if ok then
					setOwnedValue(key, owned == true)
				end
				if ownedQueue[1] then
					task.wait(OWNED_CHECK_INTERVAL)
				end
			end
			checkingOwned = false
		end)
	end

	local function checkOwned(item, token: number?, setOwned: (() -> ())?)
		local key = bulkKey(item.id, item.bundle)
		local unlockLevel = getScriptedUnlockLevel(item)
		if unlockLevel ~= nil then
			local currentLevel = getDonationLevel()
			if currentLevel == nil then
				if setOwned then
					local cbs = ownedCallbacks[key]
					if not cbs then
						cbs = {}
						ownedCallbacks[key] = cbs
					end
					table.insert(cbs, { token = token, fn = setOwned })
				end
				local existingPending = pendingScripted[key]
				if existingPending then
					upgradeToken(existingPending, token)
				else
					pendingScripted[key] = { item = item, token = token }
				end
				return
			elseif currentLevel >= unlockLevel then
				if setOwned then
					setOwned()
				end
				return
			end
		end
		if ownedCache[key] == true then
			if setOwned then
				setOwned()
			end
			return
		elseif ownedCache[key] == false then
			return
		end
		if setOwned then
			local cbs = ownedCallbacks[key]
			if not cbs then
				cbs = {}
				ownedCallbacks[key] = cbs
			end
			table.insert(cbs, { token = token, fn = setOwned })
		end
		local existingQueued = ownedQueued[key]
		if existingQueued then
			upgradeToken(existingQueued, token)
		else
			local entry: QueueEntry = { item = item, key = key, token = token }
			ownedQueued[key] = entry
			table.insert(ownedQueue, entry)
			pumpOwnedQueue()
		end
	end

	local state = {
		news = news,
		ownedCache = ownedCache,
		bulkKey = bulkKey,
		isDebugShowPrices = isDebugShowPrices,
		getScriptedUnlockLevel = getScriptedUnlockLevel,
		getDonationLevel = getDonationLevel,
		checkOwned = checkOwned,
		notifyOwned = notifyOwned,
		onOwnedChanged = onOwnedChanged,
		setOwned = setOwnedValue,
		nextSearchToken = function(): number
			searchToken += 1
			return searchToken
		end,
		getSearchToken = function(): number
			return searchToken
		end,
		markBuilt = function()
			built = true
			news(false)
		end,
		isBuilt = function(): boolean
			return built
		end,
	}

	function state.start()
		if started then
			return
		end
		started = true

		local _ = _K.LocalPlayer:GetAttributeChangedSignal("_KDonationLevel"):Connect(function()
			local level = getDonationLevel()
			if level == nil then
				return
			end
			for key, entry in table.clone(pendingScripted) do
				pendingScripted[key] = nil
				if entry.token ~= nil and entry.token ~= searchToken then
					pruneCallbacks(key)
					continue
				end
				local unlockLevel = getScriptedUnlockLevel(entry.item)
				if unlockLevel ~= nil and level >= unlockLevel then
					notifyOwned(key)
					emitOwnedChanged(key, true)
				else
					checkOwned(entry.item, entry.token, nil)
				end
			end
		end)

		-- Clear the news dot if VIP or market announcements are toggled off after it appears.
		UI.effect(function()
			local vipOn = _K.client.settings.vip()
			local annSetting = _K.client.settings.marketAnnouncements
			local annOn = not annSetting or annSetting() ~= false
			if not (vipOn and annOn) then
				news(false)
			end
		end):get()

		-- Quietly prefetch Kohl's first catalog page and slowly check item ownership in the background
		-- after VIP donation level settles so owned items already show WEAR when Market opens.
		task.spawn(function()
			for _ = 1, 20 do
				if getDonationLevel() ~= nil or built then
					break
				end
				task.wait(0.25)
			end
			task.wait(3)
			if built or isDebugShowPrices() or not _K.client.settings.vip:peek() then
				return
			end
			local found = _K.VIP.groupCatalog.search("")
			if not found or type(found.items) ~= "table" then
				return
			end
			for _, item in found.items do
				checkOwned(item, nil, nil)
			end
		end)

		-- The server names the group's newest item while it is fresh; each player hears about it once per visit,
		-- unless the game or Roblox's ad policy for them says otherwise, or they already own it.
		local announced: number? = nil
		local function announce()
			local id = _K.LocalPlayer:GetAttribute("_KMarketNews")
			local name = _K.LocalPlayer:GetAttribute("_KMarketNewsName")
			if type(id) ~= "number" or type(name) ~= "string" or id == announced then
				return
			end
			announced = id
			local bundle = _K.LocalPlayer:GetAttribute("_KMarketNewsBundle") == true

			local setting = _K.client.settings.marketAnnouncements
			if not _K.client.settings.vip:peek() or (setting and setting:peek() == false) then
				return
			end
			local okPolicy, policy = pcall(function()
				return game:GetService("PolicyService"):GetPolicyInfoForPlayerAsync(_K.LocalPlayer)
			end)
			if not okPolicy or type(policy) ~= "table" or policy.AreAdsAllowed ~= true then
				return
			end
			local okOwned, owned = pcall(function()
				if bundle then
					return _K.Service.Marketplace:PlayerOwnsBundleAsync(_K.LocalPlayer, id)
				end
				return _K.Service.Marketplace:PlayerOwnsAssetAsync(_K.LocalPlayer, id)
			end)
			if not okOwned or owned then
				return
			end

			local latestSetting = _K.client.settings.marketAnnouncements
			if not _K.client.settings.vip:peek() or (latestSetting and latestSetting:peek() == false) then
				return
			end

			if not built then
				news(true)
			end
			_K.Notify({
				From = "_K",
				Image = _K.VIP.groupCatalog.thumbnail(id, bundle),
				Text = `New in the Market: <b>{_K.Util.String.escapeRichText(name)}</b>`,
				Duration = 10,
				Activated = function()
					if _K.client.openMarket then
						_K.client.openMarket()
					end
				end,
			})
		end

		local _ = _K.LocalPlayer:GetAttributeChangedSignal("_KMarketNewsName"):Connect(function()
			task.spawn(announce)
		end)
		task.defer(announce)
	end

	return state
end

return MarketState
