--!strict
-- Shared caller-framed argument validation helper across all Ouro public modules.
local hostDebugInfo: ((...any) -> ...any)? = if debug ~= nil and type(debug.info) == "function"
	then debug.info :: any
	else nil

local internalSources: { [string]: boolean } = {}

local function registerSource()
	if hostDebugInfo ~= nil then
		local src = hostDebugInfo(2, "s")
		if type(src) == "string" and #src > 0 then
			internalSources[src] = true
		end
	end
end

local function throw(msg: string, errLevel: number): never
	if errLevel <= 0 then
		return error(msg, 0)
	end
	local level = errLevel + 1
	if hostDebugInfo ~= nil then
		while true do
			local src = hostDebugInfo(level, "s")
			if type(src) ~= "string" or not internalSources[src] then
				break
			end
			level += 1
		end
	end
	return error(msg, level)
end

registerSource()

return table.freeze({
	registerSource = registerSource,
	throw = throw,
})
