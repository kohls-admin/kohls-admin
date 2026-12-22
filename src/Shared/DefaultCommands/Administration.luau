-- dangerous admin commands reserved for admin role or above

return {
	{
		name = "announce",
		description = "Shows a message to everyone in the game, saves and shows to new users until it has been cleared.",
		args = {
			{
				type = "rawString",
				name = "Message",
				description = "The message to send.",
			},
		},
		envClient = function(_K)
			_K.Chat.onMessage("announce", function(text: string, from: number, data: any)
				-- the pinned announcement ({ text, from, duration, id }) also arrives through settings, it shows once
				if type(data) == "table" and not _K.Chat.pinAnnouncement(data) then
					return
				end
				_K.Announce({
					From = from,
					Text = text,
					Duration = (if type(data) == "table" then data[3] else data) or 0,
				})
			end)
		end,
		env = function(_K)
			_K.Data.subscribeTopic("announce", function(message)
				local data = message.Data
				if type(data) ~= "table" then
					_K.Data.savedSettings.announcement = false
					-- clients forget the shown announcement, so the next one shows even when it is the same
					for _, player in _K.Service.Players:GetPlayers() do
						if player:GetAttribute("_K_READY") then
							_K.Remote.Settings:Fire(player, { announcement = false })
						end
					end
					return
				end

				local msg, from = table.unpack(data, 1, 2)
				_K.Data.savedSettings.announcement = data
				_K.Chat.send(
					{ global = true, from = from, fromPlayer = from and _K.Service.Players:GetPlayerByUserId(from) },
					"announce",
					msg,
					nil,
					data
				)
			end)
		end,

		run = function(context, message)
			if context._K.Data.SEPARATE_DATASTORE or context.global then
				return `Announcements are disabled in private servers.`
			end

			-- announcements are user text shown across servers, so reserve cooldown before filtering when multi-user
			local okFilter, filteredList = context._K.Chat.filterBroadcast(context.from, { message }, true)
			if not okFilter then
				return filteredList
			end
			message = (filteredList :: { string })[1]
			if context.args[1] then
				context.args[1].parsedArgs = { message }
				context.args[1].filtered = true
				context.args[1].redactLog = false
			end

			-- the id tells a repeated announcement apart from the same one arriving again in a settings sync
			local announcement = { message, context.from, 0, context._K.Service.Http:GenerateGUID(false) }
			context._K.Data.savedSettings.announcement = announcement
			context._K.Data.Sync.settings.announcement = announcement
			context._K.Data._skipNextAnnounceSync = announcement
			task.spawn(context._K.Data.publishTopic, "announce", announcement)
			return
		end,
	},
	{
		name = "unannounce",
		aliases = { "clearannounce" },
		description = "Removes the pinned announcement.",
		args = {},

		run = function(context)
			if context._K.Data.SEPARATE_DATASTORE or context.global then
				return `Announcements are disabled in private servers.`
			end

			context._K.Data.savedSettings.announcement = false
			context._K.Data.Sync.settings.announcement = context._K.Data.REMOVE
			context._K.Data._skipNextAnnounceSync = context._K.Data.REMOVE
			context._K.Data.publishTopic("announce", nil)
			return
		end,
	},
	{
		name = "role",
		aliases = { "rank" },
		description = "Assigns a role(s) to one or more user(s).",
		args = {
			{
				type = "userIds",
				name = "Users(s)",
				description = "The user(s) to assign roles.",
			},
			{
				type = "roles",
				name = "Roles(s)",
				description = "The roles(s) to assign.",
			},
			{
				type = "boolean",
				name = "Temporary",
				description = "Assigns the role(s) only for the current server.",
				optional = true,
				permissions = { saveRoles = true },
			},
		},

		run = function(context, userIds, roles, temporary)
			local isDeveloper = context._K.Auth.hasRestrictedRole(context.from)
			local persist = if temporary
					or not isDeveloper
					or not context._K.Auth.hasPermission(context.from, "saveRoles")
				then false
				else true

			for _, userId in userIds do
				local rolesAdded = {}
				for _, role in roles do
					if context._K.Auth.userRoleAdd(userId, role, persist, not isDeveloper) then
						local roleData = context._K.Data.roles[role]
						table.insert(rolesAdded, `<b><font color="{roleData.color}">{roleData.name}</font></b>`)
					end
				end

				local player = context._K.Service.Players:GetPlayerByUserId(userId)
				if player and #rolesAdded > 0 then
					local prefix = context._K.getCommandPrefix(player.UserId)
					context._K.Remote.Notify:Fire(player, {
						Text = `Gave you the {table.concat(rolesAdded, ", ")} role{if #rolesAdded > 1 then "s" else ""}!\nSay <b>{prefix}cmds</b> or <b>{prefix}info</b> for details.`,
						From = context.from,
					})
				end
			end

			task.spawn(function()
				local roleString = {}
				for _, role in roles do
					local roleData = context._K.Data.roles[role]
					table.insert(roleString, `<b><font color="{roleData.color}">{roleData.name}</font></b>`)
				end

				local names = {}
				for _, userId in userIds do
					table.insert(
						names,
						context._K.Util.String.escapeRichText(context._K.Util.getUserInfo(userId).DisplayName)
					)
				end

				context._K.Remote.Notify:Fire(context.fromPlayer, {
					From = "_K",
					Text = `<b>Gave Roles:</b> {table.concat(roleString, ", ")}\n<b>To:</b> <i>{table.concat(
						names,
						", "
					)}</i>`,
				})
			end)
		end,
	},
	{
		name = "temprole",
		aliases = { "temprank" },
		description = "Assigns a temporary role(s) to one or more user(s).",
		args = {
			{
				type = "userIds",
				name = "Users(s)",
				description = "The user(s) to assign roles.",
			},
			{
				type = "roles",
				name = "Roles(s)",
				description = "The roles(s) to assign.",
			},
		},

		run = function(context, userIds, roles)
			local unrestricted = not context._K.Auth.hasRestrictedRole(context.from)
			for _, userId in userIds do
				local rolesAdded = {}
				for _, role in roles do
					if context._K.Auth.userRoleAdd(userId, role, false, unrestricted) then
						local roleData = context._K.Data.roles[role]
						table.insert(rolesAdded, `<b><font color="{roleData.color}">{roleData.name}</font></b>`)
					end
				end

				local player = context._K.Service.Players:GetPlayerByUserId(userId)
				if player and #rolesAdded > 0 then
					local prefix = context._K.getCommandPrefix(player.UserId)
					context._K.Remote.Notify:Fire(player, {
						Text = `Gave you the {table.concat(rolesAdded, ", ")} role{if #rolesAdded > 1 then "s" else ""}!\nSay <b>{prefix}cmds</b> or <b>{prefix}info</b> for details.`,
						From = context.from,
					})
				end
			end

			task.spawn(function()
				local roleString = {}
				for _, role in roles do
					local roleData = context._K.Data.roles[role]
					table.insert(roleString, `<b><font color="{roleData.color}">{roleData.name}</font></b>`)
				end

				local names = {}
				for _, userId in userIds do
					table.insert(
						names,
						context._K.Util.String.escapeRichText(context._K.Util.getUserInfo(userId).DisplayName)
					)
				end

				context._K.Remote.Notify:Fire(context.fromPlayer, {
					From = "_K",
					Text = `<b>Gave Roles:</b> {table.concat(roleString, ", ")}\n<b>To:</b> <i>{table.concat(
						names,
						", "
					)}</i>`,
				})
			end)
		end,
	},
	{
		name = "unrole",
		aliases = { "removerole", "unrank", "removerank" },
		description = "Removes one or more role(s) from one or more member(s).",
		args = {
			{
				type = "members",
				name = "Member(s)",
				description = "The member(s) to remove roles from.",
				lowerRank = true,
			},
			{
				type = "roles",
				name = "Roles(s)",
				description = "The roles(s) to remove.",
			},
		},

		run = function(context, members, roles)
			local escapeRichText = context._K.Util.String.escapeRichText
			local membersUnroled = {}
			for _, userId in members do
				local member = context._K.Data.members[tostring(userId)]
				for _, role in roles do
					if context._K.Auth.userRoleRemove(userId, role) then
						table.insert(membersUnroled, escapeRichText(tostring(member and member.name or userId)))
					end
				end
			end

			if #membersUnroled == 0 then
				return
			end

			local roleString = {}
			for _, role in roles do
				local roleData = context._K.Data.roles[role]
				table.insert(roleString, `<b><font color="{roleData.color}">{roleData.name}</font></b>`)
			end
			context._K.Remote.Notify:Fire(context.fromPlayer, {
				Text = `<b>Removed Roles:</b> {table.concat(roleString, ", ")}\n<b>From:</b> <i>{table.concat(
					membersUnroled,
					", "
				)}</i>`,
			})
		end,
	},
	{
		name = "removemember",
		aliases = { "removepermissions", "removeroles" },
		description = "Removes all roles and permissions from one or more member(s).",
		args = {
			{
				type = "members",
				name = "Members(s)",
				description = "The member(s) to remove all roles and permissions from.",
				lowerRank = true,
				ignoreSelf = true,
			},
		},

		run = function(context, members)
			local escapeRichText = context._K.Util.String.escapeRichText
			local membersUnroled = {}
			for _, userId in members do
				local key = tostring(userId)
				local userIdNumber = tonumber(userId) :: number
				local member = context._K.Data.members[key]
				if member then
					local removedRoles = {}
					local remainingRoles = {}
					for _, roleId in member.roles or {} do
						if userIdNumber and context._K.Auth.hasAsyncRole(userIdNumber, roleId) then
							table.insert(remainingRoles, roleId)
						else
							table.insert(removedRoles, roleId)
						end
					end
					if #remainingRoles > 0 then
						member.roles = remainingRoles
						member.persist = {}
					else
						context._K.Data.members[key] = nil
					end
					context._K.Data.Sync.members[key] = context._K.Data.REMOVE
					if userIdNumber then
						context._K.Auth.networkMember(userIdNumber)
						for _, roleId in removedRoles do
							context._K.Hook.roleRemoved:Fire(userIdNumber, roleId)
						end
					end
					table.insert(membersUnroled, escapeRichText(tostring(member.name or key)))
				end
			end

			if #membersUnroled == 0 then
				return
			end

			context._K.Remote.Notify:Fire(context.fromPlayer, {
				Text = `<b>Removed member{#membersUnroled > 1 and "s" or ""}:</b> <i>{table.concat(
					membersUnroled,
					", "
				)}</i>`,
			})
		end,
	},
	{
		name = "gear",
		description = "Gives one or more player(s) a gear.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to give the gear.",
			},
			{
				type = "integer",
				name = "AssetId",
				description = "The assetId of the gear.",
			},
		},

		run = function(context, players, assetId)
			local model = context._K.Service.Insert:LoadAsset(assetId)
			for _, child in model:GetChildren() do
				if child:IsA("BackpackItem") then
					for _, player in players do
						child:Clone().Parent = player:FindFirstChild("Backpack") or player.Character
					end
				end
			end
			model:Destroy()
		end,
	},
	{
		name = "insert",
		aliases = { "ins" },
		description = "Inserts a model at the player's position. The model must be in the game creator's inventory.",
		args = {
			{
				type = "integer",
				name = "AssetId",
				description = "The assetId of the model. It must be in the game creator's inventory.",
			},
		},

		env = function(_K)
			return {
				blocked = { 59524079, 59524162, 59524102, 59524044, 59524124, 59524006 },
			}
		end,
		run = function(context, assetId)
			if table.find(context.env.blocked, assetId) then
				return "Model has been blocked."
			end
			local ok, result = pcall(function()
				return context._K.Service.Insert:LoadAsset(assetId)
			end)
			if not ok then
				if string.find(result, "authorized") then
					return `{result} It must be added to the Game Creator's inventory!`
				else
					return result
				end
			end
			local packageRef = result:FindFirstChild("packageRef", true)
			if packageRef and packageRef:FindFirstChildOfClass("ObjectValue") then
				result:Destroy()
				return "Model has been blocked."
			end
			result.Parent = workspace
			if context.fromPlayer and context.fromPlayer.Character then
				result:MoveTo(context.fromPlayer.Character:GetPivot().Position)
			end
			result:MakeJoints()
			table.insert(context._K.cleanupCommands, result)
			return
		end,
	},
	{
		name = "place",
		aliases = { "pl" },
		description = "Teleports one or more player(s) to a place.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to teleport to a place.",
				shouldRequest = true,
			},
			{
				type = "integer @ reservedServer",
				name = "PlaceId",
				description = "The identifier of the place or reserved server.",
			},
		},
		run = function(context, players, id)
			if type(id) == "number" then
				context._K.Util.SafeTeleport(id, players)
			else -- reservedServer
				local options = Instance.new("TeleportOptions")
				options.ReservedServerAccessCode = id[2]
				context._K.Util.SafeTeleport(id[3], players, options)
			end
			for _, player in players do
				context._K.Remote.Notify:Fire(player, {
					From = "_K",
					Text = "Teleport initiated...",
				})
			end
		end,
	},
	{
		name = "serverlock",
		aliases = { "slock" },
		description = "Locks the server preventing new players from joining.",
		args = {},
		run = function(context)
			if not context._K._serverLock then
				context._K._serverLock = if context.fromPlayer
					then context.fromPlayer.Name
					else tostring(context.from or true)
				context._K.Remote.Notify:FireAll({
					Text = "The server has been <b>locked</b>.",
					From = context.from,
				})
			end
		end,
	},
	{
		name = "unserverlock",
		aliases = { "unslock" },
		description = "Unlocks the server allowing new players to join again.",
		args = {},
		run = function(context)
			context._K._serverLock = nil
			context._K.Remote.Notify:FireAll({
				Text = "The server has been <b>unlocked</b>.",
				From = context.from,
			})
		end,
	},
}
