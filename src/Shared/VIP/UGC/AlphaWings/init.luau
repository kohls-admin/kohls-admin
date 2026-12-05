--!strict
local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local InsertService = game:GetService("InsertService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Package = script.Parent.Parent.Parent.Parent

local Util = require(Package.Shared:WaitForChild("Util"))
local Common = require(script.Parent:WaitForChild("Common"))

local hclToRGB = Util.Color.hclToRGB

local HAT_NAME = "_KAlphaWings"
local MESH = "rbxassetid://89119211625300"
local FIXED_MESH = "rbxassetid://139540637914262"
local RIGGED_MESH = "rbxassetid://135389107063517"

local WHITE_TEX, DARK_TEX, GOLD_TEX = 18966762989, 74391200400192, 115319077247149
local HANDLE_COLOR = Color3.fromRGB(163, 162, 165)

local SURFACES: { [number]: string } = {
	[93174615124972] = "Chrome",
	[136889868415494] = "Gold",
	[123880225378584] = "Ink",
	[124560295474897] = "Void",
	[84146780722896] = "Aether",
}

type Look = {
	color: Color3?,
	tint: Color3?,
	mesh: number?,
	texture: number?,
	roughness: number?,
}

local LOOKS: { [number]: Look } = {
	-- New PBR Alpha Wings
	[93174615124972] = { mesh = 139540637914262, tint = Color3.new(1, 1, 1), roughness = 123901350785616 },
	[136889868415494] = { mesh = 139540637914262, tint = Color3.fromHex("#ffbf00"), roughness = 123901350785616 },
	[123880225378584] = { mesh = 139540637914262, tint = Color3.new(), roughness = 123901350785616 },
	[124560295474897] = { mesh = 139540637914262, tint = Color3.new(), roughness = 116860516523886 },
	[84146780722896] = { mesh = 139540637914262, tint = Color3.new(1, 1, 1), roughness = 0 },
	-- Legacy neon Alpha Wings
	[133292294488871] = { color = Color3.fromRGB(170, 170, 170), texture = WHITE_TEX },
	[110848154960799] = { color = Color3.new(), texture = DARK_TEX },
	[92807314389236] = { color = Color3.fromRGB(170, 125, 0), texture = GOLD_TEX },
}

local NAME_TO_VARIANT: { { key: string, id: number } } = {
	{ key = "chrome", id = 93174615124972 },
	{ key = "ink", id = 123880225378584 },
	{ key = "void", id = 124560295474897 },
	{ key = "aether", id = 84146780722896 },
	{ key = "dark", id = 110848154960799 },
	{ key = "black", id = 110848154960799 },
	{ key = "gold", id = 92807314389236 },
	{ key = "light", id = 133292294488871 },
	{ key = "white", id = 133292294488871 },
}

local MATERIALS: { [string]: Enum.Material } = {}
for _, item in Enum.Material:GetEnumItems() do
	MATERIALS[item.Name] = item :: Enum.Material
end

local function resolveServerFolder(): Instance?
	if not RunService:IsServer() then
		return nil
	end
	local k = shared._K_INTERFACE
	if type(k) == "table" and typeof(k.Server) == "Instance" then
		return k.Server
	end
	local serverStorage = game:GetService("ServerStorage")
	for _, child in serverStorage:GetChildren() do
		if child:FindFirstChild("Bones") or child:FindFirstChild("WingAnimation") then
			return child
		end
	end
	return serverStorage:FindFirstChild("Server")
end

local serverFolder = resolveServerFolder()
local bonesModule = script:FindFirstChild("Bones") or (serverFolder and serverFolder:FindFirstChild("Bones"))
local wingAnimationTemplate = script:FindFirstChild("WingAnimation")
	or (serverFolder and serverFolder:FindFirstChild("WingAnimation"))
local surfacesFolder = script:FindFirstChild("Surfaces")

local function matchVariantFromAccessory(accessory: Accessory): number
	local meshId, texture, _, roughness, tint = Common.readHandleInfo(accessory)
	local mesh = Common.assetNumber(meshId)
	for id, look in LOOKS do
		if
			(look.mesh == nil or look.mesh == mesh)
			and (look.texture == nil or look.texture == texture)
			and (look.roughness == nil or look.roughness == roughness)
			and (look.tint == nil or (tint ~= nil and Common.sameTint(look.tint, tint)))
		then
			return id
		end
	end
	return if mesh == 139540637914262 then 84146780722896 else 133292294488871
end

local function lookColor(id: number): Color3
	local look = LOOKS[id]
	if not look then
		return Color3.fromRGB(170, 170, 170)
	end
	return look.color or look.tint or Color3.new(1, 1, 1)
end

local function paint(accessory: Accessory, color: Color3)
	local wings = accessory:FindFirstChild("Wings")
	if not (wings and wings:IsA("MeshPart")) then
		if wings and wings:IsA("BasePart") then
			wings.Color = color
		end
		return
	end
	local id = tonumber(accessory:GetAttribute("_KVariant")) or 0
	local surfaceName: string? = SURFACES[id]
	local material = accessory:GetAttribute("_KMaterial")
	local texture = accessory:GetAttribute("_KTexture")
	local reflectance = accessory:GetAttribute("_KReflectance")
	if material ~= nil or texture ~= nil or reflectance ~= nil then
		surfaceName = nil
	elseif color ~= Color3.new() then
		if surfaceName == "Ink" then
			surfaceName = "Chrome"
		elseif surfaceName == "Void" then
			surfaceName = "VoidColor"
		end
	end
	local surface: SurfaceAppearance? = nil
	for _, child in wings:GetChildren() do
		if child:IsA("SurfaceAppearance") then
			if surface == nil and surfaceName and child:GetAttribute("_KWingSurface") == surfaceName then
				surface = child
			else
				child:Destroy()
			end
		end
	end
	wings.TextureID = if type(texture) == "string" then texture else ""
	wings.Reflectance = if type(reflectance) == "number" then reflectance else 0
	local named = if type(material) == "string" then MATERIALS[material] else nil
	wings.Material = named or if SURFACES[id] then Enum.Material.Plastic else Enum.Material.Neon
	if surfaceName then
		if surface == nil and surfacesFolder then
			local template = surfacesFolder:FindFirstChild(surfaceName)
			if template and template:IsA("SurfaceAppearance") then
				local cloned = template:Clone()
				cloned.Name = "SurfaceAppearance"
				cloned:SetAttribute("_KWingSurface", surfaceName)
				cloned.Parent = wings
				surface = cloned
			end
		end
		if surface then
			wings.Color = HANDLE_COLOR
			surface.Color = color
			if surfaceName == "Aether" then
				pcall(function()
					(surface :: any).EmissiveTint = color
				end)
			end
			return
		end
	end
	wings.Color = color
end

local ensureHat = Common.makeHatBuilder(function(): Accessory?
	local ok, result = Util.Retry(function()
		return InsertService:CreateMeshPartAsync(RIGGED_MESH, Enum.CollisionFidelity.Box, Enum.RenderFidelity.Precise)
	end)
	if not (ok and result) then
		if not ok then
			warn(result)
		end
		return nil
	end

	local newHat = Instance.new("Accessory")
	newHat.AccessoryType = Enum.AccessoryType.Back
	newHat.Name = HAT_NAME
	newHat:AddTag("_KAlphaWings")

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Transparency = 1
	handle.CanCollide = false
	handle.CanQuery = false
	handle.CanTouch = false
	handle.Massless = true
	handle.Locked = true
	handle.Parent = newHat

	local attachment = Instance.new("Attachment")
	attachment.CFrame = CFrame.new(0, -0.5, 0)
	attachment.Name = "BodyBackAttachment"
	attachment.Parent = handle

	local wingMesh = result
	wingMesh:AddTag("_KAlphaWings")
	wingMesh.Parent = newHat
	wingMesh.Name = "Wings"
	wingMesh.Color = Color3.fromRGB(170, 170, 170)
	wingMesh.CastShadow = false
	wingMesh.CanCollide = false
	wingMesh.CanQuery = false
	wingMesh.CanTouch = false
	wingMesh.Massless = true
	wingMesh.Locked = true
	wingMesh.Material = Enum.Material.Neon
	wingMesh:SetAttribute("OriginalSize", wingMesh.Size)

	local weld = Instance.new("Weld")
	weld.Part0 = handle
	weld.Part1 = wingMesh
	weld.Parent = wingMesh

	if bonesModule and bonesModule:IsA("ModuleScript") then
		local Bones = require(bonesModule) :: Instance
		for _, bone in Bones:GetChildren() do
			local clone = bone:Clone() :: Bone
			clone:SetAttribute("WingSide", if clone.CFrame.X < 0 then -1 else 1)
			clone.Parent = wingMesh
		end
	end

	if wingAnimationTemplate then
		wingAnimationTemplate:Clone().Parent = wingMesh
	end

	return newHat
end)

local function setEmissiveTint(surface: any, color: Color3)
	surface.EmissiveTint = color
end

if RunService:IsClient() then
	type RainbowEntry = {
		mesh: BasePart?,
		surface: SurfaceAppearance?,
		isAether: boolean,
		initialized: boolean,
	}
	local rainbow: { [Instance]: RainbowEntry } = {}
	local heartbeatConn: RBXScriptConnection? = nil
	local lastRainbowTick = 0
	local RAINBOW_INTERVAL = 1 / 20
	local fxReduced = Common.isFxReduced(Players.LocalPlayer)

	local function restoreWingsColor(obj: Instance)
		if obj:IsA("Accessory") and obj.Parent then
			local saved = obj:GetAttribute("_KWingsColor")
			local color = if typeof(saved) == "Color3"
				then saved
				else lookColor(tonumber(obj:GetAttribute("_KVariant")) or 0)
			paint(obj, color)
		end
	end

	local function stopHeartbeat()
		if heartbeatConn then
			heartbeatConn:Disconnect()
			heartbeatConn = nil
		end
	end

	local function stopHeartbeatIfEmpty()
		if heartbeatConn and (fxReduced or next(rainbow) == nil) then
			stopHeartbeat()
		end
	end

	local function ensureHeartbeat()
		if heartbeatConn or fxReduced or next(rainbow) == nil then
			return
		end
		lastRainbowTick = 0
		heartbeatConn = RunService.Heartbeat:Connect(function()
			if Common.isFxReduced(Players.LocalPlayer) then
				fxReduced = true
				stopHeartbeat()
				for wings, entry in rainbow do
					entry.initialized = false
					restoreWingsColor(wings)
				end
				return
			end
			local now = time()
			if now - lastRainbowTick < RAINBOW_INTERVAL then
				return
			end
			lastRainbowTick = now
			if next(rainbow) then
				local color = hclToRGB(Vector3.new((now / 10) % 1, 0.4, 1))
				for wings, entry in rainbow do
					if not wings or not wings.Parent then
						rainbow[wings :: Instance] = nil
						continue
					end
					if wings:IsA("Accessory") then
						local wingsMesh = entry.mesh
						if not wingsMesh or wingsMesh.Parent ~= wings then
							local found = wings:FindFirstChild("Wings")
							wingsMesh = if found and found:IsA("BasePart") then found else nil
							entry.mesh = wingsMesh
							entry.initialized = false
							entry.surface = nil
						end
						if wingsMesh then
							if not entry.initialized or (entry.surface and entry.surface.Parent ~= wingsMesh) then
								paint(wings, color)
								local foundSurface = wingsMesh:FindFirstChildOfClass("SurfaceAppearance")
								entry.surface = foundSurface
								entry.isAether = foundSurface ~= nil
									and foundSurface:GetAttribute("_KWingSurface") == "Aether"
								entry.initialized = true
							elseif entry.surface then
								entry.surface.Color = color
								if entry.isAether then
									pcall(setEmissiveTint, entry.surface, color)
								end
							else
								wingsMesh.Color = color
							end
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
			for wings, entry in rainbow do
				entry.initialized = false
				restoreWingsColor(wings)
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

	CollectionService:GetInstanceAddedSignal("_KAlphaWingsRainbow"):Connect(function(obj)
		rainbow[obj] = { mesh = nil, surface = nil, isAether = false, initialized = false }
		ensureHeartbeat()
	end)
	CollectionService:GetInstanceRemovedSignal("_KAlphaWingsRainbow"):Connect(function(obj)
		rainbow[obj] = nil
		restoreWingsColor(obj)
		stopHeartbeatIfEmpty()
	end)
	for _, obj in CollectionService:GetTagged("_KAlphaWingsRainbow") do
		rainbow[obj] = { mesh = nil, surface = nil, isAether = false, initialized = false }
	end
	ensureHeartbeat()
end

return {
	Name = HAT_NAME,
	MatchId = MESH,
	MatchIds = { MESH, FIXED_MESH },
	Looks = LOOKS,
	paint = paint,
	Method = function(character: Model, accessoryOrVariant: (Accessory | number | string)?, variantHint: number?)
		local variantId = 133292294488871
		local wornAccessory: Accessory? = nil
		if accessoryOrVariant ~= nil then
			if typeof(accessoryOrVariant) == "Instance" then
				if not (accessoryOrVariant:IsA("Accessory") and accessoryOrVariant:IsDescendantOf(character)) then
					return
				end
				wornAccessory = accessoryOrVariant
				variantId = if variantHint and LOOKS[variantHint]
					then variantHint
					else matchVariantFromAccessory(accessoryOrVariant)
			elseif typeof(accessoryOrVariant) == "number" and LOOKS[accessoryOrVariant] then
				variantId = accessoryOrVariant
			elseif typeof(accessoryOrVariant) == "string" then
				local lower = string.lower(accessoryOrVariant)
				for _, entry in NAME_TO_VARIANT do
					if string.find(lower, entry.key, 1, true) then
						variantId = entry.id
						break
					end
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
		local color = lookColor(variantId)
		clone:SetAttribute("_KVariant", variantId)
		clone:SetAttribute("_KWingsColor", color)
		paint(clone, color)

		local wings = clone:FindFirstChild("Wings")
		if wings then
			local animate = wings:FindFirstChild("WingAnimation")
			if animate and animate:IsA("BaseScript") then
				animate.Enabled = true
			end
		end

		Common.attachAccessory(character, clone)

		return clone
	end,
}
