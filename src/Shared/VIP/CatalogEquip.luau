--!strict
export type StashedWorn = {
	kind: "scripted" | "accessory",
	effect: any?,
	variant: any?,
	accessory: Accessory?,
}

export type PreloadedCatalog = {
	bundle: boolean,
	template: Instance?,
	bundleDesc: HumanoidDescription?,
	bundleType: string?,
}

export type Deps = {
	Util: any,
	Common: any,
	getFloatHat: () -> any,
	syncCharacterCosmetics: (character: Model?) -> (),
	getScanAccessory: () -> ((character: Model, child: Instance, hints: any?) -> ())?,
}

local NOT_OWNED_TTL = 10

local CatalogEquip = {}

function CatalogEquip.new(deps: Deps)
	local Util = deps.Util
	local Common = deps.Common
	local getFloatHat = deps.getFloatHat
	local syncCharacterCosmetics = deps.syncCharacterCosmetics
	local getScanAccessory = deps.getScanAccessory

	local ownedAssetCache: { [number]: { [number]: boolean } } = {}
	local ownedBundleCache: { [number]: { [number]: boolean } } = {}
	local notOwnedCache: { [number]: { [string]: number } } = {}
	local checkingWaiters: { [string]: { thread } } = {}

	local stashedWorn: { [Model]: { [string]: StashedWorn } } = {}
	local assetTemplateCache: { [number]: Instance } = {}
	local activeCatalogCleanups: { [number]: { [string]: (keepStash: boolean?) -> () } } = {}
	local activeSlotItem: { [number]: { [string]: string } } = {}
	local activeItemSlot: { [number]: { [string]: string } } = {}
	local triedCache: { [number]: { [string]: true } } = {}
	local applyingDescription: { [Model]: number } = {}

	local self = {}

	function self.clearNegativeCache(userId: number, assetId: number, bundle: boolean?)
		local denied = notOwnedCache[userId]
		if denied then
			denied[(if bundle then "b" else "a") .. assetId] = nil
		end
	end

	function self.markOwned(userId: number, id: number, isBundle: boolean)
		local targetCache = if isBundle then ownedBundleCache else ownedAssetCache
		local owned = targetCache[userId]
		if not owned then
			local created: { [number]: boolean } = {}
			targetCache[userId] = created
			owned = created
		end
		(owned :: { [number]: boolean })[id] = true
		self.clearNegativeCache(userId, id, isBundle)
	end

	function self.ownsCatalogEntry(player: Player, id: number, isBundle: boolean): boolean
		local userId = player.UserId
		local targetCache = if isBundle then ownedBundleCache else ownedAssetCache
		local owned = targetCache[userId]
		if not owned then
			local created: { [number]: boolean } = {}
			targetCache[userId] = created
			owned = created
		end
		if (owned :: { [number]: boolean })[id] == true then
			return true
		end

		local prefix = if isBundle then "b" else "a"
		local deniedKey = prefix .. id
		local denied = notOwnedCache[userId]
		if denied and denied[deniedKey] and os.clock() < denied[deniedKey] then
			return false
		end

		local checkKey = `{prefix}:{userId}:{id}`
		local existingWaiters = checkingWaiters[checkKey]
		if existingWaiters then
			table.insert(existingWaiters, coroutine.running())
			return coroutine.yield()
		end

		local waiters: { thread } = {}
		checkingWaiters[checkKey] = waiters

		local ok, result = Util.Retry(function()
			if isBundle then
				return Util.Service.Marketplace:PlayerOwnsBundleAsync(player, id)
			end
			return Util.Service.Marketplace:PlayerOwnsAssetAsync(player, id)
		end)
		checkingWaiters[checkKey] = nil

		local isOwned = false
		if ok then
			if result == true then
				isOwned = true
				owned[id] = true
				self.clearNegativeCache(userId, id, isBundle)
			elseif player.Parent then
				local userDenied = notOwnedCache[userId]
				if not userDenied then
					userDenied = {}
					notOwnedCache[userId] = userDenied
				end
				userDenied[deniedKey] = os.clock() + NOT_OWNED_TTL
			end
		end

		for _, thread in waiters do
			if coroutine.status(thread) == "suspended" then
				task.spawn(thread, isOwned)
			end
		end

		return isOwned
	end

	function self.getUserTried(userId: number): { [string]: true }
		local userTried = triedCache[userId]
		if not userTried then
			userTried = {}
			triedCache[userId] = userTried
		end
		return userTried
	end

	function self.stashWorn(character: Model, slotKey: string, entry: StashedWorn)
		local bySlot = stashedWorn[character]
		if not bySlot then
			bySlot = {}
			stashedWorn[character] = bySlot
		end
		if bySlot[slotKey] then
			if entry.accessory then
				entry.accessory:Destroy()
			end
			return
		end
		bySlot[slotKey] = entry
	end

	function self.clearStashedWorn(character: Model)
		local bySlot = stashedWorn[character]
		if not bySlot then
			return
		end
		stashedWorn[character] = nil
		for _, entry in bySlot do
			if entry.accessory and entry.accessory.Parent == nil then
				pcall(entry.accessory.Destroy, entry.accessory)
			end
		end
	end

	function self.restoreStashedWorn(character: Model, slotKey: string)
		if not character or not character.Parent then
			return
		end
		local bySlot = stashedWorn[character]
		local entry = bySlot and bySlot[slotKey]
		if not entry then
			return
		end
		bySlot[slotKey] = nil
		if entry.kind == "scripted" and entry.effect then
			task.spawn(function()
				local spawned = entry.effect.Method(character, entry.variant)
				if typeof(spawned) == "Instance" and type(entry.variant) == "number" then
					spawned:SetAttribute("_KAssetId", entry.variant)
				end
				syncCharacterCosmetics(character)
			end)
		elseif entry.kind == "accessory" and entry.accessory then
			local acc = entry.accessory
			local ok = pcall(Common.attachAccessory, character, acc)
			local scanAccessory = getScanAccessory()
			if ok and acc.Parent == character and scanAccessory then
				scanAccessory(character, acc)
			end
		end
	end

	function self.getCleanupKeyForItem(userId: number, itemKey: string): string?
		local itemSlots = activeItemSlot[userId]
		return if itemSlots then itemSlots[itemKey] else nil
	end

	function self.getActiveSlotItem(userId: number, cleanupKey: string): string?
		local slotItems = activeSlotItem[userId]
		return if slotItems then slotItems[cleanupKey] else nil
	end

	function self.setActiveCleanup(
		userId: number,
		cleanupKey: string,
		itemKey: string,
		cleanupFn: (keepStash: boolean?) -> ()
	)
		local userCleanups = activeCatalogCleanups[userId]
		if not userCleanups then
			userCleanups = {}
			activeCatalogCleanups[userId] = userCleanups
		end
		userCleanups[cleanupKey] = cleanupFn

		local slotItems = activeSlotItem[userId]
		if not slotItems then
			slotItems = {}
			activeSlotItem[userId] = slotItems
		end
		local prevItem = slotItems[cleanupKey]
		local itemSlots = activeItemSlot[userId]
		if not itemSlots then
			itemSlots = {}
			activeItemSlot[userId] = itemSlots
		end
		if prevItem and itemSlots[prevItem] == cleanupKey then
			itemSlots[prevItem] = nil
		end
		slotItems[cleanupKey] = itemKey
		itemSlots[itemKey] = cleanupKey
	end

	function self.isActiveCleanup(userId: number, cleanupKey: string, cleanupFn: (keepStash: boolean?) -> ()): boolean
		local userCleanups = activeCatalogCleanups[userId]
		return userCleanups ~= nil and userCleanups[cleanupKey] == cleanupFn
	end

	function self.runCatalogCleanup(userId: number, cleanupKey: string, keepStash: boolean?)
		local slotItems = activeSlotItem[userId]
		if slotItems then
			local prevItem = slotItems[cleanupKey]
			slotItems[cleanupKey] = nil
			local itemSlots = activeItemSlot[userId]
			if prevItem and itemSlots and itemSlots[prevItem] == cleanupKey then
				itemSlots[prevItem] = nil
			end
		end
		local userCleanups = activeCatalogCleanups[userId]
		if userCleanups and userCleanups[cleanupKey] then
			local fn = userCleanups[cleanupKey]
			userCleanups[cleanupKey] = nil
			pcall(fn, keepStash)
		end
	end

	function self.loadCatalogTemplate(assetId: number): Instance?
		if assetTemplateCache[assetId] then
			return assetTemplateCache[assetId]
		end
		local ok, model = pcall(Util.Service.Insert.LoadAsset, Util.Service.Insert, assetId)
		if not (ok and model) then
			return nil
		end
		local child = model:GetChildren()[1]
		if child then
			child.Parent = nil
			assetTemplateCache[assetId] = child
		end
		model:Destroy()
		return child
	end

	function self.loadBundleDescription(bundleId: number): (HumanoidDescription?, string?)
		local okDetails, details = pcall(Util.Service.Asset.GetBundleDetailsAsync, Util.Service.Asset, bundleId)
		if not (okDetails and type(details) == "table" and type(details.Items) == "table") then
			return nil, nil
		end
		for _, item in details.Items do
			if item.Type == "UserOutfit" and type(item.Id) == "number" and item.Id > 0 then
				local okDesc, desc =
					pcall(Util.Service.Players.GetHumanoidDescriptionFromOutfitIdAsync, Util.Service.Players, item.Id)
				if okDesc and desc then
					return desc, details.BundleType
				end
			end
		end
		return nil, nil
	end

	function self.isApplyingDescription(character: Model): boolean
		return (applyingDescription[character] or 0) > 0
	end

	function self.clearCharacter(character: Model)
		applyingDescription[character] = nil
		self.clearStashedWorn(character)
	end

	function self.clearPlayer(userId: number)
		ownedAssetCache[userId] = nil
		ownedBundleCache[userId] = nil
		notOwnedCache[userId] = nil
		activeCatalogCleanups[userId] = nil
		activeSlotItem[userId] = nil
		activeItemSlot[userId] = nil
		triedCache[userId] = nil
	end

	local function applyDescriptionGuarded(character: Model, humanoid: Humanoid, desc: HumanoidDescription)
		applyingDescription[character] = (applyingDescription[character] or 0) + 1
		pcall(humanoid.ApplyDescriptionAsync, humanoid, desc)
		task.defer(function()
			local count = applyingDescription[character]
			if count then
				if count <= 1 then
					applyingDescription[character] = nil
				else
					applyingDescription[character] = count - 1
				end
			end
		end)
	end

	function self.resolveCatalogSlot(
		assetId: number,
		isBundle: boolean,
		itemKey: string,
		preloaded: PreloadedCatalog?
	): (string?, PreloadedCatalog?)
		if isBundle then
			local bundleDesc: HumanoidDescription?, bundleType: string?
			if preloaded and preloaded.bundle then
				bundleDesc, bundleType = preloaded.bundleDesc, preloaded.bundleType
			else
				bundleDesc, bundleType = self.loadBundleDescription(assetId)
			end
			if not bundleDesc then
				return nil, nil
			end
			local cleanupKey = if bundleType == "DynamicHead" then "dynamicHead" else "bundle"
			return cleanupKey, {
				bundle = true,
				bundleDesc = bundleDesc,
				bundleType = bundleType,
			}
		end

		local template = if preloaded and not preloaded.bundle
			then preloaded.template
			else self.loadCatalogTemplate(assetId)
		if not template then
			return nil, nil
		end
		local FloatHat = getFloatHat()
		local animatedKind = if FloatHat and FloatHat.ASSET_KIND then FloatHat.ASSET_KIND[assetId] else nil
		local cleanupKey = if animatedKind
			then animatedKind
			elseif template:IsA("Shirt") or template:IsA("Pants") then template.ClassName
			else itemKey
		return cleanupKey, {
			bundle = false,
			template = template,
		}
	end

	function self.equipCatalogOnCharacter(
		player: Player,
		character: Model,
		assetId: number,
		bundle: boolean,
		preloaded: PreloadedCatalog?
	): ((keepStash: boolean?) -> ())?
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if bundle then
			local bundleDesc: HumanoidDescription? = if preloaded and preloaded.bundle
				then preloaded.bundleDesc
				else nil
			local bundleType: string? = if preloaded and preloaded.bundle then preloaded.bundleType else nil
			if not humanoid then
				if bundleDesc then
					bundleDesc:Destroy()
				end
				return nil
			end
			local desc = humanoid:FindFirstChildOfClass("HumanoidDescription")
			if not desc then
				if bundleDesc then
					bundleDesc:Destroy()
				end
				return nil
			end
			if not bundleDesc then
				bundleDesc, bundleType = self.loadBundleDescription(assetId)
			end
			if not bundleDesc then
				return nil
			end
			if not (character.Parent and player.Character == character) then
				bundleDesc:Destroy()
				return nil
			end
			local originalDesc = player:FindFirstChild("_KHumanoidDescription") :: HumanoidDescription?
			if not originalDesc then
				local cloned = desc:Clone()
				cloned.Name = "_KHumanoidDescription"
				cloned.Parent = player
			end
			if bundleType == "DynamicHead" then
				local merged = desc:Clone()
				merged.Head = bundleDesc.Head
				if bundleDesc.MoodAnimation ~= 0 then
					merged.MoodAnimation = bundleDesc.MoodAnimation
				end
				applyDescriptionGuarded(character, humanoid, merged)
				merged:Destroy()
			else
				applyDescriptionGuarded(character, humanoid, bundleDesc)
			end
			bundleDesc:Destroy()
			return function()
				local currentChar = player.Character
				local currentHum = currentChar and currentChar:FindFirstChildOfClass("Humanoid")
				local saved = player:FindFirstChild("_KHumanoidDescription") :: HumanoidDescription?
				if currentChar and currentHum and saved then
					applyDescriptionGuarded(currentChar, currentHum, saved)
				end
			end
		end

		local template = if preloaded and not preloaded.bundle
			then preloaded.template
			else self.loadCatalogTemplate(assetId)
		if not template then
			return nil
		end
		if not (character.Parent and player.Character == character) then
			return nil
		end

		if template:IsA("Accessory") then
			local FloatHat = getFloatHat()
			local animatedKind = if FloatHat and FloatHat.ASSET_KIND then FloatHat.ASSET_KIND[assetId] else nil
			for _, child in character:GetChildren() do
				if not child:IsA("Accessory") then
					continue
				end
				if child:HasTag("_KMarketEquipped") then
					if
						child:GetAttribute("_KMarketAssetId") == assetId
						or (animatedKind and child:GetAttribute("_KMarketKind") == animatedKind)
					then
						child:Destroy()
					end
				elseif
					animatedKind
					and (
						child:GetAttribute("_KAnimatedKind") == animatedKind
						or (FloatHat and FloatHat.matchAccessory(child) == animatedKind)
					)
				then
					child.Parent = nil
					self.stashWorn(character, animatedKind, { kind = "accessory", accessory = child })
				end
			end
			local clone = template:Clone()
			clone:SetAttribute("_KMarketAssetId", assetId)
			if animatedKind and FloatHat then
				clone:SetAttribute("_KMarketKind", animatedKind)
				FloatHat.applyToAccessory(clone, animatedKind, assetId)
			end
			clone:AddTag("_KMarketEquipped")
			Common.attachAccessory(character, clone)
			return function(keepStash: boolean?)
				if clone and clone.Parent then
					clone:Destroy()
				end
				if animatedKind and not keepStash then
					self.restoreStashedWorn(character, animatedKind)
				end
			end
		elseif template:IsA("Shirt") or template:IsA("Pants") then
			local className = template.ClassName
			local prop = if className == "Shirt" then "ShirtTemplate" else "PantsTemplate"
			local backupAttr = `_KMarketOrig{className}`
			local existing = character:FindFirstChildOfClass(className)
			if character:GetAttribute(backupAttr) == nil then
				character:SetAttribute(backupAttr, if existing then (existing :: any)[prop] else false)
			end
			local target: any = existing or Instance.new(className)
			target[prop] = (template :: any)[prop]
			target.Parent = character
			return function()
				if not character.Parent then
					return
				end
				local saved = character:GetAttribute(backupAttr)
				local current: any = character:FindFirstChildOfClass(className)
				if type(saved) == "string" then
					if current then
						current[prop] = saved
					end
				elseif saved == false and current then
					current:Destroy()
				end
			end
		else
			local anim = if template:IsA("Animation")
				then template
				else template:FindFirstChildWhichIsA("Animation", true)
			if anim and anim:IsA("Animation") and humanoid then
				local animator = humanoid:FindFirstChildOfClass("Animator") or humanoid
				local okTrack, track = pcall(function()
					return (animator :: any):LoadAnimation(anim)
				end)
				if okTrack and track then
					track.Looped = true
					pcall(track.Play, track)
					return function()
						pcall(track.Stop, track)
						pcall(track.Destroy, track)
					end
				end
			end
		end
		return nil
	end

	return self
end

return CatalogEquip
