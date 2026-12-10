local UI = require(script.Parent:WaitForChild("UI"))

local Settings = { _K = nil }
Settings.__index = Settings

type GradientColorConfig = {
	key: string,
	label: string,
	startTooltip: string,
	toggleSetting: string,
	toggleTooltip: string,
	angleKey: string,
	angleSetting: string,
	angleTooltip: string,
	stopTooltip: string,
}

local GRADIENT_COLOR_CONFIGS: { [string]: GradientColorConfig } = {
	Border = {
		key = "Border",
		label = "UI Borders",
		startTooltip = "Border Color Start",
		toggleSetting = "themeStrokeEnabled",
		toggleTooltip = "Toggle UI Borders",
		angleKey = "BorderAngle",
		angleSetting = "themeBorderAngle",
		angleTooltip = "Border Rotation",
		stopTooltip = "Border Color Stop",
	},
	BackgroundGradient = {
		key = "BackgroundGradient",
		label = "Background Gradient",
		startTooltip = "Gradient Color Start",
		toggleSetting = "themeBackgroundGradientEnabled",
		toggleTooltip = "Toggle Background Gradients",
		angleKey = "BackgroundGradientAngle",
		angleSetting = "themeBackgroundGradientAngle",
		angleTooltip = "Gradient Rotation",
		stopTooltip = "Gradient Color Stop",
	},
}

local function addGradientColorControls(
	_K: any,
	listItem: any,
	color: any,
	config: GradientColorConfig,
	inputSize: any,
	change: (key: string, value: any, current: any?, skipCustomCheck: boolean?) -> ()
)
	listItem.Text(config.label)
	UI.new "Tooltip" { Parent = color, Text = config.startTooltip }
	local toggleSignal = _K.client.settings[config.toggleSetting]
	UI.new "Switch" {
		Parent = listItem,
		LayoutOrder = -1,
		Value = function()
			return toggleSignal()
		end,
		UI.new "Tooltip" { Text = config.toggleTooltip },
		[UI.Hook] = {
			Value = function(value)
				change(config.toggleSetting, value, toggleSignal)
			end,
		},
	}
	local angleSignal = UI.Theme[config.angleKey]
	local input = UI.new "Input" {
		Parent = listItem,
		LayoutOrder = 0,
		FontFace = UI.Theme.FontMono,
		FontSize = UI.Theme.FontSize,
		Size = inputSize,
		MaxChars = 5,
		NumberOnly = true,
		NumberRange = NumberRange.new(-360, 360),
		Placeholder = "",
		Value = function()
			return angleSignal()
		end,
		[UI.Hook] = {
			Value = function(value)
				local number = tonumber(value)
				if not number or math.abs(number - angleSignal:peek()) < 0.001 then
					return
				end
				change(config.angleSetting, number)
			end,
		},
	}
	UI.new "Tooltip" { Parent = input._displayLabel, Text = config.angleTooltip }
	UI.new "Color" {
		Parent = listItem,
		LayoutOrder = 2,
		Value = function()
			return UI.Theme[config.key .. "Stop"]()
		end,
		UI.new "Tooltip" { Text = config.stopTooltip },
		[UI.Hook] = {
			Value = function(value)
				change("theme" .. config.key .. "Stop", value)
			end,
		},
	}
end

local function buildAdminSection(ctx: any)
	local _K = ctx._K
	local addItem = ctx.addItem
	local rankItem = ctx.rankItem
	local switchItem = ctx.switchItem
	local change = ctx.change
	local inputSize = ctx.inputSize
	local reservedPrefixes = ctx.reservedPrefixes
	local rankChoices = ctx.rankChoices
	local disabledRankChoice = ctx.disabledRankChoice
	local freeAdminCache = ctx.freeAdminCache
	local authRevision = ctx.authRevision

	local adminLineItems: { any } = { Name = "Admin" }
	addItem(adminLineItems, function()
		return UI.new "ListItem" {
			Text = "Command Prefix",
			Tooltip = "The character to trigger a command.",
			UI.new "Input" {
				FontFace = UI.Theme.FontMono,
				FontSize = UI.Theme.FontSize,
				Size = inputSize,
				Placeholder = ";",
				MaxChars = 1,
				Value = function()
					return _K.client.settings.prefix()[1]
				end,
				Validate = function(text)
					return not (text == "" or table.find(reservedPrefixes, text))
				end,

				[UI.Hook] = {
					Value = function(value)
						local currentPrefixes = _K.client.settings.prefix:peek()
						if value == currentPrefixes[1] then
							return
						end
						local newPrefixes = { value }
						for i, prefix in currentPrefixes do
							if i > 1 and prefix ~= value then
								table.insert(newPrefixes, prefix)
							end
						end
						change("prefix", newPrefixes, _K.client.settings.prefix)
					end,
				},
			},
		}
	end)
	addItem(adminLineItems, function()
		return UI.new "ListItem" {
			Text = "Free Admin",
			Tooltip = "🚨 Role given to every player who joins",
			UI.new "Select" {
				Lazy = true,
				Value = function()
					local freeAdmin = _K.client.settings.freeAdmin and _K.client.settings.freeAdmin()
					local resolved = if type(freeAdmin) == "table" and freeAdmin[1]
						then _K.Auth.resolveRoleId(freeAdmin[1], true)
						else nil
					return (resolved and _K.Data.roles[resolved]) or disabledRankChoice
				end,
				Choices = rankChoices,
				[UI.Hook] = {
					Value = function(value)
						local roleId = value._key
						value = freeAdminCache[roleId]
						if not value then
							value = { roleId }
							if roleId ~= nil then
								freeAdminCache[roleId] = value
							end
						end

						local freeAdmin = _K.client.settings.freeAdmin and _K.client.settings.freeAdmin:peek()
						local resolved = if type(freeAdmin) == "table" and freeAdmin[1]
							then _K.Auth.resolveRoleId(freeAdmin[1], true)
							else nil
						local current = (resolved and _K.Data.roles[resolved]) or disabledRankChoice

						if roleId == current._key then
							return
						end

						change("freeAdmin", value)
						if _K.client.settings.freeAdmin then
							_K.client.settings.freeAdmin(
								_K.Util.Table.merge(table.clone(_K.Data.defaultSettings.freeAdmin or {}), value)
							)
						end
					end,
				},
			},
		}
	end)
	addItem(adminLineItems, function()
		return rankItem("commandBarRank", "Command Bar Rank", "Minimum role to use the Command Bar")
	end)
	addItem(adminLineItems, function()
		return rankItem("dashboardRank", "Dashboard Rank", "Minimum role to use the Dashboard", function()
			if _K.client.settings.dashboardRank() == false then
				_K.Process.runCommands(_K, _K.LocalPlayer.UserId, ";settings")
			end
		end)
	end)
	addItem(adminLineItems, function()
		return rankItem("commandsButtonRank", "Commands Button Rank", "Minimum role to show the Commands Button")
	end)
	addItem(adminLineItems, function()
		return rankItem("dashboardButtonRank", "Dashboard Button Rank", "Minimum role to show the Dashboard Button")
	end)
	addItem(adminLineItems, function()
		return rankItem(
			"joinNotificationRank",
			"Join Notification Rank",
			"Minimum role to show the default join notification"
		)
	end)
	addItem(adminLineItems, function()
		return switchItem(
			"addToCharts",
			"Add Game to Charts",
			"Adds the game to a list of games using Kohl's Admin, check About for details."
		)
	end)
	addItem(adminLineItems, function()
		return switchItem(
			"vip",
			"Global VIP Features",
			"Toggles VIP features for the admin.\n<b>Required if game is added to charts!</b>"
		)
	end)
	addItem(adminLineItems, function()
		return UI.new "ListItem" {
			Text = "Creator Affiliate Revenue",
			Tooltip = "You earn 40% of Robux spent on Kohl's Admin VIP, animated UGC, Theme Sets, and Emotes purchased inside your experience. Active automatically while Global VIP Features is enabled — no Roblox Third-Party Sales setting required.",
			Visible = function()
				if _K.client.rank then
					_K.client.rank()
				end
				authRevision()
				return _K.LocalPlayer.UserId == _K.creatorId or _K.Auth.hasPermission(_K.LocalPlayer.UserId, "settings")
			end,
			UI.new "TextLabel" {
				AutoLocalize = false,
				AutomaticSize = Enum.AutomaticSize.XY,
				BackgroundTransparency = 1,
				FontFace = UI.Theme.FontMono,
				TextSize = UI.Theme.FontSizeSmall,
				TextColor3 = function()
					return if _K.client.settings.vip()
						then Color3.fromRGB(80, 220, 120)
						else Color3.fromRGB(255, 180, 70)
				end,
				Text = function()
					return if _K.client.settings.vip() then "<b>40% Cut Active</b>" else "<b>Paused (VIP off)</b>"
				end,
				RichText = true,
			},
		}
	end)
	addItem(adminLineItems, function()
		return switchItem(
			"marketAnnouncements",
			"New Item Announcements",
			"Tells each player once when a new Kohl item reaches the Market tab.\n<b>Needs Global VIP Features.</b>"
		)
	end)
	addItem(adminLineItems, function()
		return switchItem(
			"cosmeticDiscovery",
			"Cosmetic & Emote Discovery",
			"Allows players to discover and join synced emotes.\n<b>Needs Global VIP Features.</b>"
		)
	end)
	addItem(adminLineItems, function()
		return switchItem("chatCommands", "Chat Commands", "Toggle commands via chat")
	end)
	addItem(adminLineItems, function()
		return switchItem(
			"chatCommandsNotification",
			"Chat Commands Notification",
			"Shows users a notification to purchase VIP (non-abusable) chat commands on join, 40% of the purchase goes to the game creator."
		)
	end)
	addItem(adminLineItems, function()
		return switchItem(
			"commandRequests",
			"Command Requests",
			"Toggle commands requests on same or higher rank users"
		)
	end)
	addItem(adminLineItems, function()
		return switchItem(
			"onlyShowUsableCommands",
			"Only Show Usable Commands",
			"Show only purchasable/usable commands"
		)
	end)
	addItem(adminLineItems, function()
		return switchItem(
			"getKohlsAdminPopup",
			"Get Kohl's Admin Popup",
			"Shows users a popup after using a few commands to get the Kohl's Admin model"
		)
	end)
	addItem(adminLineItems, function()
		return switchItem(
			"wrongPrefixWarning",
			"Wrong Prefix Warning",
			"Warns users when the wrong command prefix is used"
		)
	end)
	addItem(adminLineItems, function()
		return switchItem("saveLogs", "Save Logs", "Toggle the saving and syncing of logs across servers")
	end)
	addItem(adminLineItems, function()
		return switchItem(
			"saveLogsForAllRoles",
			"Save Logs For All Roles",
			"Toggle the saving and syncing of command logs for all roles, instead of only logging non-purchasable restricted roles"
		)
	end)
	return adminLineItems
end

local function buildLocalSection(ctx: any)
	local _K = ctx._K
	local addItem = ctx.addItem
	local inputSize = ctx.inputSize
	local reservedPrefixes = ctx.reservedPrefixes
	local sendPlayerPrefix = ctx.sendPlayerPrefix

	local localLineItems: { any } = { Name = "Local" }
	addItem(localLineItems, function()
		return UI.new "ListItem" {
			Text = "Custom Command Prefix",
			Tooltip = "A custom character to trigger a command, only affects the client.",
			UI.new "Input" {
				FontFace = UI.Theme.FontMono,
				FontSize = UI.Theme.FontSize,
				Size = inputSize,
				Placeholder = ";",
				MaxChars = 1,
				Value = function()
					return _K.client.playerPrefix() or _K.client.settings.prefix()[1]
				end,
				Validate = function(text)
					if text == "" then
						return true
					end
					return text ~= "/"
						and not table.find(reservedPrefixes, text)
						and #_K.Chat.commandPrefixes({ text }) == 1
				end,

				[UI.Hook] = {
					Value = function(value)
						local nextPrefix = if value == "" then nil else value
						local current = _K.client.playerPrefix:peek()
						if nextPrefix == current then
							return
						end
						if not current and nextPrefix == _K.client.settings.prefix:peek()[1] then
							return
						end
						_K.client.playerPrefix(nextPrefix)
						sendPlayerPrefix(if nextPrefix then nextPrefix else "")
					end,
				},
			},
		}
	end)
	addItem(localLineItems, function()
		return UI.new "ListItem" {
			Text = "Command Bar Hotkey",
			Tooltip = "The keyboard shortcut to open the command bar.",
			UI.new "Input" {
				FontFace = UI.Theme.FontMono,
				FontSize = UI.Theme.FontSize,
				Size = inputSize,
				Placeholder = ";",
				HotkeyInput = true,
				Value = UI.UserInputService:GetStringForKeyCode(_K.client.hotkeys.commandBar.key:peek()),
				Hotkey = _K.client.hotkeys.commandBar.key,
				Modifiers = _K.client.hotkeys.commandBar.mods,
			},
		}
	end)
	addItem(localLineItems, function()
		return UI.new "ListItem" {
			Text = "Dashboard Hotkey",
			Tooltip = "The keyboard shortcut to open the dashboard.",
			UI.new "Input" {
				FontFace = UI.Theme.FontMono,
				FontSize = UI.Theme.FontSize,
				Size = inputSize,
				Placeholder = "'",
				HotkeyInput = true,
				Value = UI.UserInputService:GetStringForKeyCode(_K.client.hotkeys.dashboard.key:peek()),
				Hotkey = _K.client.hotkeys.dashboard.key,
				Modifiers = _K.client.hotkeys.dashboard.mods,
			},
		}
	end)
	addItem(localLineItems, function()
		return UI.new "ListItem" {
			Text = "Status Bar",
			Tooltip = "Shows the ping and performance bar at the bottom of the dashboard, only affects the client.",
			UI.new "Switch" {
				Value = function()
					return _K.client.showStatusBar()
				end,
				[UI.Hook] = {
					Value = function(value)
						_K.client.showStatusBar(value)
					end,
				},
			},
		}
	end)
	return localLineItems
end

local function buildSoundSection(ctx: any)
	local addItem = ctx.addItem
	local switchItem = ctx.switchItem

	local soundLineItems: { any } = { Name = "Sound" }
	addItem(soundLineItems, function()
		return switchItem("themeSoundEnabled", "UI Sounds")
	end)
	addItem(soundLineItems, function()
		return switchItem("themeTypingSounds", "Typing sounds")
	end)
	addItem(soundLineItems, function()
		return switchItem("themeTypingSoundsOnEveryTextBox", "Typing sounds on every TextBox")
	end)
	return soundLineItems
end

local function buildAppearanceSection(ctx: any, themeLineItems: { any })
	local _K = ctx._K
	local addItem = ctx.addItem
	local change = ctx.change
	local inputSize = ctx.inputSize
	local settingsScroller = ctx.settingsScroller

	-- Theme select
	_K.Util.Defer.wait()
	local themeList = UI.computed(function()
		local themes = {}
		for key in UI.Themes do
			table.insert(themes, key)
		end
		table.sort(themes)
		table.insert(themes, "Custom (DataStore)")
		return themes
	end)
	addItem(themeLineItems, function()
		return UI.new "ListItem" {
			Text = "Theme",
			Tooltip = "Changes the theme of Kohl's Admin interfaces.",
			UI.new "Select" {
				Lazy = true,
				Value = function()
					return _K.client.settings.theme()
				end,
				Choices = themeList,
				[UI.Hook] = {
					Value = function(value)
						change("theme", value)
					end,
				},
			},
		}
	end)

	-- font faces
	do
		local lines = { Font = nil, FontMono = nil }
		for _, key in { "Font", "FontMono" } do
			lines[key] = UI.new "ListItem" {
				Text = key:gsub("(.)(%u)", "%1 %2"),
				UI.new "TextLabel" {
					BackgroundTransparency = 1,
					AutomaticSize = Enum.AutomaticSize.XY,
					FontFace = UI.Theme[key],
					Text = "Loading Fonts...",
					TextColor3 = UI.Theme.PrimaryText,
					TextSize = UI.Theme.FontSize,
					TextTransparency = UI.Theme.TransparencyBalanced,
				},
			}
			table.insert(themeLineItems, lines[key])
		end

		task.defer(function()
			local fonts = {}
			local mono = {
				16658246179,
				Enum.Font.Code,
				12187606783,
				Enum.Font.Arcade,
				Enum.Font.RobotoMono,
				12187371840,
				12187362578,
			}
			for id in UI.Fonts do
				table.insert(fonts, Font.fromId(tonumber(id) :: number))
			end
			for i, font in mono do
				mono[i] = if type(font) == "number" then Font.fromId(font) else Font.fromEnum(font)
			end
			for _, font in Enum.Font:GetEnumItems() do
				if font.Name == "Unknown" then
					continue
				end
				table.insert(fonts, Font.fromEnum(font))
			end
			table.sort(fonts, function(a, b)
				return UI.getFontName(a) < UI.getFontName(b)
			end)

			task.spawn(function()
				for _, key in { "Font", "FontMono" } do
					task.spawn(function()
						local temp = Instance.new("Frame")
						temp.BackgroundTransparency = 1
						temp.Parent = UI.LayerTop

						local list = if key == "Font" then fonts else mono
						local loader = (if key == "Font" then lines.Font else lines.FontMono)._content.TextLabel
						local content = {}
						for i = 1, #list, 8 do
							table.clear(content)
							for j = 1, 8 do
								local font = list[i + j - 1]
								if not font then
									break
								end
								local label = Instance.new("TextLabel")
								label.BackgroundTransparency = 1
								label.TextTransparency = 1
								label.FontFace = font
								label.Parent = temp
								content[j] = label
							end

							loader.Text = `Loading fonts... {i}/{#list}`
							_K.Service.ContentProvider:PreloadAsync(content)
							for _, label in content do
								label:Destroy()
							end
						end
						table.clear(content)

						UI.batch(function()
							UI.new "Select" {
								Lazy = true,
								Parent = lines[key],
								FontFace = UI.Theme[key],
								Value = function()
									return UI.Theme[key]()
								end,
								Choices = list,
								[UI.Hook] = {
									Value = function(value)
										change("theme" .. key, value)
									end,
								},
							}
						end)

						loader:Destroy()
						temp:Destroy()
					end)
				end
			end)
		end)
	end
	_K.Util.Defer.wait()

	local lastSelected
	local lastSelectedY = 0
	settingsScroller._instance:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(function()
		if not lastSelected then
			return
		end
		local delta, selectedY = 0, lastSelected.AbsolutePosition.Y + lastSelected.AbsoluteSize.Y / 2
		if settingsScroller._instance.CanvasPosition.Y > 0 then
			delta = selectedY - lastSelectedY
			settingsScroller._instance.CanvasPosition += Vector2.new(0, delta)
		end
		lastSelectedY = selectedY - delta
	end)

	addItem(themeLineItems, function() -- Font Size
		local slider
		slider = UI.new "Slider" {
			Snap = 25,
			Value = function()
				return math.clamp(UI.Theme.FontSize() - 7, 1, 25)
			end,
			UI.flex("fill"),
			[UI.Hook] = {
				Value = function(value)
					if value + 7 ~= UI.Theme.FontSize:peek() then
						lastSelected = slider._instance
						lastSelectedY = lastSelected.AbsolutePosition.Y + lastSelected.AbsoluteSize.Y / 2
					end
					change("themeFontSize", value + 7)
				end,
			},
		}
		local listItem = UI.new "ListItem" {
			Text = "Font Size",
			UI.new "Input" {
				FontFace = UI.Theme.FontMono,
				FontSize = UI.Theme.FontSize,
				Size = inputSize,
				NumberOnly = true,
				NumberRange = NumberRange.new(8, 32),
				Placeholder = "",
				Value = function()
					return UI.Theme.FontSize()
				end,
				[UI.Hook] = {
					Value = function(value)
						local number = tonumber(value)
						if not number then
							return
						end
						change("themeFontSize", number)
					end,
				},
			},
			slider,
		}
		listItem._label.Size = UDim2.fromScale(0.5, 0)
		return listItem
	end)

	-- UDim options
	for _, key in { "CornerRadius", "Padding" } do
		addItem(themeLineItems, function()
			local slider
			slider = UI.new "Slider" {
				Snap = 17,
				Value = function()
					return math.clamp(UI.Theme[key]().Offset + 1, 1, 17)
				end,
				UI.flex("fill"),
				[UI.Hook] = {
					Value = function(value)
						if value == math.clamp(UI.Theme[key]:peek().Offset + 1, 1, 17) then
							return
						end
						lastSelected = slider._instance
						lastSelectedY = lastSelected.AbsolutePosition.Y + lastSelected.AbsoluteSize.Y / 2
						value = UDim.new(0, value - 1)
						change("theme" .. key, value)
					end,
				},
			}
			local listItem = UI.new "ListItem" {
				Text = key:gsub("(.)(%u)", "%1 %2"),
				UI.new "Input" {
					FontFace = UI.Theme.FontMono,
					FontSize = UI.Theme.FontSize,
					Size = inputSize,
					NumberOnly = true,
					NumberRange = NumberRange.new(0, 16),
					Placeholder = "",
					Value = function()
						return UI.Theme[key]().Offset
					end,
					[UI.Hook] = {
						Value = function(value)
							local number = tonumber(value)
							if not number then
								return
							end
							value = UDim.new(0, number)
							change("theme" .. key, value)
						end,
					},
				},
				slider,
			}
			listItem._label.Size = UDim2.fromScale(0.5, 0)
			return listItem
		end)
	end

	do -- Background Image
		addItem(themeLineItems, function()
			return UI.new "ListItem" {
				Text = "Background Image AssetId",
				Tooltip = "Changes the Background Image of windows and dialogs.",
				UI.new "Input" {
					FontFace = UI.Theme.FontMono,
					FontSize = UI.Theme.FontSize,
					Size = inputSize,
					NumberOnly = true,
					NumberRange = NumberRange.new(0, math.huge),
					Placeholder = "12345",
					Value = function()
						return tonumber(string.match(UI.Theme.BackgroundImage(), "(%d+)$")) or 0
					end,
					[UI.Hook] = {
						Value = function(value)
							local number = tonumber(value)
							if not number then
								return
							end
							change("themeBackgroundImage", "rbxassetid://" .. value)
						end,
					},
				},
			}
		end)

		local scaleTypes = { Enum.ScaleType.Crop, Enum.ScaleType.Fit, Enum.ScaleType.Stretch }

		addItem(themeLineItems, function()
			return UI.new "ListItem" {
				Text = "Background Image ScaleType",
				Tooltip = "Changes the ScaleType of the Background Image.",
				UI.new "Select" {
					Lazy = true,
					Value = function()
						return _K.client.settings.themeBackgroundImageScaleType()
					end,
					Choices = scaleTypes,
					[UI.Hook] = {
						Value = function(value)
							change("themeBackgroundImageScaleType", value)
						end,
					},
				},
			}
		end)
	end

	do -- Transparency
		for _, data in
			{
				{ key = "BackgroundImageTransparency", text = "Background Image Transparency" },
				{ key = "Transparency", text = "Background Transparency" },
				{ key = "TextStrokeTransparency", text = "Text Stroke Transparency" },
			}
		do
			addItem(themeLineItems, function()
				local slider = UI.new "Slider" {
					Value = function()
						return UI.Theme[data.key]()
					end,
					UI.flex("fill"),
					[UI.Hook] = {
						Value = function(value)
							change("theme" .. data.key, value)
						end,
					},
				}
				local listItem = UI.new "ListItem" {
					Text = data.text,
					UI.new "Input" {
						FontFace = UI.Theme.FontMono,
						FontSize = UI.Theme.FontSize,
						Size = inputSize,
						MaxChars = 5,
						NumberOnly = true,
						NumberRange = NumberRange.new(0, 1),
						Placeholder = "",
						Value = function()
							return string.sub(UI.Theme[data.key](), 1, 5)
						end,
						[UI.Hook] = {
							Value = function(value)
								local number = tonumber(value)
								if not number or math.abs(number - UI.Theme[data.key]:peek()) < 0.001 then
									return
								end
								change("theme" .. data.key, number)
							end,
						},
					},
					slider,
				}
				listItem._label.Size = UDim2.fromScale(0.5, 0)
				return listItem
			end)
		end
	end

	-- Color options
	for _, key in
		{
			"Border",
			"BackgroundGradient",
			"Primary",
			"PrimaryText",
			"Secondary",
			"SecondaryText",
			"Valid",
			"Invalid",
		}
	do
		addItem(themeLineItems, function()
			local color = UI.new "Color" {
				Value = function()
					return UI.Theme[key]()
				end,
				[UI.Hook] = {
					Value = function(value)
						change("theme" .. key, value)
					end,
				},
			}
			local listItem = UI.new "ListItem" {
				Text = key:gsub("(.)(%u)", "%1 %2") .. " Color",
				color,
			}
			local gradientConfig = GRADIENT_COLOR_CONFIGS[key]
			if gradientConfig then
				addGradientColorControls(_K, listItem, color, gradientConfig, inputSize, change)
			else
				UI.new "Tooltip" { Parent = color, Text = listItem.Text:peek() }
			end
			return listItem
		end)
	end
end

local filterRichFormat = `<font transparency="0.5">%s</font><b>%s</b><font transparency="0.5">%s</font>`

function Settings.new(_K)
	local settingsDialog
	local ensureSettingsDialog
	local originalValues: { [string]: any } = {}
	local pendingChanges: { [string]: any } = {}

	local function applySavedSetting(key, value)
		_K.Data.savedSettings[key] = if type(value) == "table" then _K.Util.Table.deepCopy(value) else value
		if _K.client.settings[key] then
			_K.client.settings[key](if type(value) == "table" then _K.Util.Table.deepCopy(value) else value, true)
		end
	end

	local function resetChanges()
		if originalValues.theme ~= nil then
			applySavedSetting("theme", originalValues.theme)
			UI.flush()
		end
		for key, value in originalValues do
			if key ~= "theme" then
				applySavedSetting(key, value)
			end
		end
		UI.flush()
		if settingsDialog then
			settingsDialog.Visible(false)
		end
		table.clear(originalValues)
		table.clear(pendingChanges)
	end

	local function confirmChanges()
		_K.Remote.Settings:Fire(pendingChanges)
		if pendingChanges.theme ~= nil then
			applySavedSetting("theme", pendingChanges.theme)
			UI.flush()
		end
		for key, value in pendingChanges do
			if key ~= "theme" then
				applySavedSetting(key, value)
			end
		end
		UI.flush()
		table.clear(originalValues)
		table.clear(pendingChanges)
	end

	local function change(key, value, current, skipCustomCheck)
		if current == nil and string.find(key, "theme", 1, true) == 1 then
			current = UI.Theme[string.sub(key, 6)]
		end

		if not _K.ready or _K.Util.Table.deepCompare(value, UI.raw(current)) then
			return
		end

		if originalValues[key] ~= nil and _K.Util.Table.deepCompare(originalValues[key], value) then
			pendingChanges[key] = nil
		elseif not _K.Util.Table.deepCompare(_K.Data.savedSettings[key], value) then
			pendingChanges[key] = value
			if originalValues[key] == nil then
				local original = _K.Data.savedSettings[key]
				originalValues[key] = if type(original) == "table" then _K.Util.Table.deepCopy(original) else original
			end
		end

		if current then
			current(value, true)
		end

		local theme = pendingChanges.theme or _K.Data.savedSettings.theme
		local themeModule = UI.Themes[theme]

		local different = false
		local differentTheme = false
		for k, v in pendingChanges do
			if
				themeModule
				and k ~= "theme"
				and string.find(k :: string, "theme", 1, true) == 1
				and not _K.Util.Table.deepCompare(UI.raw(themeModule[string.sub(k :: string, 6)]), v)
			then
				differentTheme = true
			end
			if not _K.Util.Table.deepCompare(v, originalValues[k]) then
				different = true
			end
		end

		if different and ensureSettingsDialog then
			ensureSettingsDialog()
		end
		if settingsDialog then
			settingsDialog.Visible(different)
		end

		if key ~= "theme" and string.find(key :: string, "theme", 1, true) == 1 and not skipCustomCheck then
			local newTheme = if differentTheme then "Custom (DataStore)" else theme
			if pendingChanges.theme ~= newTheme then
				change("theme", newTheme)
			end
		elseif key == "theme" then
			themeModule = UI.Themes[value]
			if themeModule then
				-- FIX: update images and sounds
				for key, value in themeModule do
					local dataKey = "theme" .. key
					local rawVal = UI.raw(value)
					local existing = if pendingChanges[dataKey] ~= nil
						then pendingChanges[dataKey]
						else _K.Data.savedSettings[dataKey]
					if existing ~= nil and existing ~= rawVal then
						change(dataKey, rawVal, nil, true)
					end
				end
			end
			_K.client.settings.theme(value)
		end
		UI.flush()
	end

	local ignoredDefaultSettings = {
		announcement = true,
		announcements = true,
		notifications = true,
		freeAdmin = true,
		prefix = true,
	}

	local settingsScroller = UI.new "Scroller" {
		UI.flex("fill"),
	}

	local settingsLineItems = {}

	local filterInput = UI.new "Input" {
		ClearTextButton = true,
		Fill = true,
		Placeholder = "Search",
		Icon = UI.Theme.Image.Search,
		IconProperties = {
			ImageColor3 = UI.Theme.PrimaryText,
			Size = UDim2.fromOffset(18, 18),
		},
	}

	local function filterSettings()
		local filter = string.lower(filterInput._input.Text)
		for _, lineItems in ipairs(settingsLineItems) do
			local list = settingsScroller._instance:FindFirstChild(lineItems.Name)
			if not list then
				continue
			end
			if filter == "" then
				list.Visible = true
				for _, lineItem in ipairs(lineItems) do
					lineItem.Text(lineItem._instance.Name)
					lineItem._instance.Visible = true
				end
				continue
			end

			local listFound = string.find(string.lower(lineItems.Name), filter :: string, 1, true)
			if listFound then
				list.Visible = true
				settingsLineItems[lineItems.Name].Collapsed(false)
			else
				list.Visible = false
			end

			for _, lineItem in ipairs(lineItems) do
				local rawText = lineItem._instance.Name
				local found = string.find(string.lower(rawText), filter :: string, 1, true)
				if found then
					list.Visible = true
					settingsLineItems[lineItems.Name].Collapsed(false)
				end
				local text = if found
					then string.format(
						filterRichFormat,
						_K.Util.String.escapeRichText(string.sub(rawText, 1, found - 1)),
						_K.Util.String.escapeRichText(string.sub(rawText, found, found + #filter - 1)),
						_K.Util.String.escapeRichText(string.sub(rawText, found + #filter))
					)
					else `<font transparency="0.5">{rawText}</font>`
				lineItem.Text(text)
				lineItem._instance.Visible = found or listFound
			end
		end
	end

	filterInput._input:GetPropertyChangedSignal("Text"):Connect(filterSettings)

	local settingsFrame = UI.new "Frame" {
		Name = "Settings",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),

		UI.list { gap = UI.Theme.Padding },
		filterInput,
		settingsScroller,
	}

	UI.onFirstDisplayed(settingsFrame, function()
		local function close(self)
			self.Activated(false)
		end

		ensureSettingsDialog = function()
			if settingsDialog then
				return
			end
			UI.withOwner(nil, function()
				UI.untrack(function()
					UI.batch(function()
						settingsDialog = UI.new "Dialog" {
							Parent = settingsFrame,
							LayoutOrder = 4,
							BackgroundTransparency = UI.Theme.TransparencyHeavy,
							BackgroundColor3 = UI.Theme.Secondary,
							AutomaticSize = Enum.AutomaticSize.Y,
							Size = function()
								return UDim2.new(1, -UI.Theme.Padding().Offset - 8, 0, 0)
							end,
							ActionText = "Save changes"
								.. (
									_K.Data.settings.changeThemeAuthority == "Server"
										and " and update for everyone?"
									or "?"
								),
							Action = true,
							LeftAction = true,
							RightAction = true,
							Visible = false,
							Close = function(self)
								task.defer(close, self)
							end,

							[UI.Hook] = {
								Action = function(v)
									settingsDialog.Visible(false)
									if v then
										confirmChanges()
									else
										resetChanges()
									end
								end,
							},
						}
						settingsDialog._content:Destroy()
					end)
				end)
			end)
		end

		task.defer(function()
			_K.Util.Defer.reset()

			UI.batch(function()
				UI.new "Button" {
					Parent = settingsScroller,
					BackgroundColor3 = UI.Theme.Invalid,
					LayoutOrder = 2 ^ 31 - 1,
					Label = "Restore Default Settings",
					Visible = _K.client.settings.useSavedSettings,

					Activated = function()
						for k, v in _K.Data.defaultSettings do
							if not ignoredDefaultSettings[k] and _K.Data.savedSettings[k] ~= v then
								change(k, v)
								if _K.client.settings[k] then
									_K.client.settings[k](v, true)
								end
							end
						end
					end,
				}
			end)

			local lineItemHeight = UI.computed(function()
				return UI.Theme.FontSize() + UI.Theme.Padding().Offset
			end)

			local inputSize = UI.computed(function()
				return UDim2.new(0, 0, 0, lineItemHeight())
			end)

			local themeLineItems = { Name = "Appearance" }

			local rankChoices = table.clone(_K.Data.rolesList)
			local disabledRankChoice = { _rank = false, name = "Disabled" }
			table.insert(rankChoices, disabledRankChoice)

			local function rankItem(setting: string, text: string, tooltip: string, callback)
				return UI.new "ListItem" {
					Text = text,
					Tooltip = tooltip,
					UI.new "Select" {
						Lazy = true,
						Value = function()
							local current = _K.client.settings[setting]()
							return if current then _K.Auth.getRoleFromRank(current) else disabledRankChoice
						end,
						Choices = rankChoices,
						[UI.Hook] = {
							Value = function(value)
								change(setting, value._rank, _K.client.settings[setting])
								if callback then
									callback()
								end
							end,
						},
					},
				}
			end

			local function switchItem(setting: string, text: string, tooltip: string?)
				return UI.new "ListItem" {
					Text = text,
					Tooltip = tooltip,
					UI.new "Switch" {
						Value = function()
							return _K.client.settings[setting]()
						end,
						[UI.Hook] = {
							Value = function(value)
								change(setting, value, _K.client.settings[setting])
							end,
						},
					},
				}
			end

			local freeAdminCache = {}
			local reservedPrefixes = { ",", " ", "`", '"', "@", "$", "%", "*", "~" }
			local sendPlayerPrefix = _K.Util.Function.throttle(2, function(value: string)
				_K.Remote.PlayerPrefix:Fire(value)
			end)

			local function addItem(targetList: { any }, buildFn: () -> any)
				_K.Util.Defer.wait()
				local item = UI.batch(buildFn)
				table.insert(targetList, item)
			end

			local authRevision = UI.signal(0)
			local sectionCtx = {
				_K = _K,
				addItem = addItem,
				rankItem = rankItem,
				switchItem = switchItem,
				change = change,
				inputSize = inputSize,
				reservedPrefixes = reservedPrefixes,
				rankChoices = rankChoices,
				disabledRankChoice = disabledRankChoice,
				freeAdminCache = freeAdminCache,
				sendPlayerPrefix = sendPlayerPrefix,
				authRevision = authRevision,
				settingsScroller = settingsScroller,
			}

			local adminLineItems = buildAdminSection(sectionCtx)
			local localLineItems = buildLocalSection(sectionCtx)
			local soundLineItems = buildSoundSection(sectionCtx)

			for _, section in { adminLineItems, localLineItems, themeLineItems, soundLineItems } do
				table.insert(settingsLineItems, section)
			end

			buildAppearanceSection(sectionCtx, themeLineItems)

			local function getAuthVisibility()
				local settingsAuth = _K.Auth.hasPermission(_K.LocalPlayer.UserId, "settings")
				local themeAuthority = _K.Data.settings.changeThemeAuthority
				return settingsAuth,
					settingsAuth and _K.client.settings.useSavedSettings:peek(),
					themeAuthority == "Client" or (themeAuthority == "Server" and settingsAuth)
			end

			local initialSettingsAuth, initialAdminVisible, initialAppearanceVisible = getAuthVisibility()

			local savedSettingsSwitch = UI.batch(function()
				local item =
					switchItem("useSavedSettings", "Use Saved Settings", "Toggles using saved or studio-only settings.")
				UI.edit(item._label)({
					FontFace = UI.Theme.FontBold,
				})
				UI.edit(item)({ LayoutOrder = -1, Parent = settingsScroller, Visible = initialSettingsAuth })
				return item
			end)

			for layoutOrder, definition in ipairs(settingsLineItems) do
				_K.Util.Defer.wait()
				local initialVisible = if definition.Name == "Admin"
					then initialAdminVisible
					elseif definition.Name == "Appearance" then initialAppearanceVisible
					else true
				UI.batch(function()
					settingsLineItems[definition.Name] = UI.new("List")(_K.Util.Table.merge({
						Parent = settingsScroller,
						Label = definition.Name,
						Collapsible = true,
						Padding = UI.Theme.PaddingDouble,
						LayoutOrder = layoutOrder,
						Visible = initialVisible,
					}, definition))
				end)
			end

			local function updateSettingsAuth()
				authRevision(authRevision:peek() + 1)
				local settingsAuth, adminVisible, appearanceVisible = getAuthVisibility()
				local appearance = settingsScroller._instance:FindFirstChild("Appearance")
				if appearance then
					appearance.Visible = appearanceVisible
				end
				local admin = settingsScroller._instance:FindFirstChild("Admin")
				if admin then
					admin.Visible = adminVisible
				end
				savedSettingsSwitch._instance.Visible = settingsAuth
			end
			local _ = _K.Hook.authChanged:Connect(updateSettingsAuth)
			UI.effect(UI.on(_K.client.settings.useSavedSettings, updateSettingsAuth, true)):get()
			updateSettingsAuth()
			if filterInput._input.Text ~= "" then
				filterSettings()
			end
		end)
	end)

	return {
		_instance = settingsFrame,
		_input = filterInput,
		_scroller = settingsScroller._instance,
	}
end

return Settings
