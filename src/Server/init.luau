return function(_K)
	local Package = _K.script

	local Shared = Package.Shared

	Package:SetAttribute("ServerStartTime", workspace:GetServerTimeNow())

	local Client = Package:WaitForChild("Client")
	local Server = _K.Server
	local Util = _K.Util

	local SharedReference = Instance.new("ObjectValue")
	SharedReference.Name = "Shared"
	SharedReference.Value = Shared
	SharedReference.Parent = Server

	local ChatCommands = require(script.ChatCommands)
	local Servers = require(script.Servers)
	local ServersSubscribers = Servers.Subscribers

	_K.Data.servers = Servers.Map

	if Util.Service.Run:IsClient() then
		error("Cannot load server-side code on the client")
	end

	local characterCleanup = {}

	local function characterRemoving(character: Model)
		_K.Flux.dispose(characterCleanup[character])
		characterCleanup[character] = nil
		task.defer(game.Destroy, character)
	end

	local function characterAdded(character: Model)
		if characterCleanup[character] then
			return
		end
		local cleanup = {}
		characterCleanup[character] = cleanup
		local player = _K.Service.Players:GetPlayerFromCharacter(character)
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not (player and humanoid) then
			return -- custom characters can spawn without a humanoid
		end

		-- damage logs
		local alive, lastHealth = true, humanoid.Health
		local damageBatch = {}
		local function logDamage(from)
			local damage = damageBatch[from]
			damageBatch[from] = nil
			if not damage then
				return
			end
			damage = math.round(damage)
			-- creator tags can point at any instance, only players have a UserId
			if typeof(from) == "Instance" and from:IsA("Player") then
				_K.log(`damaged {player} for {damage} damage.`, "DAMAGE", from.UserId)
			else
				_K.log(`{player} took {damage} damage.`, "DAMAGE", player.UserId)
			end
		end
		local logDamageDebounce = _K.Util.Function.debounce(1, logDamage)
		local healthConn = humanoid.HealthChanged:Connect(function(health)
			if alive then
				local tag = humanoid:FindFirstChild("creator")
				local from = (tag and tag.Value) or game
				local damage = lastHealth - health
				lastHealth = health
				if damage > 0 and health >= 0 then
					damageBatch[from] = (damageBatch[from] or 0) + damage
					logDamageDebounce(from)
				end
			end
		end)
		table.insert(cleanup, healthConn)

		-- kill logs
		local diedConn = humanoid.Died:Connect(function()
			alive = false
			local tag = humanoid:FindFirstChild("creator")
			local from = tag and tag.Value
			for attacker in damageBatch do
				logDamage(attacker)
			end
			if from then
				_K.log(`died to {from}.`, "DEATH", player.UserId)
				if typeof(from) == "Instance" and from:IsA("Player") then
					_K.log(`killed {player}.`, "KILL", from.UserId)
				end
			else
				_K.log(`died.`, "DEATH", player.UserId)
			end
		end)
		table.insert(cleanup, diedConn)
	end

	local function awardBadge(userId: number, badgeId: number)
		local ok, result = _K.Util.Retry(function()
			return _K.Service.Badge:GetBadgeInfoAsync(badgeId)
		end)
		if ok and result.IsEnabled then
			_K.Util.Retry(function()
				if not _K.Service.Badge:UserHasBadgeAsync(userId, badgeId) then
					_K.Service.Badge:AwardBadgeAsync(userId, badgeId)
				end
			end)
		end
	end

	local _initialized
	function _K.initialize(
		config: Configuration | Folder | ModuleScript | { [string]: any }?,
		oldAddonStructure: Folder?
	)
		if _initialized then
			return _K
		end
		_initialized = true
		local initStart = os.clock()
		local loadScript
		_K.LoadScript = function(...)
			if not loadScript then
				loadScript = require(Server.LoadScript)
			end
			return loadScript(...)
		end

		local settings: { [string]: any } = {}
		if typeof(config) == "Instance" then
			if config:IsA("ModuleScript") then
				settings = require(config)
			elseif config:IsA("Configuration") or config:IsA("Folder") then
				(config :: Instance).Parent = Package
				local addons = config:FindFirstChild("Addons")
				if addons then
					addons.Parent = Server
				end
				local settingsModule = config:FindFirstChild("Settings")
				if settingsModule and settingsModule:IsA("ModuleScript") then
					settings = require(settingsModule)
				end
				local studioThemes = config:FindFirstChild("Themes")
				if studioThemes then
					local builtinThemes: { [string]: Instance } = {}
					for _, existing in Client.UI.Theme.Themes:GetChildren() do
						builtinThemes[existing.Name] = existing
					end
					for _, child in studioThemes:GetChildren() do
						local existing = builtinThemes[child.Name]
						if existing and child:IsA("ModuleScript") then
							builtinThemes[child.Name] = nil
							existing:Destroy()
						end
						child.Parent = Client.UI.Theme.Themes
					end
					_K.Data.syncThemeDefaults()
				end
			end
		elseif type(config) == "table" then
			settings = config
		end

		_K.Data.settingsModuleData = settings

		if type(settings.prefix) == "string" then
			settings.prefix = if settings.prefix ~= "" then { settings.prefix } else nil
		elseif settings.prefix ~= nil and (type(settings.prefix) ~= "table" or #settings.prefix == 0) then
			settings.prefix = nil
		end

		-- format array role hierarchy
		do
			local roles = Util.Table.deepCopy(_K.Data.defaultRoles)
			if type(settings.roles) == "table" then
				if settings.roles.default then
					settings.roles.everyone = settings.roles.default
					settings.roles.default = nil
				end
				local customRoles = {}
				for rank, definition in settings.roles do
					if type(definition) ~= "table" then
						warn(`Skipped invalid role definition at key "{tostring(rank)}"`)
						continue
					end
					if type(rank) == "number" then
						if definition._key == "default" then
							definition._key = "everyone"
						end
						settings.roles[rank] = nil
						if type(definition._key) ~= "string" or definition._key == "" then
							warn(`Skipped role definition at index {rank}: missing string _key`)
							continue
						end
						definition._rank = rank - 1
						customRoles[definition._key] = definition
					else
						definition._key = rank
						customRoles[rank] = definition
					end
				end
				for roleKey, definition in customRoles do
					local existing = roles[roleKey]
					if existing then
						for k, v in definition do
							if type(v) == "table" and type(existing[k]) == "table" and not Util.Table.isArray(v) then
								Util.Table.merge(existing[k], v)
							else
								existing[k] = v
							end
						end
						if type(existing.permissions) ~= "table" then
							existing.permissions = {}
						end
						if
							definition.onlyTargetSelf ~= nil
							and (type(definition.permissions) ~= "table" or definition.permissions.targetOthers == nil)
						then
							existing.permissions.targetOthers = not definition.onlyTargetSelf
						end
					else
						definition._rank = tonumber(definition._rank) or 0
						definition.name = if type(definition.name) == "string" and definition.name ~= ""
							then definition.name
							else roleKey
						definition.color = if type(definition.color) == "string" and definition.color ~= ""
							then definition.color
							else "#ffffff"
						definition.permissions = if type(definition.permissions) == "table"
							then definition.permissions
							else {}
						if definition.permissions.targetOthers == nil then
							definition.permissions.targetOthers = not definition.onlyTargetSelf
						end
						roles[roleKey] = definition
					end
				end
			end
			settings.roles = roles
		end

		settings.bans = if type(settings.bans) == "table" then settings.bans else {}
		_K.Data.bans = table.clone(settings.bans)
		_K.Data.roles = table.clone(settings.roles)

		_K.Data.Migrate.Settings(settings)

		local function resolveRoleList(roleList: any, excludeEveryone: boolean?): { string }
			local resolvedList = {}
			if type(roleList) == "string" then
				roleList = { roleList }
			end
			if type(roleList) ~= "table" then
				return resolvedList
			end
			for _, roleId in roleList do
				local resolved = _K.Auth.resolveRoleId(roleId)
				if
					resolved
					and (not excludeEveryone or resolved ~= "everyone")
					and not table.find(resolvedList, resolved)
				then
					table.insert(resolvedList, resolved)
				end
			end
			return resolvedList
		end

		if settings.freeAdmin ~= nil then
			settings.freeAdmin = resolveRoleList(settings.freeAdmin, true)
		end

		local ignoredSettings = {
			bans = true,
			userRoles = true,
			assetRoles = true,
			gamePassRoles = true,
			gamepassRoles = true,
			subscriptionRoles = true,
			groupRoles = true,
			friendRoles = true,
			commands = true,
			roles = true,
		}
		for _, data in { _K.Data.settings, settings } do
			for key, value in data do
				if not ignoredSettings[key] then
					_K.Data.defaultSettings[key] = value
					_K.Data.savedSettings[key] = if type(value) == "table" then table.clone(value) else value
				end
			end
		end
		_K.Data.settings = _K.Data.savedSettings

		for role, roleData in _K.Data.roles do
			if not table.find(_K.Data.rolesList, roleData) then
				table.insert(_K.Data.rolesList, roleData)
			end
		end
		table.sort(_K.Data.rolesList, function(a, b)
			return a._rank < b._rank
		end)

		task.spawn(function() -- populate ban names
			for userId, ban in _K.Data.bans do
				if type(ban) == "table" and not ban[1] then
					ban[1] = Util.getUserInfo(userId).Username
				end
			end
		end)

		if type(settings.commands) == "table" then
			for role, commands in settings.commands do
				local resolvedRole = _K.Auth.resolveRoleId(role)
				local roleData = resolvedRole and _K.Data.roles[resolvedRole]
				if roleData and type(commands) == "table" then
					if roleData.commands then
						_K.Util.Table.merge(roleData.commands, commands)
					else
						roleData.commands = commands
					end
				end
			end
		end

		if _K.Data.beginInitialize then
			_K.Data.beginInitialize()
		end
		task.spawn(function()
			if _K.Data.IS_PRIVATE_SERVER then
				repeat
					task.wait()
				until _K.creatorId
			end

			_K.Data.SEPARATE_DATASTORE = _K.Data.IS_PRIVATE_SERVER and game.PrivateServerOwnerId ~= _K.creatorId

			local dataStoreScope = "_K_0.1" -- WARN: REQUIRES DATA MIGRATION WHEN CHANGED
			if _K.Data.SEPARATE_DATASTORE then
				dataStoreScope ..= game.PrivateServerOwnerId
			end

			_K.Data.initialize(dataStoreScope)

			if _K.Data.canSave == false then
				for _, player in _K.Service.Players:GetPlayers() do
					if player:GetAttribute("_K_READY") then
						task.spawn(_K.alert, player, `<b>DataStores failed to load!\n{_K.Data.saveError}</b>`, true)
					end
				end
			end
		end)

		-- define user roles
		if type(settings.userRoles) == "table" then
			for role, users in settings.userRoles do
				local resolvedRole = _K.Auth.resolveRoleId(role)
				if not resolvedRole or resolvedRole == "everyone" or type(users) ~= "table" then
					continue
				end
				for _, user in users do
					task.spawn(function()
						local userId
						if type(user) == "string" then
							local ok, result = _K.Util.Retry(function()
								return _K.Service.Players:GetUserIdFromNameAsync(user)
							end)
							if ok then
								userId = result
							end
						elseif (tonumber(user) or 0) > 0 then
							userId = tonumber(user)
						end
						if userId then
							task.spawn(_K.Auth.userRoleAdd, userId, resolvedRole)
						end
					end)
				end
			end
		end

		function _K.setupPurchasables(purchasables, key)
			if type(purchasables) ~= "table" then
				return
			end
			for id, roles in purchasables do
				for _, role in resolveRoleList(roles, true) do
					local roleData = _K.Data.roles[role]
					if roleData then
						roleData[key] = roleData[key] or {}
						if not table.find(roleData[key], id) then
							table.insert(roleData[key], id)
						end
					end
				end
			end
		end

		local function normalizePurchasables(purchasables: any): { [any]: { string } }
			local normalized = {}
			if type(purchasables) ~= "table" then
				return normalized
			end
			for id, roles in purchasables do
				local resolved = resolveRoleList(roles, true)
				if #resolved > 0 then
					normalized[id] = resolved
				end
			end
			return normalized
		end

		if type(settings.assetRoles) == "table" then
			local assetRoles = normalizePurchasables(settings.assetRoles)
			Util.Table.deepMerge(_K.Data.async.asset, assetRoles, true)
			_K.setupPurchasables(assetRoles, "assets")
		end
		if type(settings.gamepassRoles) == "table" then
			local gamepassRoles = normalizePurchasables(settings.gamepassRoles)
			Util.Table.deepMerge(_K.Data.async.gamepass, gamepassRoles, true)
			_K.setupPurchasables(gamepassRoles, "gamepasses")
		end
		if type(settings.subscriptionRoles) == "table" then
			local subscriptionRoles = normalizePurchasables(settings.subscriptionRoles)
			Util.Table.deepMerge(_K.Data.async.subscription, subscriptionRoles, true)
			_K.setupPurchasables(subscriptionRoles, "subscriptions")
		end

		if type(settings.groupRoles) == "table" then
			local defaultRoles = { "vip", "mod", "admin", "superadmin", "creator" }
			local group = {}
			for groupId, rules in settings.groupRoles do
				if type(rules) ~= "table" then
					continue
				end
				if rules.rank ~= nil or rules.roles ~= nil then
					rules = { rules }
				end
				local definition = {}
				for k, rule in rules do
					if type(rule) == "table" then
						local rank = tonumber(rule.rank)
						local roles = resolveRoleList(rule.roles, true)
						local exactRank = if rule.exactRank ~= nil
							then rule.exactRank
							elseif rule.rankAndAbove == false then true
							else nil
						if rank and #roles > 0 then
							table.insert(definition, { rank = rank, roles = roles, exactRank = exactRank })
						end
					elseif tonumber(k) then
						local rawRoleId = if type(rule) == "string"
							then rule
							elseif tonumber(rule) then defaultRoles[math.clamp(
								math.abs(tonumber(rule) :: number),
								1,
								5
							)]
							else nil
						local roleId = if rawRoleId then _K.Auth.resolveRoleId(rawRoleId) else nil
						if roleId and roleId ~= "everyone" and _K.Data.roles[roleId] then
							table.insert(definition, { rank = tonumber(k) :: number, roles = { roleId } })
						end
					end
				end
				group[groupId] = definition
			end
			_K.Util.Table.deepMerge(_K.Data.async.group, group, true)
			_K.Auth.prefetchGroupEntryRanks()
		end

		if type(settings.friendRoles) == "table" then
			local friendRoles = resolveRoleList(settings.friendRoles, true)
			if #friendRoles > 0 then
				_K.Data.friendRoles = friendRoles
				task.spawn(function()
					while not _K.creatorId do
						task.wait()
					end
					if _K.creatorId <= 0 then
						return
					end
					local ok, friendPages = Util.Retry(function()
						return _K.Service.Players:GetFriendsAsync(_K.creatorId)
					end)
					if not ok then
						warn(`Failed to load friend roles: {friendPages}`)
						return
					end
					local okIter, iterator = pcall(Util.iterPageItems, friendPages)
					if not okIter then
						warn(`Failed to iterate friend roles: {iterator}`)
						return
					end
					for item, _pageNo in iterator do
						if item.Id then
							for _, role in friendRoles do
								_K.Auth.userRoleAdd(item.Id, role)
							end
						end
					end
				end)
			end
		end

		for role, roleData in _K.Data.roles do
			for _, key in { "asset", "gamepass", "subscription" } do
				local value = roleData[key]
				if value then
					local listKey = key .. if string.find(key, "s$") then "es" else "s"
					roleData[listKey] = roleData[listKey] or {}
					for _, id in if type(value) == "table" then value else { value } do
						if not table.find(roleData[listKey], id) then
							table.insert(roleData[listKey], id)
						end

						if not _K.Data.async[key][id] then
							_K.Data.async[key][id] = { role }
						elseif not table.find(_K.Data.async[key][id], role) then
							table.insert(_K.Data.async[key][id], role)
						end
					end
				end
			end
		end

		local _ = _K.Service.Marketplace.PromptGamePassPurchaseFinished:Connect(
			function(player, gamePassId, purchaseSuccess)
				if not purchaseSuccess then
					return
				end
				_K.log(`bought gamepass {gamePassId}`, "PURCHASE", player.UserId)
				local roles = _K.Data.async.gamepass[gamePassId]
				if roles then
					-- exploits can fake purchaseSuccess, and ownership can lag a few seconds behind a real purchase
					local owned = _K.Util.Retry(function()
						assert(_K.Service.Marketplace:UserOwnsGamePassAsync(player.UserId, gamePassId), "not owned")
					end, 3)
					if not owned then
						return
					end
					local rolesAdded = {}
					for _, role in roles do
						local resolved = _K.Auth.resolveRoleId(role)
						if resolved and _K.Auth.asyncRoleAdd(player.UserId, resolved) then
							local roleData = _K.Data.roles[resolved]
							if roleData then
								table.insert(rolesAdded, `<b><font color="{roleData.color}">{roleData.name}</font></b>`)
							end
						end
					end

					if player and #rolesAdded > 0 then
						local prefix = _K.getCommandPrefix(player.UserId)
						_K.Remote.Notify:Fire(player, {
							Text = `You got the {table.concat(rolesAdded, ", ")} role{if #rolesAdded > 1
								then "s"
								else ""}!\nSay <b>{prefix}cmds</b> or <b>{prefix}info</b> for details.`,
							From = "_K",
						})
					end
				end
			end
		)

		-- addons
		local serverAddons = Instance.new("Folder")
		serverAddons.Name = "_KServerAddons"
		serverAddons.Parent = _K.Service.ServerStorage

		local sharedAddons = Instance.new("Folder")
		sharedAddons.Name = "Addons"
		sharedAddons.Parent = Package

		local loadedAddons = {}
		local function loadAddons(list)
			for _, object in list do
				if loadedAddons[object] then
					continue
				end
				loadedAddons[object] = true
				if object:IsA("ModuleScript") then
					if string.find(object.Name, "Server", 1, true) then
						object.Parent = serverAddons
						task.spawn(function()
							require(object :: ModuleScript)(_K)
						end)
					elseif not string.find(object.Name, "Client", 1, true) then
						object.Parent = sharedAddons
						task.spawn(function()
							require(object :: ModuleScript)(_K)
						end)
					else
						object.Parent = sharedAddons
					end
				else
					loadAddons(object:GetChildren())
				end
			end
		end

		loadAddons(Shared.DefaultAddons:GetChildren())
		local taggedAddons = {}
		for _, object in _K.Service.Collection:GetTagged(_K._addonTag) do
			local parent = object.Parent
			local grandParent = parent and parent.Parent
			if
				object.Name == "Addons"
				and parent
				and parent.Name == "Config"
				and grandParent
				and grandParent ~= Package
				and grandParent:FindFirstChild("Loader")
			then
				warn(`Multiple Kohl's Admin models detected; removing duplicate at {grandParent:GetFullName()}`)
				grandParent:Destroy()
				continue
			end
			table.insert(taggedAddons, object)
		end
		loadAddons(taggedAddons)
		if oldAddonStructure and not oldAddonStructure:HasTag(_K._addonTag) then
			loadAddons(oldAddonStructure:GetChildren())
		end

		-- ;whois shows Platform as RichText, so only take what the client sets it to (UI.Platform)
		local platforms = { Console = true, Mobile = true, PC = true, VR = true }
		local function isValidSessionStart(value)
			return type(value) == "number" and value == value and math.abs(value) ~= math.huge
		end
		local attributeSchema = {
			Platform = function(value)
				return platforms[value] == true
			end,
			SessionStart = isValidSessionStart,
		}

		-- server network events
		local LogsSubscribers = {}
		local function updateServersSubscriber(player: Player)
			if _K.Auth.hasCommand(player.UserId, "servers") then
				if not ServersSubscribers[player] then
					ServersSubscribers[player] = true
					Servers.syncSubscription()
					if player:GetAttribute("_K_READY") then
						_K.Remote.Servers:Fire(player, nil, Servers.Map)
					end
				end
			elseif ServersSubscribers[player] then
				ServersSubscribers[player] = nil
				Servers.syncSubscription()
			end
		end
		local lastLogsVersion, cachedLogsBuffer
		local function getSerializedLogs()
			if lastLogsVersion ~= _K.Data.logsVersion or not cachedLogsBuffer then
				lastLogsVersion = _K.Data.logsVersion
				local err
				cachedLogsBuffer, err = _K.Z.ser(_K.Data.Schema.logsRemote, _K.Data.logs)
				if not cachedLogsBuffer then
					warn("Failed to serialize logs:", err)
				end
			end
			return cachedLogsBuffer
		end

		local _ = _K.Remote.Init:Connect(function(player, initData)
			local attributes = type(initData) == "table" and initData.Attributes
			if type(attributes) == "table" then
				for attribute, isValid in attributeSchema do
					local value = attributes[attribute]
					if isValid(value) then
						player:SetAttribute("_K" .. attribute, value)
					end
				end
			end

			if player:GetAttribute("_K_READY") then
				return
			end

			local logs
			local needAsyncLogs = false
			if _K.Auth.hasPermission(player.UserId, "serverlogs") then
				LogsSubscribers[player] = true
				if _K.Data.logsLoaded then
					logs = getSerializedLogs()
				else
					needAsyncLogs = true
				end
			end

			local bans = if _K.Auth.hasCommand(player.UserId, "ban") then _K.Data.bans else nil
			local members = if _K.Auth.hasCommand(player.UserId, "members")
				then _K.Data.members
				else {
					[tostring(player.UserId)] = _K.Data.members[tostring(player.UserId)],
				}
			local roles = _K.Data.roles
			local reservedServers
			local needAsyncServers = false
			if _K.Auth.hasCommand(player.UserId, "place") or _K.Auth.hasCommand(player.UserId, "unreserve") then
				if _K.Data.serversLoaded then
					reservedServers = _K.Data.reservedServers
				else
					needAsyncServers = true
				end
			end
			local servers
			if _K.Auth.hasCommand(player.UserId, "servers") then
				ServersSubscribers[player] = true
				Servers.syncSubscription()
				servers = Servers.Map
			end
			local savedSettings = _K.Data.savedSettings
			local defaultSettings = _K.Data.defaultSettings

			_K.Remote.Init:Fire(
				player,
				bans,
				logs,
				members,
				roles,
				reservedServers,
				servers,
				savedSettings,
				defaultSettings
			)
			player:SetAttribute("_K_READY", true)

			if needAsyncLogs then
				task.spawn(function()
					_K.Data.ensureLogsLoaded()
					if
						player.Parent
						and LogsSubscribers[player]
						and _K.Auth.hasPermission(player.UserId, "serverlogs")
					then
						local serialized = getSerializedLogs()
						if serialized then
							_K.Remote.Logs:Fire(player, serialized)
						end
					end
				end)
			end

			if needAsyncServers then
				task.spawn(function()
					_K.Data.ensureServersLoaded(true)
					if
						player.Parent
						and (
							_K.Auth.hasCommand(player.UserId, "place") or _K.Auth.hasCommand(player.UserId, "unreserve")
						)
					then
						_K.Remote.ReservedServers:Fire(player, _K.Data.reservedServers)
					end
				end)
			end

			if type(_K.Data.savedSettings.announcement) == "table" then
				local msg, from = table.unpack(_K.Data.savedSettings.announcement)
				_K.Chat.send(
					{ global = true, from = from, fromPlayer = from and _K.Service.Players:GetPlayerByUserId(from) },
					"announce",
					msg,
					{ player },
					_K.Data.savedSettings.announcement
				)
			end

			if _K.Data.canSave == false then
				_K.alert(player, `<b>Global save data failed to load:</b>\n{_K.Data.saveError}`, true)
			end

			if
				_K.Data.settings.vip
				and _K.Data.settings.addToCharts
				and not _K.Service.Http.HttpEnabled
				and _K.Auth.hasPermission(player.UserId, "settings")
			then
				task.delay(4, function()
					_K.Remote.Notify:Fire(player, {
						From = "_K",
						Text = `Your game is unable to participate in the <b>Kohl's Admin Games Hub</b> because <b><font color='#{_K.Data.settings.themeInvalid:ToHex()}'>HTTP Requests are disabled in your game settings</font></b>.\n\n<i><font transparency='0.5'>Enable HTTP Requests in your Roblox game settings to avoid missing out on free advertising and other benefits!</font></i>`,
						Sound = "Call_Leave",
					})
				end)
			end
		end)

		-- initialize core remotes
		local _
		_ = _K.Remote.Announce
		_ = _K.Remote.Bans
		_ = _K.Remote.DisplayBubble
		_ = _K.Remote.Member
		_ = _K.Remote.Members
		_ = _K.Remote.Log
		_ = _K.Remote.Logs
		_ = _K.Remote.Notify
		_ = _K.Remote.RequestCommand
		-- TODO: implement in-game role creation
		_ = _K.Remote.Role
		_ = _K.Remote.Roles
		_ = _K.Remote.RolesNotification
		_ = _K.Remote.SetCore
		_ = _K.Remote.VIPNotification

		local _ = _K.Remote.Command:Connect(function(player: Player, message: string, displayBubble: boolean?)
			if type(message) ~= "string" then
				return
			end
			local onCooldown = _K.Process.onCooldown(_K, player.UserId)
			local ok = _K.Process.runCommands(_K, player.UserId, message)
			if
				displayBubble == true
				and ok
				and not onCooldown
				and not _K.Auth.hasPermission(player.UserId, "targetOthers")
			then
				local cmdName, command = ChatCommands.extractCommand(_K, player.UserId, message, true)
				if cmdName and command and _K.Auth.hasCommand(player.UserId, command) then
					ChatCommands.tryDisplayVipBubble(_K, player, cmdName, command)
				end
			end
		end)

		local reservedPrefixes = { ",", " ", "`", '"', "@", "$", "%", "*", "~" }

		local function hasUsableOrPurchasableCommand(userId: number): boolean
			for _, command in _K.Registry.commandsList do
				if _K.Auth.hasCommand(userId, command) or _K.VIP.canPurchaseCommand(command) then
					return true
				end
			end
			return false
		end

		-- handle custom command prefix
		local _ = _K.Remote.PlayerPrefix:Connect(function(player, prefix)
			if type(prefix) ~= "string" then
				return
			end
			if
				prefix ~= ""
				and (
					prefix == "/"
					or #_K.Chat.commandPrefixes({ prefix }) ~= 1
					or table.find(reservedPrefixes, prefix) ~= nil
				)
			then
				return
			end
			local defaultPrefix = _K.Data.settings.prefix[1] or ";"
			local nextPrefix = if prefix == "" or prefix == defaultPrefix then nil else prefix
			if _K.Data.playerPrefix[player.UserId] == nextPrefix then
				return
			end
			if not hasUsableOrPurchasableCommand(player.UserId) then
				return
			end
			if _K.Chat.cooldown(player.UserId, "playerPrefix", 1) then
				return
			end
			_K.Data.playerPrefix[player.UserId] = nextPrefix
			player:SetAttribute("_KPlayerPrefix", nextPrefix)
			if _K.ChatCommands and _K.Data.settings.chatCommands ~= false then
				_K.ChatCommands:resync()
			end
		end)

		local handledSettings = {
			freeAdmin = true,
			announcement = true,
			announcements = true,
			notifications = true,
			prefix = true,
			splitKey = true,
		}

		local function isValidSetting(key: any, value: any): boolean
			if type(key) ~= "string" then
				return false
			end
			if handledSettings[key] then
				return true
			end
			local default = _K.Data.defaultSettings[key]
			if default == nil then
				return false
			end
			if string.sub(key, -4) == "Rank" then
				return value == false or (type(value) == "number" and value == value and math.abs(value) ~= math.huge)
			elseif key == "themeBackgroundImage" then
				return type(value) == "string" and string.match(value, "^rbxassetid://%d+$") ~= nil
			elseif key == "theme" then
				return type(value) == "string"
					and (
						value == "Default"
						or value == "Custom (DataStore)"
						or Client.UI.Theme.Themes:FindFirstChild(value) ~= nil
					)
			elseif key == "changeThemeAuthority" then
				return value == "Client" or value == "Server" or value == "Studio"
			elseif key == "saveChatLogs" then
				return value == false -- chat is only logged client-side
			end
			local defaultType = typeof(default)
			if defaultType == "string" or defaultType == "table" then
				return false
			elseif defaultType == "number" then
				return type(value) == "number" and value == value and math.abs(value) ~= math.huge
			elseif defaultType == "EnumItem" then
				return typeof(value) == "EnumItem" and value.EnumType == default.EnumType
			end
			return typeof(value) == defaultType
		end

		-- handle changing of settings
		local _ = _K.Remote.Settings:Connect(function(player, changes)
			local themeAuthority = _K.Data.settings.changeThemeAuthority
			local studioThemeLock = _K.Data.defaultSettings.changeThemeAuthority == "Studio"
				or themeAuthority == "Studio"
			--TODO: make the Client authority save each players' theming

			if type(changes) ~= "table" or not _K.Auth.hasPermission(player.UserId, "settings") then
				return
			end

			local isDeveloper = _K.Auth.hasRestrictedRole(player.UserId)

			if changes.freeAdmin ~= nil then
				if type(changes.freeAdmin) ~= "table" or not isDeveloper then
					changes.freeAdmin = nil
				else
					local rank = _K.Auth.getRank(player.UserId)
					for _, roleId in changes.freeAdmin do
						local role = type(roleId) == "string" and _K.Data.roles[roleId]
						if
							not role
							or role == _K.Data.roles.everyone
							or (player.UserId ~= _K.creatorId and rank <= role._rank)
						then
							changes.freeAdmin = nil
							break
						end
					end
				end
			end

			-- announcements and notifications are user text shown to everyone, so new ones are filtered and rate
			-- limited like ;announce
			local announcement = changes.announcement
			changes.announcement = nil
			local newAnnouncement = type(announcement) == "table"
				and type(announcement[1]) == "string"
				and #announcement[1] <= 1000
				and utf8.len(announcement[1]) ~= nil
			local newCount = if newAnnouncement then 1 else 0

			-- these settings are lists, existing entries are kept as is and only new ones need the rate limit
			local function itemKey(item)
				return `{item.From}\0{item.Duration}\0{item.Text}`
			end
			local lists = {}
			for _, key in { "announcements", "notifications" } do
				local items = changes[key]
				changes[key] = nil
				if type(items) ~= "table" then
					continue
				end
				local existing, existingCounts, entries = {}, {}, {}
				for _, item in _K.Data.savedSettings[key] or {} do
					local k = itemKey(item)
					existing[k] = item
					existingCounts[k] = (existingCounts[k] or 0) + 1
				end
				for _, item in items do
					if
						type(item) == "table"
						and type(item.Text) == "string"
						and #item.Text <= 1000
						and utf8.len(item.Text) ~= nil
					then
						local k = itemKey(item)
						if (existingCounts[k] or 0) > 0 then
							existingCounts[k] -= 1
							table.insert(entries, existing[k])
						else
							newCount += 1
							table.insert(entries, { new = item })
						end
					end
				end
				lists[key] = entries
			end

			local err, broadcastToken
			if newCount > 0 then
				-- a rejected burst doesn't start the cooldown shared with ;announce
				if _K.Data.SEPARATE_DATASTORE then
					err = "Announcements are disabled in private servers."
				elseif newCount > 1 then
					err = "Please wait before adding another message."
				else
					err, broadcastToken = _K.Chat.limitBroadcast(player.UserId, nil, true)
				end
				if err then
					_K.alert(player, err, true)
				end
			end

			if announcement == false then
				changes.announcement = false -- clearing it, like ;unannounce
			elseif not err and newAnnouncement then
				local okFilter, filteredList = _K.Chat.filterBatch(player.UserId, { announcement[1] })
				if okFilter then
					changes.announcement = {
						(filteredList :: { string })[1],
						player.UserId,
						0,
						_K.Service.Http:GenerateGUID(false), -- shows again when the same text is pinned again
					}
				else
					_K.Chat.refundCooldown(player.UserId, broadcastToken)
					err = "Message could not be filtered"
					_K.alert(player, err, true)
				end
			end

			for key, entries in lists do
				if err ~= nil then
					changes[key] = nil
					continue
				end
				local items = {}
				local filterFailed = false
				for _, entry in entries do
					if not entry.new then
						table.insert(items, entry)
					else
						local rawDuration = tonumber(entry.new.Duration)
						local okFilter, filteredList = _K.Chat.filterBatch(player.UserId, { entry.new.Text })
						if not okFilter then
							_K.Chat.refundCooldown(player.UserId, broadcastToken)
							err = "Message could not be filtered"
							_K.alert(player, err, true)
							filterFailed = true
							break
						end
						local filteredText = (filteredList :: { string })[1]
						table.insert(items, {
							From = player.UserId,
							Duration = if rawDuration and rawDuration == rawDuration
								then math.clamp(rawDuration, 0, 600)
								else nil,
							Text = _K.Chat.restoreRichText(_K.Util.String.escapeRichText(filteredText)),
						})
					end
				end
				if filterFailed then
					changes[key] = nil
					continue
				end
				local existingItems = _K.Data.savedSettings[key]
				local same = type(existingItems) == "table" and #existingItems == #items
				if existingItems == nil and #items == 0 then
					same = true
				elseif same then
					for i = 1, #items do
						local a, b = items[i], existingItems[i]
						if type(b) ~= "table" or a.From ~= b.From or a.Duration ~= b.Duration or a.Text ~= b.Text then
							same = false
							break
						end
					end
				end
				changes[key] = if same then nil else items
			end

			-- the prefix and split key are shown to everyone, users are limited to single valid symbols, and
			-- multi-admin / non-restricted servers share the 60s text cooldown
			do
				local current = _K.Data.savedSettings
				local existingPrefixes = current.prefix or {}
				-- nil when invalid, otherwise number of newly added characters
				local function countAddedCharacters(values, existing, isPrefix: boolean): number?
					local maxCount = if isPrefix then math.max(#existing, 8) else 1
					if type(values) ~= "table" or #values == 0 or #values > maxCount then
						return nil
					end
					local added = 0
					local seen = {}
					for _, value in values do
						if
							type(value) ~= "string"
							or utf8.len(value) ~= 1
							or seen[value]
							or (isPrefix and (table.find(reservedPrefixes, value) or string.find(value, "[%w%s]")))
							or (not isPrefix and string.find(value, "%w"))
						then
							return nil
						end
						seen[value] = true
						if not table.find(existing, value) then
							added += 1
						end
					end
					return added
				end
				if type(changes.prefix) == "table" then
					local deduped, seen = {}, {}
					for _, v in changes.prefix do
						if not seen[v] then
							seen[v] = true
							table.insert(deduped, v)
						end
					end
					changes.prefix = deduped
				end
				local invalid, totalAdded = false, 0
				for key, existing in { prefix = existingPrefixes, splitKey = { current.splitKey } } do
					local value = changes[key]
					if value == nil then
						continue
					end
					local added =
						countAddedCharacters(if key == "splitKey" then { value } else value, existing, key == "prefix")
					if added == nil or (not isDeveloper and added > 1) then
						changes[key], invalid = nil, true
					else
						totalAdded += added
					end
				end
				if invalid then
					_K.alert(player, "Prefixes and split keys are limited to a single symbol character.", true)
				elseif totalAdded > 0 and not _K.Chat.isOneWayInServer(player.UserId) then
					local cooldownError = _K.Chat.cooldown(player.UserId)
					if cooldownError then
						changes.prefix, changes.splitKey = nil, nil
						_K.alert(player, cooldownError, true)
					end
				end
			end

			local changeStrings = {}
			for key, value in changes do
				-- skipped keys aren't sent to other players either
				if
					(_K.Data.savedSettings[key] == nil and not handledSettings[key])
					or (studioThemeLock and (key == "changeThemeAuthority" or string.find(key, "theme", 1, true) == 1))
					or not isValidSetting(key, value)
				then
					changes[key] = nil
					continue
				end

				_K.Data.savedSettings[key] = value
				local isStaticStringSetting = key == "themeBackgroundImage"
					or key == "changeThemeAuthority"
					or key == "splitKey"
					or (
						key == "theme"
						and (
							value == "Default"
							or value == "Custom (DataStore)"
							or Client.UI.Theme.Themes:FindFirstChild(value) ~= nil
						)
					)
				local logValue = if type(value) == "string" and not isStaticStringSetting
					then _K.Util.String.filterForBroadcast(value, player.UserId)
					elseif key == "announcement" and type(value) == "table" then value[1] -- already filtered
					elseif key == "announcements" or key == "notifications" then `{#value} {key}`
					elseif (key == "freeAdmin" or key == "prefix") and type(value) == "table" then table.concat(
						value,
						", "
					)
					else value
				table.insert(changeStrings, `[{key}]: {logValue}`)

				local cacheValue, valueType = value, typeof(value)
				if valueType == "Color3" then
					cacheValue = { "color", value.R, value.G, value.B }
				elseif valueType == "EnumItem" then
					cacheValue = { "enum", tostring(value.EnumType), value.Name }
				elseif valueType == "UDim" then
					cacheValue = { "udim", value.Scale, value.Offset }
				elseif valueType == "Font" then
					cacheValue = value.Family
				end

				_K.Data.Sync.settings[key] = cacheValue
			end

			if next(changes) == nil then
				return -- nothing valid changed, skip the broadcast
			end

			for _, toPlayer in _K.Service.Players:GetPlayers() do
				if toPlayer ~= player then
					_K.Remote.Settings:Fire(toPlayer, changes)
				end
			end
			-- the editor applied its own changes, but sees the filtered pinned announcement like everyone else
			if changes.announcement ~= nil then
				_K.Data._skipNextAnnounceSync = nil
				_K.Remote.Settings:Fire(player, { announcement = changes.announcement })
			end

			_K.Data.settings = if _K.Data.savedSettings.useSavedSettings
				then _K.Data.savedSettings
				else _K.Data.defaultSettings
			for _, toPlayer in _K.Service.Players:GetPlayers() do
				updateServersSubscriber(toPlayer)
			end
			-- the prefixes and chatCommands are chat command aliases
			if _K.ChatCommands then
				_K.ChatCommands.schedule()
			end

			if #changeStrings > 0 then
				_K.log(`changed settings: {table.concat(changeStrings, " ")}`, "COMMAND", player.UserId)
			end
		end)

		-- handle ban events
		local _ = _K.Remote.Ban:Connect(function(player: Player, userId: number, reason: string?, duration: number?)
			userId = tonumber(userId) :: number
			local canBan = _K.Auth.hasCommand(player.UserId, "ban")
			if not (canBan and userId and userId > 0 and userId <= 2 ^ 53 and math.floor(userId) == userId) then
				return
			end
			if duration ~= nil then
				if type(duration) ~= "number" or duration ~= duration or math.abs(duration) == math.huge then
					return
				end
				duration = math.floor(duration)
			end

			local fromRank, fromRole = _K.Auth.getRank(player.UserId)
			local fauxArg = {
				_K = _K,
				definition = _K.Registry.commands.ban.args[1],
				command = {
					from = player.UserId,
					fromRank = fromRank,
					fromRole = fromRole or {},
					rank = canBan or 0,
				},
			}

			_K.Data.targetLimits[player.UserId] = 0
			if (reason == nil or type(reason) == "string") and _K.Auth.targetUserArgument(fauxArg, userId, userId) then
				if
					not _K.Auth.hasPermission(player.UserId, "banasync") or not _K.Auth.hasRestrictedRole(player.UserId)
				then
					duration = 0
				end
				local existingBan = _K.Data.bans[tostring(userId)]
				if existingBan and reason == existingBan[2] then
					reason = existingBan[2]
				elseif reason then
					reason = string.sub(reason, 1, 400) -- banasync limit
					-- ban reasons are user text other admins can see
					local crossServer = duration ~= nil and duration ~= 0
					reason = _K.Chat.limitReason(player.UserId, reason, crossServer)
				end
				local targetPlayer = _K.Service.Players:GetPlayerByUserId(userId)
				if targetPlayer then
					targetPlayer:Kick(reason or "No reason.")
				end
				if #_K.Auth.banUsers({ userId }, reason, duration, player.UserId) > 0 then
					local logText = `{_K.getCommandPrefix()}ban {userId} {duration}`
					_K.log(if reason then `{logText} {reason}` else logText, "COMMAND", player.UserId)
				else
					-- saved bans are kept unless the caller can use banasync
					_K.Remote.Notify:Fire(player, { Text = `Kept saved ban for <b>{userId}</b>.` })
				end
			end
		end)

		local _ = _K.Remote.Unban:Connect(function(player: Player, userId: number)
			userId = tonumber(userId) :: number
			local canUnban = _K.Auth.hasCommand(player.UserId, "unban")
			if not (canUnban and userId and userId > 0 and userId <= 2 ^ 53 and math.floor(userId) == userId) then
				return
			end
			local ban = _K.Data.bans[tostring(userId)]
			if not ban then
				return
			end
			local savedBan = ban[3] and (ban[3] < 0 or ban[3] > os.time())
			if
				savedBan
				and player.UserId ~= _K.Data.creatorId
				-- banasync includes admin, and only developers change saved bans, as in Auth.unbanUsers
				and (
					not _K.Auth.hasPermission(player.UserId, "banasync")
					or not _K.Auth.hasRestrictedRole(player.UserId)
				)
			then
				return
			end
			local fromRank, fromRole = _K.Auth.getRank(player.UserId)
			local fauxArg = {
				_K = _K,
				definition = _K.Registry.commands.unban.args[1],
				command = {
					from = player.UserId,
					fromRank = fromRank,
					fromRole = fromRole or {},
					rank = canUnban or 0,
				},
			}
			_K.Data.targetLimits[player.UserId] = 0
			if _K.Auth.targetUserArgument(fauxArg, userId, userId) then
				if #_K.Auth.unbanUsers({ userId }, player.UserId) > 0 then
					_K.log(`{_K.getCommandPrefix()}unban {userId}`, "COMMAND", player.UserId)
				end
			end
		end)

		local _ = _K.Remote.Idled:Connect(function(player: Player, idleTime: number)
			if type(idleTime) == "number" and idleTime >= 0 and idleTime < math.huge then
				player:SetAttribute("_KIdleTime", idleTime)
			end
		end)

		local function cloneInstanceUnsafe(instance, parent: Instance?)
			local clone = instance:Clone()
			clone.Parent = parent

			return clone
		end

		-- the admin system's own instances, changing them breaks it for everyone
		local function isProtectedInstance(instance: Instance, allowAncestors: boolean?): boolean
			local chatFolder = _K.ChatCommands and _K.ChatCommands.folder
			local textChatService = _K.Service.TextChatService or _K.Service.TextChat
			for _, root in { Package, Server, serverAddons, chatFolder, textChatService } do
				if
					root
					and (
						instance == root
						or instance:IsDescendantOf(root)
						or (not allowAncestors and root:IsDescendantOf(instance))
					)
				then
					return true
				end
			end
			return false
		end

		-- the player an instance belongs to, through the Player object or their character
		local function getInstanceOwner(instance: Instance): Player?
			if instance:IsA("Player") then
				return instance
			end
			local owner = instance:FindFirstAncestorWhichIsA("Player")
			if owner then
				return owner
			end
			for _, player in _K.Service.Players:GetPlayers() do
				local character = player.Character
				if character and (instance == character or instance:IsDescendantOf(character)) then
					return player
				end
			end
			return nil
		end

		local explorerRate: { [number]: { count: number, resetAt: number } } = {}

		local _ = _K.Remote.Explorer:Connect(function(player: Player, action: string, data: any, selected: Instance?)
			local explorerRank = _K.Auth.hasCommand(player.UserId, "explorer")
			if not explorerRank or type(data) ~= "table" then
				return
			end

			local now = os.clock()
			local rate = explorerRate[player.UserId]
			if not rate or now >= rate.resetAt then
				rate = { count = 0, resetAt = now + 1 }
				explorerRate[player.UserId] = rate
			end
			if rate.count >= 15 then
				return
			end
			rate.count += 1

			local fromRank, fromRole = _K.Auth.getRank(player.UserId)
			local fauxArg = {
				_K = _K,
				definition = { type = "player", lowerRank = true, ignoreSelf = false },
				command = {
					from = player.UserId,
					fromRank = fromRank,
					fromRole = fromRole or {},
					rank = explorerRank or 0,
				},
			}
			_K.Data.targetLimits[player.UserId] = 0
			local checkedOwners: { [Player]: boolean } = {}

			-- instances of other players (their character, PlayerGui, Backpack...) follow the same rank rules as
			-- targeting the player, so a lower rank can't run scripts on or remove the parts of a higher rank
			local function canModify(instance: Instance, allowAncestors: boolean?): boolean
				if isProtectedInstance(instance, allowAncestors) then
					return false
				end
				local owner = getInstanceOwner(instance)
				if owner and owner ~= player then
					if checkedOwners[owner] == nil then
						checkedOwners[owner] = _K.Auth.targetUserArgument(fauxArg, owner.UserId, owner.UserId) ~= nil
					end
					return checkedOwners[owner]
				end
				if not allowAncestors then
					if instance == _K.Service.Players or _K.Service.Players:IsDescendantOf(instance) then
						return false
					end
					for _, other in _K.Service.Players:GetPlayers() do
						if other ~= player and other.Character and instance:IsAncestorOf(other.Character) then
							if checkedOwners[other] == nil then
								checkedOwners[other] = _K.Auth.targetUserArgument(fauxArg, other.UserId, other.UserId)
									~= nil
							end
							if not checkedOwners[other] then
								return false
							end
						end
					end
				end
				return true
			end

			if action == "PASTE" then
				if typeof(selected) ~= "Instance" or not canModify(selected, true) then
					return
				end
				local count = 0
				for _, copy in data do
					count += 1
					if count > 64 then
						break
					end
					if
						typeof(copy) ~= "Instance"
						or copy:IsA("Player")
						or copy == selected
						or copy:IsAncestorOf(selected)
						or not canModify(copy)
					then
						continue
					end
					local wasArchivable = copy.Archivable
					copy.Archivable = true
					local _ = pcall(cloneInstanceUnsafe, copy, selected)
					if not wasArchivable then
						copy.Archivable = false
					end
				end
			elseif action == "PARENT" then
				if typeof(selected) ~= "Instance" or not canModify(selected, true) then
					return
				end
				local count = 0
				for _, inst in data do
					count += 1
					if count > 64 then
						break
					end
					if
						typeof(inst) ~= "Instance"
						or inst:IsA("Player")
						or inst == selected
						or inst:IsAncestorOf(selected)
						or inst.Parent == selected
						or not canModify(inst)
					then
						continue
					end
					local _ = pcall(function()
						inst.Parent = selected
					end)
				end
			elseif action == "DELETE" then
				local count = 0
				for _, instance in data do
					count += 1
					if count > 64 then
						break
					end
					if typeof(instance) ~= "Instance" or instance:IsA("Player") or not canModify(instance) then
						continue
					end

					local _ = pcall(game.Destroy, instance)
				end
			end
		end)

		-- Server/init owns detaching server-only AlphaWings assets pre-replication (before Package moves to ReplicatedStorage)
		local alphaWingsModule = Package.Shared.VIP.UGC:FindFirstChild("AlphaWings")
		if alphaWingsModule then
			local bones = alphaWingsModule:FindFirstChild("Bones")
			if bones then
				bones.Parent = Server
			end
			local wingAnimation = alphaWingsModule:FindFirstChild("WingAnimation")
			if wingAnimation then
				wingAnimation.Parent = Server
			end
		end
		Package.Name = "Kohl's Admin Source"
		Package.Parent = _K.Service.ReplicatedStorage
		Client.Enabled = true

		-- chat commands are TextChatCommands, Player.Chatted never fires with platform-integrated chat
		_K.ChatCommands = ChatCommands.start(_K)

		local _ = _K.Hook.postSyncMain:Connect(function()
			for _, player in _K.Service.Players:GetPlayers() do
				updateServersSubscriber(player)
			end
		end)

		local _ = _K.Hook.roleAdded:Connect(function(userId: number, _roleId: string)
			local player = _K.Service.Players:GetPlayerByUserId(userId)
			if player then
				updateServersSubscriber(player)
				if player:GetAttribute("_K_READY") then
					if _K.Auth.hasCommand(userId, "ban") then
						_K.Remote.Bans:Fire(player, _K.Data.bans)
					end
					if _K.Auth.hasCommand(userId, "members") then
						_K.Remote.Members:Fire(player, _K.Data.members)
					end
					if _K.Auth.hasCommand(userId, "place") or _K.Auth.hasCommand(userId, "unreserve") then
						_K.Data.ensureServersLoaded(true)
						_K.Remote.ReservedServers:Fire(player, _K.Data.reservedServers)
					end
					if _K.Auth.hasPermission(userId, "serverlogs") and not LogsSubscribers[player] then
						LogsSubscribers[player] = true
						_K.Data.ensureLogsLoaded()
						local logs = getSerializedLogs()
						if logs then
							_K.Remote.Logs:Fire(player, logs)
						end
					end
				end
			end
		end)

		local _ = _K.Hook.roleRemoved:Connect(function(userId: number, _roleId: string)
			local player = _K.Service.Players:GetPlayerByUserId(userId)
			if player then
				updateServersSubscriber(player)
				if not _K.Auth.hasPermission(userId, "serverlogs") then
					LogsSubscribers[player] = nil
				end
			end
		end)

		local initialJoin = {}
		local playerCleanup = {}

		_K.Util.SafePlayerAdded(function(player: Player)
			local initialJoinTime = initialJoin[player.UserId]
			if not initialJoinTime then
				initialJoinTime = workspace:GetServerTimeNow()
				initialJoin[player.UserId] = initialJoinTime
			end
			player:SetAttribute("_KInitialJoin", initialJoinTime)

			if _K.Service.Run:IsStudio() then
				_K.Auth.userRoleAdd(player.UserId, "creator")
			end

			if (_K.Data.settings.welcomeBadgeId or 0) > 0 then
				task.spawn(awardBadge, player.UserId, _K.Data.settings.welcomeBadgeId)
			end

			task.spawn(_K.log, "joined the server.", "JOIN", player.UserId)

			local cleanup = {}
			playerCleanup[player.UserId] = cleanup
			table.insert(cleanup, player.CharacterAdded:Connect(characterAdded))
			table.insert(cleanup, player.CharacterRemoving:Connect(characterRemoving))

			updateServersSubscriber(player)

			if player.Character then
				task.spawn(characterAdded, player.Character)
			end

			local warning = os.clock() + 10
			while not _K.Data.roles do
				task.wait()
				if os.clock() > warning then
					warn("Unexpected yield while waiting for _K.Data.roles")
					warning = math.huge
				end
			end

			if _K.Auth.banHandler(player) then
				return
			end

			-- group admin and gamepass roles
			_K.Auth.userAsyncRoles(player.UserId, true)
			player:SetAttribute("_KRolesLoaded", true)

			if _K._serverLock and not _K.Auth.hasRestrictedRole(player.UserId) then
				player:Kick(`Server has been locked by {_K._serverLock}`)
				return
			end
		end)

		local _ = _K.Service.Players.PlayerRemoving:Connect(function(player)
			if ServersSubscribers[player] then
				ServersSubscribers[player] = nil
				Servers.syncSubscription()
			end
			LogsSubscribers[player] = nil

			local userId = player.UserId

			local character = player.Character
			if character and characterCleanup[character] then
				_K.Flux.dispose(characterCleanup[character])
				characterCleanup[character] = nil
			end

			task.spawn(_K.log, "left the server.", "LEAVE", userId)

			_K.Flux.dispose(playerCleanup[userId])
			playerCleanup[userId] = nil
			explorerRate[userId] = nil
			_K.Data.targetLimits[userId] = nil
			_K.Process.resetLimit(userId)
			if _K.Data.playerPrefix[userId] then
				_K.Data.playerPrefix[userId] = nil
				if _K.ChatCommands then
					_K.ChatCommands:resync()
				end
			end
		end)

		Servers.start()

		task.spawn(_K.log, `Initialized in {math.round((os.clock() - initStart) * 1000)} ms`, "DEBUG")
		_K.ready = true
		_K.Hook.init:Fire()

		return _K
	end
end
