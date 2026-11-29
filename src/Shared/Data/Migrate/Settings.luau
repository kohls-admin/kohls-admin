local Data = require(script.Parent.Parent:WaitForChild("Defaults"))

local function convertFont(font: Enum.Font | Font | string)
	return if type(font) == "string"
		then Font.new(font)
		elseif typeof(font) == "EnumItem" then Font.fromEnum(font)
		else font
end

local function never()
	return false
end

local function migrateSplitKey(splitKey: string)
	return if splitKey == "%s" then " " else splitKey
end

local MIGRATE = {
	defaultTheme = "theme",
	gameHubEnabled = "addToCharts",
	-- chat is only logged client-side
	saveChatLogs = never,
	splitKey = migrateSplitKey,
	themeFont = convertFont,
	themeFontMono = convertFont,
}

return function(settings)
	if type(settings.gamePassRoles) == "table" then
		if type(settings.gamepassRoles) == "table" then
			for id, roles in settings.gamePassRoles do
				if settings.gamepassRoles[id] == nil then
					settings.gamepassRoles[id] = roles
				end
			end
		else
			settings.gamepassRoles = settings.gamePassRoles
		end
		settings.gamePassRoles = nil
	end
	for key, value in MIGRATE do
		if settings[key] ~= nil then
			if type(value) == "function" then
				settings[key] = value(settings[key])
			elseif type(value) == "string" then
				settings[value] = settings[key]
				settings[key] = nil
				Data.Sync.settings[key] = Data.REMOVE
			end
		end
	end
end
