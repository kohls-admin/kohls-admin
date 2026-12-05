--!strict
local Common = require(script.Parent.Parent:WaitForChild("Common"))
local Purchasables = require(script.Parent.Parent.Parent:WaitForChild("Purchasables"))

local SHATTERED_AURA_ID = 81728951828101
local SHATTERED_AURA_MESH = "rbxassetid://117628292606460"

-- Clean procedural-first texture slots; swap any entry with a custom rbxassetid:// decal or flipbook later.
local TEXTURES = {
	ribbon = "",
	veil = "",
	vortex = "rbxasset://textures/particles/forcefield_vortex_main.dds",
	smoke = "rbxasset://textures/particles/smoke_main.dds",
	ember = "rbxasset://textures/particles/fire_sparks_main.dds",
	glow = "rbxasset://textures/particles/forcefield_glow_main.dds",
}

export type Kind = "star" | "sigil" | "mantle" | "aura"
export type AnimationStyle = "starburst" | "shattered" | "mantle" | "sigil"
export type ThemeKey = "gold" | "prism" | "aether" | "chrome" | "ink" | "void" | "shattered"
export type ThemeBehavior = "buoyant" | "streak" | "celestial" | "glint" | "ink" | "void" | "rift"

export type StarFire = {
	color: Color3,
	secondary: Color3,
	rainbow: boolean?,
}

export type ThemeProfile = {
	key: ThemeKey,
	color: Color3,
	secondary: Color3,
	sheenColor: Color3?,
	lightEmission: number,
	lightInfluence: number,
	brightness: number,
	lightColor: Color3,
	lightRange: number,
	lightBrightness: number,
	behavior: ThemeBehavior,
	particleTexture: string,
	beamTexture: string,
	ribbonWidthMult: number,
	rainbow: boolean?,
}

export type StarFingerprint = {
	assetId: number,
	fire: StarFire,
	texture: number?,
	colorMap: number?,
	roughness: number?,
	tint: Color3?,
	emissive: number?,
}

local THEME_PROFILES: { [string]: ThemeProfile } = {
	gold = {
		key = "gold",
		color = Color3.fromRGB(255, 204, 46),
		secondary = Color3.fromRGB(184, 134, 18),
		lightEmission = 0.55,
		lightInfluence = 0.12,
		brightness = 1.3,
		lightColor = Color3.fromRGB(255, 198, 56),
		lightRange = 6,
		lightBrightness = 0.48,
		behavior = "buoyant",
		particleTexture = TEXTURES.ember,
		beamTexture = TEXTURES.ribbon,
		ribbonWidthMult = 1.0,
	},
	prism = {
		key = "prism",
		color = Color3.fromRGB(120, 248, 255),
		secondary = Color3.fromRGB(255, 118, 242),
		lightEmission = 0.78,
		lightInfluence = 0,
		brightness = 1.38,
		lightColor = Color3.fromRGB(190, 240, 255),
		lightRange = 6.5,
		lightBrightness = 0.5,
		behavior = "streak",
		particleTexture = TEXTURES.glow,
		beamTexture = TEXTURES.ribbon,
		ribbonWidthMult = 1.02,
		rainbow = true,
	},
	aether = {
		key = "aether",
		color = Color3.fromRGB(255, 255, 255),
		secondary = Color3.fromRGB(232, 244, 255),
		lightEmission = 0.65,
		lightInfluence = 0,
		brightness = 1.02,
		lightColor = Color3.fromRGB(246, 250, 255),
		lightRange = 6,
		lightBrightness = 0.38,
		behavior = "celestial",
		particleTexture = TEXTURES.glow,
		beamTexture = TEXTURES.ribbon,
		ribbonWidthMult = 1.02,
	},
	chrome = {
		key = "chrome",
		color = Color3.fromRGB(244, 247, 252),
		secondary = Color3.fromRGB(172, 180, 192),
		lightEmission = 0.38,
		lightInfluence = 0.28,
		brightness = 1.18,
		lightColor = Color3.fromRGB(232, 238, 246),
		lightRange = 5.5,
		lightBrightness = 0.36,
		behavior = "glint",
		particleTexture = TEXTURES.ember,
		beamTexture = TEXTURES.ribbon,
		ribbonWidthMult = 0.9,
	},
	ink = {
		key = "ink",
		color = Color3.fromRGB(14, 14, 20),
		secondary = Color3.fromRGB(4, 4, 8),
		sheenColor = Color3.fromRGB(224, 230, 242),
		lightEmission = 0.14,
		lightInfluence = 0.2,
		brightness = 1.08,
		lightColor = Color3.fromRGB(210, 218, 232),
		lightRange = 4.5,
		lightBrightness = 0.22,
		behavior = "ink",
		particleTexture = TEXTURES.smoke,
		beamTexture = TEXTURES.ribbon,
		ribbonWidthMult = 1.02,
	},
	void = {
		key = "void",
		color = Color3.fromRGB(6, 6, 10),
		secondary = Color3.fromRGB(0, 0, 2),
		lightEmission = 0,
		lightInfluence = 0,
		brightness = 1,
		lightColor = Color3.new(0, 0, 0),
		lightRange = 0,
		lightBrightness = 0,
		behavior = "void",
		particleTexture = TEXTURES.smoke,
		beamTexture = TEXTURES.smoke,
		ribbonWidthMult = 1.18,
	},
	shattered = {
		key = "shattered",
		color = Color3.fromRGB(196, 232, 255),
		secondary = Color3.fromRGB(92, 148, 214),
		lightEmission = 0.72,
		lightInfluence = 0,
		brightness = 1.75,
		lightColor = Color3.fromRGB(142, 204, 255),
		lightRange = 6.5,
		lightBrightness = 0.5,
		behavior = "rift",
		particleTexture = TEXTURES.ember,
		beamTexture = TEXTURES.ribbon,
		ribbonWidthMult = 1.05,
	},
}

local STAR_FIRE: { [number]: StarFire } = {
	[94966004016447] = { color = Color3.fromRGB(255, 191, 0), secondary = Color3.fromRGB(170, 125, 0) }, -- Gold Star
	[122653720002575] = { color = Color3.new(0, 0, 0), secondary = Color3.new(0, 0, 0), rainbow = true }, -- Prism Star (matches Rainbow Crown)
	[129773088880049] = { color = Color3.new(1, 1, 1), secondary = Color3.new(0, 0, 0) }, -- Ink Star
	[96755642093269] = { color = Color3.new(1, 1, 1), secondary = Color3.fromRGB(190, 200, 215) }, -- Chrome Star
	[130932154590788] = { color = Color3.fromRGB(200, 235, 255), secondary = Color3.new(1, 1, 1) }, -- Aether Star
	[120960333748012] = { color = Color3.new(1, 1, 1), secondary = Color3.new(0, 0, 0) }, -- Void Star
}

local DEFAULT_MESH_BY_KIND: { [string]: string } = {
	star = "rbxassetid://83193251869274",
	sigil = "rbxassetid://93842385502580",
	mantle = "rbxassetid://131800365685618",
	aura = "rbxassetid://124305173371569",
	shattered = SHATTERED_AURA_MESH,
}

-- Derive ASSET_KIND, VARIANT_THEME_BY_ASSET, and STATIC_MESH_BY_ASSET from Purchasables.
local ASSET_KIND: { [number]: Kind } = {}
local STATIC_MESH_BY_ASSET: { [number]: string } = {}
for _, ugc in Purchasables.scriptedUGC do
	local kind = ugc.kind
	if kind == "star" or kind == "sigil" or kind == "mantle" or kind == "aura" then
		ASSET_KIND[ugc.id] = kind :: Kind
		STATIC_MESH_BY_ASSET[ugc.id] = if ugc.id == SHATTERED_AURA_ID
			then SHATTERED_AURA_MESH
			else DEFAULT_MESH_BY_KIND[kind]
	end
end

local VARIANT_THEME_BY_ASSET: { [number]: ThemeKey } = {
	[SHATTERED_AURA_ID] = "shattered",
}
for _, setDef in Purchasables.sets do
	if THEME_PROFILES[setDef.id] then
		for _, assetId in setDef.items do
			local kind = ASSET_KIND[assetId]
			if kind and kind ~= "star" then
				VARIANT_THEME_BY_ASSET[assetId] = setDef.id :: ThemeKey
			end
		end
	end
end

local STATIC_STAR_FINGERPRINTS: { StarFingerprint } = {
	{
		assetId = 94966004016447,
		fire = STAR_FIRE[94966004016447],
		colorMap = 116860516523886,
		roughness = 123901350785616,
		tint = Color3.fromRGB(255, 191, 0),
		emissive = 0,
	},
	{
		assetId = 122653720002575,
		fire = STAR_FIRE[122653720002575],
		colorMap = 125749803890502,
		roughness = 0,
		tint = Color3.new(1, 1, 1),
		emissive = 5,
	},
	{
		assetId = 129773088880049,
		fire = STAR_FIRE[129773088880049],
		colorMap = 123901350785616,
		roughness = 123901350785616,
		tint = Color3.new(0, 0, 0),
		emissive = 0,
	},
	{
		assetId = 96755642093269,
		fire = STAR_FIRE[96755642093269],
		colorMap = 116860516523886,
		roughness = 123901350785616,
		tint = Color3.new(1, 1, 1),
		emissive = 0,
	},
	{
		assetId = 130932154590788,
		fire = STAR_FIRE[130932154590788],
		colorMap = 116860516523886,
		roughness = 0,
		tint = Color3.new(1, 1, 1),
		emissive = 5,
	},
	{
		assetId = 120960333748012,
		fire = STAR_FIRE[120960333748012],
		colorMap = 123901350785616,
		roughness = 116860516523886,
		tint = Color3.new(0, 0, 0),
		emissive = 0,
	},
}

local PROBE_ASSETS: { { id: number, kind: Kind } } = {}
for id, kind in ASSET_KIND do
	if kind == "star" then
		table.insert(PROBE_ASSETS, { id = id, kind = kind })
	end
end
for id, kind in ASSET_KIND do
	if kind ~= "star" then
		table.insert(PROBE_ASSETS, { id = id, kind = kind :: Kind })
	end
end

local Themes = {
	SHATTERED_AURA_ID = SHATTERED_AURA_ID,
	SHATTERED_AURA_MESH = SHATTERED_AURA_MESH,
	TEXTURES = TEXTURES,
	THEME_PROFILES = THEME_PROFILES,
	STAR_FIRE = STAR_FIRE,
	DEFAULT_MESH_BY_KIND = DEFAULT_MESH_BY_KIND,
	ASSET_KIND = ASSET_KIND,
	VARIANT_THEME_BY_ASSET = VARIANT_THEME_BY_ASSET,
	STATIC_MESH_BY_ASSET = STATIC_MESH_BY_ASSET,
	STATIC_STAR_FINGERPRINTS = STATIC_STAR_FINGERPRINTS,
	PROBE_ASSETS = PROBE_ASSETS,
}

function Themes.isShatteredAura(accessory: Accessory, assetId: number?): boolean
	if assetId == SHATTERED_AURA_ID then
		return true
	end
	local meshId = Common.readHandleInfo(accessory)
	if not meshId or meshId == "" then
		return false
	end
	if meshId == SHATTERED_AURA_MESH then
		return true
	end
	local num = Common.assetNumber(meshId)
	return num ~= nil and `rbxassetid://{num}` == SHATTERED_AURA_MESH
end

function Themes.resolveTheme(accessory: Accessory, style: AnimationStyle?, assetId: number?): ThemeKey
	local attrTheme = accessory:GetAttribute("_KVariantTheme")
	if type(attrTheme) == "string" and THEME_PROFILES[attrTheme] then
		return attrTheme :: ThemeKey
	end
	local explicitId = assetId
	if type(explicitId) ~= "number" then
		local rawId = accessory:GetAttribute("_KMarketAssetId") or accessory:GetAttribute("_KResolvedAssetId")
		if type(rawId) == "number" then
			explicitId = rawId
		end
	end
	if explicitId and VARIANT_THEME_BY_ASSET[explicitId] then
		return VARIANT_THEME_BY_ASSET[explicitId]
	end
	if style == "shattered" then
		return "shattered"
	end
	local _, _, colorMap, roughness, tint, emissive = Common.readHandleInfo(accessory)
	if colorMap == 125749803890502 then
		return "prism"
	end
	if tint then
		if Common.sameTint(tint, Color3.fromRGB(255, 191, 0)) then
			return "gold"
		end
		if Common.sameTint(tint, Color3.new(0, 0, 0)) then
			return if roughness == 116860516523886 then "void" else "ink"
		end
		if Common.sameTint(tint, Color3.new(1, 1, 1)) then
			if emissive and emissive > 0.5 then
				return "aether"
			end
			return "chrome"
		end
	end
	return "chrome"
end

return Themes
