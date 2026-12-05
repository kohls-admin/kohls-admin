-- dangerous moderation commands, but not the most dangerous of commands

local function setDisplayDistanceType(players: { Player }, displayType: Enum.HumanoidDisplayDistanceType)
	for _, player in players do
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.DisplayDistanceType = displayType
		end
	end
end

local function setVehicleSeatProperty(players: { Player }, prop: "MaxSpeed" | "Torque", value: number)
	for _, player in players do
		local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
		local seat = humanoid and humanoid.SeatPart
		if seat and seat:IsA("VehicleSeat") then
			if prop == "MaxSpeed" then
				seat.MaxSpeed = value
			else
				seat.Torque = value
			end
		end
	end
end

local function removeLimbs(players: { Player }, pattern: string)
	for _, player in players do
		if not player.Character then
			continue
		end
		for _, instance in player.Character:GetChildren() do
			if string.find(instance.Name, pattern) then
				instance:Destroy()
			end
		end
	end
end

return {
	{
		name = "bans",
		aliases = {},
		description = "Shows the bans in a separate window.",
		args = {},
		envClient = function(_K)
			return _K.Registry.dashboardWindowEnv("Bans")(_K)
		end,

		runClient = function(context)
			context._K.UI.edit(context.env.window)({
				Visible = true,
				context._K.client.dashboard.Bans,
			})
			context._K.client.dashboard.Bans._instance.Visible = true
		end,
	},
	{
		name = "members",
		aliases = { "admins", "roles" },
		description = "Shows the roled members in a separate window.",
		args = {},
		envClient = function(_K)
			return _K.Registry.dashboardWindowEnv("Members")(_K)
		end,

		runClient = function(context)
			context._K.UI.edit(context.env.window)({
				Visible = true,
				context._K.client.dashboard.Members,
			})
			context._K.client.dashboard.Members._instance.Visible = true
		end,
	},
	{
		name = "servers",
		description = "Shows the live game servers in a separate window.",
		args = {},
		envClient = function(_K)
			return _K.Registry.dashboardWindowEnv("Servers")(_K)
		end,

		runClient = function(context)
			context._K.UI.edit(context.env.window)({
				Visible = true,
				context._K.client.dashboard.Servers,
			})
			context._K.client.dashboard.Servers._instance.Visible = true
		end,
	},

	{
		name = "ban",
		description = "Bans one or more user(s) by UserId.",
		args = {
			{
				type = "userIds",
				name = "User(s)",
				description = "The Player(s) or UserId(s) to ban.",
				lowerRank = true,
				ignoreSelf = true,
			},
			{
				type = "timeSimple",
				name = "Duration",
				description = "The duration for the ban.",
				optional = true,
			},
			{
				type = "rawString",
				name = "Reason",
				description = "The reason for the ban.",
				optional = true,
			},
		},

		run = function(context, userIds, duration: number?, reason: string?)
			if
				not context._K.Auth.hasRestrictedRole(context.from)
				or not context._K.Auth.hasPermission(context.from, "banasync")
			then
				duration = 0
			end

			local hadReason = type(reason) == "string" and reason ~= ""
			if hadReason then
				reason = string.sub(reason :: string, 1, 400) -- banasync limit
				-- ban reasons are user text other admins can see
				if not context.global then
					local crossServer = duration ~= nil and duration ~= 0
					reason = context._K.Chat.limitReason(context.from, reason, crossServer)
				end
				if reason and context.args[3] then
					context.args[3].parsedArgs = { reason }
					if not context.global then
						context.args[3].filtered = true
					end
					context.args[3].redactLog = false
				elseif context.args[3] then
					context.args[3].parsedArgs = { "…" }
					context.args[3].filtered = true
					context.args[3].redactLog = false
				end
			elseif reason == "" then
				reason = nil
			end

			local term = if not duration or duration == 0
				then "Server"
				elseif duration == -1 then "Permanently"
				else context._K.Util.Time.readable(duration)

			local players = context._K.Service.Players:GetPlayers()
			local names, getNames = {}, {}
			for _, userId in userIds do
				local skip
				for _, player in players do
					if player.UserId == tonumber(userId) then
						player:Kick(reason or "No reason.")
						names[userId] = player.Name
						skip = true
						break
					end
				end
				if skip then
					continue
				end
				table.insert(getNames, userId)
			end

			local banned = context._K.Auth.banUsers(userIds, reason, duration, context.from)

			local tasks = context._K.Util.Tasks.new()
			for _, userId in getNames do
				tasks:add(function()
					names[userId] = context._K.Util.getUserInfo(userId).Username
				end)
			end
			tasks:wait()

			-- saved bans are kept unless the caller can use banasync
			local escapeRichText = context._K.Util.String.escapeRichText
			local bannedNames, keptNames = {}, {}
			for _, userId in userIds do
				table.insert(
					if table.find(banned, userId) then bannedNames else keptNames,
					escapeRichText(tostring(names[userId] or userId))
				)
			end

			local lines = {}
			if #bannedNames > 0 then
				local safeReason = escapeRichText(reason or "no reason")
				table.insert(
					lines,
					`Banned <b>{table.concat(bannedNames, ", ")}</b> for <b>{safeReason}</b>.\nDuration: <b>{term}</b>`
				)
			end
			if #keptNames > 0 then
				table.insert(lines, `Kept saved ban for <b>{table.concat(keptNames, ", ")}</b>.`)
			end
			context._K.Remote.Notify:Fire(context.fromPlayer, { Text = table.concat(lines, "\n") })

			return
		end,
	},
	{
		name = "unban",
		description = "Unbans one or more player(s).",
		args = {
			{
				type = "bans",
				name = "Player(s)",
				description = "The player(s) to unban.",
				lowerRank = true,
				-- lifting a ban can't harm the target, so offline ranks aren't looked up (also used by Remote.Unban)
				skipOfflineRank = true,
			},
		},

		run = function(context, bans)
			local escapeRichText = context._K.Util.String.escapeRichText
			local unbannedNames = {}
			for i, userId in bans do
				local ban = context._K.Data.bans[userId]
				if ban then
					table.insert(unbannedNames, escapeRichText(tostring(ban[1] or userId)))
				end
			end
			context._K.Auth.unbanUsers(bans, context.from)
			context._K.Remote.Notify:Fire(
				context.fromPlayer,
				{ Text = `<b>Unbanned:</b> <i>{table.concat(unbannedNames, ", ")}</i>` }
			)
		end,
	},
	{
		name = "kick",
		description = "Kicks one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to kick.",
				ignoreSelf = true,
				lowerRank = true,
			},
			{
				type = "rawString",
				name = "Reason",
				description = "The reason for the kick.",
				optional = true,
			},
		},
		run = function(context, players, reason: string?)
			local hadReason = type(reason) == "string" and reason ~= ""
			-- kick reasons are user text the kicked players see
			if not context.global then
				reason = context._K.Chat.limitReason(context.from, reason, false)
			end
			if reason and context.args[2] then
				context.args[2].parsedArgs = { reason }
				if not context.global then
					context.args[2].filtered = true
				end
				context.args[2].redactLog = false
			elseif hadReason and context.args[2] then
				context.args[2].parsedArgs = { "…" }
				context.args[2].filtered = true
				context.args[2].redactLog = false
			end
			for _, player in players do
				player:Kick(reason)
			end
			local escapeRichText = context._K.Util.String.escapeRichText
			local names = context._K.Util.Suggest.getNames(players)
			for i, name in names do
				names[i] = escapeRichText(tostring(name))
			end
			context._K.Remote.Notify:Fire(
				context.fromPlayer,
				{ Text = `<b>Kicked:</b> <i>{table.concat(names, ", ")}</i>` }
			)
		end,
	},
	{
		name = "crash",
		description = "Crashes one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to crash.",
				ignoreSelf = true,
				lowerRank = true,
			},
		},
		envClient = function(_K)
			local _ = _K.Remote.Crash:Connect(function()
				repeat
				until nil
			end)
		end,
		env = function(_K)
			return { remote = _K.Remote.Crash }
		end,
		run = function(context, players, reason: string?)
			for _, player in players do
				context.env.remote:Fire(player)
			end
		end,
	},
	{
		name = "mute",
		aliases = { "silence", "shush", "shh" },
		description = "Mutes one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to mute.",
				lowerRank = true,
			},
		},
		envClient = function(_K)
			local _ = _K.Remote.Mute:Connect(function(muted)
				local muteText = if muted then "muted" else "unmuted"
				if _K.Service.TextChat.ChatVersion == Enum.ChatVersion.LegacyChatService then
					_K.Service.StarterGui:SetCore("ChatBarDisabled", muted)
					_K.Service.StarterGui:SetCore("ChatMakeSystemMessage", {
						Text = `You have been {muteText}!`,
						Color = if muted then Color3.new(1, 0, 0) else Color3.new(0, 1, 0),
					})
				else
					local chatbar = _K.Service.TextChat:FindFirstChildOfClass("ChatInputBarConfiguration")
					if chatbar then
						chatbar.Enabled = not muted
					end
					local channels = _K.Service.TextChat:FindFirstChild("TextChannels")
					if not channels then
						return
					end
					local system = channels:FindFirstChild("RBXSystem")
					if not system then
						return
					end
					system:DisplaySystemMessage(
						`<font color="#{_K.UI.Theme[if muted then "Invalid" else "Valid"]:peek():ToHex()}"><b>You have been {muteText}!</b></font>`
					)
				end
			end)
		end,
		env = function(_K)
			local muted = {}
			local _ = _K.Service.TextChat.DescendantAdded:Connect(function(descendant)
				if descendant:IsA("TextSource") then
					if muted[descendant.UserId] and descendant.CanSend then
						descendant:SetAttribute("_KCouldSend", true)
						descendant.CanSend = false
					end
				end
			end)

			_K.Data.muted = muted
			return { muted = muted, remote = _K.Remote.Mute }
		end,
		run = function(context, players)
			for _, player in players do
				context.env.remote:Fire(player, true)
				context.env.muted[player.UserId] = true

				for _, descendant in context._K.Service.TextChat:GetDescendants() do
					if descendant:IsA("TextSource") and descendant.UserId == player.UserId and descendant.CanSend then
						descendant:SetAttribute("_KCouldSend", true)
						descendant.CanSend = false
					end
				end
			end
			local names = context._K.Util.Suggest.getNames(players)
			context._K.Remote.Notify:Fire(
				context.fromPlayer,
				{ Text = `<b>Muted:</b> <i>{table.concat(names, ", ")}</i>` }
			)
		end,
	},
	{
		name = "unmute",
		aliases = { "unsilence", "unshush", "unshh" },
		description = "Unmutes one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to unmute.",
				lowerRank = true,
			},
		},

		run = function(context, players)
			for _, player in players do
				local con = context._K.Data.muted[player.UserId]
				if typeof(con) == "RBXScriptConnection" then
					con:Disconnect()
				end
				context._K.Data.muted[player.UserId] = nil

				for _, descendant in context._K.Service.TextChat:GetDescendants() do
					if
						descendant:IsA("TextSource")
						and descendant.UserId == player.UserId
						and descendant:GetAttribute("_KCouldSend")
					then
						descendant:SetAttribute("_KCouldSend", nil)
						descendant.CanSend = true
					end
				end

				context._K.Remote.Mute:Fire(player)
			end
			local names = context._K.Util.Suggest.getNames(players)
			context._K.Remote.Notify:Fire(
				context.fromPlayer,
				{ Text = `<b>Unmuted:</b> <i>{table.concat(names, ", ")}</i>` }
			)
		end,
	},
	{
		name = "punish",
		aliases = {},
		description = "Punishes one or more player(s) to the void.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to punish.",
				shouldRequest = true,
			},
		},
		env = function(_K)
			local punished = {}
			local _ = _K.Service.Players.PlayerRemoving:Connect(function(player)
				local character = punished[player]
				if character then
					character:Destroy()
					punished[player] = nil
				end
			end)
			return { punished = punished }
		end,

		run = function(context, players)
			for _, player in players do
				if player.Character then
					local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
					if humanoid then
						humanoid:UnequipTools()
					end
					local oldChar = context.env.punished[player]
					if oldChar then
						oldChar:Destroy()
					end
					context.env.punished[player] = player.Character
					player.Character.Parent = nil
					player.Character = nil
				end
			end
		end,
	},
	{
		name = "unpunish",
		aliases = {},
		description = "Unpunishes one or more player(s) from the void.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to forgive.",
			},
		},
		envClient = function(_K)
			local function reactivate(script)
				script.Enabled = true
			end
			local _ = _K.Remote.RefreshLocalScripts:Connect(function(model: Model)
				for _, descendant in model:GetDescendants() do
					if descendant:IsA("LocalScript") and descendant.Enabled then
						descendant.Enabled = false
						task.defer(reactivate, descendant)
					end
				end
			end)
		end,
		env = function(_K)
			return {
				remote = _K.Remote.RefreshLocalScripts,
				reparent = function(character)
					character.Parent = workspace
				end,
			}
		end,

		run = function(context, players)
			local punished = context._K.Registry.commands.punish.env.punished
			for _, player in players do
				local character = punished[player]
				if character then
					punished[player] = nil
					if player.Character then
						character:Destroy()
						continue
					end
					local ok = pcall(context.env.reparent, character)
					if ok then
						player.Character = character
						context.env.remote:Fire(player, character)
					else -- fix for PlayerCharacterDestroyBehaviour
						local old = character:GetPivot()
						player:LoadCharacterAsync()
						player.Character:PivotTo(old)
						context._K.Remote.Refresh:Fire(player)
						character:Destroy()
						continue
					end
				end
			end
		end,
	},
	{
		name = "name",
		aliases = { "nickname", "displayname", "unname" },
		description = "Changes the DisplayName of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose DisplayName to change.",
			},
			{
				type = "rawString",
				name = "DisplayName",
				description = "The DisplayName string to use.",
				optional = true,
			},
		},
		envClient = function(_K)
			local display
			local _ = _K.Remote.DisplayName:Connect(function(name)
				local character = _K.LocalPlayer.Character
				local head = character and character:FindFirstChild("Head")
				if display and (not name or display.Parent ~= character) then
					display:Destroy()
					display = nil
				end
				if head and name then
					if not display then
						display = Instance.new("Model")
						local humanoid = Instance.new("Humanoid")
						humanoid.Parent = display
						local fakeHead = Instance.new("Part")
						fakeHead.Name = "Head"
						fakeHead.CanQuery = false
						fakeHead.CanTouch = false
						fakeHead.Massless = true
						fakeHead.Size = Vector3.zero
						fakeHead.Parent = display
						local mesh = Instance.new("SpecialMesh")
						mesh.MeshType = Enum.MeshType.Brick
						mesh.Scale = Vector3.zero
						mesh.Parent = fakeHead
						local weld = Instance.new("Weld")
						weld.Part0 = head
						weld.Part1 = fakeHead
						weld.Parent = fakeHead
						display.Parent = character
					end
					display.Name = name
				end
			end)
		end,
		env = function(_K)
			local cleanup = {}
			local displayNames = {}

			_K.Util.SafePlayerAdded(function(player)
				local charConn = player.CharacterAdded:Connect(function(character)
					local name = displayNames[player.UserId]
					if not name then
						return
					end
					local humanoid = character:FindFirstChildOfClass("Humanoid")
						or character:WaitForChild("Humanoid", 5)
					if humanoid and humanoid:IsA("Humanoid") then
						humanoid.DisplayName = name
					end
					_K.Remote.DisplayName:Fire(player, name)
				end)
				cleanup[player] = { charConn }
			end)

			local _ = _K.Service.Players.PlayerRemoving:Connect(function(player)
				if cleanup[player] then
					_K.Flux.dispose(cleanup[player])
					cleanup[player] = nil
				end
			end)

			return {
				displayNames = displayNames,
				remote = _K.Remote.DisplayName,
			}
		end,

		run = function(context, players, displayName)
			if context.undo then
				displayName = nil
			end

			if displayName and #players > 0 then
				if not context.global then
					local okFilter, filteredList = context._K.Chat.filterBroadcast(context.from, { displayName }, false)
					if not okFilter then
						return filteredList
					end
					displayName = (filteredList :: { string })[1]
					if context.args[2] then
						context.args[2].parsedArgs = { displayName }
						context.args[2].filtered = true
					end
				end
				if context.args[2] then
					context.args[2].redactLog = false
				end
			end

			for _, player in players do
				context.env.displayNames[player.UserId] = displayName
				player:SetAttribute("_KDisplayName", displayName)
				local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					humanoid.DisplayName = displayName or player.DisplayName
					context._K.Remote.DisplayName:Fire(player, displayName)
				end
			end
			return
		end,
	},
	{
		name = "hidename",
		aliases = {},
		description = "Hides the character name of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose name to hide.",
			},
		},

		run = function(context, players)
			setDisplayDistanceType(players, Enum.HumanoidDisplayDistanceType.None)
		end,
	},
	{
		name = "showname",
		aliases = {},
		description = "Shows the character name of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose name to show.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			setDisplayDistanceType(players, Enum.HumanoidDisplayDistanceType.Viewer)
		end,
	},
	{
		name = "setcoregui",
		aliases = { "coregui" },
		description = "Enables/disables a CoreGui for one or more player(s)",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to affect.",
				shouldRequest = true,
			},
			{
				type = "Enum.CoreGuiType",
				name = "CoreGui",
				description = "The CoreGui to enable/disable.",
			},
			{
				type = "boolean",
				name = "Enabled",
				description = "If the CoreGui is enabled.",
				optional = true,
			},
		},
		envClient = function(_K)
			local _ = _K.Remote.SetCoreGuiEnabled:Connect(function(coreType: Enum.CoreGuiType, enabled: boolean)
				_K.Service.StarterGui:SetCoreGuiEnabled(coreType, if enabled then true else false)
			end)
		end,
		env = function(_K)
			return { remote = _K.Remote.SetCoreGuiEnabled }
		end,
		run = function(context, players, coreType: Enum.CoreGuiType, enabled: boolean?)
			for _, player in players do
				context.env.remote:Fire(player, coreType, enabled)
			end
		end,
	},
	{
		name = "toolban",
		aliases = { "bantools" },
		description = "Bans one or more player(s) from using tools.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to ban from using tools.",
				lowerRank = true,
			},
		},
		env = function(_K)
			local bans = {}
			local _ = _K.Service.Players.PlayerRemoving:Connect(function(player)
				local toolBan = bans[player]
				if toolBan then
					toolBan:Disconnect()
					bans[player] = nil
				end
			end)
			return {
				bans = bans,
				removeTool = function(tool: Instance)
					if tool:IsA("Tool") or tool:IsA("HopperBin") then
						task.defer(tool.Destroy, tool)
					end
				end,
				removeTools = function(source: Instance?)
					if not source then
						return
					end
					for _, tool in source:GetChildren() do
						if tool:IsA("Tool") or tool:IsA("HopperBin") then
							task.spawn(tool.Destroy, tool)
						end
					end
				end,
			}
		end,

		run = function(context, players)
			for _, player in players do
				if context.env.bans[player] then
					continue
				end
				local conns: { [string]: RBXScriptConnection } = {}
				local function watch(key: string, container: Instance?)
					if conns[key] then
						conns[key]:Disconnect()
					end
					if container then
						conns[key] = container.ChildAdded:Connect(context.env.removeTool)
						context.env.removeTools(container)
					end
				end
				conns.child = player.ChildAdded:Connect(function(child)
					if child:IsA("Backpack") then
						watch("backpack", child)
					end
				end)
				conns.charAdded = player.CharacterAdded:Connect(function(character)
					watch("character", character)
				end)
				watch("backpack", player:FindFirstChildOfClass("Backpack"))
				watch("character", player.Character)
				context.env.bans[player] = {
					Connected = true,
					Disconnect = function(self)
						self.Connected = false
						for _, conn in conns do
							conn:Disconnect()
						end
						table.clear(conns)
					end,
				}
			end
		end,
	},
	{
		name = "untoolban",
		aliases = { "unbantools" },
		description = "Unbans one or more player(s) from using tools.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to unban from using tools.",
				lowerRank = true,
			},
		},

		run = function(context, players)
			local toolBans = context._K.Registry.commands.toolban.env.bans
			for _, player in players do
				local toolBan = toolBans[player]
				if toolBan then
					toolBan:Disconnect()
					toolBans[player] = nil
				end
			end
		end,
	},
	{
		name = "give",
		description = "Gives a tool to one or more player(s).\nTools must be a descendant of <b>Lighting</b> or <b>ServerStorage</b>.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to give the tools.",
			},
			{
				type = "tools",
				name = "Tools",
				description = "The tools to give.",
			},
		},

		run = function(context, players, tools)
			for _, player in players do
				local destination = player:FindFirstChildOfClass("Backpack")
				if destination then
					for _, tool in tools do
						tool:Clone().Parent = destination
					end
				end
			end
		end,
	},
	{
		name = "startergive",
		aliases = { "sgive" },
		description = "Permanently gives a tool to one or more player(s).\nTools must be a descendant of <b>Lighting</b> or <b>ServerStorage</b>.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to give the tools.",
			},
			{
				type = "tools",
				name = "Tools",
				description = "The tools to give.",
			},
		},

		run = function(context, players, tools)
			for _, player in players do
				local destinations =
					{ player:FindFirstChildOfClass("Backpack"), player:FindFirstChildOfClass("StarterGear") }
				for _, destination in destinations do
					for _, tool in tools do
						tool:Clone().Parent = destination
					end
				end
			end
		end,
	},
	{
		name = "starterremove",
		aliases = { "sremove", "unstartergive", "unsgive" },
		description = "Permanently removes a tool from one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to remove the tools from.",
			},
			{
				type = "tools",
				name = "Tools",
				description = "The tools to remove.",
			},
		},

		run = function(context, players, tools)
			for _, player in players do
				local sources = {
					player:FindFirstChildOfClass("Backpack"),
					player:FindFirstChildOfClass("StarterGear"),
					player.Character,
				}
				for _, source in sources do
					for _, tool in tools do
						local existing = source:FindFirstChild(tool.Name)
						if existing and (existing:IsA("Tool") or existing:IsA("HopperBin")) then
							task.spawn(game.Destroy, existing)
						end
					end
				end
			end
		end,
	},
	{
		name = "copytools",
		aliases = { "ctools" },
		description = "Copies tools from one or more player(s) to one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose tools to copy.",
			},
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to give the copied tools.",
			},
		},

		run = function(context, fromPlayers, toPlayers)
			for _, fromPlayer in fromPlayers do
				local tools = {}
				local sources = { fromPlayer:FindFirstChildOfClass("Backpack"), fromPlayer.Character }
				for _, source in sources do
					for _, child in source:GetChildren() do
						if (child:IsA("Tool") or child:IsA("HopperBin")) and not child:HasTag("_K_Ignore") then
							table.insert(tools, child)
						end
					end
				end
				if #tools == 0 then
					continue
				end
				for _, toPlayer in toPlayers do
					local toBackpack = toPlayer:FindFirstChildOfClass("Backpack")
					if toBackpack then
						for _, tool in tools do
							tool:Clone().Parent = toBackpack
						end
					end
				end
			end
		end,
	},
	{
		name = "removetools",
		aliases = { "rtools" },
		description = "Removes all tools from one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to remove tools from.",
				lowerRank = true,
			},
		},
		env = function(_K)
			return {
				removeTools = function(source: Instance)
					if not source then
						return
					end
					for _, tool in source:GetChildren() do
						if tool:IsA("Tool") or tool:IsA("HopperBin") then
							task.spawn(tool.Destroy, tool)
						end
					end
				end,
			}
		end,

		run = function(context, players)
			for _, player in players do
				context.env.removeTools(player:FindFirstChildOfClass("Backpack"))
				context.env.removeTools(player.Character)
			end
		end,
	},
	{
		name = "tools",
		aliases = { "toollist" },
		description = "Views all tools usable with the give command.\nThe default tool location is <b>game.ServerStorage</b>",

		envClient = function(_K)
			local UI = _K.UI

			local env = {
				command = UI.signal("give"),
				removeCommand = UI.signal("removetools"),
				target = UI.signal(nil),
			}

			local built = false
			local function ensureBuilt()
				if built then
					return
				end
				built = true

				local function hasCommand()
					_K.client.rank()
					local command = _K.Registry.commands[env.command()]
					return command and command.LocalPlayerAuthorized
				end

				local function hasTarget()
					return env.target() ~= nil
				end

				local function itemSize()
					return UDim2.new(1, 0, 0, UI.Theme.FontSize() + UI.Theme.Padding().Offset)
				end

				local function scrollerItemSize()
					return UDim2.new(1, 0, 0, UI.Theme.FontSize() + UI.Theme.PaddingDouble().Offset)
				end

				local scroller = UI.new "ScrollerFast" {
					List = {},
					Enabled = true,
					FilterInput = true,
					Visible = true,
					CreateItem = function(self)
						local item
						item = UI.new "ListItem" {
							ContentAutomaticSize = false,
							Size = itemSize,

							UI.new "Button" {
								AnchorPoint = Vector2.new(1, 0),
								Icon = UI.Theme.Image.Add,
								IconRightAlign = true,
								IconProperties = {
									Size = UDim2.fromScale(0.625, 0.625),
								},
								Position = UDim2.new(1, 0),
								Size = UDim2.new(1, 0, 1, 0),
								SizeConstraint = Enum.SizeConstraint.RelativeYY,
								Visible = hasCommand,

								Activated = function()
									local cmd = `{_K.getCommandPrefix()}{env.command:peek()} me {item.tool}`
									_K.Process.runCommands(_K, _K.LocalPlayer.UserId, cmd)
								end,
							},

							UI.new "Button" {
								AnchorPoint = Vector2.new(1, 0),
								Icon = UI.Theme.Image.Close_Bold,
								IconRightAlign = true,
								IconProperties = {
									Size = UDim2.fromScale(0.5, 0.5),
								},
								Position = UDim2.new(1, 0),
								Size = UDim2.new(1, 0, 1, 0),
								SizeConstraint = Enum.SizeConstraint.RelativeYY,
								Visible = hasTarget,

								Activated = function()
									if env.target:peek() then
										_K.Remote.RemoveTool:Fire(env.target:peek(), item.tool)
										-- TODO: refresh list
									end
								end,
							},
						}
						item._content.AutomaticSize = Enum.AutomaticSize.None
						item._content.Size = UDim2.new()

						return item
					end,
					RenderItem = function(self, item, tool)
						item.tool = tool
						item.Text(if tool == "all" then "all (All Tools)" else tool)
					end,
					ItemSize = scrollerItemSize,
				}

				UI.edit(scroller._scroller)({
					UI.flex("fill"),
				})

				UI.edit(scroller._instance)({
					UI.padding(UDim.new(0, 1)),
				})

				UI.new "Button" {
					Parent = scroller,
					Label = "<b>Remove all tools</b>",
					LayoutOrder = 9,
					Icon = UI.Theme.Image.Close_Bold,
					IconProperties = {
						ImageColor3 = UI.Theme.PrimaryText,
						Size = UDim2.fromScale(0.5, 0.5),
					},
					IconRightAlign = true,
					Size = scrollerItemSize,
					TextXAlignment = Enum.TextXAlignment.Left,
					Visible = function()
						if _K.client then
							_K.client.rank()
						end
						local command = _K.Registry.commands[env.removeCommand()]
						return command and command.LocalPlayerAuthorized
					end,

					Activated = function()
						local cmd =
							`{_K.getCommandPrefix()}{env.removeCommand:peek()} {env.target:peek() and env.target:peek().Name or "me"}`
						_K.Process.runCommands(_K, _K.LocalPlayer.UserId, cmd)
					end,
				}

				rawset(env, "scroller", scroller)
				rawset(
					env,
					"window",
					UI.new "Window" {
						Parent = UI.LayerTopInset,
						Icon = "rbxassetid://71961243872230",
						Title = "Tools",
						Exitable = true,
						Position = UDim2.new(0.5, -128, 0.5, -128),
						Size = UDim2.new(0, 256, 0, 256),

						scroller,
					}
				)
			end

			function env.refreshTools()
				if not built then
					return
				end
				local window = rawget(env, "window")
				if not window or not window._instance.Visible then
					return
				end
				if env.target:peek() ~= nil or env.command:peek() ~= "give" then
					return
				end
				local toolNames = {}
				if _K.tools and #_K.tools > 1 then
					for _, tool in _K.tools do
						if not table.find(toolNames, tool.Name) then
							table.insert(toolNames, tool.Name)
						end
					end
				end
				local scroller = rawget(env, "scroller")
				if scroller then
					scroller.List(toolNames)
				end
			end

			return setmetatable(env, {
				__index = function(self, key)
					if key == "window" or key == "scroller" then
						ensureBuilt()
						return rawget(self, key)
					end
					return nil
				end,
			})
		end,
		env = function(_K)
			local remote = _K.Remote.RemoveTool
			local _ = remote:Connect(function(player: Player, target: Player, toolName: string)
				local canRemove = _K.Auth.hasCommand(player.UserId, "removetools")
				if
					canRemove
					and typeof(target) == "Instance"
					and target:IsA("Player")
					and type(toolName) == "string"
				then
					local fauxArg = {
						_K = _K,
						definition = _K.Registry.commands.removetools.args[1],
						command = {
							from = player.UserId,
							fromRank = _K.Auth.getRank(player.UserId),
							fromRole = {},
							rank = canRemove or 0,
						},
					}
					_K.Data.targetLimits[player.UserId] = 0
					if not _K.Auth.targetUserArgument(fauxArg, target.UserId, target) then
						return
					end
					local removed
					for _, source in { target.Character, target:FindFirstChildOfClass("Backpack") } do
						if not source then
							continue
						end
						for _, tool in source:GetChildren() do
							if (tool:IsA("Tool") or tool:IsA("HopperBin")) and tool.Name == toolName then
								task.spawn(game.Destroy, tool)
								removed = true
								break
							end
						end
					end
					if removed then
						_K.log(`Removed "{toolName}" tool from {target.Name}`, "COMMAND", player.UserId)
					end
				end
			end)

			return {
				remote = remote,
			}
		end,
		runClient = function(context, player)
			if not context._K.tools or #context._K.tools <= 1 then
				context._K.Notify({ Text = `No tools found!` })
				return
			end

			local toolNames = {}
			for _, tool in context._K.tools do
				if table.find(toolNames, tool.Name) then
					continue
				end
				table.insert(toolNames, tool.Name)
			end

			context.env.command("give")
			context.env.removeCommand("removetools")
			context.env.target:set(nil)
			context.env.scroller.List(toolNames)
			context.env.window.Title("Tools")
			context.env.window._instance.Visible = true
		end,
	},
	{
		name = "startertools",
		aliases = { "starttools", "stools" },
		description = "Views all tools in the StarterPack.",

		runClient = function(context, player)
			local tools = context._K.Service.StarterPack:GetChildren()
			if #tools == 0 then
				context._K.Notify({ Text = `No starter tools found!` })
				return
			end

			local toolNames = {}
			for _, tool in tools do
				if tool:IsA("Tool") or tool:IsA("HopperBin") then
					table.insert(toolNames, tool.Name)
				end
			end
			table.sort(toolNames)

			local toolsEnv = context._K.Registry.commands.tools.env
			toolsEnv.command("startergive")
			toolsEnv.removeCommand("starterremove")
			toolsEnv.target:set(nil)
			toolsEnv.scroller.List(toolNames)
			toolsEnv.window.Title("Starter Tools")
			toolsEnv.window._instance.Visible = true
		end,
	},
	{
		name = "viewtools",
		aliases = { "vtools" },
		description = "Views all tools from a player.",
		args = {
			{
				type = "player",
				name = "Player",
				description = "The player whose tools to view.",
			},
		},
		envClient = function(_K)
			local env = {
				connections = {},
				target = nil,
			}

			function env.createConnections(player)
				env.removeConnections()
				env.target = player
				env.updateTools(player)
				for _, source in { player.Character, player:FindFirstChildOfClass("Backpack") } do
					table.insert(env.connections, source.ChildAdded:Connect(env.childChanged))
					table.insert(env.connections, source.ChildRemoved:Connect(env.childChanged))
				end
				table.insert(env.connections, player.Destroying:Once(env.removeConnections))
				table.insert(
					env.connections,
					player.CharacterAdded:Once(function(character)
						env.createConnections(_K.Service.Players:GetPlayerFromCharacter(character))
					end)
				)
				local titleEff =
					_K.Flux.effect(_K.Flux.on(_K.Registry.commands.tools.env.window.Title, env.removeConnections, true))
				titleEff:get()
				table.insert(env.connections, titleEff)
			end

			function env.removeConnections()
				_K.Flux.dispose(env.connections)
				table.clear(env.connections)
				env.target = nil
			end

			function env.updateTools(player)
				local toolNames = {}
				for _, source in { player.Character, player:FindFirstChildOfClass("Backpack") } do
					for _, tool in source:GetChildren() do
						if (tool:IsA("Tool") or tool:IsA("HopperBin")) and not table.find(toolNames, tool.Name) then
							table.insert(toolNames, tool.Name)
						end
					end
				end

				if #toolNames > 0 then
					table.sort(toolNames)
				end

				_K.Registry.commands.tools.env.scroller.List(toolNames)

				return #toolNames > 0
			end

			function env.childChanged(child)
				if env.target and (child:IsA("Tool") or child:IsA("HopperBin")) then
					env.updateTools(env.target)
				end
			end

			return env
		end,

		runClient = function(context, player: Player)
			if context.env.updateTools(player) then
				local toolsEnv = context._K.Registry.commands.tools.env
				toolsEnv.command("give")
				toolsEnv.removeCommand("removetools")
				toolsEnv.target:set(player)
				toolsEnv.window.Title(player.Name .. "'s Tools", true)
				toolsEnv.window._instance.Visible = true

				context.env.createConnections(player)
			else
				context._K.Notify({ Text = `No tools found for <b>{player.Name}</b>!` })
			end
		end,
	},
	{
		name = "sword",
		credit = { "Luckymaxer", "EUROCOW", "StarWars", "TakeoHonorable", "Kohl @Scripth" },
		description = "Gives a sword to one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to give a sword.",
			},
		},
		env = function(_K)
			local env: { sword: Tool?, ensureSword: (() -> Tool?)? } = {}
			local loading = false
			local waiters: { thread } = {}

			env.ensureSword = function(): Tool?
				if env.sword then
					return env.sword
				end
				if loading then
					table.insert(waiters, coroutine.running())
					return coroutine.yield()
				end
				loading = true
				local okLoad, loadErr = pcall(function()
					local ok, model = _K.Util.Retry(_K.Service.Insert.LoadAsset, 5, 2, _K.Service.Insert, 47433)
					local sword = ok and model and model:FindFirstChildOfClass("Tool")
					if not sword then
						if ok and model then
							model:Destroy()
						end
						warn(`Sword failed to load, sword command won't work!`)
					else
						sword.Parent = _K.Service.ServerStorage
						model:Destroy()
						env.sword = sword
					end
				end)
				loading = false
				if not okLoad then
					warn(`Sword failed to load: {loadErr}`)
				end
				local pending = table.clone(waiters)
				table.clear(waiters)
				for _, thread in pending do
					if coroutine.status(thread) == "suspended" then
						task.spawn(thread, env.sword)
					end
				end
				return env.sword
			end

			return env
		end,

		run = function(context, players)
			local sword = context.env.sword or context.env.ensureSword()
			if not sword then
				return "Sword failed to load."
			end
			for _, player in players do
				local backpack = player:FindFirstChildOfClass("Backpack")
				if backpack then
					sword:Clone().Parent = backpack
				end
			end
		end,
	},
	{
		name = "kill",
		aliases = { "slay", "unalive", "💀" },
		description = "Kills one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to kill.",
				shouldRequest = true,
			},
		},
		run = function(context, players)
			for _, player in players do
				if player.Character then
					local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
					if not humanoid then
						continue
					end
					humanoid.MaxHealth = math.max(1, humanoid.MaxHealth)
					humanoid.Health = 0
				end
			end
		end,
	},
	{
		name = "loopkill",
		credit = { "SkellyLua" },
		aliases = { "loopslay", "loopunalive", "loop💀", "unloopkill", "unloopslay", "unloopunalive", "unloop💀" },
		description = "Kills one or more player(s) repeatedly.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to kill repeatedly.",
				shouldRequest = true,
			},
		},
		env = function(_K)
			local killing = {}
			task.spawn(function()
				repeat
					for userId in killing do
						local player = _K.Service.Players:GetPlayerByUserId(userId)
						if not (player and player.Character) then
							continue
						end
						local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
						if not humanoid then
							continue
						end
						humanoid.MaxHealth = math.max(1, humanoid.MaxHealth)
						humanoid.Health = 0
					end
					task.wait(1)
				until _K.Data.gameClosing
			end)
			return { killing = killing }
		end,
		run = function(context, players)
			for _, player in players do
				context.env.killing[player.UserId] = if context.undo then nil else true
			end
		end,
	},
	{
		name = "hurt",
		aliases = { "damage" },
		description = "Damages one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to hurt.",
				shouldRequest = true,
			},
			{
				type = "number",
				name = "Damage",
				description = "The damage to deal to their health.",
			},
		},

		run = function(context, players, damage)
			for _, player in players do
				local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					humanoid:TakeDamage(damage)
				end
			end
		end,
	},
	{
		name = "health",
		aliases = { "maxhealth" },
		description = "Changes the maximum health one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose health to change.",
			},
			{
				type = "number",
				name = "Max Health",
				description = "The new maximum health.",
			},
		},

		run = function(context, players, health)
			health = math.max(1, health)
			for _, player in players do
				local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					humanoid.MaxHealth = health
					humanoid.Health = health
				end
			end
		end,
	},
	{
		name = "heal",
		description = "Heals one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to heal.",
			},
		},

		run = function(context, players)
			for _, player in players do
				local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					humanoid.Health = humanoid.MaxHealth
				end
			end
		end,
	},
	{
		name = "immortal",
		aliases = { "god" },
		description = "Makes one or more player(s) invincible.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to make invincible.",
			},
		},

		run = function(context, players)
			for _, player in players do
				if not player.Character then
					continue
				end

				local existing = player.Character:FindFirstChild("_Kff")
				if existing then
					existing.Visible = false
				else
					local ff = Instance.new("ForceField")
					ff.Name = "_Kff"
					ff.Visible = false
					ff.Parent = player.Character
				end

				local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					context._K.Util.Property.override(humanoid, "MaxHealth", math.huge)
					humanoid.Health = math.huge
				end
			end
		end,
	},
	{
		name = "forcefield",
		aliases = { "ff" },
		description = "Gives a ForceField to one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to protect.",
			},
		},

		run = function(context, players)
			for _, player in players do
				if not player.Character then
					continue
				end
				local existing = player.Character:FindFirstChild("_Kff")
				if existing then
					existing.Visible = true
				else
					local ff = Instance.new("ForceField")
					ff.Name = "_Kff"
					ff.Parent = player.Character
				end
			end
		end,
	},
	{
		name = "unforcefield",
		aliases = { "unff", "ungod", "mortal" },
		description = "Removes a ForceField from one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to remove a ForceField from.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			for _, player in players do
				if player.Character then
					for _, child in player.Character:GetChildren() do
						if child:IsA("ForceField") then
							child:Destroy()
						end
					end

					local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
					if humanoid then
						context._K.Util.Property.reset(humanoid, "MaxHealth")
						humanoid.Health = math.min(humanoid.Health, humanoid.MaxHealth)
					end
				end
			end
		end,
	},
	{
		name = "invisible",
		aliases = { "inv", "invis", "hide" },
		description = "Makes one or more player(s) invisible.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to make invisible.",
			},
		},

		run = function(context, players)
			for _, player in players do
				if not player.Character then
					continue
				end
				for _, child in player.Character:GetDescendants() do
					if
						(child:IsA("BasePart") or child:IsA("Decal") or child:IsA("Texture"))
						and not child:GetAttribute("kTransparency")
					then
						child:SetAttribute("kTransparency", child.Transparency)
						child.Transparency = 1
					elseif
						(
							child:IsA("Light")
							or child:IsA("Beam")
							or child:IsA("Trail")
							or child:IsA("ParticleEmitter")
							or child:IsA("Fire")
							or child:IsA("Smoke")
							or child:IsA("Sparkles")
							or child:IsA("SurfaceGui")
						) and not child:GetAttribute("kEnabled")
					then
						child:SetAttribute("kEnabled", child.Enabled)
						child.Enabled = false
					end
				end
			end
		end,
	},
	{
		name = "visible",
		aliases = { "vis", "show", "unhide" },
		description = "Makes one or more player(s) visible.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to make visible.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			for _, player in players do
				if not player.Character then
					continue
				end
				for _, child in player.Character:GetDescendants() do
					local kTransparency = child:GetAttribute("kTransparency")
					local kEnabled = child:GetAttribute("kEnabled")
					if kTransparency then
						child:SetAttribute("kTransparency", nil)
						child.Transparency = kTransparency
					elseif kEnabled then
						child:SetAttribute("kEnabled", nil)
						child.Enabled = kEnabled
					end
				end
			end
		end,
	},

	{
		name = "blind",
		description = "Blinds one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to blind.",
				shouldRequest = true,
			},
		},
		env = function(_K)
			return { remote = _K.Remote.Blind }
		end,
		envClient = function(_K)
			local blind = _K.UI.new "Frame" {
				Parent = _K.UI.LayerTop,
				BackgroundColor3 = Color3.new(),
				Size = UDim2.fromScale(1, 1),
				ZIndex = 9e8,
				Visible = false,
			}
			local _ = _K.Remote.Blind:Connect(function(blinded)
				blind.Visible = if blinded then true else false
			end)
			return { frame = blind }
		end,

		run = function(context, players)
			for _, player in players do
				context._K.Remote.Blind:Fire(player, true)
			end
		end,
	},
	{
		name = "unblind",
		description = "Unblinds one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to unblind.",
				lowerRank = true,
			},
		},

		run = function(context, players)
			for _, player in players do
				context._K.Remote.Blind:Fire(player)
			end
		end,
	},
	{
		name = "freeze",
		aliases = { "anchor", "ice" },
		description = "Freezes one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to freeze.",
				shouldRequest = true,
			},
		},

		env = function(_K)
			local env = {
				anchorPos = {},
				frozen = {},
			}

			function env.anchor(player: Player)
				if not player.Character then
					return
				end
				for _, descendant in player.Character:GetDescendants() do
					if descendant:IsA("BasePart") then
						descendant.Anchored = true
					end
				end
				env.anchorPos[player.UserId] = player.Character:GetBoundingBox()
			end

			function env.freeze(player: Player)
				if not player.Character then
					return
				end
				local orientation, size = player.Character:GetBoundingBox()
				local kFreeze = Instance.new("Part")
				kFreeze.Name = "kFreeze"
				kFreeze.Anchored = true
				kFreeze.CFrame = orientation
				kFreeze.Reflectance = 1
				kFreeze.Transparency = 0.3
				kFreeze.Size = size + Vector3.new(2, 2, 2)
				kFreeze.Color = Color3.fromHex("#8bf")
				kFreeze.Material = Enum.Material.Ice
				kFreeze.TopSurface = Enum.SurfaceType.Smooth
				kFreeze.BottomSurface = Enum.SurfaceType.Smooth
				kFreeze.Parent = player.Character

				env.frozen[player.UserId] = true
			end

			local function reapply(player: Player)
				if not player then
					return
				end
				local anchorPos = env.anchorPos[player.UserId]
				if anchorPos then
					if not player.Character then
						player.CharacterAppearanceLoaded:Wait()
					end
					task.wait()
					if player.Character then
						player.Character:PivotTo(anchorPos)
					end
					env.anchor(player)
					if env.frozen[player.UserId] then
						env.freeze(player)
					end
				end
			end

			local function reapplyCharacter(character: Model)
				reapply(_K.Service.Players:GetPlayerFromCharacter(character))
			end

			local cleanup = {}

			_K.Util.SafePlayerAdded(function(player: Player)
				cleanup[player] = player.CharacterAppearanceLoaded:Connect(reapplyCharacter)
				reapply(player)
			end)

			local _ = _K.Service.Players.PlayerRemoving:Connect(function(player)
				_K.Flux.dispose(cleanup[player])
				cleanup[player] = nil
			end)

			return env
		end,
		run = function(context, players)
			for _, player in players do
				context.env.anchor(player)
				if context.alias == "anchor" or context.env.frozen[player.UserId] then
					continue
				end
				context.env.freeze(player)
			end
		end,
	},
	{
		name = "thaw",
		aliases = { "unfreeze", "unanchor", "unice" },
		description = "Thaws one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to thaw.",
			},
		},

		run = function(context, players)
			for _, player in players do
				if not player.Character then
					continue
				end
				local kFreeze = player.Character:FindFirstChild("kFreeze")
				if kFreeze then
					kFreeze:Destroy()
				end
				for _, descendant in player.Character:GetDescendants() do
					if descendant:IsA("BasePart") then
						descendant.Anchored = false
					end
				end
				local freezeEnv = context._K.Registry.commands.freeze.env
				freezeEnv.anchorPos[player.UserId] = nil
				freezeEnv.frozen[player.UserId] = nil
			end
		end,
	},
	{
		name = "jail",
		aliases = {},
		description = "Jails one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to jail.",
				shouldRequest = true,
			},
		},
		envClient = function(_K)
			local _ = _K.Remote.JailCollide:Connect(function(jail: Part)
				if jail then
					jail.CanCollide = false
					for _, child in jail:GetChildren() do
						if child:IsA("BasePart") then
							child.CanCollide = true
						end
					end
					local conn = jail.ChildAdded:Connect(function(child)
						if child:IsA("BasePart") then
							child.CanCollide = true
						end
					end)
					jail.Destroying:Once(function()
						conn:Disconnect()
					end)
				end
			end)
		end,
		env = function(_K)
			local JailCollide = _K.Remote.JailCollide
			local Jail = {
				parts = {},
				users = {},
			}

			local function pointInBounds(point, lower, upper)
				return not (
					point.X < lower.X
					or point.Y < lower.Y
					or point.Z < lower.Z
					or point.X > upper.X
					or point.Y > upper.Y
					or point.Z > upper.Z
				)
			end

			function Jail.recapture(player)
				if not (player and player.Character and player.Character.PrimaryPart) then
					return true
				end
				local existing = Jail.parts[player.UserId]
				if existing then
					task.defer(player.Character.PivotTo, player.Character, existing.CFrame)
					return true
				end
				return
			end

			function Jail.recaptureCharacter(character)
				return Jail.recapture(_K.Service.Players:GetPlayerFromCharacter(character))
			end

			function Jail.new(player: Player, oldPosition: Vector3?)
				if Jail.recapture(player) then
					return
				end

				local character = player.Character
				local head = character:FindFirstChild("Head")
				local humanoid = character:FindFirstChildOfClass("Humanoid")
				local root = character:FindFirstChild("HumanoidRootPart")
				if not (player and head and humanoid and root) then
					return
				end

				local rootCFrame = root.CFrame
				local hipHeight = if humanoid.RigType == Enum.HumanoidRigType.R15
					then humanoid.HipHeight + root.Size.Y / 2
					else root.Size.Y * 1.5
				local groundPos = oldPosition or rootCFrame.Position - Vector3.new(0, hipHeight, 0)

				local width = math.max(root.Size.X, root.Size.Z) + 4
				local size = Vector3.new(width, hipHeight + root.Size.Y / 2 + head.Size.Y + 3, width)
				local position = groundPos + Vector3.new(0, size.Y / 2, 0)
				local offset = (size - Vector3.one) / 2

				local kJail = Instance.new("Part")
				kJail.Name = "kJail"
				kJail.Anchored = true
				kJail.Size = size
				kJail.CanCollide = false
				kJail.CFrame = CFrame.new(position)
				kJail.Color = Color3.new(0, 0, 0)
				kJail.Transparency = 0.3
				kJail.Material = Enum.Material.Neon
				kJail.TopSurface = Enum.SurfaceType.Smooth
				kJail.BottomSurface = Enum.SurfaceType.Smooth

				Jail.parts[player.UserId] = kJail
				if not Jail.users[player.UserId] then
					Jail.users[player.UserId] = groundPos
				end

				local top = kJail:Clone()
				top.Parent = kJail
				top.Transparency = 1
				top.Size = Vector3.new(width, 1, width)
				top.Position = position + Vector3.new(0, offset.Y, 0)

				local bottom = top:Clone()
				bottom.Parent = kJail
				bottom.Position = position - Vector3.new(0, offset.Y, 0)

				local left = top:Clone()
				left.Parent = kJail
				left.Size = Vector3.new(1, size.Y, width)
				left.Position = position - Vector3.new(offset.X, 0, 0)

				local right = left:Clone()
				right.Parent = kJail
				right.Position = position + Vector3.new(offset.X, 0, 0)

				local front = top:Clone()
				front.Parent = kJail
				front.Size = Vector3.new(width, size.Y, 1)
				front.Position = position - Vector3.new(0, 0, offset.Z)

				local back = front:Clone()
				back.Parent = kJail
				back.Position = position + Vector3.new(0, 0, offset.Z)

				kJail.Parent = workspace
				root.CFrame = rootCFrame

				local lowerBounds = position - size / 2
				local upperBounds = position + size / 2

				task.defer(function()
					repeat
						task.wait()
						if
							player
							and player.Character
							and not pointInBounds(player.Character:GetPivot().Position, lowerBounds, upperBounds)
						then
							Jail.recapture(player)
						end
					until not player or Jail.parts[player.UserId] ~= kJail
				end)

				task.delay(0, JailCollide.Fire, JailCollide, player, kJail)

				return kJail
			end

			local cleanup = {}

			_K.Util.SafePlayerAdded(function(player)
				cleanup[player] = player.CharacterAdded:Connect(Jail.recaptureCharacter)
				local jailPos = Jail.users[player.UserId]
				if jailPos then
					if not player.Character then
						player.CharacterAppearanceLoaded:Wait()
					end
					Jail.new(player, jailPos)
					Jail.recapture(player)
				end
			end)

			local _ = _K.Service.Players.PlayerRemoving:Connect(function(player)
				_K.Flux.dispose(cleanup[player])
				cleanup[player] = nil
				local parts = Jail.parts[player.UserId]
				_K.Flux.dispose(parts)
				Jail.parts[player.UserId] = nil
			end)

			return Jail
		end,

		run = function(context, players)
			for _, player in players do
				if context.env.parts[player.UserId] then
					continue
				end
				if player.Character then
					context.env.new(player)
				end
			end
		end,
	},
	{
		name = "unjail",
		aliases = {},
		description = "Frees one or more player(s) from jail.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to release.",
			},
		},

		run = function(context, players)
			local Jail = context._K.Registry.commands.jail.env
			for _, player in players do
				Jail.users[player.UserId] = nil
				local jail = Jail.parts[player.UserId]
				if jail then
					Jail.parts[player.UserId] = nil
					jail:Destroy()
				end
			end
		end,
	},
	{
		name = "cameraoffset",
		aliases = { "camoffset" },
		description = "Changes the CameraOffset of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose CameraOffset to change.",
			},
			{
				type = "vector3",
				name = "Offset",
				description = "The Vector3 CameraOffset to set.",
			},
		},
		env = function(_K)
			return { remote = _K.Remote.CameraOffset }
		end,
		envClient = function(_K)
			local _ = _K.Remote.CameraOffset:Connect(function(offset: Vector3)
				local player = game.Players.LocalPlayer
				local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					humanoid.CameraOffset = offset
				end
			end)
		end,
		run = function(context, players: { Player }, offset: Vector3)
			for _, player in players do
				context._K.Remote.CameraOffset:Fire(player, offset)
			end
		end,
	},
	{
		name = "antilag",
		aliases = { "unantilag" },
		description = "Improves the game performance for one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose performance to improve.",
				shouldRequest = true,
			},
		},
		envClient = function(_K)
			local parentMap = setmetatable({}, { __mode = "k" })
			local runId = 0
			local _ = _K.Remote.AntiLag:Connect(function(undo: boolean?)
				runId += 1
				local myRunId = runId
				if undo then
					for _, instance in workspace:GetDescendants() do
						if myRunId ~= runId then
							return
						end
						if instance:HasTag("_K_Ignore") then
							continue
						end

						if instance:IsA("MeshPart") then
							_K.Util.Property.reset(instance, "Material")
							_K.Util.Property.reset(instance, "TextureID")
						elseif instance:IsA("BasePart") and not instance:IsA("Terrain") then
							_K.Util.Property.reset(instance, "Material")
						end
						_K.Util.Defer.wait()
						if myRunId ~= runId then
							return
						end
					end
					for instance, parent in parentMap do
						if myRunId ~= runId then
							return
						end
						if typeof(parent) == "Instance" and parent.Parent then
							pcall(function()
								instance.Parent = parent
							end)
						end
					end
					table.clear(parentMap)
					return
				end

				for _, instance in workspace:GetDescendants() do
					if myRunId ~= runId then
						return
					end
					local parent = instance.Parent
					if not parent then
						continue
					end
					local model = instance:FindFirstAncestorOfClass("Model")
					local humanoid = model and model:FindFirstChildOfClass("Humanoid")

					if humanoid or instance:HasTag("_K_Ignore") then
						continue
					end

					if instance:IsA("Decal") or instance:IsA("Texture") then
						parentMap[instance] = parent
						pcall(function()
							instance.Parent = nil
						end)
					elseif instance:IsA("MeshPart") then
						_K.Util.Property.override(instance, "Material", Enum.Material.SmoothPlastic)
						_K.Util.Property.override(instance, "TextureID", "")
					elseif instance:IsA("BasePart") and not instance:IsA("Terrain") then
						_K.Util.Property.override(instance, "Material", Enum.Material.SmoothPlastic)
					end

					_K.Util.Defer.wait()
					if myRunId ~= runId then
						return
					end
				end
			end)
		end,
		env = function(_K)
			return { remote = _K.Remote.AntiLag }
		end,
		run = function(context, players)
			for _, player in players do
				context.env.remote:Fire(player, context.undo)
			end
		end,
	},
	{
		name = "fps",
		aliases = { "lag", "unlag", "unfps" },
		description = "Limits the frames per second of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose frames per second to limit.",
				shouldRequest = true,
			},
			{
				type = "number",
				name = "FPS",
				description = "The frames per second limit.",
				optional = true,
			},
		},
		envClient = function(_K)
			local connection
			local fps = 0

			local frameStart = 0
			local _ = _K.Service.Run.PreRender:Connect(function()
				frameStart = os.clock()
			end)

			local function lag()
				if not _K.LocalPlayer:GetAttribute("_KFPSLimit") then
					connection:Disconnect()
					return
				end

				local now = os.clock()
				local elapsed = now - frameStart
				local nextStep = now + (1 / fps :: number) - elapsed * 2
				repeat
				until os.clock() >= nextStep
			end

			local _ = _K.Remote.FPS:Connect(function(amount: number?)
				fps = math.max(1, amount or 32)
				if connection then
					connection:Disconnect()
				end
				connection = _K.Service.Run.Heartbeat:Connect(lag)
			end)
		end,
		env = function(_K)
			return { remote = _K.Remote.FPS }
		end,

		run = function(context, players, fps)
			local undo = context.undo or (not fps and context.alias == "fps")
			for _, player in players do
				if undo then
					player:SetAttribute("_KFPSLimit", nil)
					continue
				end
				player:SetAttribute("_KFPSLimit", true)
				context.env.remote:Fire(player, fps)
			end
		end,
	},
	{
		name = "lock",
		description = "Locks the character of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to lock.",
			},
		},

		run = function(context, players)
			for _, player in players do
				if not player.Character then
					continue
				end
				for _, descendant in player.Character:GetDescendants() do
					if descendant:IsA("BasePart") then
						descendant.Locked = true
					end
				end
			end
		end,
	},
	{
		name = "unlock",
		description = "Unlocks the character of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to unlock.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			for _, player in players do
				if not player.Character then
					continue
				end
				for _, descendant in player.Character:GetDescendants() do
					if descendant:IsA("BasePart") then
						descendant.Locked = false
					end
				end
			end
		end,
	},

	{
		name = "stun",
		aliases = { "disable" },
		description = "Stuns one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to stun.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			for _, player in players do
				if player.Character and player.Character:FindFirstChildOfClass("Humanoid") then
					player.Character:FindFirstChildOfClass("Humanoid").PlatformStand = true
				end
			end
		end,
	},
	{
		name = "unstun",
		aliases = { "undisable", "enable" },
		description = "Removes stun from one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to remove the stun from.",
			},
		},

		run = function(context, players)
			for _, player in players do
				if player.Character and player.Character:FindFirstChildOfClass("Humanoid") then
					player.Character:FindFirstChildOfClass("Humanoid").PlatformStand = false
				end
			end
		end,
	},

	{
		name = "bring",
		aliases = {},
		description = "Teleports one or more player(s) to you.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to bring.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			if not (context.fromPlayer and context.fromPlayer.Character) then
				return
			end
			for _, player in players do
				if player == context.fromPlayer then
					continue
				end
				context._K.Registry.commands.teleport.env.teleport(player.Character, context.fromPlayer.Character)
			end
		end,
	},
	{
		name = "to",
		aliases = { "goto" },
		description = "Teleports to a player.",
		args = {
			{
				type = "player # vector3",
				name = "Destination",
				description = "The player or position to teleport to.",
			},
		},

		run = function(context, target)
			if not (context.fromPlayer and context.fromPlayer.Character) then
				return
			end
			local destination = if typeof(target) == "Vector3" then target else target.Character
			context._K.Registry.commands.teleport.env.teleport(context.fromPlayer.Character, destination)
		end,
	},
	{
		name = "tp",
		aliases = { "teleport" },
		description = "Teleports one or more player(s) to another player.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to teleport.",
				shouldRequest = true,
			},
			{
				type = "player # vector3",
				name = "Destination",
				description = "The player or position to teleport to.",
			},
		},
		envClient = function(_K)
			local _ = _K.Remote.Teleport:Connect(function(cframe)
				local character = _K.LocalPlayer.Character
				if character then
					character:PivotTo(cframe)
				end
			end)
		end,
		env = function(_K)
			local remote = _K.Remote.Teleport
			return {
				remote = remote,
				teleport = function(from, to)
					if not (from and to) then
						return
					end

					-- prevent teleporting seats
					local humanoid = from:FindFirstChildOfClass("Humanoid")
					if humanoid then
						if humanoid.SeatPart then
							local weld = humanoid.SeatPart:FindFirstChild("SeatWeld")
							if weld then
								weld:Destroy()
							end
						end
						humanoid.Sit = false
					end

					-- reset velocity on teleport
					for _, v in from:GetDescendants() do
						if v:IsA("BasePart") then
							v.AssemblyLinearVelocity = Vector3.zero
							v.AssemblyAngularVelocity = Vector3.zero
						end
					end

					-- add a small offset to prevent clipping
					local cframe
					if typeof(to) == "Vector3" then
						cframe = CFrame.new(to) * from:GetPivot().Rotation
					else
						local offset = Vector3.new(
							(math.random(1, 2) - 1) * math.random(2, 4),
							0,
							(math.random(1, 2) - 1) * math.random(2, 4)
						)
						cframe = to:GetPivot() + offset
					end
					from:PivotTo(cframe)

					local player = _K.Service.Players:GetPlayerFromCharacter(from)
					if player then
						remote:Fire(player, cframe)
					end
				end,
			}
		end,
		run = function(context, players, target: Player | Vector3)
			local destination = if typeof(target) == "Vector3" then target else target.Character
			for _, player in players do
				context.env.teleport(player.Character, destination)
			end
		end,
	},
	{
		name = "join",
		description = "Join a player in the same game.",
		args = {
			{
				type = "userId",
				name = "UserId",
				description = "The UserId of the player to join.",
			},
		},

		run = function(context, userId)
			local Teleport = context._K.Service.Teleport
			local getPlace = Teleport.GetPlayerPlaceInstanceAsync
			local ok, samePlace, errorMessage, placeId, jobId = pcall(getPlace, Teleport, userId)
			if not ok then
				return errorMessage or samePlace
			end
			if samePlace then
				return "You're already in the same server!"
			end
			if not (placeId and jobId) then
				return errorMessage or "Couldn't find that user's server."
			end

			if context.fromPlayer then
				local options = Instance.new("TeleportOptions")
				options.ServerInstanceId = jobId
				context._K.Util.SafeTeleport(placeId, { context.fromPlayer }, options)
			end
			return
		end,
	},

	{
		name = "fov",
		aliases = { "unfov", "resetfov" },
		description = "Changes the field of view of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose field of view to change.",
				shouldRequest = true,
			},
			{
				type = "number",
				name = "Degrees",
				description = "The field of view in degrees.",
				optional = true,
			},
		},
		envClient = function(_K)
			local last
			local _ = _K.Remote.FOV:Connect(function(degrees)
				if degrees and not last then
					last = workspace.CurrentCamera.FieldOfView
				end
				if degrees or last then
					workspace.CurrentCamera.FieldOfView = math.clamp(degrees or last, 1, 120)
					if not degrees then
						last = nil
					end
				end
			end)
			return true
		end,
		env = function(_K)
			return {
				remote = _K.Remote.FOV,
			}
		end,

		run = function(context, players, degrees)
			for _, player in players do
				context.env.remote:Fire(player, if degrees == nil then nil else degrees)
			end
		end,
	},
	{
		name = "jump",
		description = "Makes one or more player(s) jump.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) who will jump.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			for _, player in players do
				if player.Character and player.Character:FindFirstChildOfClass("Humanoid") then
					player.Character:FindFirstChildOfClass("Humanoid").Jump = true
				end
			end
		end,
	},
	{
		name = "jumppower",
		description = "Changes the jump power of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose jump power to change.",
				shouldRequest = true,
			},
			{
				type = "number",
				name = "JumpPower",
				description = "The jump power to use.",
			},
		},

		run = function(context, players, jumpPower)
			for _, player in players do
				local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if not humanoid then
					continue
				end

				if humanoid.UseJumpPower then
					humanoid.JumpPower = jumpPower
				else
					humanoid.JumpHeight = jumpPower ^ 2 / (2 * workspace.Gravity)
				end
			end
		end,
	},
	{
		name = "starterjumppower",
		description = "Changes the jump power of one or more player(s) when they spawn.",
		args = {
			{
				type = "number",
				name = "JumpPower",
				description = "The jump power to use.",
				shouldRequest = true,
			},
		},

		run = function(context, walkSpeed: number)
			context._K.Service.StarterPlayer.CharacterJumpPower = walkSpeed
		end,
	},
	{
		name = "sit",
		description = "Makes one or more player(s) sit.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) who will sit.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			for _, player in players do
				if player.Character and player.Character:FindFirstChildOfClass("Humanoid") then
					player.Character:FindFirstChildOfClass("Humanoid").Sit = true
				end
			end
		end,
	},
	{
		name = "unsit",
		description = "Makes one or more player(s) stop sitting.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) who will stop sitting.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			for _, player in players do
				if player.Character and player.Character:FindFirstChildOfClass("Humanoid") then
					player.Character:FindFirstChildOfClass("Humanoid").Sit = false
				end
			end
		end,
	},
	{
		name = "speed",
		aliases = { "walkspeed" },
		description = "Changes the walkspeed of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose walkspeed to change.",
				shouldRequest = true,
			},
			{
				type = "number",
				name = "Speed",
				description = "The walkspeed to use.",
			},
		},

		run = function(context, players, walkSpeed: number)
			for _, player in players do
				if player.Character and player.Character:FindFirstChildOfClass("Humanoid") then
					player.Character:FindFirstChildOfClass("Humanoid").WalkSpeed = walkSpeed
				end
			end
		end,
	},
	{
		name = "starterspeed",
		aliases = { "starterwalkspeed" },
		description = "Changes the walkspeed of one or more player(s) when they spawn.",
		args = {
			{
				type = "number",
				name = "Speed",
				description = "The walkspeed to use.",
				shouldRequest = true,
			},
		},

		run = function(context, walkSpeed: number)
			context._K.Service.StarterPlayer.CharacterWalkSpeed = walkSpeed
		end,
	},
	{
		name = "vehiclespeed",
		aliases = {},
		description = "Changes the vehicle speed of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose vehicle speed to change.",
				shouldRequest = true,
			},
			{
				type = "number",
				name = "Speed",
				description = "The vehicle speed to use.",
			},
		},

		run = function(context, players, speed: number)
			setVehicleSeatProperty(players, "MaxSpeed", speed)
		end,
	},
	{
		name = "vehicletorque",
		aliases = {},
		description = "Changes the vehicle torque of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose vehicle torque to change.",
				shouldRequest = true,
			},
			{
				type = "number",
				name = "Torque",
				description = "The vehicle torque to use.",
			},
		},

		run = function(context, players, torque: number)
			setVehicleSeatProperty(players, "Torque", torque)
		end,
	},
	{
		name = "slopeangle",
		aliases = { "maxslopeangle" },
		description = "Changes the max slope angle of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose max slope angle to change.",
			},
			{
				type = "number",
				name = "MaxSlopeAngle",
				description = "The max slope angle to use.",
			},
		},

		run = function(context, players, maxSlopeAngle)
			for _, player in players do
				if player.Character and player.Character:FindFirstChildOfClass("Humanoid") then
					player.Character:FindFirstChildOfClass("Humanoid").MaxSlopeAngle = math.clamp(maxSlopeAngle, 0, 89)
				end
			end
		end,
	},
	{
		name = "starterslopeangle",
		aliases = { "startermaxslopeangle" },
		description = "Changes the starting max slope angle of one or more player(s) when they spawn.",
		args = {
			{
				type = "number",
				name = "MaxSlopeAngle",
				description = "The max slope angle to use.",
			},
		},

		run = function(context, maxSlopeAngle: number)
			context._K.Service.StarterPlayer.CharacterMaxSlopeAngle = math.clamp(maxSlopeAngle, 0, 89)
		end,
	},
	{
		name = "r6",
		aliases = { "r15" },
		description = "Changes the rig type of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose rig type to change.",
				shouldRequest = true,
			},
		},

		env = function(_K)
			return {
				apply = function(player: Player, rigType: Enum.HumanoidRigType)
					local character = player.Character
					local humanoid = character and character:FindFirstChildOfClass("Humanoid")
					local description = humanoid and humanoid:FindFirstChildOfClass("HumanoidDescription")
					if not description then
						return
					end

					-- TODO: save rig type as an attribute for application on spawn

					local rig = _K.Service.Players:CreateHumanoidModelFromDescription(description, rigType)
					rig:PivotTo(character:GetPivot())
					rig.Name = character.Name
					local rigHumanoid = rig:FindFirstChildOfClass("Humanoid")
					if rigHumanoid then
						local properties = {
							"CameraOffset",
							"DisplayName",
							"HealthDisplayDistance",
							"NameDisplayDistance",
							"UseJumpPower",
							"JumpPower",
							"WalkSpeed",
							"MaxSlopeAngle",
							"Health",
							"MaxHealth",
						}
						for _, property in properties do
							rigHumanoid[property] = humanoid[property]
						end
					end

					local StarterCharacterScripts = _K.Service.StarterPlayer:FindFirstChild("StarterCharacterScripts")

					if StarterCharacterScripts then
						for _, child in StarterCharacterScripts:GetChildren() do
							child:Clone().Parent = rig
						end
					end

					player.Character = rig
					_K.VIP.EffectHandler(rig)
					rig.Parent = workspace
					_K.Remote.Refresh:Fire(player)

					return rig
				end,
			}
		end,
		run = function(context, players)
			local rigType = if context.alias == "r6" then Enum.HumanoidRigType.R6 else Enum.HumanoidRigType.R15
			for _, player in players do
				context.env.apply(player, rigType)
			end
		end,
	},
	{
		name = "respawn",
		aliases = { "spawn" },
		description = "Respawns the character of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to respawn.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			for _, player in players do
				local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					humanoid:UnequipTools()
				end
				player:LoadCharacterAsync()
			end
		end,
	},
	{
		name = "refresh",
		aliases = { "re" },
		description = "Refreshes the character of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to refresh.",
				shouldRequest = true,
			},
		},

		env = function(_K)
			return { remote = _K.Remote.Refresh }
		end,

		envClient = function(_K)
			local lastCameraCFrame
			local _ = _K.Remote.Refresh:Connect(function()
				if lastCameraCFrame then
					workspace.CurrentCamera:GetPropertyChangedSignal("CFrame"):Wait()
					workspace.CurrentCamera.CFrame = lastCameraCFrame
				end
			end)

			local _ = _K.Service.Players.LocalPlayer.CharacterRemoving:Connect(function()
				lastCameraCFrame = workspace.CurrentCamera.CFrame
			end)
		end,

		run = function(context, players)
			for _, player in players do
				if player and player.Character then
					local old = player.Character:GetPivot()
					player:LoadCharacterAsync()
					player.Character:PivotTo(old)
					context.env.remote:Fire(player)
				end
			end
		end,
	},
	{
		name = "removelimbs",
		aliases = { "rlimbs" },
		description = "Removes the limbs of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose limbs to remove.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			for _, player in players do
				if not player.Character then
					continue
				end
				for _, instance in player.Character:GetChildren() do
					if string.find(instance.Name, "Arm$") or string.find(instance.Name, "Leg$") then
						instance:Destroy()
					end
				end
			end
		end,
	},
	{
		name = "removearms",
		aliases = { "rarms" },
		description = "Removes the arms of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose arms to remove.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			removeLimbs(players, "Arm$")
		end,
	},
	{
		name = "removelegs",
		aliases = { "rlegs" },
		description = "Removes the legs of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose legs to remove.",
				shouldRequest = true,
			},
		},

		run = function(context, players)
			removeLimbs(players, "Leg$")
		end,
	},

	{
		name = "buy",
		aliases = { "purchase" },
		description = "Prompts a purchase for one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to prompt.",
			},
			{
				type = "Enum.InfoType",
				name = "InfoType",
				description = "The Enum.InfoType of the purchase.",
				optional = true,
			},
			{
				type = "integer",
				name = "Identifier",
				description = "The identifier of the item to purchase.",
			},
		},

		env = function(_K)
			local MarketplaceService = _K.Service.Marketplace
			return {
				market = MarketplaceService,
				method = {
					[Enum.InfoType.Asset] = MarketplaceService.PromptPurchase,
					[Enum.InfoType.Bundle] = MarketplaceService.PromptBundlePurchase,
					[Enum.InfoType.GamePass] = MarketplaceService.PromptGamePassPurchase,
					[Enum.InfoType.Product] = MarketplaceService.PromptProductPurchase,
					[Enum.InfoType.Subscription] = MarketplaceService.PromptSubscriptionPurchase,
				},
			}
		end,

		run = function(context, players, infoType, id)
			if infoType == nil then
				infoType = Enum.InfoType.Asset
			end
			local method = context.env.method[infoType]
			if not method then
				return
			end
			if infoType == Enum.InfoType.Subscription then
				id = "EXP-" .. id
			end
			for _, player in players do
				local _ = pcall(method, context.env.market, player, id)
			end
		end,
	},
	{
		name = "has",
		aliases = { "owns" },
		description = "Checks if a player(s) owns an item.",
		args = {
			{
				type = "player",
				name = "Player",
				description = "The player to check ownership.",
			},
			{
				type = "Enum.InfoType",
				name = "InfoType",
				description = "The Enum.InfoType of the purchase.",
				optional = true,
			},
			{
				type = "integer",
				name = "Identifier",
				description = "The identifier of the item to purchase.",
			},
		},

		env = function(_K)
			local MarketplaceService = _K.Service.Marketplace
			return {
				market = MarketplaceService,
				method = {
					[Enum.InfoType.Asset] = MarketplaceService.PlayerOwnsAssetAsync,
					[Enum.InfoType.Bundle] = MarketplaceService.PlayerOwnsBundleAsync,
					[Enum.InfoType.GamePass] = MarketplaceService.UserOwnsGamePassAsync,
					[Enum.InfoType.Subscription] = MarketplaceService.GetUserSubscriptionStatusAsync,
				},
			}
		end,

		run = function(context, player, infoType, id)
			if infoType == nil then
				infoType = Enum.InfoType.Asset
			end
			local method = context.env.method[infoType]
			if not method then
				return
			end
			if infoType == Enum.InfoType.Subscription then
				id = "EXP-" .. id
			end
			local target = player
			if infoType == Enum.InfoType.GamePass then
				target = player.UserId
			end
			local ok, result = pcall(method, context.env.market, target, id)
			if infoType == Enum.InfoType.Subscription and result then
				result = result.IsSubscribed
			end
			if ok then
				context._K.Remote.Notify:Fire(context.fromPlayer, {
					From = player.UserId,
					Text = `<b>{if result
						then `<font color="#{context._K.Data.settings.themeValid:ToHex()}">Owns`
						else `<font color="#{context._K.Data.settings.themeInvalid:ToHex()}">DOES NOT own`}</font></b> {infoType.Name} {id}`,
				})
			end
			return
		end,
	},
	{
		name = "promptgroup",
		aliases = { "joingroup" },
		description = "Prompts one or more player(s) to join a group.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to prompt.",
			},
			{
				type = "integer",
				name = "Identifier",
				description = "The identifier of the group.",
			},
		},

		envClient = function(_K)
			local _ = _K.Remote.PromptJoinAsync:Connect(function(id: number)
				local _ = pcall(_K.Service.Group.PromptJoinAsync, _K.Service.Group, id)
			end)
		end,
		env = function(_K)
			return { remote = _K.Remote.PromptJoinAsync }
		end,

		run = function(context, players: { Player }, id: number)
			for _, player in players do
				context.env.remote:Fire(player, id)
			end
		end,
	},
	{
		name = "change",
		aliases = {},
		description = "Changes a leaderstat of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose leaderstat to change.",
			},
			{
				type = "rawString",
				name = "Stat",
				description = "The stat to change.",
			},
			{
				type = "rawString",
				name = "Value",
				description = "The value of the stat.",
			},
		},
		run = function(context, players, stat, value)
			stat = string.lower(stat)
			local filteredValue, cooldownError, matchedStat, appliedValue
			for _, player in players do
				local leaderstats = player:FindFirstChild("leaderstats")
				if not leaderstats then
					continue
				end
				for _, child in leaderstats:GetChildren() do
					if string.find(string.lower(child.Name), stat, 1, true) == 1 then
						if child:IsA("IntValue") or child:IsA("NumberValue") then
							local num = tonumber(value)
							if num then
								child.Value = num
								matchedStat, appliedValue = child.Name, tostring(child.Value)
							end
						elseif child:IsA("BoolValue") then
							local v = string.lower(value)
							child.Value = v ~= "false" and v ~= "nil" and v ~= "0" and v ~= "off"
							matchedStat, appliedValue = child.Name, tostring(child.Value)
						elseif child:IsA("StringValue") and not cooldownError then
							matchedStat = matchedStat or child.Name
							-- text stats are shown to everyone, so reserve cooldown before filtering when multi-user
							if not filteredValue then
								if not context.global then
									local okFilter, filteredList =
										context._K.Chat.filterBroadcast(context.from, { value }, false)
									if not okFilter then
										cooldownError = filteredList :: string
										continue
									end
									filteredValue = (filteredList :: { string })[1]
								else
									filteredValue = value
								end
							end
							child.Value = filteredValue
							appliedValue = filteredValue
						end
					end
				end
			end
			if matchedStat and context.args[2] then
				context.args[2].parsedArgs = { matchedStat }
				context.args[2].redactLog = false
			end
			if appliedValue ~= nil and context.args[3] then
				context.args[3].parsedArgs = { appliedValue }
				context.args[3].filtered = true
				context.args[3].redactLog = false
			end
			return cooldownError
		end,
	},
	{
		name = "resetstats",
		aliases = { "rs" },
		description = "Resets the stats of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose stats to reset.",
				shouldRequest = true,
			},
		},
		run = function(context, players)
			for _, player in players do
				local leaderstats = player:FindFirstChild("leaderstats")
				if not leaderstats then
					continue
				end
				for _, child in leaderstats:GetChildren() do
					if child:IsA("IntValue") or child:IsA("NumberValue") then
						child.Value = 0
					end
				end
			end
		end,
	},
	{
		name = "team",
		aliases = { "tm" },
		description = "Changes the team of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose teams to change.",
			},
			{
				type = "team",
				name = "Team",
				description = "The team to assign.",
				optional = true,
			},
		},
		run = function(context, players, team)
			for _, player in players do
				player.Team = team
			end
		end,
	},
	{
		name = "teamrespawn",
		aliases = { "tmrs", "trs", "teamrs" },
		description = "Changes the team of one or more player(s) and spawns them.",
		credit = { "Rie @Rietria" },
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose teams to change and spawn.",
			},
			{
				type = "team",
				name = "Team",
				description = "The team to assign.",
				optional = true,
			},
		},
		run = function(context, players, team)
			for _, player in players do
				player.Team = team
				player:LoadCharacterAsync()
			end
		end,
	},
	{
		name = "substitute",
		aliases = { "sub", "subteams", "switch", "switchteams" },
		description = "Switches the teams of 2 players and spawns them.",
		credit = { "Rie @Rietria" },
		args = {
			{
				type = "player",
				name = "Player1",
				description = "The first player to switch",
			},
			{
				type = "player",
				name = "Player2",
				description = "The second player to switch",
			},
		},
		run = function(context, player1, player2)
			player1.Team, player2.Team = player2.Team, player1.Team
			player1:LoadCharacterAsync()
			player2:LoadCharacterAsync()
		end,
	},
	{
		name = "randomizeteams",
		aliases = { "randomiseteams", "randomteams", "rteams", "rteam", "rt" },
		description = "Randomizes the team of one or more player(s) from a list of teams.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose teams to randomize.",
			},
			{
				type = "teams",
				name = "Random Teams",
				description = "The teams to randomly assign.",
				optional = true,
			},
		},
		run = function(context, players, teams)
			teams = context._K.Util.Table.shuffle(teams or context._K.Service.Teams:GetTeams())
			if #teams == 0 then
				return "No teams available."
			end
			for i, player in context._K.Util.Table.shuffle(players) do
				player.Team = teams[((i - 1) % #teams) + 1]
			end
		end,
	},
	{
		name = "createteam",
		aliases = { "cteam", "newteam" },
		description = "Creates a new team with the given name and color.",
		credit = {
			"Realistic @iiRealistic_Dev",
		},
		args = {
			{
				type = "rawString",
				name = "Name",
				description = "The name of the new team.",
			},
			{
				type = "color",
				name = "Color",
				optional = true,
				description = "The color of the new team.",
			},
			{
				type = "boolean",
				name = "AutoAssignable",
				optional = true,
				description = "If the new team is AutoAssignable.",
			},
		},
		run = function(context, name, color, autoAssignable)
			local escapeRichText = context._K.Util.String.escapeRichText
			local existingTeams = context._K.Service.Teams:GetTeams()
			local lowerName = string.lower(name)
			local usedColors = {}
			for _, existing in existingTeams do
				if string.lower(existing.Name) == lowerName then
					return `Team "{existing.Name}" already exists.`
				end
				usedColors[existing.TeamColor.Name] = existing
			end

			local brickColor: BrickColor?
			if color then
				local chosen = BrickColor.new(color)
				local conflict = usedColors[chosen.Name]
				if conflict then
					return `Team color "{chosen.Name}" is already in use by "{conflict.Name}".`
				end
				brickColor = chosen
			else
				local start = math.random(0, 127)
				for offset = 0, 127 do
					local candidate = BrickColor.palette((start + offset) % 128)
					if not usedColors[candidate.Name] then
						brickColor = candidate
						break
					end
				end
				if not brickColor then
					for i = 1, 1032 do
						local candidate = BrickColor.new(i)
						if not usedColors[candidate.Name] then
							brickColor = candidate
							break
						end
					end
				end
				if not brickColor then
					return "No unused team colors available."
				end
				color = brickColor.Color
			end

			if not context.global then
				local okFilter, filteredList = context._K.Chat.filterBroadcast(context.from, { name }, false)
				if not okFilter then
					return filteredList
				end
				name = (filteredList :: { string })[1]
				local filteredLower = string.lower(name)
				for _, existing in context._K.Service.Teams:GetTeams() do
					if string.lower(existing.Name) == filteredLower then
						return `Team "{existing.Name}" already exists.`
					end
				end
				if context.args[1] then
					context.args[1].parsedArgs = { name }
					context.args[1].filtered = true
				end
			end
			if context.args[1] then
				context.args[1].redactLog = false
			end

			local team = Instance.new("Team")
			team.Name = name
			team.TeamColor = brickColor
			if autoAssignable ~= nil then
				team.AutoAssignable = autoAssignable
			end
			team.Parent = context._K.Service.Teams

			context._K.Remote.Notify:Fire(context.fromPlayer, {
				From = "_K",
				Text = `<b>Created team:</b> <font color="#{color:ToHex()}">{escapeRichText(name)}</font>`,
			})
			return
		end,
	},
	{
		name = "editteam",
		aliases = { "eteam" },
		description = "Edits a team with the given name and color.",
		credit = {
			"Realistic @iiRealistic_Dev",
			"Kohl @Scripth",
		},
		args = {
			{
				type = "team",
				name = "Team",
				description = "The team to edit.",
			},
			{
				type = "rawString",
				name = "Name",
				description = "The new name of the team.",
			},
			{
				type = "color",
				name = "Color",
				optional = true,
				description = "The new color of the team.",
			},
			{
				type = "boolean",
				name = "AutoAssignable",
				optional = true,
				description = "If the team is AutoAssignable.",
			},
		},

		run = function(context, team, name, color, autoAssignable)
			local escapeRichText = context._K.Util.String.escapeRichText
			if team and context._K.Service.Teams:FindFirstChild(team.Name) then
				local lowerName = string.lower(name)
				local newBrickColor = if color ~= nil then BrickColor.new(color) else nil
				for _, existing in context._K.Service.Teams:GetTeams() do
					if existing ~= team then
						if string.lower(existing.Name) == lowerName then
							return `Team "{existing.Name}" already exists.`
						end
						if newBrickColor and existing.TeamColor.Name == newBrickColor.Name then
							return `Team color "{newBrickColor.Name}" is already in use by "{existing.Name}".`
						end
					end
				end

				if name ~= team.Name and not context.global then
					local okFilter, filteredList = context._K.Chat.filterBroadcast(context.from, { name }, false)
					if not okFilter then
						return filteredList
					end
					name = (filteredList :: { string })[1]
					local filteredLower = string.lower(name)
					for _, existing in context._K.Service.Teams:GetTeams() do
						if existing ~= team and string.lower(existing.Name) == filteredLower then
							return `Team "{existing.Name}" already exists.`
						end
					end
					if context.args[2] then
						context.args[2].parsedArgs = { name }
						context.args[2].filtered = true
					end
				end
				if context.args[2] then
					context.args[2].redactLog = false
				end

				local oldColor, oldName = team.TeamColor.Color, team.Name
				team.Name = name
				if newBrickColor then
					team.TeamColor = newBrickColor
				end
				if autoAssignable ~= nil then
					team.AutoAssignable = autoAssignable
				end
				local finalColor = team.TeamColor.Color

				context._K.Remote.Notify:Fire(context.fromPlayer, {
					From = "_K",
					Text = `<b>Edited team:</b> <font color="#{oldColor:ToHex()}">{escapeRichText(oldName)}</font> to <font color="#{finalColor:ToHex()}">{escapeRichText(
						name
					)}</font>`,
				})
			else
				local teamDesc = if team
					then ` <font color="#{team.TeamColor.Color:ToHex()}">{escapeRichText(team.Name)}</font>`
					else ""
				context._K.Remote.Notify:Fire(context.fromPlayer, {
					From = "_K",
					Text = `<b>Failed to edit team{if teamDesc ~= "" then ":" else "."}</b>{teamDesc}`,
				})
			end
			return
		end,
	},
	{
		name = "removeteam",
		aliases = { "delteam", "deleteteam" },
		description = "Removes a team with the given name.",
		credit = {
			"Realistic @iiRealistic_Dev",
		},
		args = {
			{
				type = "team",
				name = "Team",
				description = "The team to remove.",
			},
		},

		run = function(context, team)
			local escapeRichText = context._K.Util.String.escapeRichText
			if team and context._K.Service.Teams:FindFirstChild(team.Name) then
				local teamColorHex = team.TeamColor.Color:ToHex()
				local safeName = escapeRichText(team.Name)
				team:Destroy()
				context._K.Remote.Notify:Fire(context.fromPlayer, {
					From = "_K",
					Text = `<b>Removed team:</b> <font color="#{teamColorHex}">{safeName}</font>`,
				})
			else
				local teamDesc = if team
					then ` <font color="#{team.TeamColor.Color:ToHex()}">{escapeRichText(team.Name)}</font>`
					else ""
				context._K.Remote.Notify:Fire(context.fromPlayer, {
					From = "_K",
					Text = `<b>Failed to remove team{if teamDesc ~= "" then ":" else "."}</b>{teamDesc}`,
				})
			end
		end,
	},
	{
		name = "clearteams",
		aliases = { "ctm", "cleartm" },
		description = "Clears all teams.",
		credit = {
			"Realistic @iiRealistic_Dev",
		},
		run = function(context)
			for _, team in context._K.Service.Teams:GetTeams() do
				team:Destroy()
			end
			context._K.Remote.Notify:Fire(context.fromPlayer, {
				From = "_K",
				Text = "<b>Cleared all teams.</b>",
			})
		end,
	},
	{
		name = "collide",
		aliases = { "nocollide", "uncollide" },
		description = "Toggles collisions for one or more player(s) against other player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose collisions to toggle.",
			},
		},
		env = function(_K)
			local COLLISION_GROUP = "_KNoCollide"
			local registered, err = pcall(function()
				if not workspace:IsCollisionGroupRegistered(COLLISION_GROUP) then
					workspace:RegisterCollisionGroup(COLLISION_GROUP)
				end
				workspace:CollisionGroupSetCollidable(COLLISION_GROUP, COLLISION_GROUP, false)
			end)
			if not registered then
				warn(`Failed to register the {COLLISION_GROUP} collision group: {err}`)
			end

			return {
				setCollision = function(character: Model, collide: boolean)
					if not collide and not registered then
						return
					end
					for _, descendant in character:GetDescendants() do
						if descendant:IsA("BasePart") then
							if not descendant:GetAttribute("_KCollisionGroup") then
								descendant:SetAttribute("_KCollisionGroup", descendant.CollisionGroup)
							end
							descendant.CollisionGroup = if collide
								then descendant:GetAttribute("_KCollisionGroup") or "Default"
								else COLLISION_GROUP
							if collide then
								descendant:SetAttribute("_KCollisionGroup", nil)
							end
						end
					end
				end,
			}
		end,
		run = function(context, players: { Player })
			local collide = context.alias == "collide"
			for _, player in players do
				if player.Character then
					context.env.setCollision(player.Character, collide)
				end
			end
			context._K.Remote.Notify:Fire(context.fromPlayer, {
				From = "_K",
				Text = `<b>Collisions {collide and "enabled" or "disabled"} for the given player(s) or team(s).</b>`,
			})
		end,
	},
}
