local _K
local tools = {}

local function getRestrictedRoles(tool: Tool): ({ string }, boolean)
	local value = tool:GetAttribute("KohlRoles")
	if type(value) ~= "string" or not string.find(value, "%S") then
		return {}, false
	end

	local roles = {}
	for name in string.gmatch(value, "[^,]+") do
		local trimmed = string.match(name, "^%s*(.-)%s*$")
		name = string.lower(trimmed or "")
		for roleId, role in _K.Data.roles do
			if string.lower(roleId) == name or string.lower(role.name) == name then
				table.insert(roles, roleId)
				break
			end
		end
	end
	return roles, true
end

local function canUseTool(userId: number, tool: Tool): boolean
	local roles, restricted = getRestrictedRoles(tool)
	if not restricted then
		return true
	end
	local member = _K.Data.members[tostring(userId)]
	if not member then
		return false
	end
	for _, roleId in roles do
		if member.roles and table.find(member.roles, roleId) then
			return true
		end
	end
	return false
end

local typeTool = {
	validate = function(input: string, argument: any): (boolean, string?)
		local query = string.lower(input)
		for _, tool in tools do
			if string.find(string.lower(tool.Name), query, 1, true) == 1 then
				if _K.IsServer and not canUseTool(argument.command.from, tool) then
					return false, "You do not have access to this tool"
				end
				return true
			end
		end
		return false, "Invalid tool"
	end,
	parse = function(input: string, argument: any): Tool
		local query = string.lower(input)
		for _, tool in tools do
			if string.lower(tool.Name) == query then
				if _K.IsServer and not canUseTool(argument.command.from, tool) then
					error("You do not have access to this tool")
				end
				return tool
			end
		end
		for _, tool in tools do
			if string.find(string.lower(tool.Name), query, 1, true) == 1 then
				if _K.IsServer and not canUseTool(argument.command.from, tool) then
					error("You do not have access to this tool")
				end
				return tool
			end
		end
		error("Invalid tool value")
	end,
	suggestions = function(text: string, from: number)
		return _K.Util.Suggest.new(tools)
	end,
	prefixes = { ["^all$"] = "allTools" },
}

local function allParse(_, argument)
	local available = tools
	if _K.IsServer then
		available = {}
		for _, tool in tools do
			if canUseTool(argument.command.from, tool) then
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
}

return function(context)
	_K = context

	if _K.IsServer then
		local function sortName(a, b)
			return a.Name < b.Name
		end

		local debounceSort = _K.Util.Function.debounce(0.2, table.sort)

		local function shouldIgnore(object)
			if object == nil then
				return
			end
			if object:HasTag("_K_Ignore") then
				return true
			end
			return shouldIgnore(object.Parent)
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
			debounceSort(tools, sortName)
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

		local function getToolData(player: Player)
			local toolData = {}
			for _, tool in tools do
				if canUseTool(player.UserId, tool) then
					table.insert(toolData, { Name = tool.Name })
				end
			end
			return toolData
		end

		local function syncTools(player: Player)
			if _K.Auth.hasCommand(player.UserId, "tools") then
				_K.Remote.Tools:Fire(player, getToolData(player))
			end
		end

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
				syncTools(player)
			end
		end)

		task.spawn(function()
			if not _K.ready then
				_K.Hook.init:Wait()
			end
			for _, player in _K.Service.Players:GetPlayers() do
				syncTools(player)
			end
		end)
	else -- Client
		local _ = _K.Remote.Tools:Connect(function(toolData)
			tools = toolData
			_K.tools = tools
			table.insert(tools, 1, { Name = "all" })
		end)
		_K.Remote.Tools:Fire()
	end

	_K.Registry.registerType("tool", typeTool)
	_K.Registry.registerType("tools", { listable = true }, typeTool)
	_K.Registry.registerType("allTools", typeAllTools)
end