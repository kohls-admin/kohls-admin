local _K = require(script.Parent.Parent)
local UI = require(script.Parent:WaitForChild("UI"))

local About = require(script.Parent:WaitForChild("About"))
local Bans = require(script.Parent:WaitForChild("Bans"))
local Commands = require(script.Parent:WaitForChild("Commands"))
local Logs = require(script.Parent:WaitForChild("Logs"))
local Members = require(script.Parent:WaitForChild("Members"))
local Servers = require(script.Parent:WaitForChild("Servers"))
local Settings = require(script.Parent:WaitForChild("Settings"))
local Market = require(script.Parent:WaitForChild("Market"))

local clockStart = os.clock()

local dashboardTable = _K.client.dashboard or {}
_K.client.dashboard = dashboardTable

local AboutPage = About.new(_K)
local BansPage = Bans.new(_K)
local MarketPage = Market.new(_K)
local CommandsPage = Commands.new(_K)
local MembersPage = Members.new(_K)
local ServersPage = Servers.new(_K)
local LogsPage = Logs.new(_K)
local SettingsPage = Settings.new(_K)

rawset(dashboardTable, "About", AboutPage)
rawset(dashboardTable, "Bans", BansPage)
rawset(dashboardTable, "Market", MarketPage)
rawset(dashboardTable, "Commands", CommandsPage)
rawset(dashboardTable, "Members", MembersPage)
rawset(dashboardTable, "Servers", ServersPage)
rawset(dashboardTable, "Logs", LogsPage)
rawset(dashboardTable, "Settings", SettingsPage)

local defaultPage = if _K.Auth.hasRestrictedRole(_K.LocalPlayer.UserId) then AboutPage else MarketPage

local tabs = UI.new "Tabs" {
	CurrentPage = defaultPage,
	Tabs = {
		{ CommandsPage },
		{ BansPage },
		{ MembersPage },
		{ ServersPage },
		{ LogsPage },
		{ SettingsPage },
		{ AboutPage },
		{ MarketPage },
	},
	Vertical = true,

	_AbsoluteSize = function()
		-- can fire while the dashboard is still being built, before Window and Tabs are assigned below
		local window, dashboardTabs = rawget(dashboardTable, "Window"), rawget(dashboardTable, "Tabs")
		if not window or not dashboardTabs then
			return
		end
		local size = window._instance.AbsoluteSize
		dashboardTabs.Vertical(size.X > size.Y)
	end,
}
rawset(dashboardTable, "Tabs", tabs)

local notPaddedWhenVertical = UI.pick(tabs.Vertical, UDim.new(), UI.Theme.Padding)

local paddedWhenVertical = UI.pick(tabs.Vertical, UI.Theme.Padding, UDim.new())

local paddedWhenVerticalWithStroke = UI.pick(tabs.Vertical, UI.Theme.PaddingWithStroke, UI.Theme.PaddingStroke)

UI.edit(tabs._content)({
	BackgroundColor3 = UI.Theme.Secondary,
	BackgroundTransparency = UI.pick(tabs.Vertical, UI.Theme.TransparencyMax, 1),
	UI.corner(UI.Theme.CornerPadded),
	UI.padding {
		x = paddedWhenVertical,
	},
})

UI.edit(tabs._instance)({
	UI.padding {
		right = paddedWhenVertical,
	},
})

local dashboard = UI.new "Window" {
	Parent = UI.LayerTopInset,
	Icon = "rbxassetid://71961243872230",
	IconProperties = {
		Size = function()
			return UDim2.fromOffset(UI.Theme.FontSize(), UI.Theme.FontSize())
		end,
		UI.new "Tooltip" {
			Text = "Kohl's Admin",
		},
	},
	Position = UDim2.new(0.5, -320, 0.5, -240),
	Size = UDim2.fromOffset(648, 492),
	SizeBounds = Rect.new(128, 128, 9e9, 9e9),
	Title = "",
	Visible = false,
	tabs,
}
rawset(dashboardTable, "Window", dashboard)
dashboard._exitButton.ActiveSound(false)
dashboard._content.UIPadding:Destroy()

local dashboardVisibleSignal = dashboard._instance:GetPropertyChangedSignal("Visible")
dashboardVisibleSignal:Connect(function()
	if dashboard._instance.Visible then
		UI.notifyDisplayWatchers()
		if _K.client.showVIPPopupOnFirstOpen then
			_K.client.showVIPPopupOnFirstOpen()
		end
	end
end)
CommandsPage._instance:GetPropertyChangedSignal("Visible"):Connect(function()
	if CommandsPage._instance.Visible and _K.client.showVIPPopupOnFirstOpen then
		_K.client.showVIPPopupOnFirstOpen()
	end
end)

local titleBar = dashboard._instance.Frame.TitleBar

UI.edit(titleBar.UIPadding)({
	PaddingLeft = UI.Theme.PaddingDouble,
})

UI.edit(titleBar.Left.Title)({
	TextSize = UI.Theme.FontSize,
	TextTransparency = 0.5,
})

local timeTooltip = UI.new "Tooltip" {
	Parent = titleBar.Left.Title,
}

-- The local UTC offset as text, e.g. "UTC+7", "UTC-3:30" or "UTC".
local function formatUtcOffset(now: DateTime): string
	local localTime = now:ToLocalTime()
	local localAsUtc = DateTime.fromUniversalTime(
		localTime.Year,
		localTime.Month,
		localTime.Day,
		localTime.Hour,
		localTime.Minute,
		localTime.Second
	)
	local offsetMinutes = math.round((localAsUtc.UnixTimestamp - now.UnixTimestamp) / 60)
	if offsetMinutes == 0 then
		return "UTC"
	end
	local sign = if offsetMinutes < 0 then "-" else "+"
	local hours = math.abs(offsetMinutes) // 60
	local minutes = math.abs(offsetMinutes) % 60
	return if minutes == 0 then `UTC{sign}{hours}` else `UTC{sign}{hours}:{string.format("%02d", minutes)}`
end

local function updateClockDisplay()
	local now = DateTime.now()
	dashboard.Title(now:FormatLocalTime("LT", "en-us"))
	timeTooltip.Text(`{now:FormatLocalTime("dddd, LL", UI.LocalPlayer.LocaleId)} ({formatUtcOffset(now)})`)
end
dashboardVisibleSignal:Connect(function()
	if dashboard._instance.Visible then
		updateClockDisplay()
	end
end)
task.spawn(function()
	while true do
		if not dashboard._instance.Visible then
			dashboardVisibleSignal:Wait()
			continue
		end
		updateClockDisplay()
		task.wait(1)
	end
end)

local parented = {}
for _, page in
	{
		_K.client.dashboard.Bans,
		_K.client.dashboard.Commands,
		_K.client.dashboard.Logs,
		_K.client.dashboard.Members,
		_K.client.dashboard.Settings,
	}
do
	local instance = if type(page) == "table" then page._instance else page
	local moveToTitleBar = UI.signal(false)

	local function update()
		local parent = instance.Parent
		local move = parent
			and parent:IsDescendantOf(dashboard._instance)
			and tabs._pages.CurrentPage == parent
			and tabs.Vertical()

		moveToTitleBar(move, true)
	end

	instance:GetPropertyChangedSignal("Parent"):Connect(update)
	tabs._pages:GetPropertyChangedSignal("CurrentPage"):Connect(function()
		local current = tabs._pageCache[tabs._pages.CurrentPage]
		if current == instance or moveToTitleBar:peek() then
			update()
		end
	end)
	UI.effect(UI.on(tabs.Vertical, update, true)):get()
	if tabs._pageCache[tabs._pages.CurrentPage] == instance then
		update()
	end

	UI.edit(page._input._instance)({
		UI.flex(UI.pick(moveToTitleBar, "fill", "none")),
	})
	UI.edit(page._input)({
		Size = function()
			local y = if moveToTitleBar() then 0 else 1
			return UDim2.new(y, 0, 0, UI.Theme.FontSize() + UI.Theme.Padding().Offset * 2)
		end,
		LayoutOrder = function()
			return if moveToTitleBar() then 4 else -1
		end,
		Parent = function()
			local move = moveToTitleBar()
			parented[page] = if move then true else nil
			local spacer = titleBar:FindFirstChild("Spacer")
			if spacer then
				spacer.Visible = next(parented) == nil
			end
			return if move then titleBar else instance
		end,
	})
	UI.edit(page._scroller.UIPadding)({
		PaddingTop = paddedWhenVerticalWithStroke,
		PaddingBottom = paddedWhenVerticalWithStroke,
	})
end

UI.edit(_K.client.dashboard.Logs._scroller.UIPadding)({
	PaddingTop = UDim.new(),
})

UI.edit(tabs._instance.Bar.UIPadding)({
	PaddingBottom = notPaddedWhenVertical,
})

UI.edit(tabs._instance.Bar.Tabs)({
	UI.new "Spacer" {
		LayoutOrder = 9e8 - 1,
		Visible = tabs.Vertical,
	},
})

UI.edit(tabs._instance.Bar.Tabs.Market)({
	LayoutOrder = 9e8,
})

UI.edit(tabs._instance.Bar.Tabs.Market.UIContent.Label)({
	Name = "Title",
	UI.gradient(),
})

tabs._instance.Bar.Tabs.Market.UIContent:AddTag("_Keternal")

-- a dot on the tab while the Kohl group has a new item this player hasn't opened the Market to see
UI.new "Frame" {
	Name = "News",
	Parent = tabs._instance.Bar.Tabs.Market,
	AnchorPoint = Vector2.new(1, 0),
	BackgroundColor3 = Color3.fromRGB(0, 200, 0),
	Position = UDim2.new(1, -4, 0, 4),
	Size = UDim2.fromOffset(8, 8),
	Visible = _K.client.dashboard.Market.news,
	ZIndex = 2,

	UI.corner(UDim.new(1, 0)),
}

local tabBarSize = UI.property(tabs._instance.Bar, "AbsoluteSize")

UI.edit(titleBar.Left)({
	Size = function()
		return if tabs.Vertical()
			then UDim2.fromOffset(tabBarSize().X - UI.Theme.Padding().Offset * 3, 0)
			else UDim2.new()
	end,
})

local statusLabelPosition = UI.computed(function()
	return UDim2.fromOffset(UI.Theme.FontSize() + UI.Theme.PaddingHalf().Offset, 0)
end)

local function statusIconLabel(name, imageDefinition, labelDefinition, tooltipDefinition)
	return UI.new "Frame" {
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		Name = name,
		Size = UDim2.new(0, 0, 1, 0),
		UI.edit(UI.new "ImageLabel" {
			BackgroundTransparency = 1,
			Image = UI.Theme.Image.Signal,
			ImageColor3 = UI.Theme.PrimaryText,
			ImageTransparency = 0.5,
			Size = UDim2.new(1, 0, 1, 0),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
		})(imageDefinition or {}),
		UI.edit(UI.new "TextLabel" {
			Name = "Label",
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			Position = statusLabelPosition,
			Size = UDim2.fromScale(0, 1),
			FontFace = UI.Theme.FontMono,
			Text = "?",
			TextColor3 = UI.Theme.PrimaryText,
			TextSize = UI.Theme.FontSize,
			TextTransparency = 0.5,
		})(labelDefinition or {}),
		UI.edit(UI.new "Tooltip" { FontFace = UI.Theme.FontMono, Text = name })(tooltipDefinition or {}),
	}
end

local function getAvgLow(buffer, avg, low, sum, nextAvgUpdate)
	local now = os.clock()
	if now > nextAvgUpdate and #buffer > 0 then
		nextAvgUpdate = now + 2
		table.sort(buffer)
		avg, low = math.round(sum / #buffer), 0
		local lowCount = math.ceil(#buffer / 100)
		for i = 1, lowCount do
			low += buffer[i]
		end
		low //= lowCount
		sum = 0
		table.clear(buffer)
	end
	return avg, low, sum, nextAvgUpdate
end

local function oklabHue(color: Color3): number
	local lab = UI.Color.Oklab.fromRGB(color)
	return math.atan2(lab.Z, lab.Y) / (2 * math.pi)
end

-- interpolates only the Oklab hue (green -> yellow -> red) at fixed chroma/lightness, so the midpoint stays vivid;
-- the shorter way round the hue circle, for themes whose hues straddle the wrap
local function lerpGreenRed(alpha: number)
	local from = oklabHue(UI.Theme.Valid:peek())
	local delta = (oklabHue(UI.Theme.Invalid:peek()) - from + 0.5) % 1 - 0.5
	return _K.Util.Color.hclToRGB(Vector3.new(from + delta * alpha, 0.4, 1))
end

local statusConnections: { RBXScriptConnection } = {}
local dashboardDestroyed = false
dashboard._instance.Destroying:Once(function()
	dashboardDestroyed = true
	for _, conn in statusConnections do
		conn:Disconnect()
	end
	table.clear(statusConnections)
end)

local function bindVisibleHeartbeat(sampleFn: () -> (), updateDisplay: () -> ())
	local hbConn: RBXScriptConnection? = nil
	local function disconnectHb()
		if hbConn then
			hbConn:Disconnect()
			hbConn = nil
		end
	end

	local function syncVisible()
		if dashboardDestroyed then
			disconnectHb()
			return
		end
		if dashboard._instance.Visible then
			if not hbConn then
				hbConn = _K.Service.Run.Heartbeat:Connect(sampleFn)
			end
			updateDisplay()
		else
			disconnectHb()
		end
	end

	table.insert(statusConnections, dashboardVisibleSignal:Connect(syncVisible))
	table.insert(statusConnections, dashboard._instance.Destroying:Once(disconnectHb))
	syncVisible()

	task.spawn(function()
		while not dashboardDestroyed do
			if not dashboard._instance.Visible then
				dashboardVisibleSignal:Wait()
				continue
			end
			task.wait(1)
			if not dashboardDestroyed and dashboard._instance.Visible then
				updateDisplay()
			end
		end
		disconnectHb()
	end)
end

UI.new "Frame" {
	Name = "StatusBar",
	Parent = dashboard._instance.Frame,
	LayoutOrder = 2 ^ 31 - 1,
	AnchorPoint = Vector2.new(0, 1),
	BackgroundTransparency = 1,
	ClipsDescendants = true,
	Position = UDim2.fromScale(0, 1),
	Size = function()
		return UDim2.new(1, 0, 0, UI.Theme.FontSizeSmall() + UI.Theme.PaddingDouble().Offset)
	end,

	UI.new "Frame" {
		Name = "Content",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		UI.list {
			direction = "x",
			verticalAlign = "center",
			gap = UI.Theme.PaddingDouble,
		},
		UI.padding(UI.Theme.Padding),
		statusIconLabel("Ping", {
			Image = UI.Theme.Image.SignalSheet,
			ImageRectSize = Vector2.new(86, 86),
		}, {
			function(instance)
				local ping, max, avg, nFrames, sum = 0, 0, 0, 0, 0
				local nextAvgUpdate = os.clock()

				local function samplePing()
					ping = math.round(_K.Service.Players.LocalPlayer:GetNetworkPing() * 1000)
					max = math.min(math.max(max, ping), 30000)
					nFrames += 1
					sum += ping
				end

				local function updateDisplay()
					if nFrames == 0 then
						samplePing()
					end
					if os.clock() > nextAvgUpdate then
						nextAvgUpdate = os.clock() + 2
						avg = if nFrames > 0 then sum // nFrames else ping
						sum, nFrames = 0, 0
					elseif avg == 0 then
						avg = ping
					end

					local alpha = math.clamp(ping / 350, 0, 1)
					local color = lerpGreenRed(alpha)
					instance.Parent.ImageLabel.ImageRectOffset =
						Vector2.new(math.round((1 - alpha) * 4) * 90 + math.ceil(alpha), 0)
					instance.Parent.ImageLabel.ImageColor3 = color
					instance.TextColor3 = color
					instance.Text = `{avg}ms`

					local tooltip = UI.Class.Tooltip.Cache[instance.Parent]
					if tooltip then
						tooltip.Text(`Ping\n\n<b>Avg:</b>     {avg}ms\n<b>Max:</b>     {max}ms`)
					end
				end

				bindVisibleHeartbeat(samplePing, updateDisplay)
			end,
		}),
		statusIconLabel("FPS", {
			Image = UI.Theme.Image.Pace,
		}, {
			function(instance)
				local fps, max, avg, low, sum = 0, 0, 0, 0, 0
				local buffer, nextAvgUpdate = {}, os.clock()

				local function sampleFPS()
					local frameTime = _K.Service.Stats.FrameTime
					if frameTime > 0 then
						fps = math.round(1 / frameTime)
					end
					max = math.clamp(fps, max, 240)
					sum += fps
					table.insert(buffer, fps)
				end

				local function updateDisplay()
					if #buffer == 0 then
						sampleFPS()
					end
					avg, low, sum, nextAvgUpdate = getAvgLow(buffer, avg, low, sum, nextAvgUpdate)
					avg = math.clamp(avg, 0, 240)

					local alpha = if max > 0 then math.clamp(fps / max, 0, 1) else 1
					local color = lerpGreenRed(1 - alpha)
					instance.Parent.ImageLabel.ImageColor3 = color
					instance.TextColor3 = color
					instance.Text = `{avg} fps`

					local tooltip = UI.Class.Tooltip.Cache[instance.Parent]
					if tooltip then
						tooltip.Text(
							`Frames Per Second\n\n<b>1% Low:</b>  {low} fps\n<b>Avg:</b>     {avg} fps\n<b>Max:</b>     {max} fps`
						)
					end
				end

				bindVisibleHeartbeat(sampleFPS, updateDisplay)
			end,
		}),
		UI.new "Spacer" {},
		statusIconLabel("Uptime", {
			Image = UI.Theme.Image.Hourglass_Bottom,
		}, {
			function(instance)
				local function updateDisplay()
					local uptime = math.round(workspace:GetServerTimeNow() - _K.script:GetAttribute("ServerStartTime"))
					instance.Text = _K.Util.Time.clock(uptime)

					local tooltip = UI.Class.Tooltip.Cache[instance.Parent]
					if tooltip then
						tooltip.Text(
							`Uptime\n\n<b>Server:</b>  {instance.Text}\n<b>Client:</b>  {_K.Util.Time.clock(time())}`
						)
					end
				end

				dashboardVisibleSignal:Connect(function()
					if dashboard._instance.Visible then
						updateDisplay()
					end
				end)

				task.spawn(function()
					while true do
						if not dashboard._instance.Visible then
							dashboardVisibleSignal:Wait()
							continue
						end
						updateDisplay()
						task.wait(1)
					end
				end)
			end,
		}),
		statusIconLabel("Kohl's Admin Version", {
			Image = UI.Theme.Image.Graph1,
			ImageTransparency = UI.Theme.TransparencyStrong,
		}, {
			Text = `{_K.VERSION}`,
			TextTransparency = UI.Theme.TransparencyStrong,
		}),
	},
}

if not _K.client.commandBarVisible then
	_K.client.commandBarVisible = if _K.client.commandBarReady and _K.client.CommandBar
		then UI.property(_K.client.CommandBar.Bar, "Visible")
		else UI.signal(false)
end

local titleBarButtonSize = UI.computed(function()
	local size = UI.Theme.FontSizeLargest()
	return UDim2.fromOffset(size, size)
end)

local function toggleCommandBar()
	if _K.client.commandBarVisible:peek() then
		_K.client.CommandBar.hide()
	else
		_K.client.CommandBar.show()
	end
end

-- add a command bar toggle button next to the exit button
_K.client.toggleCommandBar = UI.new "Button" {
	BackgroundTransparency = 1,
	HoverTransparency = 1,
	Size = titleBarButtonSize,
	Icon = UI.Theme.Image.Terminal,
	IconProperties = {
		ImageColor3 = UI.Theme.PrimaryText,
		Size = UDim2.new(0.75, 0, 0.75, 0),
	},
	Text = "",
	Parent = dashboard._instance.Frame.TitleBar,
	LayoutOrder = 8,
	Visible = _K.client.commandBarEnabled == true,

	Activated = toggleCommandBar,
}
_K.client.toggleCommandBar._instance:FindFirstChildOfClass("UIStroke"):Destroy()
UI.edit(_K.client.toggleCommandBar._content.IconFrame.Icon)({
	ImageTransparency = function()
		return if _K.client.commandBarVisible() then 0 elseif _K.client.toggleCommandBar._hovering() then 0.5 else 0.75
	end,
})

UI.new "Tooltip" {
	Parent = _K.client.toggleCommandBar,
	Hovering = _K.client.toggleCommandBar._hovering,
	Text = "Command Bar",
}

local _ = dashboard._exitButton._instance.Activated:Connect(function()
	if _K.client.closeDashboard then
		_K.client.closeDashboard()
	else
		dashboard._instance.Visible = false
	end
end)

task.spawn(_K.log, `Dashboard loaded in {math.round((os.clock() - clockStart) * 1000)} ms`, "DEBUG")

return dashboardTable
