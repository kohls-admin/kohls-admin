local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Package = script.Parent.Parent.Parent

local Util = require(Package.Shared:WaitForChild("Util"))
local Purchasables = require(script.Parent:WaitForChild("Purchasables"))
local Common = require(script.Parent:WaitForChild("UGC"):WaitForChild("Common"))

local hclToRGB = Util.Color.hclToRGB

local donationsByKey = {}
for _, data in Purchasables.donations do
	donationsByKey[string.lower(data.name)] = data
end

local function sortKeypoints(a, b)
	return a.Time < b.Time
end

local function updateTitleGradient(object: Instance, value: ColorSequence)
	local titleObj = object:FindFirstChild("Title")
	local grad = titleObj and titleObj:FindFirstChildOfClass("UIGradient")
	if grad then
		grad.Color = value
	end
end

local function oscillatingGradient(baseHue: number)
	return function(elapsed: number)
		local halfElapsed = elapsed * 0.5
		local keypoints = {}
		for i = 0, 2 do
			local step = i / 2
			local oscillate = math.abs(((halfElapsed + step) % 2) - 1) / 7
			local color = hclToRGB(Vector3.new(baseHue + oscillate, 0.4, 1))
			table.insert(keypoints, ColorSequenceKeypoint.new(step, color))
		end
		return ColorSequence.new(keypoints)
	end
end

local Title = {
	definition = {
		vip = {
			color = Color3.fromHex("#fc0"),
			assetId = { Purchasables.chatCommands[2], Purchasables.chatCommands[1] },
			gamepass = 5411126,
		},
		patron = {
			color = Color3.fromHex("#0ff"),
			assetId = donationsByKey.patron.assetId,
			gamepass = donationsByKey.patron.id,
		},
		elite = {
			color = Color3.fromHex("#0bf"),
			assetId = donationsByKey.elite.assetId,
			gamepass = donationsByKey.elite.id,
		},
		epic = {
			assetId = donationsByKey.epic.assetId,
			gamepass = donationsByKey.epic.id,
			rotation = 0,
			getValue = oscillatingGradient(3 / 7),
			update = updateTitleGradient,
		},
		hero = {
			assetId = donationsByKey.hero.assetId,
			gamepass = donationsByKey.hero.id,
			getValue = oscillatingGradient(5 / 7),
			update = updateTitleGradient,
		},
		legend = {
			assetId = donationsByKey.legend.assetId,
			gamepass = donationsByKey.legend.id,
			getValue = oscillatingGradient(0),
			update = updateTitleGradient,
		},
		mythic = {
			assetId = donationsByKey.mythic.assetId,
			gamepass = donationsByKey.mythic.id,
			getValue = function(elapsed: number)
				return ColorSequence.new(hclToRGB(Vector3.new((elapsed / 10) % 1, 0.4, 1)))
			end,
			update = updateTitleGradient,
		},
		eternal = {
			assetId = donationsByKey.eternal.assetId,
			gamepass = donationsByKey.eternal.id,
			rotation = 0,
			getValue = function(elapsed: number)
				elapsed /= 4
				local steps = 6
				local keypoints = {}
				local offset = elapsed % 1

				local colorAtStart = hclToRGB(Vector3.new(-offset, 0.4, 1))
				table.insert(keypoints, ColorSequenceKeypoint.new(0, colorAtStart))

				local colorAtEnd = hclToRGB(Vector3.new((1 - offset), 0.4, 1))
				table.insert(keypoints, ColorSequenceKeypoint.new(1, colorAtEnd))

				for i = 1, steps - 1 do
					local step = i / steps
					local color = hclToRGB(Vector3.new(step, 0.4, 1))
					local timeOffset = 1 - ((step + elapsed) % 1)
					if timeOffset > 0 and timeOffset < 1 then
						table.insert(keypoints, ColorSequenceKeypoint.new(timeOffset, color))
					end
				end
				table.sort(keypoints, sortKeypoints)
				return ColorSequence.new(keypoints)
			end,
			update = updateTitleGradient,
		},
	},
}

for _, definition in Title.definition do
	definition.ownerCache = {}
end

shared._KVIPTitle = Title

local gui = Instance.new("BillboardGui")
gui.Name = "_K_Title"
gui.MaxDistance = 256
gui.Size = UDim2.fromScale(4, 1)
gui.StudsOffset = Vector3.new(0, 3, 0)
gui.ResetOnSpawn = false
gui.LightInfluence = 0

local titleLabel = Instance.new("TextLabel")
titleLabel.AutoLocalize = false
titleLabel.Name = "Title"
titleLabel.BackgroundTransparency = 1
titleLabel.Size = UDim2.fromScale(1, 1)
titleLabel.FontFace = Font.fromEnum(Enum.Font.FredokaOne)
titleLabel.Text = "LEGEND"
titleLabel.TextScaled = true
titleLabel.TextColor3 = Color3.new(1, 1, 1)
titleLabel.Parent = gui

local stroke = Instance.new("UIStroke")
stroke.Thickness = 1
stroke.Parent = titleLabel

local gradient = Instance.new("UIGradient")
gradient.Parent = titleLabel

function Title.applyTitle(character: Model, title: string?, color: Color3?, topColor: Color3?, font: Enum.Font?)
	local titleGui = character:FindFirstChild("_K_Title")
	if titleGui then
		titleGui:Destroy()
	end
	if title == nil then
		return
	end

	local titleRef = string.lower(title)
	local titleDefinition = Title.definition[titleRef]
	if titleDefinition then
		color = color or titleDefinition.color
		topColor = topColor or titleDefinition.topColor
	end

	titleGui = gui:Clone()
	titleGui.Parent = character
	titleGui.Adornee = character:FindFirstChild("Head")
	if titleDefinition then
		titleGui:AddTag("_K" .. titleRef)
	end

	titleGui.Title.Text = title
	titleGui.Title.UIGradient.Color = ColorSequence.new(topColor or Color3.new(1, 1, 1), color or Color3.new(1, 1, 1))
	titleGui.Title.UIGradient.Rotation = titleDefinition and titleDefinition.rotation or 90
	if font then
		titleGui.Title.Font = font
	end
end
Title.Method = Title.applyTitle

if RunService:IsClient() then
	local titleCache = {}
	local activeCount = 0
	local heartbeatConn: RBXScriptConnection? = nil
	local start = os.clock()
	local fxReduced = Common.isFxReduced(Players.LocalPlayer)

	local function stopHeartbeat()
		if heartbeatConn then
			heartbeatConn:Disconnect()
			heartbeatConn = nil
		end
	end

	local function stopHeartbeatIfEmpty()
		if heartbeatConn and (fxReduced or activeCount <= 0) then
			stopHeartbeat()
		end
	end

	local function isObjectVisible(object: Instance): boolean
		if not object:IsA("GuiBase2d") then
			return false
		end
		if object.AbsoluteSize.Y <= 2 then
			return false
		end
		if object:IsA("BillboardGui") then
			return object.Enabled ~= false
		end
		if not object:IsA("GuiObject") then
			return true
		end
		local current: Instance? = object
		while current do
			if current:IsA("GuiObject") then
				if not current.Visible then
					return false
				end
			elseif current:IsA("LayerCollector") or current:IsA("ScreenGui") or current:IsA("SurfaceGui") then
				return (current :: any).Enabled ~= false
			end
			local parent = current.Parent
			if parent == current then
				break
			end
			current = parent
		end
		return false
	end

	local function ensureHeartbeat()
		if heartbeatConn or fxReduced or activeCount <= 0 then
			return
		end
		heartbeatConn = RunService.Heartbeat:Connect(function()
			if Common.isFxReduced(Players.LocalPlayer) then
				fxReduced = true
				stopHeartbeat()
				return
			end
			local elapsed = os.clock() - start
			local anyActive = false
			for _tag, cache in titleCache do
				if not next(cache.objects) then
					continue
				end
				anyActive = true
				local value = nil
				for object in cache.objects do
					if not isObjectVisible(object) then
						continue
					end
					if value == nil then
						value = cache.getValue(elapsed)
					end
					cache.update(object, value)
				end
			end
			if not anyActive then
				activeCount = 0
				stopHeartbeatIfEmpty()
			end
		end)
	end

	local function syncFxReduced()
		local nextReduced = Common.isFxReduced(Players.LocalPlayer)
		if nextReduced == fxReduced then
			return
		end
		fxReduced = nextReduced
		if fxReduced then
			stopHeartbeat()
		else
			ensureHeartbeat()
		end
	end

	GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(syncFxReduced)
	if Players.LocalPlayer then
		Players.LocalPlayer:GetAttributeChangedSignal("_KA_NoFX"):Connect(syncFxReduced)
		Players.LocalPlayer:GetAttributeChangedSignal("KAH_NoFx"):Connect(syncFxReduced)
	end

	for titleRef, definition in Title.definition do
		if not definition.update then
			continue
		end
		local tag = "_K" .. titleRef
		local cache = { getValue = definition.getValue, update = definition.update, objects = {} }
		titleCache[tag] = cache
		for _, obj in CollectionService:GetTagged(tag) do
			cache.objects[obj] = true
			activeCount += 1
		end
		CollectionService:GetInstanceAddedSignal(tag):Connect(function(obj)
			if not cache.objects[obj] then
				cache.objects[obj] = true
				activeCount += 1
				ensureHeartbeat()
			end
		end)
		CollectionService:GetInstanceRemovedSignal(tag):Connect(function(obj)
			if cache.objects[obj] then
				cache.objects[obj] = nil
				activeCount = math.max(0, activeCount - 1)
				stopHeartbeatIfEmpty()
			end
		end)
	end
	ensureHeartbeat()
end

return Title
