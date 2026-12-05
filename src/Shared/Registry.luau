local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Hook = require(script.Parent:WaitForChild("Hook"))
local Util = require(script.Parent:WaitForChild("Util"))
local Type = require(script.Parent:WaitForChild("Type"))

--- @class Registry
local Registry = {
	types = {} :: { [string]: Type.ArgumentType },
	commands = {} :: { [string]: Type.CommandDefinition },
	commandsList = {} :: { Type.CommandDefinition },
	commandNames = {} :: { string },
	aliases = {} :: { [string]: Type.CommandDefinition },
}

--- Makes an Enum argument type definition
function Registry.makeEnumType(typeName: string, enumItems: { EnumItem | string })
	local suggestions
	local function getSuggestions()
		if not suggestions then
			suggestions = Util.Suggest.new(enumItems)
		end
		return suggestions
	end
	return {
		displayName = typeName,
		validate = function(text)
			return Util.Suggest.query(text, getSuggestions())[1] ~= nil, `Invalid {typeName}`
		end,
		parse = function(text)
			return Util.Suggest.query(text, getSuggestions(), enumItems)[1][3]
		end,
		suggestions = function(text)
			return getSuggestions(), enumItems
		end,
	}
end

export type SequenceDefinition = {
	constructor: (...any) -> any,
	parse: (...any) -> any,
	transform: (string) -> any,
	validate: (any) -> boolean,
	prefixes: { [string]: string },
}

local function commandSort(a, b)
	if #a == #b then
		return a < b
	end
	return #a < #b
end

local commandNamesDirty = false
local commandNamesSortQueued = false

local function flushCommandNamesSort()
	commandNamesSortQueued = false
	if commandNamesDirty then
		commandNamesDirty = false
		table.sort(Registry.commandNames, commandSort)
	end
end

local function cacheCommandNames(command, oldCommand)
	local name = string.lower(command.name)
	if oldCommand then
		if oldCommand.aliases then
			for _, alias in oldCommand.aliases do
				local idx = table.find(Registry.commandNames, string.lower(alias :: string))
				if idx then
					table.remove(Registry.commandNames, idx)
				end
			end
		end
		if not table.find(Registry.commandNames, name) then
			table.insert(Registry.commandNames, name)
		end
	else
		table.insert(Registry.commandNames, name)
	end

	if command.aliases then
		for _, alias in command.aliases do
			alias = string.lower(alias :: string)
			table.insert(Registry.commandNames, alias)
		end
	end
	commandNamesDirty = true
	if not commandNamesSortQueued then
		commandNamesSortQueued = true
		task.defer(flushCommandNamesSort)
	end
end

--- Finds the command alias with the lowest Levenshtein distance to the provided alias.
function Registry.suggestCommandAlias(alias: string): string
	if commandNamesDirty then
		flushCommandNamesSort()
	end
	if #alias > 32 then
		alias = string.sub(alias, 1, 32)
	end
	local suggestedAlias = ""
	local lowestDistance = math.huge
	for _, commandAlias in Registry.commandNames do
		if math.abs(#alias - #commandAlias) >= lowestDistance then
			continue
		end
		local distance = Util.String.levenshteinDistance(alias, commandAlias)
		if distance < lowestDistance then
			lowestDistance = distance
			suggestedAlias = commandAlias
		end
		if distance == 0 then
			break
		end
	end

	return suggestedAlias
end

--- Makes an sequence argument type definition, useful for Color3, Vector3, etc
function Registry.makeSequenceType(definition: SequenceDefinition?)
	local options = definition or {}
	assert(options.parse ~= nil or options.constructor ~= nil, "Must provide one of: constructor, parse")

	options.transform = options.transform or function(...)
		return ...
	end
	options.validate = options.validate or function()
		return true
	end

	return {
		prefixes = options.prefixes,
		transform = function(text)
			local raw = string.split(text, ",")
			local out = {}
			for i = 1, #raw do
				local val = options.transform(raw[i])
				out[i] = val
				if val == nil then
					out.n = #raw
				end
			end
			return out
		end,
		validate = function(components)
			local count = components.n or #components
			local maxLen = options.length or options.Length
			if maxLen and count > maxLen then
				return false, `Maximum of {maxLen} values allowed in sequence`
			end
			for i = 1, maxLen or count do
				if i > count then
					break
				end
				local valid, reason = options.validate(components[i], i)
				if not valid then
					return false, reason
				end
			end
			return true
		end,
		parse = options.parse or function(components)
			return options.constructor(table.unpack(components, 1, components.n))
		end,
	}
end

--- Registers an argument type
function Registry.registerType(name: string, typeObject: Type.ArgumentType, override: Type.Dict?)
	assert(name and typeof(name) == "string", "Invalid type name: " .. typeof(name))
	assert(Registry.types[name] == nil, 'Type "' .. name .. '" already exists!')

	if override then
		Util.Table.merge(typeObject, override)
	end

	typeObject.name = name
	typeObject.displayName = typeObject.displayName or name
	Registry.types[name] = typeObject
end

--- Registers a command
function Registry.registerCommand(_K: any, commandObject: Type.CommandDefinition)
	if type(commandObject.name) ~= "string" then
		return -- invalid commandObject definition
	end
	local lowerName = string.lower(commandObject.name)
	local oldCommand = Registry.commands[lowerName]
	if oldCommand and string.lower(oldCommand.name) == lowerName then
		print("Overriding Kohl's Admin command: " .. lowerName)
		local index = table.find(Registry.commandsList, oldCommand)
		if index then
			if not commandObject.group then
				commandObject.group = oldCommand.group
			end
			Registry.commandsList[index] = commandObject
		end
		if oldCommand.aliases then
			for _, alias in oldCommand.aliases do
				Registry.commands[string.lower(alias :: string)] = nil
			end
		end
	elseif not oldCommand then
		table.insert(Registry.commandsList, commandObject)
	end

	local args: { Type.ArgumentDefinition } = commandObject.args or {}
	commandObject.args = args
	for _, arg in args do
		if Registry.types[arg.type] then
			continue
		end
		if string.find(arg.type, "Enum.", 1, true) == 1 then
			local argType = arg.type
			local ok, enum = pcall(function()
				return ((Enum :: unknown) :: { [string]: Enum })[string.sub(argType, 6)]
			end)

			if not ok and string.find(argType, "s$") then
				argType = string.sub(argType, 1, -2)
				ok, enum = pcall(function()
					return ((Enum :: unknown) :: { [string]: Enum })[string.sub(argType, 6)]
				end)
			end

			assert(ok, `Invalid Enum type: {arg.type}`)

			local enumType = Registry.makeEnumType(argType, enum:GetEnumItems())
			Registry.registerType(argType, enumType)
			Registry.registerType(argType .. "s", { listable = true }, enumType)
		elseif string.find(arg.type, "%S,%S") then
			local enumType = Registry.makeEnumType(arg.type, string.split(arg.type, ","))
			Registry.registerType(arg.type, enumType)
			Registry.registerType(arg.type .. "s", { listable = true }, enumType)
		end
	end

	if RunService:IsServer() and type(commandObject.env) == "function" then
		commandObject.env = commandObject.env(_K)
	elseif not RunService:IsServer() and type(commandObject.envClient) == "function" then
		commandObject.env = commandObject.envClient(_K)
	end

	Registry.commands[lowerName] = commandObject
	cacheCommandNames(commandObject, oldCommand)
	Hook.commandRegistered:Fire(commandObject)

	if commandObject.aliases then
		for _, alias in commandObject.aliases do
			alias = string.lower(alias)
			-- error if alias conflicts
			local conflict = Registry.commands[alias]
			assert(
				not conflict,
				`"{commandObject.name}" command alias "{alias}" conflicts with "{conflict and conflict.name}" command`
			)
			Registry.commands[alias] = commandObject
		end
	end
end

local aliases = Registry.aliases
function Registry.dashboardWindowEnv(tab: string)
	return function(_K: any)
		return setmetatable({}, {
			__index = function(self, key)
				if key ~= "window" or not (_K.UI and _K.client and _K.client.dashboard) then
					return nil
				end
				local window = _K.UI.new "Window" {
					Parent = _K.UI.LayerTopInset,
					Icon = "rbxassetid://71961243872230",
					Title = tab,
				}
				_K.UI.edit(window)({
					_Visible = function()
						if not window._instance.Visible and #_K.client.dashboard then
							_K.UI.edit(_K.client.dashboard.Tabs)({
								_K.client.dashboard[tab],
							})
						end
					end,
				})
				window._instance:GetPropertyChangedSignal("Visible"):Connect(function()
					if window._instance.Visible then
						_K.UI.notifyDisplayWatchers()
					end
				end)
				rawset(self, "window", window)
				return window
			end,
		})
	end
end

--- Registers a local command alias
function Registry.registerCommandAlias(_K: any, alias: string, command: string)
	if type(alias) ~= "string" or alias == "" or string.find(alias, "%s") then
		warn("Invalid command alias:", alias)
		return
	end
	if not string.find(alias, "^%w") then
		warn("Command alias should start with an alphanumeric character:", alias)
	end
	local lowerAlias = string.lower(alias)
	local oldAlias = aliases[lowerAlias]
	if not oldAlias and Registry.commands[lowerAlias] then
		warn("Command alias already exists")
		return
	end

	local commandObject: Type.CommandDefinition = {
		name = alias,
		aliases = {},
		description = `Alias of "{command}"`,
		group = "Utility",
		args = {},
		runClient = function(context)
			local userId = if Players.LocalPlayer then Players.LocalPlayer.UserId else context.from
			local prefix = context._K.getCommandPrefix(userId)
			local trimmed = Util.String.trimStart(command)
			local function matchesLeadingPrefix(cand: string): boolean
				if cand == "" or string.sub(trimmed, 1, #cand) ~= cand then
					return false
				end
				if not string.find(cand, "%w$") then
					return true
				end
				local nextByte = string.sub(trimmed, #cand + 1, #cand + 1)
				if nextByte == "" or not string.find(nextByte, "^%w") then
					return true
				end
				local firstWord = string.match(trimmed, "^([^%s]+)")
				if firstWord and Registry.commands[string.lower(firstWord)] then
					return false
				end
				local restWord = string.match(string.sub(trimmed, #cand + 1), "^([^%s]+)")
				return restWord ~= nil and Registry.commands[string.lower(restWord)] ~= nil
			end
			local hasPrefix = matchesLeadingPrefix(prefix)
			if not hasPrefix and context._K.Data and type(context._K.Data.settings.prefix) == "table" then
				for _, configuredPrefix in context._K.Data.settings.prefix do
					if matchesLeadingPrefix(configuredPrefix) then
						hasPrefix = true
						break
					end
				end
			end
			if not hasPrefix and context._K.Data and type(context._K.Data.defaultSettings.prefix) == "table" then
				for _, defaultPrefix in context._K.Data.defaultSettings.prefix do
					if matchesLeadingPrefix(defaultPrefix) then
						trimmed = string.sub(trimmed, #defaultPrefix + 1)
						break
					end
				end
			end
			context._K.Process.runCommands(context._K, userId, if hasPrefix then trimmed else `{prefix}{trimmed}`)
		end,
	}
	aliases[lowerAlias] = commandObject
	Registry.registerCommand(_K, commandObject)
end

--- Registers a list of commands with the module name as the command group
function Registry.registerCommandModule(_K: any, commandModule: ModuleScript)
	local moduleResult = require(commandModule)
	local moduleList = #moduleResult > 0 and commandModule.Name
	local commandList = if moduleList then moduleResult else { moduleResult }

	for _, commandObject in commandList do
		if not commandObject.group then
			commandObject.group = commandModule.Name
		end
		Registry.registerCommand(_K, commandObject)
	end
end

return Registry
