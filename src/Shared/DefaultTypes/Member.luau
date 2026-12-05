local _K = nil

local function sortPartials(a, b)
	return a.name < b.name or (a.name == b.name and a.id < b.id)
end

local function tryCandidates(self, lists, resolve)
	local targetLimits = self._K.Data.targetLimits
	local from = self.command.from
	local savedCount = targetLimits[from]
	local firstErr
	for _, list in lists do
		for _, candidate in list do
			targetLimits[from] = savedCount
			local target, err = resolve(candidate)
			if target then
				return target
			end
			if firstErr == nil then
				firstErr = err
			end
		end
	end
	targetLimits[from] = savedCount
	return nil, firstErr
end

local function parseMember(input: string, self: any): (string?, string?)
	local query = string.lower(input)
	local fromString = tostring(self.command.from)

	if input == "" or input == "me" and _K.Data.members[fromString] then
		return self._K.Auth.targetUserArgument(self, self.command.from, fromString)
	end

	local exactId = if _K.Data.members[input] then input elseif _K.Data.members[query] then query else nil
	if exactId then
		return self._K.Auth.targetUserArgument(self, tonumber(exactId) :: number, exactId)
	end

	local exacts, partials = {}, {}
	for id, member in _K.Data.members do
		-- names are fetched asynchronously, new members don't have one yet
		local name = string.lower(member.name or id)
		if id == query or name == query then
			table.insert(exacts, { name = name, id = id })
		elseif string.find(name, query, 1, true) == 1 then
			table.insert(partials, { name = name, id = id })
		end
	end

	if #exacts > 0 then
		table.sort(exacts, sortPartials)
		return tryCandidates(self, { exacts }, function(candidate)
			return self._K.Auth.targetUserArgument(self, tonumber(candidate.id) :: number, candidate.id)
		end)
	end
	if #partials > 0 then
		table.sort(partials, sortPartials)
		return tryCandidates(self, { partials }, function(candidate)
			return self._K.Auth.targetUserArgument(self, tonumber(candidate.id) :: number, candidate.id)
		end)
	end

	return nil, "Invalid member"
end

local function parseAll(arg, self)
	local feedback = {}
	local members = {}
	for id, member in _K.Data.members do
		local message
		member, message = self._K.Auth.targetUserArgument(self, tonumber(id) :: number, id)
		if member then
			table.insert(members, member)
		elseif not table.find(feedback, message) then
			table.insert(feedback, message)
		end
	end

	if #members > 0 then
		return members
	end

	return nil, #feedback > 0 and table.concat(feedback, "\n") or "No targetable member found"
end

local typeAll = {
	listable = true,
	transform = string.lower,
	validate = function(v, self)
		local ok, feedback = parseAll(v, self)
		return ok, feedback or "Invalid member"
	end,
	suggestions = { { { "*", "all" }, "*  [all] (Everyone)" } },
	parse = parseAll,
}

local function nameSort(a, b)
	return string.lower(a[1][1]) < string.lower(b[1][1])
end

local typeMember = {
	validate = parseMember,
	parse = parseMember,
	prefixes = {
		["^%*$"] = "allMembers",
		["^all$"] = "allMembers",
	},
	suggestions = function(text: string, from: number, definition)
		local names = { { { "*", "all" }, "*  [all] (Everyone)" } }
		local fromString = tostring(from)
		local rank = _K.Auth.getRank(from)
		local lowerRank = definition.lowerRank
			or (definition.shouldRequest and _K.Data.settings.commandRequests ~= false)

		for id, member in _K.Data.members do
			if id == fromString then
				continue
			end
			local memberRank = _K.Auth.getRank(tonumber(id) :: number)
			if from == _K.creatorId or not lowerRank or (fromString == id) or rank > memberRank then
				local name = member.name or id
				table.insert(names, { { name, id }, `{name} [{id}]` })
			end
		end

		table.sort(names, nameSort)

		local fromMember = _K.Data.members[fromString]
		if fromMember and not definition.ignoreSelf then
			local name = fromMember.name or fromString
			table.insert(names, 1, { { "me", name, fromString }, `me [{name}] [{from}]` })
		end

		return names
	end,
}

local typeMembers = {
	listable = true,
}

return function(context)
	_K = context
	_K.Registry.registerType("member", typeMember)
	_K.Registry.registerType("members", typeMembers, typeMember)
	_K.Registry.registerType("allMembers", typeAll)
end
