--!strict
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local InsertService = game:GetService("InsertService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Package = script.Parent.Parent.Parent.Parent

local UtilFolder = Package.Shared:WaitForChild("Util")
local Color = require(UtilFolder:WaitForChild("Color"))
local Retry = require(UtilFolder:WaitForChild("Retry"))
local Common = require(script.Parent:WaitForChild("Common"))

local hclToRGB = Color.hclToRGB

local HAT_NAME = "SuperCrown"

local ensureHat = Common.makeHatBuilder(function(): Accessory?
	local ok, result = Retry(function()
		return InsertService:CreateMeshPartAsync(
			"rbxassetid://18966762965",
			Enum.CollisionFidelity.Box,
			Enum.RenderFidelity.Automatic
		)
	end)
	if not (ok and result) then
		if not ok then
			warn(result)
		end
		return nil
	end

	local newHat = Instance.new("Accessory")
	newHat.AccessoryType = Enum.AccessoryType.Hat
	newHat.Name = HAT_NAME
	newHat.AttachmentPoint = CFrame.new(0, -1, 0)
	newHat:AddTag("_KSuperCrown")

	local handle = result
	handle.Parent = newHat
	handle.Name = "Handle"
	handle.Color = Color3.new(1, 1, 1)
	handle.CastShadow = false
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Massless = true
	handle.Locked = true
	handle.Material = Enum.Material.Neon

	local attachment = Instance.new("Attachment")
	attachment.Name = "HatAttachment"
	attachment.CFrame = CFrame.new(0, -1.5, 0)
	attachment.Parent = handle

	local fire = Instance.new("Fire")
	fire.Color = Color3.new(0, 0, 0)
	fire.SecondaryColor = Color3.new(0, 0, 0)
	fire.Heat = 4
	fire.Size = 2
	fire.Parent = handle

	return newHat
end)

if RunService:IsClient() then
	-- handle crown animations (supports both AccessoryWeld and RigidConstraint attachments)
	type Shown = Common.JointState
	local crowns: { [Instance]: Shown }, rainbowCrowns: { [Instance]: boolean } = {}, {}
	local fxReduced = Common.isFxReduced(Players.LocalPlayer)

	local function restoreCrownRainbow(obj: Instance)
		if not (obj:IsA("Accessory") and obj.Parent) then
			return
		end
		local handle = obj:FindFirstChild("Handle")
		if handle and handle:IsA("BasePart") then
			local savedColor = obj:GetAttribute("_KCrownColor")
			handle.Color = if typeof(savedColor) == "Color3" then savedColor else Color3.new(1, 1, 1)
			local fire = handle:FindFirstChild("Fire")
			if fire and fire:IsA("Fire") then
				local savedFire = obj:GetAttribute("_KCrownFireColor")
				fire.SecondaryColor = if typeof(savedFire) == "Color3" then savedFire else Color3.new()
			end
		end
	end

	local heartbeatConn: RBXScriptConnection? = nil
	local function stopHeartbeat()
		if heartbeatConn then
			heartbeatConn:Disconnect()
			heartbeatConn = nil
		end
	end

	local function stopHeartbeatIfEmpty()
		if heartbeatConn and (fxReduced or (next(crowns) == nil and next(rainbowCrowns) == nil)) then
			stopHeartbeat()
		end
	end

	local function ensureHeartbeat()
		if heartbeatConn or fxReduced or (next(crowns) == nil and next(rainbowCrowns) == nil) then
			return
		end
		heartbeatConn = RunService.Heartbeat:Connect(function()
			if Common.isFxReduced(Players.LocalPlayer) then
				fxReduced = true
				stopHeartbeat()
				for _, state in crowns do
					Common.restoreAccessoryJoint(state)
				end
				for crown in rainbowCrowns do
					restoreCrownRainbow(crown)
				end
				return
			end
			local hasCrowns = next(crowns) ~= nil
			local hasRainbow = next(rainbowCrowns) ~= nil
			if not hasCrowns and not hasRainbow then
				stopHeartbeatIfEmpty()
				return
			end
			local t = time()
			if hasCrowns then
				local tpi = t % (math.pi * 2)
				local cframe = CFrame.new(0, math.sin(tpi) / 8, 0) * CFrame.Angles(0, tpi, 0)
				for crown, state in crowns do
					if not crown.Parent then
						crowns[crown] = nil
						continue
					end
					local handle = crown:FindFirstChild("Handle")
					if handle and handle:IsA("BasePart") then
						Common.placeAccessory(state, handle, cframe)
					end
				end
			end
			if hasRainbow then
				local color = hclToRGB(Vector3.new((t / 10) % 1, 0.4, 1))
				for crown in rainbowCrowns do
					if not crown.Parent then
						rainbowCrowns[crown] = nil
						continue
					end
					local handle = crown:FindFirstChild("Handle")
					if handle and handle:IsA("BasePart") then
						handle.Color = color
						local fire = handle:FindFirstChild("Fire")
						if fire and fire:IsA("Fire") then
							fire.SecondaryColor = color
						end
					end
				end
			end
			stopHeartbeatIfEmpty()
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
			for _, state in crowns do
				Common.restoreAccessoryJoint(state)
			end
			for crown in rainbowCrowns do
				restoreCrownRainbow(crown)
			end
		else
			ensureHeartbeat()
		end
	end

	GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(syncFxReduced)
	if Players.LocalPlayer then
		Players.LocalPlayer:GetAttributeChangedSignal("_KA_NoFX"):Connect(syncFxReduced)
		Players.LocalPlayer:GetAttributeChangedSignal("KAH_NoFx"):Connect(syncFxReduced)
	end

	CollectionService:GetInstanceAddedSignal("_KSuperCrown"):Connect(function(obj)
		crowns[obj] = {}
		ensureHeartbeat()
	end)
	CollectionService:GetInstanceRemovedSignal("_KSuperCrown"):Connect(function(obj)
		local state = crowns[obj]
		if state then
			Common.restoreAccessoryJoint(state)
		end
		crowns[obj] = nil
		stopHeartbeatIfEmpty()
	end)
	for _, obj in CollectionService:GetTagged("_KSuperCrown") do
		crowns[obj] = {}
	end
	CollectionService:GetInstanceAddedSignal("_KSuperCrownRainbow"):Connect(function(obj)
		rainbowCrowns[obj] = true
		ensureHeartbeat()
	end)
	CollectionService:GetInstanceRemovedSignal("_KSuperCrownRainbow"):Connect(function(obj)
		rainbowCrowns[obj] = nil
		restoreCrownRainbow(obj)
		stopHeartbeatIfEmpty()
	end)
	for _, obj in CollectionService:GetTagged("_KSuperCrownRainbow") do
		rainbowCrowns[obj] = true
	end
	ensureHeartbeat()
end

type CrownLook = { key: string, colors: { Color3 }? }

local COLORS: { [string]: { Color3 } } = {
	dark = { Color3.new(), Color3.new(1, 1, 1) },
	black = { Color3.new(), Color3.new(1, 1, 1) },
	gold = { Color3.fromRGB(170, 125, 0), Color3.new() },
}

local LOOKS: { [number]: CrownLook } = {
	[18966788838] = { key = "light", colors = nil },
	[106645613603989] = { key = "dark", colors = COLORS.dark },
	[99317257118206] = { key = "gold", colors = COLORS.gold },
}

return {
	Name = HAT_NAME,
	MatchId = "rbxassetid://18966762965",
	Looks = LOOKS,
	Method = function(character: Model, accessory: (Accessory | number | string)?, variantHint: number?): Accessory?
		local colors: { Color3 }? = nil
		local variantKey = "light"
		local wornAccessory: Accessory? = nil
		if accessory ~= nil then
			if typeof(accessory) == "Instance" then
				-- only replace the wearer's own accessory
				if not (accessory:IsA("Accessory") and accessory:IsDescendantOf(character)) then
					return nil
				end
				wornAccessory = accessory
				local hinted = if variantHint then LOOKS[variantHint] else nil
				if hinted then
					colors = hinted.colors
					variantKey = hinted.key
				else
					local _, textureNum = Common.readHandleInfo(accessory)
					if textureNum == 74391200400192 then
						colors = COLORS.dark
						variantKey = "dark"
					elseif textureNum == 115319077247149 then
						colors = COLORS.gold
						variantKey = "gold"
					end
				end
			elseif typeof(accessory) == "number" and LOOKS[accessory] then
				local look = LOOKS[accessory]
				colors = look.colors
				variantKey = look.key
			elseif typeof(accessory) == "string" then
				local lower = string.lower(accessory :: string)
				if string.find(lower, "dark", 1, true) or string.find(lower, "black", 1, true) then
					colors = COLORS.dark
					variantKey = "dark"
				elseif string.find(lower, "gold", 1, true) then
					colors = COLORS.gold
					variantKey = "gold"
				end
			end
		end

		local template = ensureHat()
		if not template then
			return nil
		end
		if not character.Parent then
			return nil
		end
		if wornAccessory and not wornAccessory:IsDescendantOf(character) then
			return nil
		end

		local existing = character:FindFirstChild(HAT_NAME)
		if existing then
			existing:Destroy()
		end
		if wornAccessory then
			wornAccessory:Destroy()
		end

		local clone = template:Clone()
		local handle = clone:FindFirstChild("Handle")
		if handle and handle:IsA("BasePart") then
			local fire = handle:FindFirstChild("Fire")
			if colors then
				local primary, secondary = colors[1], colors[2]
				handle.Color = primary
				if fire and fire:IsA("Fire") then
					fire.Color = secondary
					fire.SecondaryColor = secondary
				end
			end

			clone:SetAttribute("_KVariant", variantKey)
			clone:SetAttribute("_KCrownColor", handle.Color)
			if fire and fire:IsA("Fire") then
				clone:SetAttribute("_KCrownFireColor", fire.Color)
			end
		end

		Common.attachAccessory(character, clone)

		return clone
	end,
}
