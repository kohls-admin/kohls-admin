return function(context)
	local _K = context

	local function roleIdSort(a, b)
		return _K.Data.roles[a[1]]._rank > _K.Data.roles[b[1]]._rank
	end

	local function getEffectiveAuth(from: number, definition: any?): (boolean, number)
		if
			_K.IsClient
			and definition
			and definition.useRealRank
			and _K.LocalPlayer
			and from == _K.LocalPlayer.UserId
		then
			local viewas = _K.Registry and _K.Registry.commands and _K.Registry.commands.viewas
			if viewas and viewas.env and viewas.env.active and viewas.env.getRealAuth then
				return viewas.env.getRealAuth(from)
			end
		end
		return from == _K.creatorId, _K.Auth.getRank(from)
	end

	local function roleParse(input: string, self: any)
		local query = string.lower(input)
		local definition = self.definition
		local allowEveryone = definition and definition.allowEveryone == true
		local useRealRank = definition and definition.useRealRank == true
		local isCreator, rank = getEffectiveAuth(self.command.from, definition)
		local partial, partialLower
		for roleId, role in _K.Data.roles do
			if
				(role == _K.Data.roles.everyone and not allowEveryone)
				or not (isCreator or if useRealRank then rank >= role._rank else rank > role._rank)
			then
				continue
			end
			local lowerId = string.lower(roleId)
			if lowerId == query then
				return roleId
			elseif string.find(lowerId, query, 1, true) == 1 and (not partial or lowerId < partialLower) then
				partial = roleId
				partialLower = lowerId
			end
		end
		if partial then
			return partial
		end
		return nil, "Invalid role"
	end

	local typeRole = {
		validate = roleParse,
		parse = roleParse,
		suggestions = function(_text: string, from: number, definition: any?)
			local roles = {}
			local allowEveryone = definition and definition.allowEveryone == true
			local useRealRank = definition and definition.useRealRank == true
			local isCreator, rank = getEffectiveAuth(from, definition)
			for roleId, role in _K.Data.roles do
				if role == _K.Data.roles.everyone and not allowEveryone then
					continue
				end
				if isCreator or (if useRealRank then rank >= role._rank else rank > role._rank) then
					table.insert(roles, { roleId, nil, role })
				end
			end
			table.sort(roles, roleIdSort)
			return roles, _K.Data.roles
		end,
	}

	_K.Registry.registerType("role", typeRole)
	_K.Registry.registerType("roles", { listable = true }, typeRole)
end
