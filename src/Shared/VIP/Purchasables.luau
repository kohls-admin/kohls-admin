--!strict
local WINGS_TIP = "🕊️ <b>Alpha Wings</b>\n<font transparency='0.33'>Provides the following special effects in games using Kohl's Admin:</font>"
	.. "\n - Flying Animations 💫\n - Original Surface Finish ✨\n\n<font transparency='0.66'>Animator: <b>@LuhHorsie</b>\nModeler: <b>@HyperbolicHydra</b>\nScripter: <b>@Scripth</b></font>"

local CROWN_TIP = "👑 <b>Crown</b>\n<font transparency='0.33'>Provides the following special effects in games using Kohl's Admin:</font>"
	.. "\n - Fire Effect 🔥\n - Neon Material ✨\n - Floating &amp; Spinning 💫"

local HALO_TIP = "😇 <b>Halo</b>\n<font transparency='0.33'>Provides the following special effects in games using Kohl's Admin:</font>"
	.. "\n - Neon Material ✨\n - Floating Animation 💫"

local STAR_TIP = "⭐ <b>Star</b>\n<font transparency='0.33'>Provides the following special effects in games using Kohl's Admin:</font>"
	.. "\n - Fire Effect 🔥\n - Floating &amp; Spinning 💫"

local SIGIL_TIP = "✨ <b>Sigil</b>\n<font transparency='0.33'>Provides the following special effects in games using Kohl's Admin:</font>"
	.. "\n - Spinning Ground Ring 💫\n - Rising Edge Veil &amp; Ground Glow ✨"

local MANTLE_TIP = "✨ <b>Mantle</b>\n<font transparency='0.33'>Provides the following special effects in games using Kohl's Admin:</font>"
	.. "\n - Floating Shoulder Sway 💫\n - Over-Head Halo Arch &amp; Theme Aura ✨"

local AURA_TIP = "✨ <b>Aura</b>\n<font transparency='0.33'>Provides the following special effects in games using Kohl's Admin:</font>"
	.. "\n - Floating &amp; Breathing Sway 💫\n - Radial Light Rays &amp; Theme Aura ✨"

local SHATTERED_AURA_TIP = "✨ <b>Shattered Aura</b>\n<font transparency='0.33'>Provides the following special effects in games using Kohl's Admin:</font>"
	.. "\n - 360° Orbiting Shard Motion 💫\n - Tangential Fracture Arcs &amp; Glitch Pulse ✨"

local Purchasables = {
	chatCommands = {
		115444443724463, -- 40% off chat commands
		110019084552349, -- chat commands
		130880915606069, -- elite
		84349662672781, -- epic
		129439770798699, -- hero
		132161234381156, -- legend
		89859349616824, -- mythic
		102980653148583, -- eternal
	},
	chatCommandsLower = {
		88978146769822, -- tribute
		115403290087767, -- patron
	},

	donations = {
		{ name = "Tip", color = "#bf0", id = 5391355, assetId = 129760409821083 },
		{ name = "Gift", color = "#8f0", id = 5391356, assetId = 77680874300094 },
		{ name = "Donor", color = "#0f0", id = 933980650, assetId = 112699242861456 },
		{ name = "Tribute", color = "#0f8", id = 933582848, assetId = 88978146769822 },
		{ name = "Patron", color = "#0ff", id = 938480383, assetId = 115403290087767 },
		{ name = "Elite", color = "#0bf", id = 939618404, assetId = 130880915606069 },
		{ name = "Epic", color = "#f0f", id = 936146448, assetId = 84349662672781 },
		{ name = "Hero", color = "#f08", id = 941076536, assetId = 129439770798699 },
		{ name = "Legend", color = "#f00", id = 941162509, assetId = 132161234381156 },
		{ name = "Mythic", color = "#000", id = 941006661, assetId = 89859349616824 },
		{ name = "Eternal", color = "#000", id = 983235767, assetId = 102980653148583 },
	},

	scriptedUGC = {
		-- Old Alpha Wings (neon)
		{
			tip = WINGS_TIP,
			id = 133292294488871,
			equip = "rbxassetid://89119211625300",
			name = "Light Wings",
			kind = "wings",
			level = 3,
		},
		{
			tip = WINGS_TIP,
			id = 110848154960799,
			equip = "rbxassetid://89119211625300",
			name = "Dark Wings",
			kind = "wings",
			level = 3,
		},
		{
			tip = WINGS_TIP,
			id = 92807314389236,
			equip = "rbxassetid://89119211625300",
			name = "Gold Wings",
			kind = "wings",
			level = 3,
		},
		-- New Alpha Wings (PBR SurfaceAppearance)
		{
			tip = WINGS_TIP,
			id = 93174615124972,
			equip = "rbxassetid://89119211625300",
			name = "Chrome Wings",
			kind = "wings",
			level = 3,
		},
		{
			tip = WINGS_TIP,
			id = 136889868415494,
			equip = "rbxassetid://89119211625300",
			name = "Gold Wings",
			kind = "wings",
			level = 3,
		},
		{
			tip = WINGS_TIP,
			id = 123880225378584,
			equip = "rbxassetid://89119211625300",
			name = "Ink Wings",
			kind = "wings",
			level = 3,
		},
		{
			tip = WINGS_TIP,
			id = 124560295474897,
			equip = "rbxassetid://89119211625300",
			name = "Void Wings",
			kind = "wings",
			level = 3,
		},
		{
			tip = WINGS_TIP,
			id = 84146780722896,
			equip = "rbxassetid://89119211625300",
			name = "Aether Wings",
			kind = "wings",
			level = 3,
		},
		-- Crowns
		{
			tip = CROWN_TIP,
			id = 18966788838,
			equip = "rbxassetid://18966762965",
			name = "Light Crown",
			kind = "crown",
			level = 2,
		},
		{
			tip = CROWN_TIP,
			id = 106645613603989,
			equip = "rbxassetid://18966762965",
			name = "Dark Crown",
			kind = "crown",
			level = 2,
		},
		{
			tip = CROWN_TIP,
			id = 99317257118206,
			equip = "rbxassetid://18966762965",
			name = "Gold Crown",
			kind = "crown",
			level = 2,
		},
		-- Halos (neon replacement + float)
		{
			tip = HALO_TIP,
			id = 110637003085338,
			equip = "rbxassetid://129245872754593",
			name = "White Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 88099184044557,
			equip = "rbxassetid://129245872754593",
			name = "Silver Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 124736458906837,
			equip = "rbxassetid://129245872754593",
			name = "Gold Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 84712428126428,
			equip = "rbxassetid://129245872754593",
			name = "Black Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 73333510957484,
			equip = "rbxassetid://129245872754593",
			name = "Red Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 103412040782952,
			equip = "rbxassetid://129245872754593",
			name = "Orange Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 115242397211936,
			equip = "rbxassetid://129245872754593",
			name = "Yellow Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 128909681310702,
			equip = "rbxassetid://129245872754593",
			name = "Yellow-green Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 136012427341057,
			equip = "rbxassetid://129245872754593",
			name = "Green Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 111855612847306,
			equip = "rbxassetid://129245872754593",
			name = "Teal Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 84320084765296,
			equip = "rbxassetid://129245872754593",
			name = "Cyan Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 79587337494381,
			equip = "rbxassetid://129245872754593",
			name = "Aqua Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 102629919445348,
			equip = "rbxassetid://129245872754593",
			name = "Blue Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 86631910726949,
			equip = "rbxassetid://129245872754593",
			name = "Purple Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 130754081170857,
			equip = "rbxassetid://129245872754593",
			name = "Pink Halo",
			kind = "halo",
			level = 3,
		},
		{
			tip = HALO_TIP,
			id = 82028019202895,
			equip = "rbxassetid://129245872754593",
			name = "Magenta Halo",
			kind = "halo",
			level = 3,
		},
		-- Stars (in-place float + spin + texture-matched Fire)
		{ tip = STAR_TIP, id = 94966004016447, equip = "star", name = "Gold Star", kind = "star", level = 3 },
		{ tip = STAR_TIP, id = 122653720002575, equip = "star", name = "Prism Star", kind = "star", level = 3 },
		{ tip = STAR_TIP, id = 129773088880049, equip = "star", name = "Ink Star", kind = "star", level = 3 },
		{ tip = STAR_TIP, id = 96755642093269, equip = "star", name = "Chrome Star", kind = "star", level = 3 },
		{ tip = STAR_TIP, id = 130932154590788, equip = "star", name = "Aether Star", kind = "star", level = 3 },
		{ tip = STAR_TIP, id = 120960333748012, equip = "star", name = "Void Star", kind = "star", level = 3 },
		-- Sigils (in-place spin)
		{ tip = SIGIL_TIP, id = 115051552402325, equip = "sigil", name = "Gold Sigil", kind = "sigil", level = 3 },
		{ tip = SIGIL_TIP, id = 115775946156992, equip = "sigil", name = "Chrome Sigil", kind = "sigil", level = 3 },
		{ tip = SIGIL_TIP, id = 88989733845401, equip = "sigil", name = "Aether Sigil", kind = "sigil", level = 3 },
		{ tip = SIGIL_TIP, id = 101318881870544, equip = "sigil", name = "Ink Sigil", kind = "sigil", level = 3 },
		{ tip = SIGIL_TIP, id = 116081679996050, equip = "sigil", name = "Prism Sigil", kind = "sigil", level = 3 },
		{ tip = SIGIL_TIP, id = 109968516013536, equip = "sigil", name = "Void Sigil", kind = "sigil", level = 3 },
		-- Mantles (in-place hover sway + matching sparkle glints)
		{ tip = MANTLE_TIP, id = 99526697557483, equip = "mantle", name = "Gold Mantle", kind = "mantle", level = 3 },
		{
			tip = MANTLE_TIP,
			id = 119740639757030,
			equip = "mantle",
			name = "Aether Mantle",
			kind = "mantle",
			level = 3,
		},
		{ tip = MANTLE_TIP, id = 131179731720136, equip = "mantle", name = "Ink Mantle", kind = "mantle", level = 3 },
		{ tip = MANTLE_TIP, id = 98905137481823, equip = "mantle", name = "Chrome Mantle", kind = "mantle", level = 3 },
		{ tip = MANTLE_TIP, id = 134110232755458, equip = "mantle", name = "Void Mantle", kind = "mantle", level = 3 },
		{ tip = MANTLE_TIP, id = 120850124344865, equip = "mantle", name = "Prism Mantle", kind = "mantle", level = 3 },
		-- Auras (starburst breathing sway / shattered 360° orbit + matching sparkle VFX)
		{
			tip = SHATTERED_AURA_TIP,
			id = 81728951828101,
			equip = "aura",
			name = "Shattered Aura",
			kind = "aura",
			level = 3,
		},
		{ tip = AURA_TIP, id = 83466576349649, equip = "aura", name = "Prism Aura", kind = "aura", level = 3 },
		{ tip = AURA_TIP, id = 120777394732029, equip = "aura", name = "Ink Aura", kind = "aura", level = 3 },
		{ tip = AURA_TIP, id = 135140018478045, equip = "aura", name = "Gold Aura", kind = "aura", level = 3 },
		{ tip = AURA_TIP, id = 98400558607987, equip = "aura", name = "Void Aura", kind = "aura", level = 3 },
		{ tip = AURA_TIP, id = 132380554672241, equip = "aura", name = "Chrome Aura", kind = "aura", level = 3 },
		{ tip = AURA_TIP, id = 117838014124415, equip = "aura", name = "Aether Aura", kind = "aura", level = 3 },
	},
	sets = {
		{
			id = "gold",
			name = "Gold Set",
			accent = "#ffd447",
			description = "Gilded aura, mantle, sigil, star, and wings.",
			items = {
				135140018478045, -- Gold Aura
				99526697557483, -- Gold Mantle
				115051552402325, -- Gold Sigil
				94966004016447, -- Gold Star
				136889868415494, -- Gold Wings (PBR)
			},
		},
		{
			id = "prism",
			name = "Prism Set",
			accent = "#78f0ff",
			description = "Iridescent rainbow aura, mantle, sigil, and star.",
			items = {
				83466576349649, -- Prism Aura
				120850124344865, -- Prism Mantle
				116081679996050, -- Prism Sigil
				122653720002575, -- Prism Star
			},
		},
		{
			id = "aether",
			name = "Aether Set",
			accent = "#bceeff",
			description = "Luminous cyan-white aura, mantle, sigil, star, and wings.",
			items = {
				117838014124415, -- Aether Aura
				119740639757030, -- Aether Mantle
				88989733845401, -- Aether Sigil
				130932154590788, -- Aether Star
				84146780722896, -- Aether Wings
			},
		},
		{
			id = "chrome",
			name = "Chrome Set",
			accent = "#9ec5f0",
			description = "Mirrored silver aura, mantle, sigil, star, and wings.",
			items = {
				132380554672241, -- Chrome Aura
				98905137481823, -- Chrome Mantle
				115775946156992, -- Chrome Sigil
				96755642093269, -- Chrome Star
				93174615124972, -- Chrome Wings
			},
		},
		{
			id = "ink",
			name = "Ink Set",
			accent = "#9a9ab0",
			description = "Obsidian ink aura, mantle, sigil, star, and wings.",
			items = {
				120777394732029, -- Ink Aura
				131179731720136, -- Ink Mantle
				101318881870544, -- Ink Sigil
				129773088880049, -- Ink Star
				123880225378584, -- Ink Wings
			},
		},
		{
			id = "void",
			name = "Void Set",
			accent = "#9e73ff",
			description = "Deep violet void aura, mantle, sigil, star, and wings.",
			items = {
				98400558607987, -- Void Aura
				134110232755458, -- Void Mantle
				109968516013536, -- Void Sigil
				120960333748012, -- Void Star
				124560295474897, -- Void Wings
			},
		},
	},
	setById = {} :: { [string]: any },
	setByAssetId = {} :: { [number]: any },
	scriptedById = {} :: { [number]: any },
	hiddenCatalogIds = {} :: { [number]: true },
}

for _, setDef in Purchasables.sets do
	Purchasables.setById[setDef.id] = setDef
	for _, assetId in setDef.items do
		Purchasables.setByAssetId[assetId] = setDef
	end
end

for _, ugc in Purchasables.scriptedUGC do
	Purchasables.scriptedById[ugc.id] = ugc
end

for _, id in Purchasables.chatCommands do
	Purchasables.hiddenCatalogIds[id] = true
end
for _, id in Purchasables.chatCommandsLower do
	Purchasables.hiddenCatalogIds[id] = true
end
for _, donation in Purchasables.donations do
	Purchasables.hiddenCatalogIds[donation.assetId] = true
end

return Purchasables
