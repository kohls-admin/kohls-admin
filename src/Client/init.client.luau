local _K = require(script.Parent)
local UI = _K.UI

_K.Announce = require(script:WaitForChild("Announce"))
_K.Notify = require(script:WaitForChild("Notify"))

_K.LocalPlayer = _K.Service.Players.LocalPlayer

_K.client = {
	Character = require(script:WaitForChild("Character")),
	Explorer = {
		Show = function()
			local real = require(script:WaitForChild("Explorer"))
			_K.client.Explorer = real
			return real.Show()
		end,
	},
	UserFrame = require(script:WaitForChild("UserFrame")),
	TopbarPlus = nil,

	bans = _K.Flux.signal(_K.Data.bans),
	logs = _K.Flux.signal(_K.Data.logs),
	members = _K.Flux.signal(_K.Data.members),
	servers = _K.Flux.signal(_K.Data.servers),
	rank = _K.Flux.signal(0),

	ready = false,
	dashboardReady = false,
	commandBarReady = false,
	hotkeys = {
		dashboard = { key = UI.signal(Enum.KeyCode.Quote), mods = UI.signal({}), callback = nil },
	},
	settings = {},
	slashCommands = {} :: { [string]: boolean },

	playerPrefix = _K.Flux.signal(";"),
	showStatusBar = _K.Flux.signal(true),
}

local topbarPlusSignal = _K.Util.Signal.new()
task.spawn(function()
	local reference = _K.Service.ReplicatedStorage:WaitForChild("TopbarPlusReference", 10)
	if reference then
		local module = reference.Value or reference.Changed:Wait()
		_K.client.TopbarPlus = require(module)
		topbarPlusSignal:Fire(_K.client.TopbarPlus)
	end
end)

local function deepMergeTheme(from, to, prefix: string?)
	for key, value in from do
		value = UI.raw(value)
		if UI.isNode(to[key]) then
			local cloned = if type(value) == "table" then _K.Util.Table.deepCopy(value) else value
			if prefix then
				local settingKey = prefix .. key
				if _K.client.settings[settingKey] then
					_K.client.settings[settingKey](cloned)
				else
					to[key](cloned)
				end
			else
				to[key](cloned)
			end
		elseif type(value) == "table" and type(to[key]) == "table" then
			deepMergeTheme(value, to[key])
		end
	end
end

function UI.changeTheme(new)
	deepMergeTheme(new, UI.Theme, "theme")
end

-- chat commands are TextChatCommands the server runs, it forwards their text so this client runs its own part (windows,
-- purchase prompts)
local _ = _K.Remote.Command:Connect(function(message: string, clientOnly: boolean?)
	if _K.ready then
		if clientOnly and type(message) == "string" then
			local trimmed = _K.Util.String.trim(message)
			local clientPrefix = _K.getCommandPrefix()
			local activeLen = if type(clientPrefix) == "string"
					and clientPrefix ~= ""
					and string.sub(trimmed, 1, #clientPrefix) == clientPrefix
				then #clientPrefix
				else 0
			if type(_K.Data.settings.prefix) == "table" then
				for _, activePrefix in _K.Data.settings.prefix do
					if
						type(activePrefix) == "string"
						and activePrefix ~= ""
						and #activePrefix > activeLen
						and string.sub(trimmed, 1, #activePrefix) == activePrefix
					then
						activeLen = #activePrefix
					end
				end
			end
			if type(_K.Data.savedSettings.prefix) == "table" then
				local savedMatch: string?
				for _, savedPrefix in _K.Data.savedSettings.prefix do
					if
						type(savedPrefix) == "string"
						and savedPrefix ~= ""
						and #savedPrefix > activeLen
						and string.sub(trimmed, 1, #savedPrefix) == savedPrefix
						and (not savedMatch or #savedPrefix > #savedMatch)
					then
						savedMatch = savedPrefix
					end
				end
				if savedMatch then
					message = clientPrefix .. string.sub(trimmed, #savedMatch + 1)
				end
			end
			if _K.client.commandBarEnabled then
				local ok, _err, prepared = _K.Process.prepareCommands(_K, _K.LocalPlayer.UserId, message, nil, true)
				local lastCommand = not ok and prepared and prepared[#prepared]
				if
					lastCommand
					and (lastCommand.argMissing ~= nil or (#lastCommand.array == 2 and lastCommand.array[2][2] == ""))
				then
					local body = string.sub(_K.Util.String.trim(message), prepared[1].array[1][1])
					_K.client.CommandBar.show(`{clientPrefix}{body} `)
					return
				end
			end
		end
		_K.Process.runCommands(_K, _K.LocalPlayer.UserId, message, nil, nil, clientOnly == true)
	end
end)

local function isEmoteMessage(text: string): boolean
	return string.find(text, "^/[eE]$") ~= nil
		or string.find(text, "^/[eE]%s") ~= nil
		or string.find(text, "^/[eE][mM][oO][tT][eE]$") ~= nil
		or string.find(text, "^/[eE][mM][oO][tT][eE]%s") ~= nil
end

local function matchesLeadingCommandPrefix(text: string, sourceUserId: number): boolean
	local senderPrefix = _K.getCommandPrefix(sourceUserId)
	if type(senderPrefix) == "string" and senderPrefix ~= "" and string.sub(text, 1, #senderPrefix) == senderPrefix then
		return true
	end
	if type(_K.Data.settings.prefix) == "table" then
		for _, configuredPrefix in _K.Data.settings.prefix do
			if
				type(configuredPrefix) == "string"
				and configuredPrefix ~= ""
				and string.sub(text, 1, #configuredPrefix) == configuredPrefix
			then
				return true
			end
		end
	end
	return false
end

local function shouldSuppressEchoedChatLog(sourceUserId: number, text: string): boolean
	if _K.Data.settings.chatCommands == false then
		return false
	end

	local trimmed = _K.Util.String.trim(text)
	if trimmed == "" then
		return false
	end

	local sourcePlayer = _K.Service.Players:GetPlayerByUserId(sourceUserId)
	if sourcePlayer and sourcePlayer:GetAttribute("_KCommandCooldown") then
		return false
	end

	local parseText: string?
	if string.sub(trimmed, 1, 1) == "/" then
		local firstWord = string.match(trimmed, "^(%S+)")
		if firstWord and _K.client.slashCommands[string.lower(firstWord)] then
			local senderPrefix = _K.getCommandPrefix(sourceUserId)
			parseText = senderPrefix .. string.sub(trimmed, 2)
		end
	end

	if not parseText then
		if not matchesLeadingCommandPrefix(trimmed, sourceUserId) then
			return false
		end
		parseText = trimmed
	end

	local ok, resultOrErr, prepared = _K.Process.prepareCommands(_K, sourceUserId, parseText :: string, nil, true)
	if ok == nil then
		return false
	end

	local localUserId = _K.LocalPlayer and _K.LocalPlayer.UserId
	local isLocalSender = localUserId ~= nil and sourceUserId == localUserId
	local canSeeServerLog = localUserId ~= nil and _K.Auth.hasPermission(localUserId, "serverlogs")

	if not ok then
		local commands = prepared
		if not commands or #commands == 0 then
			return false
		end
		local commandBarRank = _K.Data.settings.commandBarRank
		if commandBarRank == nil then
			commandBarRank = 0
		end
		local canRedirect = commandBarRank ~= false and _K.Auth.getRank(sourceUserId) >= commandBarRank
		local lastCommand = commands[#commands]
		if
			canRedirect
			and lastCommand
			and (lastCommand.argMissing ~= nil or (#lastCommand.array == 2 and lastCommand.array[2][2] == ""))
		then
			return false
		end
		return canSeeServerLog
	end

	local commands = resultOrErr
	for _, command in commands do
		local def = command.definition
		if def and not def.noLog then
			if def.run and canSeeServerLog then
				return true
			end
			if isLocalSender and def.runClient then
				return true
			end
		end
	end

	return false
end

local chatLogConn: RBXScriptConnection?
chatLogConn = _K.Service.TextChat.MessageReceived:Connect(function(textChatMessage: TextChatMessage)
	if not (_K.ready and _K.Auth.hasCommand(_K.LocalPlayer.UserId, "logs")) then
		return
	end
	local source = textChatMessage.TextSource
	local channel = textChatMessage.TextChannel
	if
		not source
		or textChatMessage.Status ~= Enum.TextChatMessageStatus.Success
		or (channel and string.find(channel.Name, "KA_", 1, true) == 1)
		or textChatMessage.Metadata == "_K_CMD"
	then
		return
	end
	local rawText = textChatMessage.Text
	if rawText == "" then
		-- Under Platform-Integrated Chat, TextChatMessage.Text on default RBX* channels returns "" and logs a warning; stop reading it
		if channel == nil or string.find(channel.Name, "^RBX") ~= nil then
			_K.client.platformIntegratedChat = true
			if chatLogConn then
				chatLogConn:Disconnect()
				chatLogConn = nil
			end
		end
		return
	end
	local text = _K.Util.String.unescapeRichText(rawText)
	if text ~= "" and not isEmoteMessage(text) and not shouldSuppressEchoedChatLog(source.UserId, text) then
		task.spawn(_K.log, text, "CHAT", source.UserId)
	end
end)

local textBoxFocused
do
	local focusedTextBoxes = {}
	textBoxFocused = function()
		if next(focusedTextBoxes) then
			return true
		end
		local ChatInputBarConfiguration = _K.Service.TextChat:FindFirstChildOfClass("ChatInputBarConfiguration")
		if ChatInputBarConfiguration and ChatInputBarConfiguration.IsFocused then
			return true
		end
		return false
	end

	local _ = _K.Service.UserInput.TextBoxFocused:Connect(function(textbox)
		if not (textbox and textbox.TextEditable) then
			return
		end
		focusedTextBoxes[textbox] = true
	end)
	local _ = _K.Service.UserInput.TextBoxFocusReleased:Connect(function(textbox)
		if not (textbox and textbox.TextEditable) then
			return
		end
		focusedTextBoxes[textbox] = nil
	end)
end

local _ = _K.Service.UserInput.InputBegan:Connect(function(input, gameProcessedEvent)
	if input.UserInputType == Enum.UserInputType.Keyboard and not textBoxFocused() then
		for keyName, data in _K.client.hotkeys do
			if
				data.callback
				and (
					input.KeyCode == data.key:peek()
					or (type(data.key:peek()) == "table" and table.find(data.key:peek(), input.KeyCode))
				)
			then
				local missingMod = false
				for _, modifierKey in Enum.ModifierKey:GetEnumItems() do
					local isDown = input:IsModifierKeyDown(modifierKey)
					if isDown == not data.mods:peek()[modifierKey.Name] then
						missingMod = true
						break
					end
				end
				if missingMod then
					continue
				end
				task.defer(data.callback)
			end
		end
	end
end)

-- initial remote connection

_K.Remote.Init:Once(function(bans, logs, members, roles, reservedServers, servers, savedSettings, defaultSettings)
	-- need to improve networking performance!
	if bans then
		_K.Util.Table.merge(_K.Data.bans, bans)
		_K.client.bans(_K.Data.bans, true)
	end

	if logs then
		local ok, result = pcall(_K.Z.des, _K.Data.Schema.logsRemote, logs)
		if not ok then
			warn(result)
		end
		if ok and result then
			_K.Util.Table.mergeList(_K.Data.logs, result)
			table.sort(_K.Data.logs, _K.Logger.sortTime)
		end
	end

	if reservedServers then
		_K.Util.Table.merge(_K.Data.reservedServers, reservedServers)
	end

	if servers then
		_K.Util.Table.merge(_K.Data.servers, servers)
		_K.client.servers(_K.Data.servers, true)
	end

	_K.Util.Table.merge(_K.Data.members, members)
	_K.client.members(_K.Data.members, true)

	_K.Data.roles = roles
	for role, roleData in roles do
		if not table.find(_K.Data.rolesList, roleData) then
			table.insert(_K.Data.rolesList, roleData)
		end
	end
	table.sort(_K.Data.rolesList, function(a, b)
		return a._rank < b._rank
	end)

	local theme = UI.Themes[defaultSettings.theme]
	if theme then
		for key, state in theme do
			local val = if type(state) == "table" and type(state.peek) == "function"
				then state:peek()
				elseif type(state) ~= "table" then state
				else nil
			if val ~= nil then
				defaultSettings["theme" .. key] = val
			end
		end
	end

	local merge = _K.Util.Table.merge
	_K.Data.defaultSettings = merge(table.clone(_K.Data.settings), defaultSettings)
	_K.Data.savedSettings = merge(_K.Util.Table.deepCopy(_K.Data.defaultSettings), savedSettings)
	_K.Data.settings = if _K.Data.savedSettings.useSavedSettings ~= false
		then _K.Data.savedSettings
		else _K.Data.defaultSettings

	local initialPrefix = if type(_K.Data.settings.prefix) == "table" then _K.Data.settings.prefix[1] else nil
	_K.client.playerPrefix(initialPrefix or ";")

	for key, value in _K.Data.settings do
		if key == "useSavedSettings" then
			value = _K.Data.savedSettings.useSavedSettings
		end
		local state
		if key ~= "theme" and string.find(key :: string, "theme", 1, true) == 1 then
			state = UI.Theme[string.sub(key :: string, 6)]
			if state then
				state(value)
			end
		end
		state = state or _K.Flux.signal(value)
		_K.client.settings[key] = state

		-- UI.Theme connection to theme settings
		if key == "theme" then
			UI.effect(UI.on(state, function(value)
				local theme = UI.Themes[value]
				if theme then
					UI.changeTheme(theme)
				end
			end, true)):get()
		elseif string.find(key :: string, "theme", 1, true) == 1 then
			key = string.sub(key :: string, 6)
			if UI.Theme[key] then
				UI.effect(UI.on(state, function(value)
					UI.Theme[key](value)
				end, true)):get()
			end
		elseif key == "useSavedSettings" then
			UI.effect(UI.on(state, function(useSaved)
				local settings = if useSaved then _K.Data.savedSettings else _K.Data.defaultSettings
				_K.Data.settings = settings
				for key, value in settings do
					if key ~= "useSavedSettings" and _K.client.settings[key] then
						_K.client.settings[key](value, true)
					end
				end
			end, true)):get()
		end
	end
	if not _K.client.settings.freeAdmin then
		_K.client.settings.freeAdmin = _K.Flux.signal({})
	end

	-- UI-free ChatCommands watcher and Market background state (prefetch + news dot)
	_K.client.chatCommands = require(script:WaitForChild("ChatCommands")).start(_K)
	local marketState = require(script:WaitForChild("MarketState")).create(_K)
	_K.client.marketState = marketState
	_K.client.marketNews = marketState.news

	-- UI-free command input formatting shared with ;cmdbar2 so opening cmdbar2 never builds topbar CommandBar
	local FormatInput = require(script:WaitForChild("CommandBar"):WaitForChild("FormatInput"))
	_K.client.updateCommandInput = FormatInput.create(_K)

	-- Lazy CommandBar facade: hotkey works immediately, full UI builds on first show() or direct property access
	_K.client.commandBarVisible = UI.signal(false)
	local commandBarReal: any = nil
	local commandBarBuildingThread: thread? = nil
	local commandBarWaiters: { thread } = {}
	local commandBarProxy: any = {}
	local function ensureCommandBar()
		if commandBarReal then
			return commandBarReal
		end
		local running = coroutine.running()
		if commandBarBuildingThread then
			if commandBarBuildingThread == running then
				return commandBarProxy
			end
			table.insert(commandBarWaiters, running)
			coroutine.yield()
			if not commandBarReal then
				error("CommandBar failed to load", 0)
			end
			return commandBarReal
		end
		commandBarBuildingThread = running
		local ok, real = pcall(function()
			local loaded = require(script:WaitForChild("CommandBar"))
			loaded:init(_K)
			_K.client.commandBarReady = true
			_K.client.commandBarVisible(loaded.Bar.Visible)
			loaded.Bar:GetPropertyChangedSignal("Visible"):Connect(function()
				_K.client.commandBarVisible(loaded.Bar.Visible)
			end)
			for k, v in loaded do
				rawset(commandBarProxy, k, v)
			end
			return loaded
		end)
		commandBarBuildingThread = nil
		if ok then
			commandBarReal = real
		end
		local waiters = commandBarWaiters
		commandBarWaiters = {}
		for _, thread in waiters do
			if coroutine.status(thread) == "suspended" then
				task.spawn(thread)
			end
		end
		if not ok then
			error(real, 0)
		end
		return commandBarReal
	end
	commandBarProxy.show = function(initText: string?)
		if not _K.client.commandBarEnabled then
			return
		end
		return ensureCommandBar().show(initText)
	end
	commandBarProxy.hide = function()
		if commandBarReal then
			return commandBarReal.hide()
		end
	end
	commandBarProxy.updateCompletionData = function(...)
		if commandBarReal then
			return commandBarReal.updateCompletionData(...)
		end
	end
	commandBarProxy.init = function(_self, k)
		local real = ensureCommandBar()
		if k and k ~= _K then
			real:init(k)
		end
		return real
	end
	setmetatable(commandBarProxy, {
		__index = function(_self, key)
			if commandBarBuildingThread == coroutine.running() then
				return rawget(commandBarProxy, key)
			end
			local real = ensureCommandBar()
			return real[key]
		end,
	})
	_K.client.CommandBar = commandBarProxy
	_K.client.hotkeys.commandBar = {
		key = UI.signal(Enum.KeyCode.Semicolon),
		mods = UI.signal({}),
		callback = function()
			_K.client.CommandBar.show()
		end,
	}

	-- Lazy Dashboard proxy: topbar buttons mount immediately; Window, Tabs, StatusBar & all 8 tabs build on first open/access
	local dashboardProxy: any = {}
	local dashboardBuilt = false
	local dashboardBuildingThread: thread? = nil
	local dashboardWaiters: { thread } = {}
	local function ensureDashboard()
		if dashboardBuilt then
			return dashboardProxy
		end
		local running = coroutine.running()
		if dashboardBuildingThread then
			if dashboardBuildingThread == running then
				return dashboardProxy
			end
			table.insert(dashboardWaiters, running)
			coroutine.yield()
			if not dashboardBuilt then
				error("Dashboard failed to load", 0)
			end
			return dashboardProxy
		end
		dashboardBuildingThread = running
		local ok, real = pcall(require, script:WaitForChild("Dashboard"))
		if ok then
			for k, v in real do
				rawset(dashboardProxy, k, v)
			end
			dashboardBuilt = true
			_K.client.dashboardReady = true
			if _K.client.syncDashboardAuth then
				_K.client.syncDashboardAuth()
			end
		end
		dashboardBuildingThread = nil
		local waiters = dashboardWaiters
		dashboardWaiters = {}
		for _, thread in waiters do
			if coroutine.status(thread) == "suspended" then
				task.spawn(thread)
			end
		end
		if not ok then
			error(real, 0)
		end
		return dashboardProxy
	end
	setmetatable(dashboardProxy, {
		__index = function(_self, key)
			if dashboardBuildingThread == coroutine.running() then
				return rawget(dashboardProxy, key)
			end
			ensureDashboard()
			return rawget(dashboardProxy, key)
		end,
	})
	_K.client.dashboard = dashboardProxy
	_K.client.Dashboard = dashboardProxy
	_K.client.ensureDashboard = ensureDashboard

	local isSelected = UI.signal(false)
	local fakeButton = { isSelected = false }
	local function dashboardToggle(button)
		if button.isSelected and not _K.client.dashboardEnabled then
			return
		end
		isSelected(button.isSelected)
		if button.isSelected then
			UI.Sound.Hover03:Play()
		else
			UI.Sound.Hover01:Play()
			UI.clearActiveStates()
		end
		if not button.isSelected and not dashboardBuilt then
			return
		end
		local dash = ensureDashboard()
		local tabs = dash.Tabs
		local container = tabs._pages.CurrentPage
		local page = container and container:FindFirstChildWhichIsA("GuiObject")
		if page then
			page.Visible = button.isSelected
		end
		dash.Window._instance.Visible = button.isSelected
		if button.isSelected then
			task.delay(4, _K.client.VIPNotification)
		end
	end

	local function toggleCommandBarWithSound()
		if not _K.client.commandBarEnabled then
			return
		end
		if _K.client.commandBarVisible:peek() then
			UI.Sound.Hover03:Play()
			_K.client.CommandBar.hide()
		else
			UI.Sound.Hover01:Play()
			_K.client.CommandBar.show()
			UI.Haptic.Hover:Play()
		end
	end

	local dashboardButtonPadding = UI.spring(function()
		return if isSelected() then UDim.new(0, 10) else UDim.new(0, 12)
	end, 8 / math.pi, 0.5)

	local dashboardButton = UI.new "TextButton" {
		Parent = UI.TopbarFrame,
		Name = "KADashboardButton",
		BackgroundColor3 = Color3.fromRGB(18, 18, 21),
		BackgroundTransparency = 0.08,
		Size = UDim2.fromScale(1, 1),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Text = "",
		Visible = false,

		UI.corner(UDim.new(1, 0)),
		UI.padding(dashboardButtonPadding),

		UI.new "ImageLabel" {
			BackgroundTransparency = 1,
			Image = "rbxassetid://71961243872230",
			Size = UDim2.fromScale(1, 1),
		},

		Activated = function()
			fakeButton.isSelected = not fakeButton.isSelected
			dashboardToggle(fakeButton)
		end,
		MouseButton2Click = toggleCommandBarWithSound,
		TouchLongPress = toggleCommandBarWithSound,
	}
	_K.client.dashboardButton = dashboardButton

	function _K.client.commandsWindowVisible(visible: boolean)
		local env = _K.Registry.commands.cmds.env
		if visible then
			local dash = ensureDashboard()
			UI.edit(env.window)({
				Visible = true,
				dash.Commands,
			})
			dash.Commands._instance.Visible = true
		else
			local window = rawget(env, "window")
			if window then
				window._instance.Visible = false
			end
			if dashboardBuilt then
				_K.UI.edit(_K.client.dashboard.Tabs)({
					_K.client.dashboard.Commands,
				})
			end
		end
	end

	local function toggleCommandsWindow()
		local window = rawget(_K.Registry.commands.cmds.env, "window")
		local inWindow = window ~= nil
			and dashboardBuilt
			and _K.client.dashboard.Commands._instance.Parent == window._content
		_K.client.commandsWindowVisible(not inWindow)
	end

	local commandsButton = UI.new "TextButton" {
		Parent = UI.TopbarFrame,
		Name = "KACommandsButton",
		BackgroundColor3 = Color3.fromRGB(18, 18, 21),
		BackgroundTransparency = 0.08,
		Size = UDim2.fromScale(1, 1),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		Text = "",
		Visible = true,

		UI.corner(UDim.new(1, 0)),
		UI.padding(12),

		UI.new "ImageLabel" {
			BackgroundTransparency = 1,
			Image = UI.Theme.Image.Terminal,
			Size = UDim2.fromScale(1, 1),
		},

		Activated = toggleCommandsWindow,
		MouseButton2Click = toggleCommandBarWithSound,
		TouchLongPress = toggleCommandBarWithSound,
	}
	_K.client.commandsButton = commandsButton

	local function bindTopbarPlus(topbarPlus: any)
		dashboardButton:Destroy()
		dashboardButton = topbarPlus
			.new()
			:setName("KADashboardButton")
			:setImage(71961243872230)
			:setImageScale(1)
			:setOrder(-1)
			:setEnabled(_K.client.dashboardButtonEnabled)
			:bindEvent("toggled", dashboardToggle)

		local image = dashboardButton:getInstance("IconImage")
		if image then
			UI.padding(dashboardButtonPadding).Parent = image.Parent
		end
		_K.client.dashboardButton = dashboardButton

		commandsButton:Destroy()
		commandsButton = topbarPlus
			.new()
			:setName("KACommandsButton")
			:setImage(string.match(UI.Theme.Image.Terminal:peek(), "%d+$"))
			:setImageScale(1)
			:setOrder(-1)
			:setEnabled(_K.client.commandsButtonEnabled)
			:bindEvent("toggled", toggleCommandsWindow)
		_K.client.commandsButton = commandsButton

		local image2 = commandsButton:getInstance("IconImage")
		if image2 then
			UI.padding(12).Parent = image2.Parent
		end

		for _, button in { commandsButton, dashboardButton } do
			if button.modifyTheme then
				button:modifyTheme({ "Widget", "BorderSize", 0 })
			end

			local clickRegion: TextButton? = button:getInstance("ClickRegion")
			if clickRegion then
				local _ = clickRegion.MouseButton2Click:Connect(toggleCommandBarWithSound)
				local _ = clickRegion.TouchLongPress:Connect(toggleCommandBarWithSound)
			end

			local iconSpot = button:getInstance("IconSpot")
			if iconSpot then
				iconSpot.Size = UDim2.fromOffset(44, 44)
			end
		end
	end

	if _K.client.TopbarPlus then
		bindTopbarPlus(_K.client.TopbarPlus)
	else
		topbarPlusSignal:Once(bindTopbarPlus)
	end

	function _K.client.openMarket()
		if not _K.client.dashboardEnabled then
			return
		end
		local dash = ensureDashboard()
		local market = dash.Market
		local tabs = dash.Tabs
		if market and tabs._containerCache[market._instance] then
			tabs._pages:JumpTo(tabs._containerCache[market._instance])
		end
		if not dash.Window._instance.Visible then
			if _K.client.dashboardButtonEnabled and _K.client.TopbarPlus then
				dashboardButton:select()
			else
				fakeButton.isSelected = true
				dashboardToggle(fakeButton)
			end
		elseif market then
			market._instance.Visible = true
		end
		dash.Window:bringToFront()
	end

	function _K.client.closeDashboard()
		fakeButton.isSelected = false
		isSelected(false)
		if _K.client.TopbarPlus and dashboardButton.isSelected then
			dashboardButton:deselect()
		else
			dashboardToggle(fakeButton)
		end
		if dashboardBuilt and _K.client.dashboard and _K.client.dashboard.Window then
			_K.client.dashboard.Window._instance.Visible = false
		end
	end

	_K.client.hotkeys.dashboard.callback = function()
		if not _K.client.dashboardEnabled then
			return
		end
		if _K.client.dashboardButtonEnabled and _K.client.TopbarPlus then
			if dashboardButton.isSelected then
				dashboardButton:deselect()
			else
				dashboardButton:select()
			end
		else
			fakeButton.isSelected = not fakeButton.isSelected
			dashboardToggle(fakeButton)
		end
	end

	require(script:WaitForChild("GetKA"))
	require(script:WaitForChild("Network"))

	function _K.client.rolesNotification()
		local member = _K.Data.members[tostring(_K.LocalPlayer.UserId)]
		local roleStrings = {}
		local seenRoles: { [string]: true } = {}
		if member and member.roles then
			for _, roleId in member.roles do
				local resolved = _K.Auth.resolveRoleId(roleId, true)
				local role = resolved and _K.Data.roles[resolved]
				if role and resolved and not seenRoles[resolved] then
					seenRoles[resolved] = true
					table.insert(roleStrings, `<font color="{role.color}">{role.name}</font>`)
				end
			end
		end
		for _, roleId in _K.Data.settings.freeAdmin or {} do
			local resolved = _K.Auth.resolveRoleId(roleId, true)
			if not resolved or seenRoles[resolved] then
				continue
			end
			local role = _K.Data.roles[resolved]
			if role then
				seenRoles[resolved] = true
				table.insert(roleStrings, `<font color="{role.color}">{role.name}</font>`)
			end
		end
		table.insert(roleStrings, `<font color="{_K.Data.roles.everyone.color}">{_K.Data.roles.everyone.name}</font>`)
		local roleString = table.concat(roleStrings, ", ")
		local plainRoles = string.gsub(roleString, "<[^>]*>", "")
		local nString = if string.find(string.lower(string.sub(plainRoles, 1, 1)), "[aeiou]") then "n" else ""

		_K.Notify({
			From = "_K",
			Text = `<font family="{UI.Theme.FontMono:peek().Family}"><b>You're a{nString}</b> <sc>{roleString}</sc></font>\n\n<i>Click to see the commands.</i>`,
			Duration = 15,
			Activated = function()
				_K.client.commandsWindowVisible(true)
			end,
		})
	end

	if
		_K.Data.settings.joinNotificationRank
		and _K.Auth.getRank(_K.Service.Players.LocalPlayer.UserId) >= _K.Data.settings.joinNotificationRank
	then
		_K.client.rolesNotification()
	end

	do
		local vipNotificationVisible = false
		local shownOnFirstOpen = false
		local shownSaleToast = false
		local joinScheduled = false
		local lastNotificationTime = -math.huge
		local NOTIFICATION_COOLDOWN = 300

		local function vipNotificationClosed()
			vipNotificationVisible = false
		end

		local function showPopup()
			_K.VIP.popup.Visible = true
			vipNotificationVisible = false
		end

		_K.client.VIPNotification = function(forceSale: boolean?)
			local donationLevel = _K.LocalPlayer:GetAttribute("_KDonationLevel")
			if
				type(donationLevel) ~= "number"
				or donationLevel >= 3
				or vipNotificationVisible
				or _K.VIP.popup.Visible
				or not _K.Data.settings.vip
				or not _K.Data.settings.chatCommandsNotification
			then
				return
			end

			local initialJoin = _K.LocalPlayer:GetAttribute("_KInitialJoin")
			local onSale = initialJoin ~= nil and (workspace:GetServerTimeNow() - initialJoin >= _K.VIP.SALE_DELAY)
			local now = os.clock()

			if forceSale and onSale then
				if shownSaleToast then
					return
				end
				shownSaleToast = true
			else
				if now - lastNotificationTime < NOTIFICATION_COOLDOWN then
					return
				end
			end

			lastNotificationTime = now
			vipNotificationVisible = true

			local prefix = _K.Util.String.escapeRichText(_K.getCommandPrefix())
			local line = if onSale
				then "<b>VIP Chat Commands</b> are now <font color='#0f0'><b>40% OFF</b></font> in <b>10k+</b> experiences!"
				else `Unlock <b>{prefix}headless</b>, <b>{prefix}korblox</b>, <b>{prefix}fire</b> &amp; more VIP chat commands in <b>10k+</b> experiences!`
			local cta = if onSale then "Click to claim 40% OFF." else "Click for more details."

			_K.Notify({
				From = "System",
				Text = `{line}\n\n<i>{cta}</i>`,
				Duration = 60,
				Sound = "Call_Accept",
				Activated = showPopup,
				Close = vipNotificationClosed,
			})
		end

		local function showPopupOnFirstOpen()
			local donationLevel = _K.LocalPlayer:GetAttribute("_KDonationLevel")
			if
				type(donationLevel) ~= "number"
				or donationLevel >= 3
				or shownOnFirstOpen
				or _K.VIP.popup.Visible
				or not _K.Data.settings.vip
			then
				return
			end
			shownOnFirstOpen = true
			_K.VIP.popup.Visible = true
		end
		_K.client.showVIPPopupOnFirstOpen = showPopupOnFirstOpen

		local function onDonationLevelReady()
			local donationLevel = _K.LocalPlayer:GetAttribute("_KDonationLevel")
			if type(donationLevel) ~= "number" or donationLevel >= 3 then
				return
			end
			if
				not shownOnFirstOpen
				and dashboardBuilt
				and (_K.client.dashboard.Commands._instance.Visible or _K.client.dashboard.Window._instance.Visible)
			then
				showPopupOnFirstOpen()
			end
			if joinScheduled then
				return
			end
			joinScheduled = true
			local initialJoin = _K.LocalPlayer:GetAttribute("_KInitialJoin")
			local elapsed = if type(initialJoin) == "number" then workspace:GetServerTimeNow() - initialJoin else 0
			local delaySeconds = math.max(0, 8 - elapsed)
			task.delay(delaySeconds, function()
				local nowInitial = _K.LocalPlayer:GetAttribute("_KInitialJoin")
				local onSale = type(nowInitial) == "number"
					and (workspace:GetServerTimeNow() - nowInitial >= _K.VIP.SALE_DELAY)
				_K.client.VIPNotification(onSale)
			end)
		end

		local _ = _K.LocalPlayer:GetAttributeChangedSignal("_KDonationLevel"):Connect(onDonationLevelReady)
		onDonationLevelReady()

		local _ = _K.Remote.VIPNotification:Connect(function(forcePopup: boolean?)
			if forcePopup then
				if _K.Data.settings.vip and _K.PromptPurchaseVIP then
					_K.PromptPurchaseVIP()
				end
				return
			end
			_K.client.VIPNotification()
		end)
		local _ = _K.Hook.postCommand:Connect(function()
			_K.client.VIPNotification()
		end)

		_K.VIP.popup.Parent = UI.LayerTopInset
	end

	if _K.Data.settings.announcements then
		for _, announcement in _K.Data.settings.announcements do
			task.spawn(_K.Announce, announcement)
		end
	end

	if _K.Data.settings.notifications then
		for _, notification in _K.Data.settings.notifications do
			task.spawn(_K.Notify, notification)
		end
	end

	-- load client and shared addons bundled with the package immediately without blocking on game.Loaded
	local loadedAddons: { [Instance]: boolean } = {}
	local function loadAddons(list): boolean
		local loadedAny = false
		for _, object in list do
			if loadedAddons[object] then
				continue
			end
			loadedAddons[object] = true
			if object:IsA("ModuleScript") then
				loadedAny = true
				task.spawn(function()
					require(object :: ModuleScript)(_K)
				end)
			else
				if loadAddons(object:GetChildren()) then
					loadedAny = true
				end
			end
		end
		return loadedAny
	end

	loadAddons(_K.script.Shared:WaitForChild("DefaultAddons"):GetChildren())
	loadAddons(_K.script:WaitForChild("Addons"):GetChildren())

	if _K.client.updateInterfaceAuthImmediate then
		_K.client.updateInterfaceAuthImmediate()
	else
		_K.client.updateInterfaceAuth()
	end

	_K.ready = true
	_K.Hook.init:Fire()

	-- Start deferred background Market catalog/ownership prefetch and news announcements after _K.ready
	marketState.start()

	-- CollectionService-tagged client addons may still be replicating until game.Loaded
	task.spawn(function()
		if not game:IsLoaded() then
			game.Loaded:Wait()
		end
		if loadAddons(_K.Service.Collection:GetTagged(_K._addonTag)) then
			_K.client.updateInterfaceAuth()
		end
	end)
end)

_K.Remote.Init:Fire({ Attributes = { Platform = UI.Platform, SessionStart = workspace:GetServerTimeNow() } })

local lastIdle = time()
local function resetIdle()
	if time() - 30 > lastIdle then
		_K.Remote.Idled:Fire(0)
	end
end

local _ = _K.Service.Players.LocalPlayer.Idled:Connect(function(idleTime)
	lastIdle = time()
	_K.Remote.Idled:Fire(idleTime)
	task.delay(35, resetIdle)
end)
