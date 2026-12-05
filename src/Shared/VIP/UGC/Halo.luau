--!strict
--[[
	Neon floating Halo (`VIP/UGC`, ported from 1.0): replaces worn or Market-equipped Kohl halos with a neon mesh
	that gently bobs up and down over the head without spinning.
]]

local InsertService = game:GetService("InsertService")

local Package = script.Parent.Parent.Parent.Parent

local Util = require(Package.Shared:WaitForChild("Util"))
local Common = require(script.Parent:WaitForChild("Common"))

local HAT_NAME = "_KHalo"
local MESH = "rbxassetid://129245872754593"
local METAL_MESH = "rbxassetid://84164591105670"

local GOLD = Color3.fromRGB(170, 125, 0)
local SILVER = Color3.fromRGB(165, 168, 180)

type Look = {
	tint: Color3,
	mesh: number?,
	color: Color3?,
}

local function tint(hex: string): Look
	return { tint = Color3.fromHex(hex) }
end

local LOOKS: { [number]: Look } = {
	[110637003085338] = { tint = Color3.new(1, 1, 1), mesh = 129245872754593 },
	[88099184044557] = { tint = Color3.new(1, 1, 1), mesh = 84164591105670, color = SILVER },
	[124736458906837] = { tint = Color3.fromHex("#ffc800"), color = GOLD },
	[84712428126428] = tint("#000000"),
	[73333510957484] = tint("#ff0000"),
	[103412040782952] = tint("#ff8000"),
	[115242397211936] = tint("#ffff00"),
	[128909681310702] = tint("#80ff00"),
	[136012427341057] = tint("#00ff00"),
	[111855612847306] = tint("#00ff80"),
	[84320084765296] = tint("#00ffff"),
	[79587337494381] = tint("#0080ff"),
	[102629919445348] = tint("#0000ff"),
	[86631910726949] = tint("#8000ff"),
	[130754081170857] = tint("#ff00ff"),
	[82028019202895] = tint("#ff0080"),
}

local NAME_TO_VARIANT: { { key: string, id: number } } = {
	{ key = "yellow-green", id = 128909681310702 },
	{ key = "silver", id = 88099184044557 },
	{ key = "gold", id = 124736458906837 },
	{ key = "black", id = 84712428126428 },
	{ key = "red", id = 73333510957484 },
	{ key = "orange", id = 103412040782952 },
	{ key = "yellow", id = 115242397211936 },
	{ key = "green", id = 136012427341057 },
	{ key = "teal", id = 111855612847306 },
	{ key = "cyan", id = 84320084765296 },
	{ key = "aqua", id = 79587337494381 },
	{ key = "blue", id = 102629919445348 },
	{ key = "purple", id = 86631910726949 },
	{ key = "pink", id = 130754081170857 },
	{ key = "magenta", id = 82028019202895 },
	{ key = "white", id = 110637003085338 },
}

local function matchVariantFromAccessory(accessory: Accessory): number
	local meshId, _, _, _, colorTint = Common.readHandleInfo(accessory)
	local mesh = Common.assetNumber(meshId)
	for id, look in LOOKS do
		if (look.mesh == nil or look.mesh == mesh) and colorTint ~= nil and Common.sameTint(look.tint, colorTint) then
			return id
		end
	end
	return if mesh == 84164591105670 then 88099184044557 else 110637003085338
end

local ensureHat = Common.makeHatBuilder(function(): Accessory?
	local ok, result = Util.Retry(function()
		return InsertService:CreateMeshPartAsync(MESH, Enum.CollisionFidelity.Box, Enum.RenderFidelity.Automatic)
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
	newHat:SetAttribute("_KFloat", true)
	newHat:AddTag("_KAnimatedUGC")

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
	attachment.CFrame = CFrame.new(0, -1, 0)
	attachment.Parent = handle

	return newHat
end)

return {
	Name = HAT_NAME,
	MatchId = MESH,
	MatchIds = { MESH, METAL_MESH },
	Looks = LOOKS,
	Method = function(character: Model, accessoryOrVariant: (Accessory | number | string)?, variantHint: number?)
		local variantId = 110637003085338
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
		local look = LOOKS[variantId]
		local color = if look then (look.color or look.tint) else Color3.new(1, 1, 1)
		local handle = clone:FindFirstChild("Handle")
		if handle and handle:IsA("BasePart") then
			handle.Color = color
		end
		clone:SetAttribute("_KVariant", variantId)
		clone:SetAttribute("_KHaloColor", color)
		Common.attachAccessory(character, clone)

		return clone
	end,
}
