local _K

local function isSavedBan(ban: any): boolean
	return ban ~= nil and ban[3] ~= nil and (ban[3] < 0 or ban[3] > os.time())
end

local function canUnbanSaved(from: number): boolean
	return from == _K.Data.creatorId or (_K.Auth.hasPermission(from, "banasync") and _K.Auth.hasRestrictedRole(from))
end

local function canUnban(userId: string, ban: any, self: any)
	local from = self.command.from
	if (not ban or isSavedBan(ban)) and not canUnbanSaved(from) then
		return nil, "No permission to unban saved bans"
	end
	local numId = tonumber(userId)
	if not numId then
		return nil, "Invalid ban."
	end
	return self._K.Auth.targetUserArgument(self, numId, userId)
end

local function sortPartials(a, b)
	return a.key < b.key or (a.key == b.key and a.userId < b.userId)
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

local function parseBan(input, self)
	local query = string.lower(input)
	local exactId = if _K.Data.bans[input] then input elseif _K.Data.bans[query] then query else nil
	if exactId then
		return canUnban(exactId, _K.Data.bans[exactId], self)
	end
	local exacts, partials = {}, {}
	for userId, ban in _K.Data.bans do
		local name = ban[1]
		local lowerId = string.lower(userId)
		local lowerName = if name then string.lower(name) else nil
		if lowerId == query or lowerName == query then
			table.insert(exacts, {
				key = lowerName or lowerId,
				userId = userId,
				ban = ban,
			})
		elseif
			(lowerName and string.find(lowerName, query, 1, true) == 1) or string.find(lowerId, query, 1, true) == 1
		then
			table.insert(partials, {
				key = lowerName or lowerId,
				userId = userId,
				ban = ban,
			})
		end
	end
	if #exacts > 0 then
		table.sort(exacts, sortPartials)
		return tryCandidates(self, { exacts }, function(candidate)
			return canUnban(candidate.userId, candidate.ban, self)
		end)
	end
	if #partials > 0 then
		table.sort(partials, sortPartials)
		return tryCandidates(self, { partials }, function(candidate)
			return canUnban(candidate.userId, candidate.ban, self)
		end)
	end

	local userId = tonumber(input)
	if userId and userId > 0 and userId <= 2 ^ 53 and math.floor(userId) == userId then
		local key = tostring(userId)
		return canUnban(key, _K.Data.bans[key], self)
	end

	return nil, "Invalid ban."
end

local typeBan = {
	validate = parseBan,
	parse = parseBan,
	prefixes = {
		["^%*$"] = "allBans",
		["^all$"] = "allBans",
	},
	suggestions = function(text, from: number?)
		local names = { { { "*", "all" }, "*  [all] (Everyone)" } }
		local allowSaved = from == nil or canUnbanSaved(from)
		for userId, ban in _K.Data.bans do
			if not allowSaved and isSavedBan(ban) then
				continue
			end
			local name = ban[1]
			if name then
				table.insert(names, { { name, userId }, `{name} [{userId}]` })
			else
				table.insert(names, { userId, `UNKNOWN [{userId}]` })
			end
		end
		return names
	end,
}

local typeBans = {
	listable = true,
}

local function parseAll(arg, self)
	local feedback = {}
	local bans = {}
	for userId, ban in _K.Data.bans do
		local target, message = canUnban(userId, ban, self)
		if target then
			table.insert(bans, userId)
		elseif not table.find(feedback, message) then
			table.insert(feedback, message)
		end
	end

	if #bans > 0 then
		return bans
	end

	return nil, #feedback > 0 and table.concat(feedback, "\n") or "No targetable user found"
end

local typeAll = {
	listable = true,
	transform = string.lower,
	validate = function(v, self)
		local ok, feedback = parseAll(v, self)
		return ok, feedback or "Invalid ban"
	end,
	suggestions = { { { "*", "all" }, "*  [all] (Everyone)" } },
	parse = parseAll,
}

return function(context)
	_K = context
	_K.Registry.registerType("ban", typeBan)
	_K.Registry.registerType("bans", typeBans, typeBan)
	_K.Registry.registerType("allBans", typeAll)
end
