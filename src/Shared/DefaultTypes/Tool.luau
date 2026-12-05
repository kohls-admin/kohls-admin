local _K
local tools = {}

local function getFromUserId(argument: any): number?
	if type(argument) == "number" then
		return argument
	end
	if type(argument) == "table" and argument.command then
		return argument.command.from
	end
	return nil
end

local function getRestrictedRoles(tool: Tool | HopperBin): ({ string }, boolean)
	local value = tool:GetAttribute("_K_Roles")
	if value == nil then
		value = tool:GetAttribute("KohlRoles")
	end
	if type(value) ~= "string" or not string.find(value, "%S") then
		return {}, false
	end

	local roles = {}
	for token in string.gmatch(value, "[^,]+") do
		local trimmed = string.match(token, "^%s*(.-)%s*$")
		if not trimmed or trimmed == "" then
			continue
		end
		local resolved = _K.Auth.resolveRoleId(trimmed, true)
		if resolved then
			if not table.find(roles, resolved) then
				table.insert(roles, resolved)
			end
			continue
		end
		local lowered = string.lower(trimmed)
		for roleId, role in _K.Data.roles do
			if string.lower(roleId) == lowered or (role.name and string.lower(role.name) == lowered) then
				if not table.find(roles, roleId) then
					table.insert(roles, roleId)
				end
				break
			end
		end
	end
	return roles, true
end

local function canUseTool(userId: number, tool: Tool | HopperBin): boolean
	local roles, restricted = getRestrictedRoles(tool)
	if not restricted then
		return true
	end
	if _K.Auth.hasPermission(userId, "admin") then
		return true
	end
	if table.find(roles, "everyone") then
		return true
	end
	local member = _K.Data.members[tostring(userId)]
	if member and member.roles then
		for _, roleId in member.roles do
			local resolved = _K.Auth.resolveRoleId(roleId, true) or roleId
			if table.find(roles, resolved) then
				return true
			end
		end
	end
	local freeAdmin = _K.Data.settings and _K.Data.settings.freeAdmin
	if freeAdmin then
		for _, roleId in freeAdmin do
			local resolved = _K.Auth.resolveRoleId(roleId, true) or roleId
			if table.find(roles, resolved) then
				return true
			end
		end
	end
	return false
end

local typeTool = {
	validate = function(input: string, argument: any): (boolean, string?)
		local query = string.lower(input)
		local from = if _K.IsServer then getFromUserId(argument) else nil
		for _, tool in tools do
			if string.lower(tool.Name) == query then
				if from ~= nil and not canUseTool(from, tool) then
					return false, "You do not have access to this tool"
				end
				return true
			end
		end
		local blocked = false
		for _, tool in tools do
			if string.find(string.lower(tool.Name), query, 1, true) == 1 then
				if from ~= nil and not canUseTool(from, tool) then
					blocked = true
					continue
				end
				return true
			end
		end
		if blocked then
			return false, "You do not have access to this tool"
		end
		return false, "Invalid tool"
	end,
	parse = function(input: string, argument: any): Tool | HopperBin
		local query = string.lower(input)
		local from = if _K.IsServer then getFromUserId(argument) else nil
		for _, tool in tools do
			if string.lower(tool.Name) == query then
				if from ~= nil and not canUseTool(from, tool) then
					error("You do not have access to this tool")
				end
				return tool
			end
		end
		local blocked = false
		for _, tool in tools do
			if string.find(string.lower(tool.Name), query, 1, true) == 1 then
				if from ~= nil and not canUseTool(from, tool) then
					blocked = true
					continue
				end
				return tool
			end
		end
		if blocked then
			error("You do not have access to this tool")
		end
		error("Invalid tool value")
	end,
	suggestions = function(text: string, from: number)
		local list: { any } = tools
		if _K.IsServer then
			list = {}
			for _, tool in tools do
				if canUseTool(from, tool) then
					table.insert(list, tool)
				end
			end
			if #list > 0 then
				table.insert(list, 1, { Name = "all" })
			end
		end
		local names: { any }, instances = _K.Util.Suggest.new(list)
		if names[1] == "all" then
			if #names > 1 then
				names[1] = { "all", "all (All Tools)" }
			else
				return {}, instances
			end
		end
		return names, instances
	end,
	prefixes = { ["^all$"] = "allTools" },
}

local function allParse(_, argument: any)
	local from = if _K.IsServer then getFromUserId(argument) else nil
	local available = tools
	if from ~= nil then
		available = {}
		for _, tool in tools do
			if canUseTool(from, tool) then
				table.insert(available, tool)
			end
		end
	end
	return #available > 0 and available, "No valid tool found"
end

local typeAllTools = {
	listable = true,
	transform = string.lower,
	validate = allParse,
	parse = allParse,
	suggestions = { { "all", "all (All Tools)" } },
}

return function(context)
	_K = context

	if _K.IsServer then
		local function sortName(a, b)
			return a.Name < b.Name
		end

		local SYNC_TOOL_COMMANDS = { "tools", "give", "startergive", "starterremove" }

		local function canSyncTools(userId: number): boolean
			for _, name in SYNC_TOOL_COMMANDS do
				local command = _K.Registry.commands[name]
				if command and _K.Auth.hasCommand(userId, command) then
					return true
				end
			end
			return false
		end

		local function getToolData(player: Player)
			local toolData = {}
			for _, tool in tools do
				if canUseTool(player.UserId, tool) then
					table.insert(toolData, { Name = tool.Name })
				end
			end
			return toolData
		end

		local function syncTools(player: Player, clearIfUnauthorized: boolean?)
			if not _K.Data.roles then
				return
			end
			if canSyncTools(player.UserId) then
				_K.Remote.Tools:Fire(player, getToolData(player))
			elseif clearIfUnauthorized then
				_K.Remote.Tools:Fire(player, {})
			end
		end

		local function refreshTools(broadcast: boolean?)
			table.sort(tools, sortName)
			if broadcast and _K.ready then
				for _, player in _K.Service.Players:GetPlayers() do
					syncTools(player)
				end
			end
		end

		local debounceRefresh = _K.Util.Function.debounce(0.2, refreshTools)

		local function shouldIgnore(object)
			if object == nil then
				return
			end
			if object:HasTag("_K_Ignore") then
				return true
			end
			return shouldIgnore(object.Parent)
		end

		local function onToolRolesChanged()
			debounceRefresh(true)
		end

		local function addTool(tool)
			if not (tool:IsA("Tool") or tool:IsA("HopperBin")) or shouldIgnore(tool) then
				return
			end
			for _, existingTool in tools do
				if existingTool.Name == tool.Name then
					return
				end
			end
			table.insert(tools, tool)
			debounceRefresh(_K.ready)
			local _rolesAttr = tool:GetAttributeChangedSignal("_K_Roles"):Connect(onToolRolesChanged)
			local _kohlRolesAttr = tool:GetAttributeChangedSignal("KohlRoles"):Connect(onToolRolesChanged)
			local _destroying = tool.Destroying:Once(function()
				local idx = table.find(tools, tool)
				if idx then
					table.remove(tools, idx)
					debounceRefresh(true)
				end
			end)
		end

		local function registerSource(source)
			for _, tool in source:GetDescendants() do
				addTool(tool)
			end
			local _ = source.DescendantAdded:Connect(addTool)
		end

		registerSource(_K.Service.Lighting)
		registerSource(_K.Service.ReplicatedStorage)
		registerSource(_K.Service.ServerStorage)
		registerSource(_K.Service.StarterPack)

		local _ = _K.Remote.Tools:Connect(function(player)
			syncTools(player)
		end)
		local _roleAdded = _K.Hook.roleAdded:Connect(function(userId: number)
			local player = _K.Service.Players:GetPlayerByUserId(userId)
			if player then
				syncTools(player)
			end
		end)
		local _roleRemoved = _K.Hook.roleRemoved:Connect(function(userId: number)
			local player = _K.Service.Players:GetPlayerByUserId(userId)
			if player then
				syncTools(player, true)
			end
		end)

		task.spawn(function()
			if not _K.ready then
				_K.Hook.init:Wait()
			end
			table.sort(tools, sortName)
			for _, player in _K.Service.Players:GetPlayers() do
				syncTools(player)
			end
		end)
	else -- Client
		local _ = _K.Remote.Tools:Connect(function(toolData)
			tools = toolData
			_K.tools = tools
			table.insert(tools, 1, { Name = "all" })
			local toolsCmd = _K.Registry.commands.tools
			if toolsCmd and toolsCmd.env and toolsCmd.env.refreshTools then
				toolsCmd.env.refreshTools()
			end
		end)
		_K.Remote.Tools:Fire()
	end

	_K.Registry.registerType("tool", typeTool)
	_K.Registry.registerType("tools", { listable = true }, typeTool)
	_K.Registry.registerType("allTools", typeAllTools)
end
