--!strict
--[[
	In-place animated UGC (`_KAnimatedUGC`):
	- Client: delegates animation and VFX rigs to `ClientVFX`.
	- Server: resolves the MeshIds (and Star surface fingerprints) of Kohl's Star, Sigil, Mantle, Aura, and
	  Shattered Aura accessories via static tables or on-demand `InsertService:LoadAsset`, so worn avatar
	  accessories and Market-equipped items get tagged in-place while preserving their original mesh and SurfaceAppearance.
]]

local InsertService = game:GetService("InsertService")
local RunService = game:GetService("RunService")

local Shared = script.Parent.Parent.Parent
local UtilFolder = Shared:WaitForChild("Util")
local Retry = require(UtilFolder:WaitForChild("Retry"))
local Signal = require(UtilFolder:WaitForChild("Signal"))

local Common = require(script.Parent:WaitForChild("Common"))
local Themes = require(script:WaitForChild("Themes"))

export type Kind = Themes.Kind
export type AnimationStyle = Themes.AnimationStyle
export type ThemeKey = Themes.ThemeKey
export type ThemeBehavior = Themes.ThemeBehavior
export type StarFire = Themes.StarFire
export type ThemeProfile = Themes.ThemeProfile

type StarFingerprint = Themes.StarFingerprint

local TAG = "_KAnimatedUGC"
local PROBE_CONCURRENCY = 6

local ASSET_KIND = Themes.ASSET_KIND
local STAR_FIRE = Themes.STAR_FIRE
local PROBE_ASSETS = Themes.PROBE_ASSETS

local FloatHat = {
	TAG = TAG,
	ASSET_KIND = ASSET_KIND,
	STAR_FIRE = STAR_FIRE,
	TEXTURES = Themes.TEXTURES,
	THEME_PROFILES = Themes.THEME_PROFILES,
	PROBE_ASSETS = PROBE_ASSETS,
	meshKinds = {} :: { [string]: Kind },
	assetMesh = {} :: { [number]: string },
	starFingerprints = {} :: { StarFingerprint },
	onMeshResolved = Signal.new(),
	onStarsResolved = Signal.new(),
	resolveTheme = Themes.resolveTheme,
}

local function matchStarFire(accessory: Accessory, assetId: number?): StarFire
	if assetId and STAR_FIRE[assetId] then
		return STAR_FIRE[assetId]
	end
	local _, texture, colorMap, roughness, tint, emissive = Common.readHandleInfo(accessory)
	local best: StarFingerprint? = nil
	local bestScore = -1
	for _, fp in FloatHat.starFingerprints do
		local score = 0
		if (fp.colorMap and fp.colorMap == colorMap) or (fp.texture and fp.texture == texture) then
			score += 2
		end
		if fp.roughness ~= nil and fp.roughness == roughness then
			score += 2
		end
		if fp.tint and tint and Common.sameTint(fp.tint, tint) then
			score += 3
		end
		if fp.emissive ~= nil and emissive ~= nil and math.abs(fp.emissive - emissive) < 0.5 then
			score += 2
		end
		if score > bestScore then
			bestScore = score
			best = fp
		end
	end
	if best and bestScore > 0 then
		return best.fire
	end
	if tint then
		return { color = tint, secondary = Color3.new(0, 0, 0) }
	end
	return STAR_FIRE[94966004016447]
end

function FloatHat.refreshSynergy(character: Model)
	if not character then
		return
	end
	local rawCount = character:GetAttribute("_KSetSynergyCount")
	local count = if type(rawCount) == "number" then rawCount else 0
	local fireSize = if count >= 4 then 3.2 elseif count >= 2 then 2.8 else 2.5

	for _, child in character:GetChildren() do
		if not (child:IsA("Accessory") and child:HasTag(TAG)) then
			continue
		end
		local handle = child:FindFirstChild("Handle")
		if not (handle and handle:IsA("BasePart")) then
			continue
		end
		local fire = handle:FindFirstChild("_KStarFire")
		if fire and fire:IsA("Fire") then
			fire.Size = fireSize
		end
	end
end

local function applyStarFire(accessory: Accessory, assetId: number?)
	local handle = accessory:FindFirstChild("Handle")
	if not (handle and handle:IsA("BasePart")) then
		return
	end
	local fireSpec = matchStarFire(accessory, assetId)
	local fire = handle:FindFirstChild("_KStarFire") :: Fire?
	if not fire then
		local newFire = Instance.new("Fire")
		newFire.Name = "_KStarFire"
		newFire.Heat = 4
		newFire.Size = 2
		newFire.Parent = handle
		fire = newFire
	end
	if fire then
		fire.Color = fireSpec.color
		fire.SecondaryColor = fireSpec.secondary
	end
	accessory:SetAttribute("_KFireRainbow", if fireSpec.rainbow then true else nil)
end

function FloatHat.refreshStarFire(accessory: Accessory)
	if accessory:GetAttribute("_KAnimatedKind") ~= "star" then
		return
	end
	local explicitId = accessory:GetAttribute("_KMarketAssetId") or accessory:GetAttribute("_KResolvedAssetId")
	applyStarFire(accessory, if type(explicitId) == "number" then explicitId else nil)
end

function FloatHat.applyToAccessory(accessory: Accessory, kind: Kind, assetId: number?)
	accessory:SetAttribute("_KAnimatedKind", kind)
	if type(assetId) == "number" then
		accessory:SetAttribute("_KResolvedAssetId", assetId)
	end
	if kind == "aura" then
		local style: AnimationStyle = if Themes.isShatteredAura(accessory, assetId) then "shattered" else "starburst"
		accessory:SetAttribute("_KFloat", true)
		accessory:SetAttribute("_KAnimatedStyle", style)
		accessory:SetAttribute("_KVariantTheme", Themes.resolveTheme(accessory, style, assetId))
	elseif kind == "mantle" then
		accessory:SetAttribute("_KFloat", true)
		accessory:SetAttribute("_KAnimatedStyle", "mantle")
		accessory:SetAttribute("_KVariantTheme", Themes.resolveTheme(accessory, "mantle", assetId))
	elseif kind == "sigil" then
		accessory:SetAttribute("_KSpin", true)
		accessory:SetAttribute("_KAnimatedStyle", "sigil")
		accessory:SetAttribute("_KVariantTheme", Themes.resolveTheme(accessory, "sigil", assetId))
	elseif kind == "star" then
		accessory:SetAttribute("_KFloat", true)
		accessory:SetAttribute("_KSpin", true)
		accessory:SetAttribute("_KAnimatedStyle", nil)
		accessory:SetAttribute("_KVariantTheme", nil)
		applyStarFire(accessory, assetId)
	end
	accessory:AddTag(TAG)
end

function FloatHat.matchAccessory(accessory: Accessory): Kind?
	local meshId = Common.readHandleInfo(accessory)
	if not meshId or meshId == "" then
		return nil
	end
	local kind: Kind? = FloatHat.meshKinds[meshId]
	if kind then
		return kind
	end
	local num = Common.assetNumber(meshId)
	return if num then FloatHat.meshKinds[`rbxassetid://{num}`] else nil
end

function FloatHat.registerMesh(meshId: string, kind: Kind)
	if meshId == "" then
		return
	end
	FloatHat.meshKinds[meshId] = kind
	local num = Common.assetNumber(meshId)
	if num then
		FloatHat.meshKinds[`rbxassetid://{num}`] = kind
	end
end

if RunService:IsServer() then
	local resolved = false
	local probedAssets: { [number]: boolean } = {}
	local probingAssets: { [number]: boolean } = {}
	local totalStars = 0
	for _, probe in PROBE_ASSETS do
		if probe.kind == "star" then
			totalStars += 1
		end
	end
	local completedStars: { [number]: boolean } = {}
	local completedStarCount = 0

	for assetId, meshId in Themes.STATIC_MESH_BY_ASSET do
		local kind: Kind? = ASSET_KIND[assetId]
		if kind then
			FloatHat.registerMesh(meshId, kind)
			FloatHat.assetMesh[assetId] = meshId
		end
	end
	for _, fp in Themes.STATIC_STAR_FINGERPRINTS do
		table.insert(FloatHat.starFingerprints, fp)
		completedStars[fp.assetId] = true
		completedStarCount += 1
	end

	local function upsertStarFingerprint(fp: StarFingerprint)
		for index, existing in FloatHat.starFingerprints do
			if existing.assetId == fp.assetId then
				FloatHat.starFingerprints[index] = fp
				return
			end
		end
		table.insert(FloatHat.starFingerprints, fp)
	end

	local function probeAsset(assetId: number, kind: Kind, priority: boolean?): boolean
		if probedAssets[assetId] then
			return true
		end
		if probingAssets[assetId] then
			return false
		end
		probingAssets[assetId] = true
		local ok, model = Retry(function()
			return InsertService:LoadAsset(assetId)
		end, 3)
		probingAssets[assetId] = nil

		local succeeded = false
		if ok and model then
			local accessory = model:FindFirstChildOfClass("Accessory")
			if accessory then
				local meshId, texture, colorMap, roughness, tint, emissive = Common.readHandleInfo(accessory)
				local isNewMesh = false
				if meshId and meshId ~= "" then
					local num = Common.assetNumber(meshId)
					local normalizedKey = if num then `rbxassetid://{num}` else meshId
					isNewMesh = FloatHat.meshKinds[normalizedKey] == nil
					FloatHat.registerMesh(meshId, kind)
					FloatHat.assetMesh[assetId] = normalizedKey
					probedAssets[assetId] = true
					succeeded = true
				end
				if kind == "star" and STAR_FIRE[assetId] then
					upsertStarFingerprint({
						assetId = assetId,
						fire = STAR_FIRE[assetId],
						texture = texture,
						colorMap = colorMap,
						roughness = roughness,
						tint = tint,
						emissive = emissive,
					})
				end
				if (isNewMesh or priority) and meshId and meshId ~= "" then
					FloatHat.onMeshResolved:Fire(meshId, kind, assetId)
				end
			end
			model:Destroy()
		end
		if kind == "star" and not completedStars[assetId] then
			completedStars[assetId] = true
			completedStarCount += 1
			if completedStarCount == totalStars then
				FloatHat.onStarsResolved:Fire()
			end
		end
		return succeeded
	end

	function FloatHat.prioritizeAsset(assetId: number)
		local kind: Kind? = ASSET_KIND[assetId]
		if not kind or probedAssets[assetId] or probingAssets[assetId] then
			return
		end
		task.spawn(probeAsset, assetId, kind :: Kind, true)
	end

	function FloatHat.resolveMeshes()
		if resolved then
			return
		end
		resolved = true
		local nextIndex = 1
		local function worker()
			while true do
				local index = nextIndex
				if index > #PROBE_ASSETS then
					return
				end
				nextIndex += 1
				local probe = PROBE_ASSETS[index]
				probeAsset(probe.id, probe.kind, false)
			end
		end
		for _ = 1, math.min(PROBE_CONCURRENCY, #PROBE_ASSETS) do
			task.spawn(worker)
		end
	end
end

if RunService:IsClient() then
	local ClientVFX = require(script:WaitForChild("ClientVFX"))
	ClientVFX.start(TAG)
end

return FloatHat
