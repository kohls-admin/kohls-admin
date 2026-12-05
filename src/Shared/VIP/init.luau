local Auth = require(script.Parent:WaitForChild("Auth"))
local Data = require(script.Parent:WaitForChild("Data"))
local Util = require(script.Parent:WaitForChild("Util"))

local Popup = require(script:WaitForChild("Popup"))
local GroupCatalog = require(script:WaitForChild("GroupCatalog"))
local Purchasables = require(script:WaitForChild("Purchasables"))
local Title = require(script:WaitForChild("Title"))
local CatalogEquip = require(script:WaitForChild("CatalogEquip"))
local Common = require(script:WaitForChild("UGC"):WaitForChild("Common"))

local Remote = Util.Remote
local EMPTY_PARAMS = table.freeze({ n = 0 })

local VIP = {
	ORIGINAL_ASSET_ID = Purchasables.chatCommands[2],
	SALE_ASSET_ID = Purchasables.chatCommands[1],
	SALE_DELAY = 600,
	BUBBLES = table.freeze({
		headless = true,
		korblox = true,
		vampire = true,
		werewolf = true,
		cape = true,
		fire = true,
		light = true,
		particle = true,
		trail = true,
		shine = true,
	}),
	allowedBulkPurchaseIds = {},
	effects = {},
	groupCatalog = GroupCatalog,
	isBulkItemPurchased = Common.isBulkItemPurchased,
	popup = Popup,
	purchasables = Purchasables,
	saleStateChanged = Util.Signal.new(),
	titleDefinition = Title.definition,
}

function VIP.collectSyncedDancers(players: { Player }, localPlayer: Player?): { { player: Player, emoteId: number } }
	local dancers = {}
	for _, plr in players do
		if localPlayer and plr == localPlayer then
			continue
		end
		local eid = plr:GetAttribute("_KEmoteId")
		if plr:GetAttribute("_KEmoteSync") == true and type(eid) == "number" then
			table.insert(dancers, { player = plr, emoteId = eid })
		end
	end
	return dancers
end

local priceCache: { [string]: number } = {}

function VIP.isOnSale(): boolean
	local player = Util.Service.Players.LocalPlayer
	local initialJoin = player and player:GetAttribute("_KInitialJoin")
	if not initialJoin then
		return false
	end
	return workspace:GetServerTimeNow() - initialJoin >= VIP.SALE_DELAY
end

function VIP.getActiveAssetId(): number
	return if VIP.isOnSale() then VIP.SALE_ASSET_ID else VIP.ORIGINAL_ASSET_ID
end

function VIP.getPriceAsync(id: number, productType: Enum.InfoType): number?
	local key = `{productType.Name}:{id}`
	if priceCache[key] then
		return priceCache[key]
	end
	local ok, result = Util.Retry(function()
		return Util.Service.Marketplace:GetProductInfoAsync(id, productType).PriceInRobux
	end)
	if ok and type(result) == "number" then
		priceCache[key] = result
		return result
	end
	return nil
end

function VIP.canPurchaseCommand(command: any): boolean
	for role, roleData in Data.roles do
		if
			(
				(role == "vip" and Data.settings.vip)
				or (roleData.gamepasses and next(roleData.gamepasses))
				or (roleData.assets and next(roleData.assets))
				or (roleData.subscriptions and next(roleData.subscriptions))
			) and Auth.roleCanUseCommand(role, command)
		then
			return true
		end
	end
	return false
end

function VIP.updatePurchasePrice(purchase: { role: string?, gamepass: number? }, button: any)
	local isVIPAsset = purchase.role == "vip" and Data.settings.vip
	local onSale = isVIPAsset and VIP.isOnSale()
	local targetId = if isVIPAsset then VIP.getActiveAssetId() else purchase.gamepass
	if not targetId then
		return
	end
	local productType = if isVIPAsset then Enum.InfoType.Asset else Enum.InfoType.GamePass
	local price = VIP.getPriceAsync(targetId, productType)
	local text = if price then tostring(price) else if isVIPAsset then (if onSale then "479" else "799") else "?"
	button._content.Price.Text = if onSale then `<font color="#0f0"><b>{text}</b></font>` else `<b>{text}</b>`
end

-- vip, supervip, premium
local gamePassDonations = { 5391359, 5391361, 5411126 }
local assetDonations = {
	{ 88978146769822, 441133423, 313102724 },
	{ 115403290087767, 441134066, 423601416 },
}

local function runParallelLevelChecks(
	totalChecks: number,
	shouldFinishEarly: (best: number) -> boolean,
	launch: (
		complete: (level: number?) -> (),
		isDone: () -> boolean,
		getBest: () -> number
	) -> ()
): number
	local caller = coroutine.running()
	local done = false
	local yielding = false
	local best = 0
	local pending = totalChecks

	local function finish(level: number)
		if done then
			return
		end
		done = true
		best = level
		if yielding and coroutine.status(caller) == "suspended" then
			task.spawn(caller, best)
		end
	end

	local function complete(level: number?)
		pending -= 1
		if level and level > best then
			best = level
		end
		if done then
			return
		end
		if shouldFinishEarly(best) or pending <= 0 then
			finish(best)
		end
	end

	launch(complete, function()
		return done
	end, function()
		return best
	end)

	if not done then
		yielding = true
		return coroutine.yield()
	end
	return best
end

-- 5 group member
-- 4 chat commands/subscriber
-- 3 premium donor
-- 2 super vip
-- 1 vip
local function getDonationLevel(player: Player): number
	if Util.Service.Run:IsStudio() then
		local override = Util.Service.ReplicatedStorage:GetAttribute("DonationLevel")
		if type(override) == "number" then
			return override
		end
	end

	-- Stage 1 (parallel): Kohl group role (5) + Chat Commands & high-tier UGC (4).
	-- Short-circuits immediately when level 5 is confirmed, or when level 4 is confirmed and group check completes.
	local groupDone = false
	local stage1Level = runParallelLevelChecks(1 + #Purchasables.chatCommands, function(best)
		return best >= 5 or (groupDone and best >= 4)
	end, function(complete, isDone, getBest)
		task.spawn(function()
			if isDone() or not player.Parent then
				groupDone = true
				complete(nil)
				return
			end
			local okRank, info = Util.Retry(function()
				if isDone() or not player.Parent then
					return nil
				end
				return Util.Service.Group:GetRolesInGroupAsync(player.UserId, 3403354)
			end, 3)
			groupDone = true
			local found: number? = nil
			-- a user can hold several roles and their order doesn't follow Rank
			if okRank and type(info) == "table" and type(info.Roles) == "table" then
				for _, role in info.Roles do
					if role.Rank > 1 then
						found = 5
						break
					end
				end
			end
			complete(found)
		end)

		for _, ugcId in Purchasables.chatCommands do
			task.spawn(function()
				if isDone() or getBest() >= 4 or not player.Parent then
					complete(nil)
					return
				end
				local ok, result = Util.Retry(function()
					if isDone() or getBest() >= 4 or not player.Parent then
						return false
					end
					return Util.Service.Marketplace:PlayerOwnsAssetAsync(player, ugcId)
				end, 3)
				complete(if ok and result then 4 else nil)
			end)
		end
	end)

	if stage1Level >= 4 or not player.Parent then
		return stage1Level
	end

	-- Stage 2 (parallel): legacy gamepasses (1-3) + lower-tier asset donations (1-2).
	local stage2Total = #gamePassDonations
	for _, ids in assetDonations do
		stage2Total += #ids
	end

	return runParallelLevelChecks(stage2Total, function(best)
		return best >= #gamePassDonations
	end, function(complete, isDone, getBest)
		for level = #gamePassDonations, 1, -1 do
			local passId = gamePassDonations[level]
			task.spawn(function()
				if isDone() or getBest() >= level or not player.Parent then
					complete(nil)
					return
				end
				local okGamePass, result = Util.Retry(function()
					if isDone() or getBest() >= level or not player.Parent then
						return false
					end
					return Util.Service.Marketplace:UserOwnsGamePassAsync(player.UserId, passId)
				end, 3)
				complete(if okGamePass and result then level else nil)
			end)
		end

		for level = #assetDonations, 1, -1 do
			for _, assetId in assetDonations[level] do
				task.spawn(function()
					if isDone() or getBest() >= level or not player.Parent then
						complete(nil)
						return
					end
					local okAsset, result = Util.Retry(function()
						if isDone() or getBest() >= level or not player.Parent then
							return false
						end
						return Util.Service.Marketplace:PlayerOwnsAssetAsync(player, assetId)
					end, 3)
					complete(if okAsset and result then level else nil)
				end)
			end
		end
	end)
end

local donationLevelWaiters: { [Player]: { thread } } = {}

local function setDonationLevel(player: Player, level: number?): number
	local waiters: { thread }?
	local resolvedLevel: number
	if level then
		resolvedLevel = level
	else
		local existing = player:GetAttribute("_KDonationLevel")
		if type(existing) == "number" then
			return existing
		end
		waiters = donationLevelWaiters[player]
		if waiters then
			table.insert(waiters, coroutine.running())
			return coroutine.yield()
		end
		local newWaiters: { thread } = {}
		waiters = newWaiters
		donationLevelWaiters[player] = newWaiters
		resolvedLevel = getDonationLevel(player)
		donationLevelWaiters[player] = nil
		if not player.Parent then
			for _, waiter in newWaiters do
				task.spawn(waiter, resolvedLevel)
			end
			return resolvedLevel
		end
	end

	local current = player:GetAttribute("_KDonationLevel")
	local finalLevel = math.max(resolvedLevel, current or 0)
	player:SetAttribute("_KDonationLevel", finalLevel)

	if Data.settings.vip and finalLevel > 0 then
		Auth.asyncRoleAdd(player.UserId, "vip")
	end
	if waiters then
		for _, waiter in waiters do
			task.spawn(waiter, finalLevel)
		end
	end
	return finalLevel
end

VIP.setDonationLevel = setDonationLevel

local assetNumber = Common.assetNumber

local ugcFolder = script:WaitForChild("UGC")
local ugcLoaded: { [string]: any } = {}
local adminUGCMap = {}
local adminUGCMapByNum: { [number]: any } = {}

local STATIC_UGC_MATCHES: { { name: string, ids: { string } } } = {
	{ name = "AlphaWings", ids = { "rbxassetid://89119211625300", "rbxassetid://139540637914262" } },
	{ name = "Crown", ids = { "rbxassetid://18966762965" } },
	{ name = "Halo", ids = { "rbxassetid://129245872754593", "rbxassetid://84164591105670" } },
}

local function loadUGCModule(name: string): any
	local loaded = ugcLoaded[name]
	if loaded ~= nil then
		return if loaded == false then nil else loaded
	end
	local module = ugcFolder:FindFirstChild(name)
	if not (module and module:IsA("ModuleScript")) then
		ugcLoaded[name] = false
		return nil
	end
	local ok, result = pcall(require, module)
	if ok and type(result) == "table" then
		ugcLoaded[name] = result
		return result
	end
	warn(`[Kohl's Admin] Failed to load UGC module {name}: {result}`)
	ugcLoaded[name] = false
	return nil
end

local function registerUGC(result: any)
	if type(result) ~= "table" then
		return
	end
	if type(result.MatchIds) == "table" then
		for _, matchId in result.MatchIds do
			adminUGCMap[matchId] = result
			local num = assetNumber(matchId)
			if num then
				adminUGCMapByNum[num] = result
			end
		end
	elseif result.MatchId then
		adminUGCMap[result.MatchId] = result
		local num = assetNumber(result.MatchId)
		if num then
			adminUGCMapByNum[num] = result
		end
	end
end

local lazyUGCByMatch: { [string]: string } = {}
local lazyUGCByNum: { [number]: string } = {}
for _, entry in STATIC_UGC_MATCHES do
	for _, matchId in entry.ids do
		lazyUGCByMatch[matchId] = entry.name
		local num = assetNumber(matchId)
		if num then
			lazyUGCByNum[num] = entry.name
		end
	end
end

local function resolveUGCByMatch(matchId: string?, meshNum: number?): any?
	if matchId then
		local existing = adminUGCMap[matchId]
		if existing then
			return existing
		end
	end
	if meshNum then
		local existingNum = adminUGCMapByNum[meshNum]
		if existingNum then
			return existingNum
		end
	end
	local moduleName = (if matchId then lazyUGCByMatch[matchId] else nil)
		or (if meshNum then lazyUGCByNum[meshNum] else nil)
	if not moduleName then
		return nil
	end
	local result = loadUGCModule(moduleName)
	if result then
		registerUGC(result)
	end
	return result
end

local FloatHat: any = nil
local function getFloatHat(): any
	if not FloatHat then
		FloatHat = loadUGCModule("FloatHat")
	end
	return FloatHat
end

setmetatable(VIP, {
	__index = function(self, key)
		if key == "AlphaWings" then
			local mod = loadUGCModule("AlphaWings")
			if mod then
				registerUGC(mod)
				rawset(self, "AlphaWings", mod)
			end
			return mod
		elseif key == "FloatHat" then
			local mod = getFloatHat()
			if mod then
				rawset(self, "FloatHat", mod)
			end
			return mod
		end
		return nil
	end,
})

local knownBuiltins = { AlphaWings = true, Common = true, Crown = true, Halo = true, FloatHat = true }

if Util.Service.Run:IsServer() then
	FloatHat = getFloatHat()
	VIP.FloatHat = FloatHat
	-- Register any custom third-party UGC modules dropped into VIP/UGC without eagerly requiring built-ins
	for _, module in ugcFolder:GetChildren() do
		if module:IsA("ModuleScript") and not knownBuiltins[module.Name] then
			local result = loadUGCModule(module.Name)
			if result then
				registerUGC(result)
			end
		end
	end
else
	-- Client: only require UGC animation modules if a tagged instance actually exists or spawns
	local CollectionService = Util.Service.Collection
	local function watchTagForModule(tag: string, moduleName: string)
		if CollectionService:GetTagged(tag)[1] then
			loadUGCModule(moduleName)
			return
		end
		local conn: RBXScriptConnection?
		conn = CollectionService:GetInstanceAddedSignal(tag):Connect(function()
			if conn then
				conn:Disconnect()
				conn = nil
			end
			loadUGCModule(moduleName)
		end)
	end
	watchTagForModule("_KAnimatedUGC", "FloatHat")
	watchTagForModule("_KSuperCrown", "Crown")
	watchTagForModule("_KSuperCrownRainbow", "Crown")
	watchTagForModule("_KAlphaWingsRainbow", "AlphaWings")
	-- Load any custom third-party UGC modules dropped into VIP/UGC without eagerly requiring built-ins
	for _, module in ugcFolder:GetChildren() do
		if module:IsA("ModuleScript") and not knownBuiltins[module.Name] then
			loadUGCModule(module.Name)
		end
	end
end

if Util.Service.Run:IsServer() then
	local DONATION_RECHECK_DELAY = 30
	local donationsByName = {}
	local donationIds: { [number]: true } = {}
	for _, data in Purchasables.donations do
		donationsByName[data.name] = data
		donationIds[data.assetId] = true
		donationIds[data.id] = true
	end
	local donationCache: { [number]: true | { [string]: number } } = {}
	local checkingDonation: { [string]: true } = {}

	function VIP.ownsDonation(player: Player, donationName: string?): boolean
		local userId = player.UserId
		local cached = donationCache[userId]
		if cached == true or (player:GetAttribute("_KDonationLevel") or 0) >= 1 then
			return true
		end
		if type(donationName) ~= "string" then
			return false
		end
		local donation = donationsByName[donationName]
		if not donation then
			return false
		end

		local checkKey = `{userId}:{donationName}`
		local checkedMap = if type(cached) == "table" then cached else nil
		local lastCheck = checkedMap and checkedMap[donationName]
		if checkingDonation[checkKey] or (lastCheck and os.clock() - lastCheck < DONATION_RECHECK_DELAY) then
			return false
		end

		checkingDonation[checkKey] = true
		local okPass, ownsPass =
			pcall(Util.Service.Marketplace.UserOwnsGamePassAsync, Util.Service.Marketplace, userId, donation.id)
		local okAsset, ownsAsset = false, false
		if not (okPass and ownsPass) then
			okAsset, ownsAsset =
				pcall(Util.Service.Marketplace.PlayerOwnsAssetAsync, Util.Service.Marketplace, player, donation.assetId)
		end
		checkingDonation[checkKey] = nil

		if (okPass and ownsPass) or (okAsset and ownsAsset) then
			if player.Parent then
				donationCache[userId] = true
			end
			return true
		elseif okPass and okAsset and player.Parent and donationCache[userId] ~= true then
			local map = if type(donationCache[userId]) == "table"
				then donationCache[userId] :: { [string]: number }
				else {}
			donationCache[userId] = map
			map[donationName] = os.clock()
		end
		return false
	end

	local function getAccessoryMesh(accessory: Accessory): (string?, number?)
		local mesh = Common.readHandleInfo(accessory)
		return mesh, assetNumber(mesh)
	end

	local function matchScriptedEffect(accessory: Accessory): any?
		local mesh, meshNum = getAccessoryMesh(accessory)
		return resolveUGCByMatch(mesh, meshNum)
	end

	local scanAccessory: (character: Model, child: Instance, hints: any?) -> ()

	local function syncCharacterCosmetics(character: Model?)
		if not character or not character.Parent then
			return
		end
		local ids: { number } = {}
		local seen: { [number]: true } = {}
		local setCounts: { [string]: number } = {}
		local bestSetId: string? = nil
		local bestCount = 0

		for _, child in character:GetChildren() do
			if not child:IsA("Accessory") then
				continue
			end
			local rawId = child:GetAttribute("_KMarketAssetId")
				or child:GetAttribute("_KResolvedAssetId")
				or child:GetAttribute("_KAssetId")
				or child:GetAttribute("_KVariant")
			if type(rawId) == "number" and Purchasables.scriptedById[rawId] and not seen[rawId] then
				seen[rawId] = true
				table.insert(ids, rawId)
				local setDef = Purchasables.setByAssetId[rawId]
				if setDef then
					local nextCount = (setCounts[setDef.id] or 0) + 1
					setCounts[setDef.id] = nextCount
					if nextCount > bestCount then
						bestCount = nextCount
						bestSetId = setDef.id
					end
				end
			end
		end

		local nextSet = if bestCount >= 2 and bestSetId then bestSetId else nil
		local nextCount = if bestCount >= 2 and bestSetId then bestCount else nil
		if character:GetAttribute("_KSetSynergy") ~= nextSet then
			character:SetAttribute("_KSetSynergy", nextSet)
		end
		if character:GetAttribute("_KSetSynergyCount") ~= nextCount then
			character:SetAttribute("_KSetSynergyCount", nextCount)
		end

		local floatHat = getFloatHat()
		if floatHat and floatHat.refreshSynergy then
			floatHat.refreshSynergy(character)
		end

		local player = Util.Service.Players:GetPlayerFromCharacter(character)
		if player then
			local nextWorn: string? = nil
			if #ids > 0 then
				table.sort(ids)
				local parts = table.create(#ids)
				for idx, id in ids do
					parts[idx] = tostring(id)
				end
				nextWorn = table.concat(parts, ",")
			end
			if player:GetAttribute("_KWornUGC") ~= nextWorn then
				player:SetAttribute("_KWornUGC", nextWorn)
			end
		end
	end
	VIP.syncCharacterCosmetics = syncCharacterCosmetics

	local catalog = CatalogEquip.new({
		Util = Util,
		Common = Common,
		getFloatHat = getFloatHat,
		syncCharacterCosmetics = syncCharacterCosmetics,
		getScanAccessory = function()
			return scanAccessory
		end,
	})

	function VIP.Effect(
		player: Player,
		assetId: number,
		match: string?,
		equip: boolean,
		name: string?,
		bundle: boolean?
	)
		if not Data.settings.vip then
			return
		end
		if
			type(assetId) ~= "number"
			or assetId ~= math.floor(assetId)
			or assetId <= 0
			or assetId > 2 ^ 53
			or type(equip) ~= "boolean"
			or (match ~= nil and type(match) ~= "string")
			or (name ~= nil and (type(name) ~= "string" or #name > 64))
		then
			return
		end
		local isBundle = bundle == true
		local scripted = if not isBundle then Purchasables.scriptedById[assetId] else nil
		local scriptedEffect = if scripted and scripted.equip then resolveUGCByMatch(scripted.equip, nil) else nil

		-- Backwards-compatible guard: if caller passed an explicit mesh match for a scripted UGC, verify it matches.
		if match and match ~= "catalog" and scripted and scriptedEffect and scripted.equip ~= match then
			return
		end
		if not player.Character then
			return
		end

		local userEffects = VIP.effects[player.UserId]
		if not userEffects then
			userEffects = {}
			VIP.effects[player.UserId] = userEffects
		end

		local itemKey = (if isBundle then "b" else "a") .. assetId

		if scriptedEffect then
			local slotKey = scripted.equip
			local character = player.Character
			if not equip then
				local existing = character:FindFirstChild(scriptedEffect.Name)
				if existing then
					existing:Destroy()
				end
				userEffects[slotKey] = nil
				catalog.restoreStashedWorn(character, slotKey)
				syncCharacterCosmetics(character)
				return
			end

			local donationLevel = player:GetAttribute("_KDonationLevel")
			if type(donationLevel) ~= "number" and scripted then
				donationLevel = setDonationLevel(player)
			end
			local levelNum = if type(donationLevel) == "number" then donationLevel else 0
			local owned = levelNum >= (scripted.level or 3) or catalog.ownsCatalogEntry(player, assetId, false)

			local userTried = catalog.getUserTried(player.UserId)
			if owned or not userTried[itemKey] then
				character = player.Character
				if not (character and character.Parent and player.Character == character) then
					return
				end
				local isTry = not owned

				-- Stash any original worn scripted or unreplaced avatar variant in this slot before replacing.
				local existingScripted = character:FindFirstChild(scriptedEffect.Name)
				if existingScripted then
					if existingScripted:IsA("Accessory") and not existingScripted:HasTag("_KMarketEquipped") then
						catalog.stashWorn(character, slotKey, {
							kind = "scripted",
							effect = scriptedEffect,
							variant = existingScripted:GetAttribute("_KVariant"),
						})
					end
					existingScripted:Destroy()
				end
				for _, child in character:GetChildren() do
					if
						child:IsA("Accessory")
						and not child:HasTag("_KMarketEquipped")
						and matchScriptedEffect(child) == scriptedEffect
					then
						child.Parent = nil
						catalog.stashWorn(character, slotKey, { kind = "accessory", accessory = child })
					end
				end

				local variantArg: any = if scriptedEffect.Looks and scriptedEffect.Looks[assetId]
					then assetId
					else (name or scripted.name)
				local ugc = scriptedEffect.Method(character, variantArg)
				if not ugc then
					return
				end
				if isTry then
					userTried[itemKey] = true
				end
				ugc:SetAttribute("_KAssetId", assetId)
				ugc:AddTag("_KMarketEquipped")
				syncCharacterCosmetics(character)
				if isTry then
					task.delay(15, function()
						if ugc and ugc.Parent == character then
							ugc:Destroy()
							catalog.restoreStashedWorn(character, slotKey)
							syncCharacterCosmetics(character)
						end
					end)
				else
					userEffects[slotKey] = {
						Method = function(char: Model)
							for _, child in char:GetChildren() do
								if
									child:IsA("Accessory")
									and not child:HasTag("_KMarketEquipped")
									and (
										child.Name == scriptedEffect.Name
										or matchScriptedEffect(child) == scriptedEffect
									)
								then
									if child.Name == scriptedEffect.Name then
										catalog.stashWorn(char, slotKey, {
											kind = "scripted",
											effect = scriptedEffect,
											variant = child:GetAttribute("_KVariant"),
										})
										child:Destroy()
									else
										child.Parent = nil
										catalog.stashWorn(char, slotKey, { kind = "accessory", accessory = child })
									end
								end
							end
							local spawned = scriptedEffect.Method(char, variantArg)
							if spawned then
								spawned:SetAttribute("_KAssetId", assetId)
								spawned:AddTag("_KMarketEquipped")
							end
							syncCharacterCosmetics(char)
						end,
						Params = EMPTY_PARAMS,
					}
				end
			end
			return
		end

		-- Non-scripted Kohl group catalog item (or in-place animated Star/Sigil/Mantle/Aura)
		local animatedKind = if not isBundle then FloatHat.ASSET_KIND[assetId] else nil
		if not equip then
			local cleanupKey = catalog.getCleanupKeyForItem(player.UserId, itemKey) or animatedKind or itemKey
			local activeItem = catalog.getActiveSlotItem(player.UserId, cleanupKey)
			if activeItem == nil or activeItem == itemKey then
				catalog.runCatalogCleanup(player.UserId, cleanupKey, false)
				userEffects[`catalog:{cleanupKey}`] = nil
				syncCharacterCosmetics(player.Character)
			end
			return
		end

		if isBundle or not VIP.allowedBulkPurchaseIds[assetId] then
			if not VIP.isGroupItem(assetId, isBundle, player) then
				return
			end
		end

		local donationLevel = player:GetAttribute("_KDonationLevel")
		if type(donationLevel) ~= "number" and scripted then
			donationLevel = setDonationLevel(player)
		end
		local levelNum = if type(donationLevel) == "number" then donationLevel else 0
		local owned = false
		if scripted and levelNum >= (scripted.level or 3) then
			owned = true
		else
			owned = catalog.ownsCatalogEntry(player, assetId, isBundle)
		end

		local userTried = catalog.getUserTried(player.UserId)
		if not owned and userTried[itemKey] then
			return
		end
		local initialCharacter = player.Character
		if not (initialCharacter and initialCharacter.Parent) then
			return
		end

		-- Resolve template/bundle before mutating userTried or running prior slot cleanups.
		local cleanupKey, preloaded = catalog.resolveCatalogSlot(assetId, isBundle, itemKey, nil)
		if not (cleanupKey and preloaded) then
			return
		end

		local character = player.Character
		if not (character and character.Parent and player.Character == character) then
			if preloaded.bundleDesc then
				preloaded.bundleDesc:Destroy()
			end
			return
		end
		if not owned and userTried[itemKey] then
			if preloaded.bundleDesc then
				preloaded.bundleDesc:Destroy()
			end
			return
		end
		if isBundle then
			local hum = character:FindFirstChildOfClass("Humanoid")
			if not (hum and hum:FindFirstChildOfClass("HumanoidDescription")) then
				if preloaded.bundleDesc then
					preloaded.bundleDesc:Destroy()
				end
				return
			end
		end

		local effectKey = `catalog:{cleanupKey}`
		-- Replace any prior Market item in this slot without restoring the stashed worn avatar item in between.
		catalog.runCatalogCleanup(player.UserId, cleanupKey, true)

		local cleanupFn = catalog.equipCatalogOnCharacter(player, character, assetId, isBundle, preloaded)
		if not cleanupFn then
			return
		end

		local isTry = not owned
		if isTry then
			userTried[itemKey] = true
			userEffects[effectKey] = nil
		end

		catalog.setActiveCleanup(player.UserId, cleanupKey, itemKey, cleanupFn)
		syncCharacterCosmetics(character)

		if isTry then
			task.delay(15, function()
				if catalog.isActiveCleanup(player.UserId, cleanupKey, cleanupFn) then
					catalog.runCatalogCleanup(player.UserId, cleanupKey, false)
					syncCharacterCosmetics(character)
				end
			end)
		else
			userEffects[effectKey] = {
				Method = function(char: Model)
					catalog.runCatalogCleanup(player.UserId, cleanupKey, true)
					local fn = catalog.equipCatalogOnCharacter(player, char, assetId, isBundle, nil)
					if fn then
						catalog.setActiveCleanup(player.UserId, cleanupKey, itemKey, fn)
					end
					syncCharacterCosmetics(char)
				end,
				Params = EMPTY_PARAMS,
			}
		end
	end

	local _ = Remote.VIPUGCMethod:Connect(VIP.Effect)

	local checkingTitle = {}
	function VIP.Title(player: Player, title, ...)
		local key = title and string.lower(title)
		local definition = Title.definition[key]
		local unlockedByDonation = key == "vip" and (player:GetAttribute("_KDonationLevel") or 0) >= 3
		if definition and definition.gamepass and not unlockedByDonation then
			local cachedOwner = definition.ownerCache[player.UserId]
			if cachedOwner == false then
				return
			elseif cachedOwner ~= true then -- known owners skip the marketplace requests
				local checkKey = `{player.UserId}:{key}`
				if checkingTitle[checkKey] then
					return
				end
				checkingTitle[checkKey] = true
				local owned = false
				local allChecked = true
				if definition.assetId then
					local assets = if typeof(definition.assetId) == "table"
						then definition.assetId
						else { definition.assetId }
					for _, assetId in assets do
						if not (player and player.Parent) then
							checkingTitle[checkKey] = nil
							return
						end
						local okAsset, result = Util.Retry(function()
							return Util.Service.Marketplace:PlayerOwnsAssetAsync(player, assetId)
						end, 3)
						if okAsset then
							if result then
								owned = true
								definition.ownerCache[player.UserId] = true
								break
							end
						else
							allChecked = false
						end
					end
				end
				if not (player and player.Parent) then
					checkingTitle[checkKey] = nil
					return
				end
				if not owned and definition.gamepass then
					local okGamePass, result = Util.Retry(function()
						return Util.Service.Marketplace:UserOwnsGamePassAsync(player.UserId, definition.gamepass)
					end, 3)
					if okGamePass and result then
						owned = true
						definition.ownerCache[player.UserId] = true
					elseif okGamePass and allChecked then
						definition.ownerCache[player.UserId] = false
					end
				end
				checkingTitle[checkKey] = nil
				if not owned or not (player and player.Parent) then
					return -- early return if they don't own or left during the check
				end
			end
		end

		local userEffects = VIP.effects[player.UserId]
		if not userEffects then
			userEffects = {}
			VIP.effects[player.UserId] = userEffects
		end

		userEffects.Title = if title then { Method = Title.applyTitle, Params = table.pack(title, ...) } else nil

		if player.Character then
			Title.applyTitle(player.Character, title, ...)
		end
	end

	local _ = Remote.Title:Connect(function(player: Player, title: string?)
		if not Data.settings.vip then
			return
		end
		if type(title) ~= "string" then
			title = nil
		end
		local titleDefinition = Title.definition[title and string.lower(title)]
		if titleDefinition then
			VIP.Title(player, title)
		else
			VIP.Title(player)
		end
	end)

	type WornHints = {
		scriptedBySlot: { [string]: { number } },
		floatByKind: { [string]: { number } },
	}

	local characterHints: { [Model]: WornHints } = setmetatable({}, { __mode = "k" }) :: any

	local function inspectCharacterDescription(character: Model, forceRefresh: boolean?): WornHints
		if not forceRefresh then
			local cached = characterHints[character]
			if cached then
				return cached
			end
		end
		local hints: WornHints = {
			scriptedBySlot = {},
			floatByKind = {},
		}
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid then
			return hints
		end
		local desc: HumanoidDescription? = nil
		local shouldDestroy = false
		local okApplied, applied = pcall(humanoid.GetAppliedDescription, humanoid)
		if okApplied and typeof(applied) == "Instance" and applied:IsA("HumanoidDescription") then
			desc = applied
			shouldDestroy = applied.Parent == nil
		else
			desc = humanoid:FindFirstChildOfClass("HumanoidDescription")
		end
		if not desc then
			return hints
		end
		local okAcc, accessories = pcall((desc :: any).GetAccessories, desc, true)
		if okAcc and type(accessories) == "table" then
			for _, entry in accessories do
				local assetId = if type(entry) == "table" then entry.AssetId else nil
				if type(assetId) ~= "number" or assetId <= 0 then
					continue
				end
				local floatKind = FloatHat.ASSET_KIND[assetId]
				if floatKind then
					local list = hints.floatByKind[floatKind]
					if not list then
						list = {}
						hints.floatByKind[floatKind] = list
					end
					if not table.find(list, assetId) then
						table.insert(list, assetId)
					end
					if not FloatHat.assetMesh[assetId] then
						FloatHat.prioritizeAsset(assetId)
					end
				else
					local scripted = Purchasables.scriptedById[assetId]
					if
						scripted
						and scripted.equip
						and (adminUGCMap[scripted.equip] or lazyUGCByMatch[scripted.equip])
					then
						local list = hints.scriptedBySlot[scripted.equip]
						if not list then
							list = {}
							hints.scriptedBySlot[scripted.equip] = list
						end
						if not table.find(list, assetId) then
							table.insert(list, assetId)
						end
					end
				end
			end
		end
		if shouldDestroy and desc.Parent == nil then
			pcall(desc.Destroy, desc)
		end
		characterHints[character] = hints
		return hints
	end

	local scanningAccessory: { [Instance]: true } = setmetatable({}, { __mode = "k" }) :: any

	scanAccessory = function(character: Model, child: Instance, hints: WornHints?)
		if not Data.settings.vip or not character or not character.Parent then
			return
		end
		if not child:IsA("Accessory") or child:HasTag("_KMarketEquipped") then
			return
		end
		if
			child:HasTag("_KAlphaWings")
			or child:HasTag("_KSuperCrown")
			or child.Name == "_KHalo"
			or child:HasTag(FloatHat.TAG)
		then
			return
		end
		if scanningAccessory[child] then
			return
		end

		local handle = child:FindFirstChild("Handle")
		if not handle then
			return
		end

		local ugcEffect = matchScriptedEffect(child)
		if ugcEffect then
			local activeMarket = character:FindFirstChild(ugcEffect.Name)
			if activeMarket and activeMarket:HasTag("_KMarketEquipped") then
				child.Parent = nil
				catalog.stashWorn(character, ugcEffect.MatchId, { kind = "accessory", accessory = child })
				return
			end
			local resolvedHints = hints or inspectCharacterDescription(character)
			local slotIds = resolvedHints.scriptedBySlot[ugcEffect.MatchId]
			local variantHint: number? = if slotIds and #slotIds == 1 then slotIds[1] else nil
			scanningAccessory[child] = true
			task.spawn(function()
				local ok, spawned = pcall(ugcEffect.Method, character, child, variantHint)
				if ok and typeof(spawned) == "Instance" and type(variantHint) == "number" then
					spawned:SetAttribute("_KAssetId", variantHint)
				end
				scanningAccessory[child] = nil
				syncCharacterCosmetics(character)
			end)
			return
		end

		local animatedKind = FloatHat.matchAccessory(child)
		if animatedKind then
			for _, sibling in character:GetChildren() do
				if
					sibling:IsA("Accessory")
					and sibling:HasTag("_KMarketEquipped")
					and sibling:GetAttribute("_KMarketKind") == animatedKind
				then
					child.Parent = nil
					catalog.stashWorn(character, animatedKind, { kind = "accessory", accessory = child })
					return
				end
			end
			local resolvedHints = hints or inspectCharacterDescription(character)
			local kindIds = resolvedHints.floatByKind[animatedKind]
			local assetHint: number? = nil
			if kindIds then
				if #kindIds == 1 then
					assetHint = kindIds[1]
				else
					local _, meshNum = getAccessoryMesh(child)
					local normalizedMesh = if meshNum then `rbxassetid://{meshNum}` else nil
					if normalizedMesh then
						local matchedId: number? = nil
						local matchCount = 0
						for _, id in kindIds do
							if FloatHat.assetMesh[id] == normalizedMesh then
								matchedId = id
								matchCount += 1
							end
						end
						if matchCount == 1 then
							assetHint = matchedId
						end
					end
				end
			end
			FloatHat.applyToAccessory(child, animatedKind, assetHint)
			syncCharacterCosmetics(character)
		elseif not hints then
			-- Unmatched accessory on ChildAdded: inspect description so any worn FloatHat asset gets prioritized immediately.
			inspectCharacterDescription(character)
		end
	end

	local function scanCharacterUGC(character: Model, forceRefreshHints: boolean?)
		if not Data.settings.vip or not character or not character.Parent then
			return
		end
		local hints = inspectCharacterDescription(character, forceRefreshHints)
		for _, child in character:GetChildren() do
			scanAccessory(character, child, hints)
		end
		-- If a player wears a FloatHat asset in HumanoidDescription whose mesh didn't match static tables, probe it once on demand.
		if forceRefreshHints then
			local hasUnmatchedAccessory = false
			for _, child in character:GetChildren() do
				if child:IsA("Accessory") and child:GetAttribute("_KAnimatedKind") == nil then
					hasUnmatchedAccessory = true
					break
				end
			end
			if hasUnmatchedAccessory then
				for kind, ids in hints.floatByKind do
					local matched = false
					for _, child in character:GetChildren() do
						if child:IsA("Accessory") and child:GetAttribute("_KAnimatedKind") == kind then
							matched = true
							break
						end
					end
					if not matched then
						for _, assetId in ids do
							FloatHat.prioritizeAsset(assetId)
						end
					end
				end
			end
		end
	end

	FloatHat.onMeshResolved:Connect(function()
		if not Data.settings.vip then
			return
		end
		for _, player in Util.Service.Players:GetPlayers() do
			if player.Character then
				scanCharacterUGC(player.Character)
			end
		end
	end)

	FloatHat.onStarsResolved:Connect(function()
		if not Data.settings.vip then
			return
		end
		for _, player in Util.Service.Players:GetPlayers() do
			local character = player.Character
			if not character then
				continue
			end
			for _, child in character:GetChildren() do
				if child:IsA("Accessory") and child:GetAttribute("_KAnimatedKind") == "star" then
					FloatHat.refreshStarFire(child)
				end
			end
		end
	end)

	local characterCleanup: { [Model]: { RBXScriptConnection } } = {}
	local pendingEffectHandler: { [Model]: boolean } = {}

	function VIP.EffectHandler(character)
		if not Data.settings.vip or not character then
			return
		end
		if not character.Parent then
			pendingEffectHandler[character] = true
			VIP.CharacterAdded(character)
			return
		end
		pendingEffectHandler[character] = nil

		-- ugc avatar effects
		scanCharacterUGC(character, true)

		-- vip equipped effects
		local player = Util.Service.Players:GetPlayerFromCharacter(character)
		local effects = player and VIP.effects[player.UserId]
		if not effects then
			return
		end

		for _, effect in effects do
			task.spawn(effect.Method, character, table.unpack(effect.Params, 1, effect.Params.n or #effect.Params))
		end
	end

	local function disconnectCharacter(character: Model)
		pendingEffectHandler[character] = nil
		characterHints[character] = nil
		local conns = characterCleanup[character]
		if conns then
			for _, conn in conns do
				if conn and conn.Connected then
					conn:Disconnect()
				end
			end
			characterCleanup[character] = nil
		end
		catalog.clearCharacter(character)
	end

	function VIP.CharacterAdded(character)
		if characterCleanup[character] then
			return
		end
		local conns: { RBXScriptConnection } = {}
		characterCleanup[character] = conns

		table.insert(
			conns,
			character.AncestryChanged:Connect(function(_, parent)
				if parent and character.Parent then
					if pendingEffectHandler[character] then
						VIP.EffectHandler(character)
					else
						scanCharacterUGC(character)
					end
				end
			end)
		)

		table.insert(
			conns,
			character.ChildAdded:Connect(function(child)
				if not child:IsA("Accessory") then
					return
				end
				task.spawn(function()
					if not child.Parent or child.Parent ~= character then
						return
					end
					if not child:FindFirstChild("Handle") then
						child:WaitForChild("Handle", 3)
					end
					if child.Parent == character and character.Parent then
						scanAccessory(character, child)
					end
				end)
			end)
		)

		table.insert(
			conns,
			character.ChildRemoved:Connect(function(child)
				if child:IsA("Accessory") and character.Parent then
					task.defer(syncCharacterCosmetics, character)
				end
			end)
		)

		local function bindHumanoid(humanoid: Humanoid)
			if characterCleanup[character] ~= conns then
				return
			end
			table.insert(
				conns,
				humanoid.ApplyDescriptionFinished:Connect(function()
					if catalog.isApplyingDescription(character) then
						return
					end
					VIP.EffectHandler(character)
				end)
			)
		end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			bindHumanoid(humanoid)
		else
			task.spawn(function()
				local found = character:WaitForChild("Humanoid", 5)
				if found and found:IsA("Humanoid") then
					bindHumanoid(found)
				end
			end)
		end

		if character.Parent then
			scanCharacterUGC(character)
		end
	end

	local playerCleanup = {}
	local _ = Util.Service.Players.PlayerRemoving:Connect(function(player)
		if playerCleanup[player] then
			for _, connection in playerCleanup[player] do
				if connection and connection.Connected then
					connection:Disconnect()
				end
			end
			table.clear(playerCleanup[player])
		end
		if player.Character then
			disconnectCharacter(player.Character)
		end
		playerCleanup[player] = nil
		donationLevelWaiters[player] = nil
		catalog.clearPlayer(player.UserId)
		donationCache[player.UserId] = nil
		VIP.effects[player.UserId] = nil
	end)

	Util.SafePlayerAdded(function(player)
		task.defer(setDonationLevel, player)
		playerCleanup[player] = {}
		table.insert(playerCleanup[player], player.CharacterAdded:Connect(VIP.CharacterAdded))
		table.insert(playerCleanup[player], player.CharacterAppearanceLoaded:Connect(VIP.EffectHandler))
		local charRemovingConn = player.CharacterRemoving:Connect(disconnectCharacter)
		table.insert(playerCleanup[player], charRemovingConn)
		if player.Character then
			VIP.CharacterAdded(player.Character)
			VIP.EffectHandler(player.Character)
		end
	end)

	-- exploits can fake purchased, so only verify ids KA grants something for, one check per player and id at a time
	local verifying = {}
	local function verifyPurchase(player: Player, id: number, titles: { any }, ownsAsync: () -> boolean): boolean
		local key = `{player.UserId}:{id}`
		if verifying[key] then
			return false
		end
		verifying[key] = true
		-- ownership can lag a few seconds behind a real purchase
		local owned = Util.Retry(function()
			assert(ownsAsync(), "not owned")
		end, 3)
		verifying[key] = nil

		for _, definition in titles do
			if owned then
				definition.ownerCache[player.UserId] = true
			elseif definition.ownerCache[player.UserId] == false then
				-- let VIP.Title check again later instead of staying locked out until rejoin
				definition.ownerCache[player.UserId] = nil
			end
		end
		return owned
	end

	local function getAssetDonationLevel(assetId: number): number
		if table.find(Purchasables.chatCommands, assetId) then
			return 4
		end
		local lowerIndex = table.find(Purchasables.chatCommandsLower, assetId)
		if lowerIndex then
			return lowerIndex
		end
		for level = #assetDonations, 1, -1 do
			if table.find(assetDonations[level], assetId) then
				return level
			end
		end
		return 0
	end

	local function handleAssetPurchase(player: Player, assetId: number, _fromBulk: boolean?, bundle: boolean?)
		local isBundle = bundle == true
		catalog.clearNegativeCache(player.UserId, assetId, isBundle)
		if isBundle then
			if
				VIP.isGroupItem(assetId, true)
				and verifyPurchase(player, assetId, {}, function()
					return Util.Service.Marketplace:PlayerOwnsBundleAsync(player, assetId)
				end)
			then
				if player.Parent ~= Util.Service.Players then
					return
				end
				catalog.markOwned(player.UserId, assetId, true)
			end
			return
		end

		local titles = {}
		for _, definition in Title.definition do
			if
				definition.assetId == assetId
				or (type(definition.assetId) == "table" and table.find(definition.assetId, assetId))
			then
				table.insert(titles, definition)
			end
		end

		local chatLevel = getAssetDonationLevel(assetId)
		local isDonation = donationIds[assetId]
		if isDonation and type(donationCache[player.UserId]) == "table" then
			donationCache[player.UserId] = nil
		end

		local shouldVerify = Purchasables.scriptedById[assetId]
			or titles[1]
			or chatLevel > 0
			or isDonation
			or VIP.isGroupItem(assetId, false)

		if
			shouldVerify
			and verifyPurchase(player, assetId, titles, function()
				return Util.Service.Marketplace:PlayerOwnsAssetAsync(player, assetId)
			end)
		then
			if player.Parent ~= Util.Service.Players then
				return
			end
			catalog.markOwned(player.UserId, assetId, false)
			if isDonation then
				donationCache[player.UserId] = true
			end
			if chatLevel > 0 then
				setDonationLevel(player, chatLevel)
				Remote.RolesNotification:Fire(player)
			end
		end
	end

	local _ = Remote.VIPCheck:Connect(function(player, id, bundle)
		if type(id) ~= "number" or id ~= math.floor(id) or id <= 0 or id > 2 ^ 53 then
			return
		end
		local isBundle = bundle == true
		if not isBundle and VIP.allowedBulkPurchaseIds[id] then
			handleAssetPurchase(player, id, true, false)
		elseif VIP.isGroupItem(id, isBundle, player) then
			handleAssetPurchase(player, id, true, isBundle)
		end
	end)

	local _ = Util.Service.Marketplace.PromptPurchaseFinished:Connect(function(player, assetId, purchased)
		if not purchased then
			return
		end
		handleAssetPurchase(player, assetId, false)
	end)

	local _ = Util.Service.Marketplace.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		if not purchased then
			return
		end

		local vipIndex = table.find(gamePassDonations, passId)
		local isDonation = donationIds[passId]
		if isDonation and type(donationCache[player.UserId]) == "table" then
			donationCache[player.UserId] = nil
		end
		local titles = {}
		for _, definition in Title.definition do
			if definition.gamepass == passId then
				table.insert(titles, definition)
			end
		end

		if
			(vipIndex or isDonation or titles[1])
			and verifyPurchase(player, passId, titles, function()
				return Util.Service.Marketplace:UserOwnsGamePassAsync(player.UserId, passId)
			end)
		then
			if player.Parent ~= Util.Service.Players then
				return
			end
			if isDonation then
				donationCache[player.UserId] = true
			end
			local level = player:GetAttribute("_KDonationLevel") or 0
			if vipIndex then
				level = math.max(level, vipIndex)
				if Data.settings.vip then
					Auth.asyncRoleAdd(player.UserId, "vip")
					Remote.RolesNotification:Fire(player)
				end
			end
			player:SetAttribute("_KDonationLevel", level)
		end
	end)

	-- Ids the Market tab's live group grid asks for aren't in the allowlist, so each is checked with Roblox once:
	-- only an on-sale item of the Kohl group's is prompted. A failed lookup isn't kept, so a later ask tries again.
	local GROUP_PROMPTS, GROUP_WINDOW, VERDICT_LIMIT = 3, 5, 512
	local groupVerdict: { [string]: boolean } = {}
	local groupVerdicts = 0
	local groupAsked: { [Player]: { number } } = {}
	local groupInFlight: { [string]: { thread } } = {}

	local _ = Util.Service.Players.PlayerRemoving:Connect(function(player)
		groupAsked[player] = nil
	end)

	local function groupThrottled(player: Player): boolean
		local now = os.clock()
		local asked = groupAsked[player]
		if not asked then
			asked = {}
			groupAsked[player] = asked
		end
		while asked[1] and now - asked[1] > GROUP_WINDOW do
			table.remove(asked, 1)
		end
		if #asked >= GROUP_PROMPTS then
			return true
		end
		table.insert(asked, now)
		return false
	end

	local function isGroupItem(id: number, bundle: boolean, player: Player?): boolean
		local key = (if bundle then "b" else "a") .. id
		local verdict = groupVerdict[key]
		if verdict ~= nil then
			return verdict
		end
		local existingWaiters = groupInFlight[key]
		if existingWaiters then
			table.insert(existingWaiters, coroutine.running())
			return coroutine.yield()
		end
		if player and groupThrottled(player) then
			return false
		end
		local waiters: { thread } = {}
		groupInFlight[key] = waiters
		local ok, info = pcall(function()
			return Util.Service.Marketplace:GetProductInfoAsync(
				id,
				if bundle then Enum.InfoType.Bundle else Enum.InfoType.Asset
			)
		end)
		groupInFlight[key] = nil
		local resolved = false
		if ok then
			resolved = GroupCatalog.sellable(info)
			if groupVerdicts >= VERDICT_LIMIT then
				table.clear(groupVerdict)
				groupVerdicts = 0
			end
			groupVerdict[key] = resolved
			groupVerdicts += 1
		end
		for _, thread in waiters do
			if coroutine.status(thread) == "suspended" then
				task.spawn(thread, resolved)
			end
		end
		return resolved
	end
	VIP.isGroupItem = isGroupItem

	local MAX_BULK_CART = 20

	local function isValidPurchaseId(id: any): boolean
		return type(id) == "number" and id == math.floor(id) and id > 0 and id <= 2 ^ 53
	end

	local function appendValidatedBulkItem(
		player: Player,
		items: { { Type: Enum.MarketplaceProductType, Id: string } },
		seen: { [string]: true },
		id: any,
		isBundle: boolean,
		promptCharged: boolean
	): (boolean, boolean, boolean)
		if not isValidPurchaseId(id) then
			return false, promptCharged, false
		end
		local dedupKey = (if isBundle then "b" else "a") .. tostring(id)
		if seen[dedupKey] then
			return false, promptCharged, false
		end
		if isBundle or not VIP.allowedBulkPurchaseIds[id] then
			if groupVerdict[dedupKey] ~= nil then
				if not promptCharged then
					promptCharged = true
					if groupThrottled(player) then
						return false, true, true
					end
				end
				if not groupVerdict[dedupKey] then
					return false, promptCharged, false
				end
			else
				promptCharged = true
				if not isGroupItem(id, isBundle, player) then
					return false, true, false
				end
			end
		end
		seen[dedupKey] = true
		table.insert(items, {
			Type = if isBundle
				then Enum.MarketplaceProductType.AvatarBundle
				else Enum.MarketplaceProductType.AvatarAsset,
			Id = tostring(id),
		})
		return true, promptCharged, false
	end

	local _ = Util.Remote.PromptBulkPurchase:Connect(function(player, idOrCart, bundle)
		local items = {}
		local seen: { [string]: true } = {}

		if type(idOrCart) == "table" then
			local promptCharged = false
			local checked = 0
			for _, entry in idOrCart do
				if #items >= MAX_BULK_CART or checked >= MAX_BULK_CART then
					break
				end
				checked += 1
				local entryId, entryBundle
				if type(entry) == "number" then
					entryId = entry
					entryBundle = false
				elseif type(entry) == "table" then
					entryId = entry.id or entry.Id
					entryBundle = entry.bundle == true
				else
					continue
				end
				local _, nextCharged, throttled =
					appendValidatedBulkItem(player, items, seen, entryId, entryBundle, promptCharged)
				promptCharged = nextCharged
				if throttled then
					break
				end
			end
			if #items == 0 then
				return
			end
		else
			local ok = appendValidatedBulkItem(player, items, seen, idOrCart, bundle == true, false)
			if not ok then
				return
			end
		end

		if not player.Parent then
			return
		end
		local _ = pcall(Util.Service.Marketplace.PromptBulkPurchase, Util.Service.Marketplace, player, items, {})
	end)

	-- Once per server: if the group's newest item is fresh, name it to every player. Each client decides
	-- whether to say so (the game's switch, Roblox's ad policy for that player, and whether they own it).
	task.spawn(function()
		task.wait(15)
		if not (Data.settings.vip and Data.settings.marketAnnouncements) then
			return
		end
		local results = GroupCatalog.search("")
		local newest = results and results.items[1]
		if not newest then
			return
		end
		local ok, info = pcall(function()
			return Util.Service.Marketplace:GetProductInfoAsync(
				newest.id,
				if newest.bundle then Enum.InfoType.Bundle else Enum.InfoType.Asset
			)
		end)
		if not ok or not GroupCatalog.sellable(info) then
			return
		end
		local okCreated, created = pcall(function()
			return DateTime.fromIsoDate(info.Created).UnixTimestamp
		end)
		if not okCreated or not GroupCatalog.shouldAnnounce(newest.id, created, nil, os.time()) then
			return
		end
		Util.SafePlayerAdded(function(player: Player)
			player:SetAttribute("_KMarketNews", newest.id)
			player:SetAttribute("_KMarketNewsBundle", newest.bundle)
			player:SetAttribute("_KMarketNewsName", newest.name)
		end)
	end)

	for _, id in Purchasables.chatCommands do
		VIP.allowedBulkPurchaseIds[id] = true
	end

	for _, id in Purchasables.chatCommandsLower do
		VIP.allowedBulkPurchaseIds[id] = true
	end

	for _, data in Purchasables.donations do
		VIP.allowedBulkPurchaseIds[data.assetId] = true
	end

	for _, data in Purchasables.scriptedUGC do
		VIP.allowedBulkPurchaseIds[data.id] = true
	end
end

return VIP
