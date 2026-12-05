--!strict
local sert = require("../sert")
local Harness = require("./Harness")

local describe, test = sert.describe, sert.test

describe("ScriptedUGC · AlphaWings, Halo, FloatHat, and Market Try/Wear", function()
	test("AlphaWings supports both legacy neon and 1.0 PBR variants with WingSide bones", function()
		local sh = Harness.newEnv()
		local _K = sh:requireK()
		local AlphaWings = _K.VIP.AlphaWings
		local g = sh.env.globals

		sert.eq(table.find(AlphaWings.MatchIds, "rbxassetid://89119211625300") ~= nil, true)
		sert.eq(table.find(AlphaWings.MatchIds, "rbxassetid://139540637914262") ~= nil, true)

		local char = g.Instance.new("Model")
		char.Name = "WingChar"
		char.Parent = sh.env.workspace
		local oldWings = AlphaWings.Method(char, 92807314389236)
		sert.eq(oldWings ~= nil, true)
		sert.eq(oldWings.Name, "_KAlphaWings")
		sert.eq(oldWings:GetAttribute("_KVariant"), 92807314389236)
		local wingsPart = oldWings:FindFirstChild("Wings")
		sert.eq(wingsPart ~= nil, true)
		if wingsPart then
			local leftBones, rightBones = 0, 0
			for _, child in wingsPart:GetChildren() do
				if child:IsA("Bone") then
					if child:GetAttribute("WingSide") == -1 then
						leftBones += 1
					elseif child:GetAttribute("WingSide") == 1 then
						rightBones += 1
					end
				end
			end
			sert.eq(leftBones > 0, true)
			sert.eq(rightBones > 0, true)
			sert.eq(wingsPart:FindFirstChild("WingAnimation") ~= nil, true)
		end

		local newWings = AlphaWings.Method(char, 93174615124972)
		sert.eq(newWings ~= nil, true)
		sert.eq(newWings:GetAttribute("_KVariant"), 93174615124972)
		local newPart = newWings:FindFirstChild("Wings")
		sert.eq(newPart ~= nil, true)
		if newPart then
			sert.eq(newPart.Material, g.Enum.Material.Plastic)
		end
	end)

	test("Halo replaces worn halo with neon floating accessory", function()
		local sh = Harness.newEnv()
		local _ = sh:requireK()
		local Halo = sh.env:require(sh.Shared.VIP.UGC.Halo)
		local g = sh.env.globals

		local char = g.Instance.new("Model")
		char.Parent = sh.env.workspace
		local halo = Halo.Method(char, 124736458906837)
		sert.eq(halo ~= nil, true)
		sert.eq(halo.Name, "_KHalo")
		sert.eq(halo:GetAttribute("_KFloat"), true)
		sert.eq(halo:HasTag("_KAnimatedUGC"), true)
		sert.eq(halo:GetAttribute("_KVariant"), 124736458906837)
	end)

	test(
		"FloatHat tags Mantle/Aura to float, Sigil to spin, and Star to float+spin with texture-matched Fire",
		function()
			local sh = Harness.newEnv()
			local _K = sh:requireK()
			local FloatHat = _K.VIP.FloatHat
			local g = sh.env.globals

			local function makeAcc(meshId: string)
				local acc = g.Instance.new("Accessory")
				local handle = g.Instance.new("MeshPart")
				handle.Name = "Handle"
				handle.MeshId = meshId
				handle.Parent = acc
				return acc
			end

			FloatHat.registerMesh("rbxassetid://11111", "mantle")
			FloatHat.registerMesh("rbxassetid://22222", "aura")
			FloatHat.registerMesh("rbxassetid://33333", "sigil")
			FloatHat.registerMesh("rbxassetid://44444", "star")

			local mantle = makeAcc("rbxassetid://11111")
			sert.eq(FloatHat.matchAccessory(mantle), "mantle")
			FloatHat.applyToAccessory(mantle, "mantle", 99526697557483)
			sert.eq(mantle:HasTag("_KAnimatedUGC"), true)
			sert.eq(mantle:GetAttribute("_KFloat"), true)
			sert.eq(mantle:GetAttribute("_KSpin"), nil)

			local sigil = makeAcc("rbxassetid://33333")
			sert.eq(FloatHat.matchAccessory(sigil), "sigil")
			FloatHat.applyToAccessory(sigil, "sigil", 115051552402325)
			sert.eq(sigil:HasTag("_KAnimatedUGC"), true)
			sert.eq(sigil:GetAttribute("_KSpin"), true)
			sert.eq(sigil:GetAttribute("_KFloat"), nil)

			local goldStar = makeAcc("rbxassetid://44444")
			FloatHat.applyToAccessory(goldStar, "star", 94966004016447)
			sert.eq(goldStar:GetAttribute("_KFloat"), true)
			sert.eq(goldStar:GetAttribute("_KSpin"), true)
			sert.eq(goldStar:GetAttribute("_KFireRainbow"), nil)
			local goldFire = goldStar.Handle:FindFirstChild("_KStarFire")
			sert.eq(goldFire ~= nil, true)
			if goldFire then
				sert.eq(goldFire.Color, g.Color3.fromRGB(255, 191, 0))
			end

			local prismStar = makeAcc("rbxassetid://44444")
			FloatHat.applyToAccessory(prismStar, "star", 122653720002575)
			sert.eq(prismStar:GetAttribute("_KFloat"), true)
			sert.eq(prismStar:GetAttribute("_KSpin"), true)
			sert.eq(prismStar:GetAttribute("_KFireRainbow"), true)
			sert.eq(prismStar:GetAttribute("_KAnimatedKind"), "star")
			local prismFire = prismStar.Handle:FindFirstChild("_KStarFire")
			sert.eq(prismFire ~= nil, true)
			if prismFire then
				sert.eq(prismFire.Color, g.Color3.new(0, 0, 0))
				sert.eq(prismFire.SecondaryColor, g.Color3.new(0, 0, 0))
			end
		end
	)

	test("Client FloatHat updates Prism Star rainbow fire identically to Rainbow Crown", function()
		local ch = Harness.newEnv({ isClient = true })
		local FloatHat = ch.env:require(ch.Shared.VIP.UGC.FloatHat)
		local Color = ch.env:require(ch.Shared.Util.Color)
		local g = ch.env.globals

		local acc = g.Instance.new("Accessory")
		local handle = g.Instance.new("MeshPart")
		handle.Name = "Handle"
		handle.Parent = acc
		acc.Parent = ch.env.workspace

		FloatHat.applyToAccessory(acc, "star", 122653720002575)
		local fire = handle:FindFirstChild("_KStarFire")
		sert.eq(fire ~= nil, true)

		local rs = ch.env.game:GetService("RunService")
		rs.Heartbeat:Fire(0.5)

		if fire then
			local expected = Color.hclToRGB(g.Vector3.new((g.time() / 10) % 1, 0.4, 1))
			sert.eq(fire.Color, g.Color3.new(0, 0, 0))
			sert.eq(math.abs(fire.SecondaryColor.R - expected.R) < 0.02, true)
			sert.eq(math.abs(fire.SecondaryColor.G - expected.G) < 0.02, true)
			sert.eq(math.abs(fire.SecondaryColor.B - expected.B) < 0.02, true)
		end
	end)

	test("AlphaWings keeps Surfaces replicated for client PBR rainbow painting", function()
		local sh = Harness.newEnv()
		local _K = sh:requireK()
		local AlphaWings = _K.VIP.AlphaWings
		local g = sh.env.globals

		-- Server init moves Bones/WingAnimation out while keeping Surfaces under AlphaWings for clients
		sert.eq(AlphaWings.detachServerAssets, nil)
		local serverStash = g.Instance.new("Folder")
		for _, serverOnly in { "Bones", "WingAnimation" } do
			local child = sh.Shared.VIP.UGC.AlphaWings:FindFirstChild(serverOnly)
			if child then
				child.Parent = serverStash
			end
		end
		local surfaces = sh.Shared.VIP.UGC.AlphaWings:FindFirstChild("Surfaces")
		sert.eq(surfaces ~= nil, true)
		sert.eq(sh.Shared.VIP.UGC.AlphaWings:FindFirstChild("Bones"), nil)
		sert.eq(sh.Shared.VIP.UGC.AlphaWings:FindFirstChild("WingAnimation"), nil)

		-- Harness mounts folders without Rojo .model.json deserialization; seed templates to exercise paint()
		if surfaces then
			for _, name in { "Ink", "Chrome" } do
				local template = g.Instance.new("SurfaceAppearance")
				template.Name = name
				template.Parent = surfaces
			end
		end

		local char = g.Instance.new("Model")
		char.Parent = sh.env.workspace
		local inkWings = AlphaWings.Method(char, 123880225378584)
		sert.eq(inkWings ~= nil, true)
		local red = g.Color3.fromRGB(255, 0, 80)
		AlphaWings.paint(inkWings, red)
		local wingsPart = inkWings:FindFirstChild("Wings")
		local surface = wingsPart and wingsPart:FindFirstChildOfClass("SurfaceAppearance")
		sert.eq(surface ~= nil, true)
		if surface then
			sert.eq(surface:GetAttribute("_KWingSurface"), "Chrome")
			sert.eq(surface.Color, red)
		end
	end)

	test(
		"VIP.Effect enforces 1-try-per-session for unowned items and unlocks scripted UGC by donation level",
		function()
			local sh = Harness.newEnv()
			local _K = sh:requireK()
			local g = sh.env.globals
			_K.Data.settings.vip = true

			local player = g.Instance.new("Player")
			player.Name = "TryTester"
			player.UserId = 55001
			player.Parent = sh.env.Players
			local char = g.Instance.new("Model")
			char.Name = player.Name
			char.Parent = sh.env.workspace
			player.Character = char

			local mps = sh.env.game:GetService("MarketplaceService")
			sert.spy(mps, "PlayerOwnsAssetAsync", function()
				return false
			end)

			-- Unowned player can try Crown once
			_K.VIP.Effect(player, 18966788838, "rbxassetid://18966762965", true, "Light Crown")
			sert.eq(char:FindFirstChild("SuperCrown") ~= nil, true)

			-- Unequip stops trial; second try in same session is rejected
			_K.VIP.Effect(player, 18966788838, "rbxassetid://18966762965", false, "Light Crown")
			sert.eq(char:FindFirstChild("SuperCrown"), nil)
			_K.VIP.Effect(player, 18966788838, "rbxassetid://18966762965", true, "Light Crown")
			sert.eq(char:FindFirstChild("SuperCrown"), nil)

			-- Donation level 2 unlocks Crown permanently
			player:SetAttribute("_KDonationLevel", 2)
			_K.VIP.Effect(player, 18966788838, "rbxassetid://18966762965", true, "Light Crown")
			sert.eq(char:FindFirstChild("SuperCrown") ~= nil, true)
		end
	)

	test(
		"FloatHat and AlphaWings read SurfaceAppearance via *Content.Uri without touching PluginSecurity properties",
		function()
			local sh = Harness.newEnv()
			local _K = sh:requireK()
			local FloatHat = _K.VIP.FloatHat
			local AlphaWings = _K.VIP.AlphaWings
			local g = sh.env.globals

			local function makeGuardedSurface(colorMapUri: string?, roughnessUri: string?, tint: any, emissive: number?)
				local sa = g.Instance.new("SurfaceAppearance")
				if colorMapUri ~= nil then
					sa.ColorMapContent = { Uri = colorMapUri }
				end
				if roughnessUri ~= nil then
					sa.RoughnessMapContent = { Uri = roughnessUri }
				end
				if tint ~= nil then
					sa.Color = tint
				end
				if emissive ~= nil then
					sa.EmissiveStrength = emissive
				end
				local origMt = getmetatable(sa)
				local origIndex = origMt.__index
				setmetatable(sa, {
					__index = function(self, key)
						if
							key == "ColorMap"
							or key == "RoughnessMap"
							or key == "MetalnessMap"
							or key == "NormalMap"
						then
							error(`The current thread cannot read '{key}' (lacking capability Plugin)`)
						end
						if type(origIndex) == "function" then
							return origIndex(self, key)
						end
						return origIndex[key]
					end,
					__newindex = origMt.__newindex,
					__tostring = origMt.__tostring,
				})
				return sa
			end

			-- Seed Star fingerprints matching Ink vs Void (distinguished by RoughnessMapContent) and Gold (by tint/ColorMapContent)
			table.clear(FloatHat.starFingerprints)
			table.insert(FloatHat.starFingerprints, {
				assetId = 94966004016447,
				fire = FloatHat.STAR_FIRE[94966004016447],
				colorMap = 116860516523886,
				roughness = 123901350785616,
				tint = g.Color3.fromHex("#ffbf00"),
				emissive = 0,
			})
			table.insert(FloatHat.starFingerprints, {
				assetId = 130932154590788,
				fire = FloatHat.STAR_FIRE[130932154590788],
				colorMap = 116860516523886,
				roughness = 0,
				tint = g.Color3.new(1, 1, 1),
				emissive = 40,
			})

			local starAcc = g.Instance.new("Accessory")
			local starHandle = g.Instance.new("MeshPart")
			starHandle.Name = "Handle"
			starHandle.MeshId = "rbxassetid://99999"
			makeGuardedSurface("rbxassetid://116860516523886", nil, g.Color3.new(1, 1, 1), 40).Parent = starHandle
			starHandle.Parent = starAcc
			FloatHat.applyToAccessory(starAcc, "star")
			local starFire = starHandle:FindFirstChild("_KStarFire")
			sert.eq(starFire ~= nil, true)
			if starFire then
				sert.eq(starFire.Color, FloatHat.STAR_FIRE[130932154590788].color)
			end

			-- AlphaWings: Aether (no RoughnessMapContent) and Void (RoughnessMapContent = 116860516523886)
			local char = g.Instance.new("Model")
			char.Parent = sh.env.workspace

			local aetherAcc = g.Instance.new("Accessory")
			local aetherHandle = g.Instance.new("MeshPart")
			aetherHandle.Name = "Handle"
			aetherHandle.MeshId = "rbxassetid://139540637914262"
			makeGuardedSurface("rbxassetid://116860516523886", nil, g.Color3.new(1, 1, 1), 40).Parent = aetherHandle
			aetherHandle.Parent = aetherAcc
			aetherAcc.Parent = char
			local aetherWings = AlphaWings.Method(char, aetherAcc)
			sert.eq(aetherWings ~= nil, true)
			sert.eq(aetherWings:GetAttribute("_KVariant"), 84146780722896)

			local voidAcc = g.Instance.new("Accessory")
			local voidHandle = g.Instance.new("MeshPart")
			voidHandle.Name = "Handle"
			voidHandle.MeshId = "rbxassetid://139540637914262"
			makeGuardedSurface("rbxassetid://123901350785616", "rbxassetid://116860516523886", g.Color3.new(), 0).Parent =
				voidHandle
			voidHandle.Parent = voidAcc
			voidAcc.Parent = char
			local voidWings = AlphaWings.Method(char, voidAcc)
			sert.eq(voidWings ~= nil, true)
			sert.eq(voidWings:GetAttribute("_KVariant"), 124560295474897)
		end
	)

	test(
		"Spawn detection normalizes http asset MeshIds, supports R6 SpecialMesh crowns, probes all 25 FloatHat variants, and rescans on late mesh resolution",
		function()
			local sh = Harness.newEnv()
			local _K = sh:requireK()
			local FloatHat = _K.VIP.FloatHat
			local g = sh.env.globals
			_K.Data.settings.vip = true

			-- All 25 ASSET_KIND entries must be in PROBE_ASSETS
			local expectedCount = 0
			for _ in FloatHat.ASSET_KIND do
				expectedCount += 1
			end
			sert.eq(#FloatHat.PROBE_ASSETS, expectedCount)
			sert.eq(expectedCount, 25)

			-- Character wearing http:// MeshId R6 SpecialMesh Dark Crown + http:// PBR AlphaWings + Aura
			local player = g.Instance.new("Player")
			player.Name = "SpawnTester"
			player.UserId = 55010
			player.Parent = sh.env.Players
			local char = g.Instance.new("Model")
			char.Name = player.Name
			char.Parent = sh.env.workspace
			player.Character = char

			local crownAcc = g.Instance.new("Accessory")
			crownAcc.Name = "DarkCrownAvatar"
			local crownHandle = g.Instance.new("Part")
			crownHandle.Name = "Handle"
			local crownMesh = g.Instance.new("SpecialMesh")
			crownMesh.MeshId = "http://www.roblox.com/asset/?id=18966762965"
			crownMesh.TextureId = "http://www.roblox.com/asset/?id=74391200400192"
			crownMesh.Parent = crownHandle
			crownHandle.Parent = crownAcc
			crownAcc.Parent = char

			local wingsAcc = g.Instance.new("Accessory")
			wingsAcc.Name = "WingsAvatar"
			local wingsHandle = g.Instance.new("MeshPart")
			wingsHandle.Name = "Handle"
			wingsHandle.MeshId = "https://assetdelivery.roblox.com/v1/asset/?id=139540637914262"
			wingsHandle.Parent = wingsAcc
			wingsAcc.Parent = char

			local auraAcc = g.Instance.new("Accessory")
			auraAcc.Name = "LateAuraAvatar"
			local auraHandle = g.Instance.new("MeshPart")
			auraHandle.Name = "Handle"
			auraHandle.MeshId = "http://www.roblox.com/asset/?id=777777"
			auraHandle.Parent = auraAcc
			auraAcc.Parent = char

			_K.VIP.EffectHandler(char)

			local superCrown = char:FindFirstChild("SuperCrown")
			sert.eq(superCrown ~= nil, true)
			if superCrown then
				sert.eq(superCrown:GetAttribute("_KVariant"), "dark")
				sert.eq(superCrown:GetAttribute("_KCrownColor"), g.Color3.new(0, 0, 0))
			end
			sert.eq(char:FindFirstChild("_KAlphaWings") ~= nil, true)
			-- Aura wasn't registered yet during initial spawn scan
			sert.eq(auraAcc:HasTag("_KAnimatedUGC"), false)

			-- Simulate FloatHat startup probe finishing after spawn -> character is rescanned automatically
			FloatHat.registerMesh("rbxassetid://777777", "aura")
			FloatHat.onMeshResolved:Fire("rbxassetid://777777", "aura")
			sert.eq(auraAcc:HasTag("_KAnimatedUGC"), true)
			sert.eq(auraAcc:GetAttribute("_KFloat"), true)
			sert.eq(auraAcc:GetAttribute("_KAnimatedKind"), "aura")
		end
	)

	test(
		"Market Wear and Try replace already-worn Wings and FloatHat variants and restore originals on HIDE",
		function()
			local sh = Harness.newEnv()
			local _K = sh:requireK()
			local FloatHat = _K.VIP.FloatHat
			local g = sh.env.globals
			_K.Data.settings.vip = true

			local player = g.Instance.new("Player")
			player.Name = "ReplaceTester"
			player.UserId = 55020
			player:SetAttribute("_KDonationLevel", 4)
			player.Parent = sh.env.Players
			local char = g.Instance.new("Model")
			char.Name = player.Name
			char.Parent = sh.env.workspace
			player.Character = char

			-- 1. Scripted Wings: player starts wearing Gold Wings (92807314389236), then wears Chrome Wings (93174615124972)
			local wornWings = _K.VIP.AlphaWings.Method(char, 92807314389236)
			sert.eq(wornWings ~= nil, true)
			sert.eq(wornWings:GetAttribute("_KVariant"), 92807314389236)

			_K.VIP.Effect(player, 93174615124972, "rbxassetid://89119211625300", true, "Chrome Wings")
			local equippedWings = char:FindFirstChild("_KAlphaWings")
			sert.eq(equippedWings ~= nil, true)
			sert.eq(equippedWings:GetAttribute("_KVariant"), 93174615124972)
			sert.eq(equippedWings:HasTag("_KMarketEquipped"), true)

			-- HIDE restores original worn Gold Wings
			_K.VIP.Effect(player, 93174615124972, "rbxassetid://89119211625300", false, "Chrome Wings")
			local restoredWings = char:FindFirstChild("_KAlphaWings")
			sert.eq(restoredWings ~= nil, true)
			sert.eq(restoredWings:GetAttribute("_KVariant"), 92807314389236)
			sert.eq(restoredWings:HasTag("_KMarketEquipped"), false)

			-- 2. FloatHat Star: player starts wearing avatar Gold Star, swaps to Prism Star then Void Star, then HIDE restores avatar Gold Star
			local wornStar = g.Instance.new("Accessory")
			wornStar.Name = "WornGoldStar"
			local wornHandle = g.Instance.new("MeshPart")
			wornHandle.Name = "Handle"
			wornHandle.MeshId = "rbxassetid://888888"
			wornHandle.Parent = wornStar
			FloatHat.registerMesh("rbxassetid://888888", "star")
			FloatHat.applyToAccessory(wornStar, "star", 94966004016447)
			wornStar.Parent = char

			local insertService = sh.env.game:GetService("InsertService")
			sert.spy(insertService, "LoadAsset", function(_self, id)
				local model = g.Instance.new("Model")
				local acc = g.Instance.new("Accessory")
				acc.Name = `Catalog_{id}`
				local handle = g.Instance.new("MeshPart")
				handle.Name = "Handle"
				handle.MeshId = "rbxassetid://888888"
				handle.Parent = acc
				acc.Parent = model
				return model
			end)

			_K.VIP.Effect(player, 122653720002575, "star", true, "Prism Star")
			sert.eq(wornStar.Parent, nil)
			sert.eq(char:FindFirstChild("Catalog_122653720002575") ~= nil, true)

			-- Swap directly to Void Star without losing stashed avatar Gold Star
			_K.VIP.Effect(player, 120960333748012, "star", true, "Void Star")
			sert.eq(wornStar.Parent, nil)
			sert.eq(char:FindFirstChild("Catalog_122653720002575"), nil)
			sert.eq(char:FindFirstChild("Catalog_120960333748012") ~= nil, true)

			-- HIDE restores original avatar Gold Star
			_K.VIP.Effect(player, 120960333748012, "star", false, "Void Star")
			sert.eq(char:FindFirstChild("Catalog_120960333748012"), nil)
			sert.eq(wornStar.Parent, char)
		end
	)

	test(
		"Studio checks real ownership unless ReplicatedStorage DonationLevel attribute is explicitly set, and VIPCheck clears Try negative cache",
		function()
			local sh = Harness.newEnv({ isStudio = true })
			local _K = sh:requireK()
			local g = sh.env.globals
			_K.DEBUG = true
			_K.Data.settings.vip = true

			local groupService = sh.env.game:GetService("GroupService")
			local gMethods = rawget(groupService, "_methods")
			if gMethods then
				gMethods.GetRolesInGroupAsync = function()
					return { Roles = {} }
				end
			end

			local mps = sh.env.game:GetService("MarketplaceService")
			local ownsChatCommands = true
			local ownsItem = false
			sert.spy(mps, "PlayerOwnsAssetAsync", function(_self, _plr, assetId)
				if assetId == 110019084552349 then
					return ownsChatCommands
				end
				if assetId == 18966788838 then
					return ownsItem
				end
				return false
			end)

			-- In Studio with DEBUG=true and NO DonationLevel attribute: real ownership resolves to 4
			local ownerPlr = g.Instance.new("Player")
			ownerPlr.Name = "StudioOwner"
			ownerPlr.UserId = 55030
			ownerPlr.Parent = sh.env.Players
			local resolved = _K.VIP.setDonationLevel(ownerPlr)
			sert.eq(resolved, 4)
			sert.eq(ownerPlr:GetAttribute("_KDonationLevel"), 4)

			-- Explicit ReplicatedStorage DonationLevel attribute overrides Studio ownership
			sh.env.ReplicatedStorage:SetAttribute("DonationLevel", 0)
			local nonOwnerPlr = g.Instance.new("Player")
			nonOwnerPlr.Name = "StudioOverride"
			nonOwnerPlr.UserId = 55031
			nonOwnerPlr.Parent = sh.env.Players
			local overridden = _K.VIP.setDonationLevel(nonOwnerPlr)
			sert.eq(overridden, 0)

			-- Try -> Buy -> Wear works immediately after VIPCheck clears negative cache
			local char = g.Instance.new("Model")
			char.Parent = sh.env.workspace
			nonOwnerPlr.Character = char

			_K.VIP.Effect(nonOwnerPlr, 18966788838, "rbxassetid://18966762965", true, "Light Crown")
			sert.eq(char:FindFirstChild("SuperCrown") ~= nil, true)
			_K.VIP.Effect(nonOwnerPlr, 18966788838, "rbxassetid://18966762965", false, "Light Crown")
			sert.eq(char:FindFirstChild("SuperCrown"), nil)

			-- Player buys the item; server checks ownership via VIPCheck and allows WEAR right away
			ownsItem = true
			_K.Remote.VIPCheck._signal:Fire(nonOwnerPlr, 18966788838, false)
			_K.VIP.Effect(nonOwnerPlr, 18966788838, "rbxassetid://18966762965", true, "Light Crown")
			sert.eq(char:FindFirstChild("SuperCrown") ~= nil, true)
		end
	)

	test(
		"Crown client rainbow survives missing Handle on first replication frame and WingAnimation tilts back in rest and flight",
		function()
			local ch = Harness.newEnv({ isClient = true })
			local g = ch.env.globals
			local rs = ch.env.game:GetService("RunService")
			local _Crown = ch.env:require(ch.Shared.VIP.UGC.Crown)

			-- Add tagged crown BEFORE Handle exists (simulating replication frame lag)
			local crown = g.Instance.new("Accessory")
			crown.Name = "SuperCrown"
			crown:AddTag("_KSuperCrown")
			crown:AddTag("_KSuperCrownRainbow")
			crown.Parent = ch.env.workspace
			rs.Heartbeat:Fire(0.016)

			-- Handle replicates on next frame -> rainbow must still update Fire.SecondaryColor
			local handle = g.Instance.new("MeshPart")
			handle.Name = "Handle"
			local fire = g.Instance.new("Fire")
			fire.Name = "Fire"
			fire.Color = g.Color3.new(0, 0, 0)
			fire.SecondaryColor = g.Color3.new(0, 0, 0)
			fire.Parent = handle
			handle.Parent = crown
			rs.Heartbeat:Fire(0.5)
			sert.eq(fire.Color, g.Color3.new(0, 0, 0))
			sert.eq(fire.SecondaryColor ~= g.Color3.new(0, 0, 0), true)

			-- WingAnimation controller tilts back at rest (WingRestSweep + WingRestPitch) and further back in flight
			local Controller = ch.env:require(ch.Shared.VIP.UGC.AlphaWings.WingAnimation.Controller)
			local rig = g.Instance.new("Part")
			rig.CFrame = g.CFrame.identity
			rig.Parent = ch.env.workspace
			local rootR = g.Instance.new("Bone")
			rootR.Name = "Bone_r"
			rootR.CFrame = g.CFrame.new(0.5, 0, 0)
			rootR:SetAttribute("WingSide", 1)
			rootR.Parent = rig
			local controller = Controller.new(rig, { mode = "idle", seed = 1 })
			for _ = 1, 40 do
				controller._test.update(1 / 60)
			end
			-- At rest, root right wing should be tilted backward (positive Z look/right component)
			local restDir = rootR.Transform:VectorToWorldSpace(g.Vector3.new(1, 0, 0))
			sert.eq(restDir.Z > 0.1, true)
			controller.setMode("flight")
			for _ = 1, 60 do
				controller._test.update(1 / 60)
			end
			-- In flight, hanging feather fan (-Y) pitches further back (+Z) behind the character
			local flightBack = rootR.Transform:VectorToWorldSpace(g.Vector3.new(0, -1, 0))
			sert.eq(flightBack.Z > 0.4, true)
			controller.Destroy()
		end
	)

	test(
		"Spawn detection survives character.Parent == nil during CharacterAdded/ChildAdded/CharacterAppearanceLoaded and uses GetAppliedDescription hints",
		function()
			local sh = Harness.newEnv()
			local _K = sh:requireK()
			local FloatHat = _K.VIP.FloatHat
			local g = sh.env.globals
			_K.Data.settings.vip = true

			-- Mock InsertService:LoadAsset to return the Prism Star mesh on prioritized lookup
			local insertService = sh.env.game:GetService("InsertService")
			local prioritizedLoads = {}
			sert.spy(insertService, "LoadAsset", function(_self, id)
				table.insert(prioritizedLoads, id)
				local model = g.Instance.new("Model")
				local acc = g.Instance.new("Accessory")
				acc.Name = `Loaded_{id}`
				local handle = g.Instance.new("MeshPart")
				handle.Name = "Handle"
				handle.MeshId = if id == 122653720002575 then "rbxassetid://555123" else `rbxassetid://{id}`
				handle.Parent = acc
				acc.Parent = model
				return model
			end)

			local player = g.Instance.new("Player")
			player.Name = "EarlySpawnTester"
			player.UserId = 55040
			player.Parent = sh.env.Players

			-- Character starts with Parent == nil (matches Roblox CharacterAdded before workspace parenting!)
			local char = g.Instance.new("Model")
			char.Name = player.Name
			local hum = g.Instance.new("Humanoid")
			local desc = g.Instance.new("HumanoidDescription")
			local descMethods = rawget(desc, "_methods") or {}
			rawset(desc, "_methods", descMethods)
			descMethods.GetAccessories = function(_self, includeRigid)
				sert.eq(includeRigid, true)
				return {
					{ AssetId = 106645613603989, AccessoryType = g.Enum.AccessoryType.Hat }, -- Black Crown
					{ AssetId = 122653720002575, AccessoryType = g.Enum.AccessoryType.Hat }, -- Prism Star
				}
			end
			local humMethods = rawget(hum, "_methods") or {}
			rawset(hum, "_methods", humMethods)
			humMethods.GetAppliedDescription = function()
				return desc
			end
			desc.Parent = hum
			hum.Parent = char
			player.Character = char

			-- Fire CharacterAdded while char.Parent == nil
			_K.VIP.CharacterAdded(char)

			-- Accessories are inserted while char.Parent == nil (ChildAdded fires while unparented)
			local crownAcc = g.Instance.new("Accessory")
			crownAcc.Name = "BlackCrownAvatar"
			local crownHandle = g.Instance.new("MeshPart")
			crownHandle.Name = "Handle"
			crownHandle.MeshId = "rbxassetid://18966762965"
			-- Intentionally empty TextureID to prove GetAppliedDescription hint identifies Black Crown
			crownHandle.TextureID = ""
			crownHandle.Parent = crownAcc
			crownAcc.Parent = char

			local starAcc = g.Instance.new("Accessory")
			starAcc.Name = "PrismStarAvatar"
			local starHandle = g.Instance.new("MeshPart")
			starHandle.Name = "Handle"
			starHandle.MeshId = "rbxassetid://555123"
			starHandle.Parent = starAcc
			starAcc.Parent = char

			-- CharacterAppearanceLoaded also fires while char.Parent == nil
			_K.VIP.EffectHandler(char)

			-- Now Roblox parents character to workspace -> AncestryChanged must scan and apply everything
			char.Parent = sh.env.workspace
			sh.env:step(0.1)

			local superCrown = char:FindFirstChild("SuperCrown")
			sert.eq(superCrown ~= nil, true)
			if superCrown then
				sert.eq(superCrown:GetAttribute("_KVariant"), "dark")
				sert.eq(superCrown:GetAttribute("_KCrownColor"), g.Color3.new(0, 0, 0))
			end

			sert.eq(table.find(prioritizedLoads, 122653720002575) ~= nil, true)
			sert.eq(starAcc:HasTag(FloatHat.TAG), true)
			sert.eq(starAcc:GetAttribute("_KAnimatedKind"), "star")
			sert.eq(starAcc:GetAttribute("_KResolvedAssetId"), 122653720002575)
			sert.eq(starAcc:GetAttribute("_KFireRainbow"), true)
		end
	)

	test(
		"Black Crown from Market equips Dark Crown, failed CreateMeshPartAsync preserves worn accessory, and RigidConstraint Attachment1 animates",
		function()
			-- 1. Black Crown catalog name & assetId both map to dark crown; failed CreateMeshPartAsync does not destroy worn accessory or cache broken hat
			local sh = Harness.newEnv()
			local _K = sh:requireK()
			local g = sh.env.globals
			local Crown = sh.env:require(sh.Shared.VIP.UGC.Crown)
			local insertService = sh.env.game:GetService("InsertService")

			local char = g.Instance.new("Model")
			char.Parent = sh.env.workspace

			local wornCrown = g.Instance.new("Accessory")
			wornCrown.Name = "WornCrown"
			local wornHandle = g.Instance.new("MeshPart")
			wornHandle.Name = "Handle"
			wornHandle.MeshId = "rbxassetid://18966762965"
			wornHandle.Parent = wornCrown
			wornCrown.Parent = char

			local failCreate = true
			local origCreate = insertService.CreateMeshPartAsync
			sert.spy(insertService, "CreateMeshPartAsync", function(self, ...)
				if failCreate then
					error("simulated transient mesh load failure")
				end
				return origCreate(self, ...)
			end)

			local failedResult = Crown.Method(char, wornCrown)
			sert.eq(failedResult, nil)
			sert.eq(wornCrown.Parent, char) -- worn accessory was NOT destroyed on build failure

			-- Once CreateMeshPartAsync recovers, Crown builds cleanly and replaces wornCrown
			failCreate = false
			local blackFromName = Crown.Method(char, "Black Crown 👑")
			sert.eq(blackFromName ~= nil, true)
			sert.eq(blackFromName:GetAttribute("_KVariant"), "dark")
			sert.eq(blackFromName:GetAttribute("_KCrownColor"), g.Color3.new(0, 0, 0))

			local blackFromId = Crown.Method(char, 106645613603989)
			sert.eq(blackFromId ~= nil, true)
			sert.eq(blackFromId:GetAttribute("_KVariant"), "dark")

			-- 2. Client RigidConstraint with Attachment1 on Handle animates for both FloatHat and Crown
			local ch = Harness.newEnv({ isClient = true })
			local cg = ch.env.globals
			local FloatHat = ch.env:require(ch.Shared.VIP.UGC.FloatHat)
			local _ClientCrown = ch.env:require(ch.Shared.VIP.UGC.Crown)

			local function makeRigidAcc(tag: string, attrs: { [string]: any })
				local acc = cg.Instance.new("Accessory")
				local handle = cg.Instance.new("MeshPart")
				handle.Name = "Handle"
				local headAtt = cg.Instance.new("Attachment")
				local handleAtt = cg.Instance.new("Attachment")
				handleAtt.CFrame = cg.CFrame.new(0, -1, 0)
				handleAtt.Parent = handle
				local rigid = cg.Instance.new("RigidConstraint")
				rigid.Attachment0 = headAtt
				rigid.Attachment1 = handleAtt
				rigid.Parent = handle
				handle.Parent = acc
				for k, v in attrs do
					acc:SetAttribute(k, v)
				end
				acc:AddTag(tag)
				acc.Parent = ch.env.workspace
				return acc, handleAtt
			end

			local _floatAcc, floatAtt1 = makeRigidAcc(FloatHat.TAG, { _KFloat = true, _KSpin = true })
			local _crownAcc, crownAtt1 = makeRigidAcc("_KSuperCrown", {})
			ch.env:step(1.0)
			sert.eq(floatAtt1.CFrame ~= cg.CFrame.new(0, -1, 0), true)
			sert.eq(crownAtt1.CFrame ~= cg.CFrame.new(0, -1, 0), true)
		end
	)

	test(
		"Server VIP.Effect awaits _KDonationLevel before calling PlayerOwnsAssetAsync for scripted UGC, and Market skips scripted UGC checks for donors",
		function()
			-- 1. Server VIP.Effect: player with chat commands ownership and unresolved _KDonationLevel (nil)
			local sh = Harness.newEnv()
			local _K = sh:requireK()
			local g = sh.env.globals
			_K.Data.settings.vip = true

			local groupService = sh.env.game:GetService("GroupService")
			local gMethods = rawget(groupService, "_methods")
			if gMethods then
				gMethods.GetRolesInGroupAsync = function()
					return { Roles = { { Rank = 255 } } } -- group role -> level 5
				end
			end

			local serverCheckedAssets: { number } = {}
			local mps = sh.env.game:GetService("MarketplaceService")
			sert.spy(mps, "PlayerOwnsAssetAsync", function(_self, _plr, assetId)
				table.insert(serverCheckedAssets, assetId)
				return false
			end)

			local player = g.Instance.new("Player")
			player.Name = "ServerDonor"
			player.UserId = 55050
			player.Parent = sh.env.Players
			local char = g.Instance.new("Model")
			char.Parent = sh.env.workspace
			player.Character = char
			sert.eq(player:GetAttribute("_KDonationLevel"), nil)

			-- Equip Chrome Wings (level 3 scripted UGC) while _KDonationLevel is still nil
			_K.VIP.Effect(player, 93174615124972, "rbxassetid://89119211625300", true, "Chrome Wings")
			sert.eq(player:GetAttribute("_KDonationLevel"), 5)
			sert.eq(char:FindFirstChild("_KAlphaWings") ~= nil, true)
			sert.eq(table.find(serverCheckedAssets, 93174615124972), nil)

			-- 2. Client Market: scripted UGC checks are deferred while _KDonationLevel is nil and skipped once level unlocks them
			local ch = Harness.newEnv({ isClient = true })
			local cg = ch.env.globals
			local clientCheckedAssets: { number } = {}
			local cMps = ch.env.game:GetService("MarketplaceService")
			sert.spy(cMps, "PlayerOwnsAssetAsync", function(_self, _plr, assetId)
				table.insert(clientCheckedAssets, assetId)
				return false
			end)
			sert.spy(cMps, "UserOwnsGamePassAsync", function()
				return false
			end)
			sert.spy(cMps, "GetProductInfoAsync", function()
				return { PriceInRobux = 100 }
			end)

			local UI = ch.env:require(ch.Client.UI)
			if UI.registerClasses then
				UI.registerClasses()
			end
			local Purchasables = ch.env:require(ch.Shared.VIP.Purchasables)
			local GroupCatalog = ch.env:require(ch.Shared.VIP.GroupCatalog)
			local Retry = ch.env:require(ch.Shared.Util.Retry)
			local StringUtil = ch.env:require(ch.Shared.Util.String)
			cg.shared._KVIPTitle = { definition = {} }

			local cK: any = {
				UI = UI,
				IsStudio = false,
				DEBUG = false,
				LocalPlayer = ch.env.Players.LocalPlayer,
				Data = {
					roles = { vip = {} },
					settings = { vip = true, marketAnnouncements = true },
				},
				Service = {
					Marketplace = cMps,
					ReplicatedStorage = ch.env.ReplicatedStorage,
					AvatarEditor = ch.env.game:GetService("AvatarEditorService"),
				},
				Util = {
					Retry = Retry,
					String = StringUtil,
				},
				Remote = {
					VIPCheck = { Fire = function() end },
					VIPUGCMethod = { Fire = function() end },
					PromptBulkPurchase = { Fire = function() end },
					Title = { Fire = function() end },
					DonorTrail = { Fire = function() end },
				},
				VIP = {
					ORIGINAL_ASSET_ID = 110019084552349,
					SALE_ASSET_ID = 115444443724463,
					purchasables = Purchasables,
					groupCatalog = GroupCatalog,
					isOnSale = function()
						return false
					end,
					getActiveAssetId = function()
						return 110019084552349
					end,
				},
				client = {
					settings = {
						vip = UI.signal(true),
						marketAnnouncements = UI.signal(true),
					},
				},
				Notify = function() end,
				PromptBulkPurchase = function() end,
				PromptPurchaseVIP = function() end,
			}
			cK.LocalPlayer:SetAttribute("_KDonationLevel", nil)
			local prevSearcher = cK.VIP.groupCatalog.setSearcher(function()
				return {
					items = {
						{ id = 18966788838, name = "White Crown 👑", bundle = false, price = 150 }, -- scripted level 2
						{ id = 93174615124972, name = "Chrome Wings", bundle = false, price = 250 }, -- scripted level 3
						{ id = 122653720002575, name = "Prism Star", bundle = false, price = 100 }, -- scripted level 3
						{ id = 999888777, name = "Regular Hat", bundle = false, price = 50 }, -- non-scripted
					},
					finished = true,
				}
			end)
			cK.VIP.groupCatalog.forget()

			local Market = ch.env:require(ch.Client.Market)
			local scroller = Market.new(cK)
			local screenGui = cg.Instance.new("ScreenGui")
			screenGui.Parent = ch.env.Players.LocalPlayer.PlayerGui
			scroller._instance.Parent = screenGui
			scroller._instance.Visible = true
			ch.env:step(0.6)

			-- While _KDonationLevel is nil: Regular Hat is checked, scripted UGC & VIP button are NOT checked
			sert.eq(table.find(clientCheckedAssets, 999888777) ~= nil, true)
			sert.eq(table.find(clientCheckedAssets, 18966788838), nil)
			sert.eq(table.find(clientCheckedAssets, 93174615124972), nil)
			sert.eq(table.find(clientCheckedAssets, 122653720002575), nil)
			sert.eq(table.find(clientCheckedAssets, cK.VIP.ORIGINAL_ASSET_ID), nil)
			sert.eq(table.find(clientCheckedAssets, cK.VIP.SALE_ASSET_ID), nil)

			-- Now _KDonationLevel replicates as 2 (unlocks Crown level 2, NOT Wings/Star level 3)
			cK.LocalPlayer:SetAttribute("_KDonationLevel", 2)
			ch.env:step(3.0)

			-- Crown (level 2) STILL never called PlayerOwnsAssetAsync, while Wings & Star (level 3) were checked
			sert.eq(table.find(clientCheckedAssets, 18966788838), nil)
			sert.eq(table.find(clientCheckedAssets, 93174615124972) ~= nil, true)
			sert.eq(table.find(clientCheckedAssets, 122653720002575) ~= nil, true)

			-- Test level 4 before opening Market -> ZERO scripted UGC or VIP checks ever
			table.clear(clientCheckedAssets)
			cK.LocalPlayer:SetAttribute("_KDonationLevel", 4)
			cK.VIP.groupCatalog.forget()
			local scroller2 = Market.new(cK)
			scroller2._instance.Parent = screenGui
			scroller2._instance.Visible = true
			ch.env:step(1.0)
			sert.eq(table.find(clientCheckedAssets, 18966788838), nil)
			sert.eq(table.find(clientCheckedAssets, 93174615124972), nil)
			sert.eq(table.find(clientCheckedAssets, 122653720002575), nil)
			sert.eq(table.find(clientCheckedAssets, cK.VIP.ORIGINAL_ASSET_ID), nil)
			sert.eq(table.find(clientCheckedAssets, cK.VIP.SALE_ASSET_ID), nil)
			sert.eq(table.find(clientCheckedAssets, 999888777) ~= nil, true)

			cK.VIP.groupCatalog.setSearcher(prevSearcher)
			cK.VIP.groupCatalog.forget()
		end
	)

	test(
		"FloatHat builds bespoke client VFX rigs per slot and theme, Set Synergy Ascension beams, and respects _KA_NoFX",
		function()
			local ch = Harness.newEnv({ isClient = true })
			local FloatHat = ch.env:require(ch.Shared.VIP.UGC.FloatHat)
			local g = ch.env.globals

			local function makeRiggedAcc(meshId: string, parent: any?)
				local acc = g.Instance.new("Accessory")
				local handle = g.Instance.new("MeshPart")
				handle.Name = "Handle"
				handle.MeshId = meshId
				handle.Size = g.Vector3.new(4, 4, 4)
				local weld = g.Instance.new("Weld")
				weld.Name = "AccessoryWeld"
				weld.C1 = g.CFrame.new(0, 0, 0)
				weld.Parent = handle
				handle.Parent = acc
				acc.Parent = parent or ch.env.workspace
				return acc, handle, weld
			end

			local char = g.Instance.new("Model")
			char.Name = "VFXWearer"
			local hrp = g.Instance.new("Part")
			hrp.Name = "HumanoidRootPart"
			hrp.Parent = char
			char.PrimaryPart = hrp
			char.Parent = ch.env.workspace

			-- Prism Starburst Aura: 6 flush XY-plane Beam rays (FaceCamera = false) + PointLight + emitter (0 Trails, 0 sparkles)
			local prismAura, prismHandle, prismWeld = makeRiggedAcc("rbxassetid://124305173371569", char)
			FloatHat.applyToAccessory(prismAura, "aura", 83466576349649)
			sert.eq(prismAura:GetAttribute("_KFloat"), true)
			sert.eq(prismAura:GetAttribute("_KAnimatedStyle"), "starburst")
			sert.eq(prismAura:GetAttribute("_KVariantTheme"), "prism")
			local prismVfx = prismHandle:FindFirstChild("_KUGCVFX")
			sert.eq(prismVfx ~= nil, true)
			local prismBeams, prismTrails = 0, 0
			for _, child in prismVfx:GetChildren() do
				if child:IsA("Beam") then
					prismBeams += 1
					sert.eq(child.FaceCamera, false)
				elseif child:IsA("Trail") then
					prismTrails += 1
				end
			end
			sert.eq(prismBeams, 6)
			sert.eq(prismTrails, 0)
			local prismPe = prismHandle:FindFirstChild("_KUGCVFXEmitter")
			sert.eq(prismPe ~= nil, true)
			sert.eq(prismPe.Texture ~= "rbxasset://textures/particles/sparkles_main.dds", true)
			sert.eq(prismHandle:FindFirstChild("_KUGCLight", true) ~= nil, true)

			-- Shattered Aura detected by MeshId -> 3 edge-aligned fracture Beams, 0 Trails
			local shatteredAura, shatteredHandle, shatteredWeld = makeRiggedAcc("rbxassetid://117628292606460", char)
			FloatHat.applyToAccessory(shatteredAura, "aura")
			sert.eq(shatteredAura:GetAttribute("_KAnimatedStyle"), "shattered")
			sert.eq(shatteredAura:GetAttribute("_KVariantTheme"), "shattered")
			local shVfx = shatteredHandle:FindFirstChild("_KUGCVFX")
			sert.eq(shVfx ~= nil, true)
			local shBeams, shTrails = 0, 0
			for _, child in shVfx:GetChildren() do
				if child:IsA("Beam") then
					shBeams += 1
					sert.eq(child.FaceCamera, false)
				elseif child:IsA("Trail") then
					shTrails += 1
				end
			end
			sert.eq(shBeams, 3)
			sert.eq(shTrails, 0)

			-- Gold Sigil -> 4 rising edge-tangent veil Beams (FaceCamera = false), 0 Trails, ground PointLight
			local goldSigil, sigilHandle, sigilWeld = makeRiggedAcc("rbxassetid://93842385502580", char)
			FloatHat.applyToAccessory(goldSigil, "sigil", 115051552402325)
			sert.eq(goldSigil:GetAttribute("_KSpin"), true)
			sert.eq(goldSigil:GetAttribute("_KAnimatedStyle"), "sigil")
			sert.eq(goldSigil:GetAttribute("_KVariantTheme"), "gold")
			local sigilVfx = sigilHandle:FindFirstChild("_KUGCVFX")
			sert.eq(sigilVfx ~= nil, true)
			local sigBeams, sigTrails = 0, 0
			for _, child in sigilVfx:GetChildren() do
				if child:IsA("Beam") then
					sigBeams += 1
					sert.eq(child.FaceCamera, false)
				elseif child:IsA("Trail") then
					sigTrails += 1
				end
			end
			sert.eq(sigBeams, 4)
			sert.eq(sigTrails, 0)
			sert.eq(sigilHandle:FindFirstChild("_KUGCLight", true) ~= nil, true)

			-- Void Mantle -> 1 over-head halo arch Beam (FaceCamera = true), 0 Trails, LightEmission=0, smoke emitter, NO PointLight
			local voidMantle, mantleHandle, mantleWeld = makeRiggedAcc("rbxassetid://131800365685618", char)
			FloatHat.applyToAccessory(voidMantle, "mantle", 134110232755458)
			sert.eq(voidMantle:GetAttribute("_KAnimatedStyle"), "mantle")
			sert.eq(voidMantle:GetAttribute("_KVariantTheme"), "void")
			local mantleVfx = mantleHandle:FindFirstChild("_KUGCVFX")
			sert.eq(mantleVfx ~= nil, true)
			local mBeams, mTrails = 0, 0
			for _, child in mantleVfx:GetChildren() do
				if child:IsA("Beam") then
					mBeams += 1
					sert.eq(child.FaceCamera, true)
					sert.eq(child.LightEmission, 0)
				elseif child:IsA("Trail") then
					mTrails += 1
				end
			end
			sert.eq(mBeams, 1)
			sert.eq(mTrails, 0)
			sert.eq(mantleHandle:FindFirstChild("_KUGCLight", true), nil)
			local voidMantlePe = mantleHandle:FindFirstChild("_KUGCVFXEmitter")
			sert.eq(voidMantlePe ~= nil and voidMantlePe.Texture, FloatHat.TEXTURES.smoke)

			-- Void Aura -> matte pitch-black inward-pulling gravity emitter; Ink Aura -> glossy sheen ribbon
			local voidAura, voidHandle = makeRiggedAcc("rbxassetid://124305173371569", char)
			FloatHat.applyToAccessory(voidAura, "aura", 98400558607987)
			local voidPe = voidHandle:FindFirstChild("_KUGCVFXEmitter")
			sert.eq(voidPe ~= nil and voidPe.ShapeInOut, g.Enum.ParticleEmitterShapeInOut.Inward)
			sert.eq(voidPe ~= nil and voidPe.LightEmission, 0)
			sert.eq(voidHandle:FindFirstChild("_KUGCLight", true), nil)

			local inkAura, inkHandle = makeRiggedAcc("rbxassetid://124305173371569", char)
			FloatHat.applyToAccessory(inkAura, "aura", 120777394732029)
			sert.eq(inkAura:GetAttribute("_KVariantTheme"), "ink")
			sert.eq(inkHandle:FindFirstChild("_KUGCLight", true) ~= nil, true)

			-- Fire client Heartbeat with 4+ Set Synergy -> welds animate & _KSetSynergyRig spawns on HumanoidRootPart
			char:SetAttribute("_KSetSynergy", "prism")
			char:SetAttribute("_KSetSynergyCount", 4)
			local rs = ch.env.game:GetService("RunService")
			rs.Heartbeat:Fire(0.05)
			sert.eq(prismWeld.C1 ~= nil, true)
			sert.eq(shatteredWeld.C1 ~= nil, true)
			sert.eq(sigilWeld.C1 ~= nil, true)
			sert.eq(mantleWeld.C1 ~= nil, true)
			local synRig = hrp:FindFirstChild("_KSetSynergyRig")
			sert.eq(synRig ~= nil, true)

			-- _KA_NoFX disables all client VFX rigs and clears Full Set Ascension rig
			local localPlr = ch.env.Players.LocalPlayer
			localPlr:SetAttribute("_KA_NoFX", true)
			rs.Heartbeat:Fire(0.05)
			sert.eq(prismPe.Enabled, false)
			sert.eq(hrp:FindFirstChild("_KSetSynergyRig"), nil)
			localPlr:SetAttribute("_KA_NoFX", false)
			rs.Heartbeat:Fire(0.05)
			sert.eq(prismPe.Enabled, true)
			sert.eq(hrp:FindFirstChild("_KSetSynergyRig") ~= nil, true)

			-- Dropping synergy below 4 destroys _KSetSynergyRig cleanly
			char:SetAttribute("_KSetSynergyCount", 2)
			rs.Heartbeat:Fire(0.05)
			sert.eq(hrp:FindFirstChild("_KSetSynergyRig"), nil)
		end
	)

	test("Theme Sets, Set Synergy VFX, _KWornUGC tracking, and multi-item PromptBulkPurchase carts", function()
		local h = Harness.newEnv()
		local _K = h:requireK()
		local g = h.env.globals
		_K.Data.settings.vip = true
		local Purchasables = _K.VIP.purchasables
		local FloatHat = h.env:require(h.Shared.VIP.UGC.FloatHat)
		local VIP = _K.VIP
		local Util = _K.Util

		sert.eq(#Purchasables.sets, 6)
		sert.eq(Purchasables.setById.gold ~= nil, true)
		sert.eq(Purchasables.setByAssetId[135140018478045], Purchasables.setById.gold)

		local plr = g.Instance.new("Player")
		plr.Name = "SynergyUser"
		plr.UserId = 4242
		plr.Parent = h.env.Players
		local char = g.Instance.new("Model")
		char.Name = "SynergyUser"
		char.Parent = h.env.workspace
		plr.Character = char

		local function attachFloatAcc(meshId: string, kind: "aura" | "mantle" | "sigil" | "star", assetId: number)
			local acc = g.Instance.new("Accessory")
			local handle = g.Instance.new("MeshPart")
			handle.Name = "Handle"
			handle.MeshId = meshId
			handle.Parent = acc
			acc.Parent = char
			FloatHat.applyToAccessory(acc, kind, assetId)
			return acc, handle
		end

		-- 1 piece -> _KWornUGC populated, theme tagged, no Set Synergy yet, zero server-side sparkles
		local auraAcc, auraHandle = attachFloatAcc("rbxassetid://124305173371569", "aura", 135140018478045)
		VIP.syncCharacterCosmetics(char)
		sert.eq(plr:GetAttribute("_KWornUGC"), "135140018478045")
		sert.eq(char:GetAttribute("_KSetSynergy"), nil)
		sert.eq(auraAcc:GetAttribute("_KVariantTheme"), "gold")
		sert.eq(auraHandle:FindFirstChild("_KUGCParticles"), nil)

		-- 2 matching Gold pieces -> Set Synergy activates
		local mantleAcc = attachFloatAcc("rbxassetid://131800365685618", "mantle", 99526697557483)
		VIP.syncCharacterCosmetics(char)
		sert.eq(char:GetAttribute("_KSetSynergy"), "gold")
		sert.eq(char:GetAttribute("_KSetSynergyCount"), 2)

		-- 4 matching Gold pieces -> full set synergy scales Star fire cleanly
		local sigilAcc = attachFloatAcc("rbxassetid://93842385502580", "sigil", 115051552402325)
		local starAcc, starHandle = attachFloatAcc("rbxassetid://83193251869274", "star", 94966004016447)
		VIP.syncCharacterCosmetics(char)
		sert.eq(char:GetAttribute("_KSetSynergyCount"), 4)
		local starFire = starHandle:FindFirstChild("_KStarFire")
		sert.eq(starFire ~= nil and starFire.Size, 3.2)

		-- Removing back to 1 piece resets synergy cleanly
		mantleAcc:Destroy()
		sigilAcc:Destroy()
		starAcc:Destroy()
		VIP.syncCharacterCosmetics(char)
		sert.eq(char:GetAttribute("_KSetSynergy"), nil)
		sert.eq(char:GetAttribute("_KSetSynergyCount"), nil)
		auraAcc:Destroy()

		-- Multi-item PromptBulkPurchase cart: validates, deduplicates, drops invalid entries
		local mps = h.env.game:GetService("MarketplaceService")
		local promptedItems: any = nil
		local mpsMethods = rawget(mps :: any, "_methods") :: any
		mpsMethods.PromptBulkPurchase = function(_self: any, _plr: any, items: any)
			promptedItems = items
		end
		Util.Remote.PromptBulkPurchase._signal:Fire(plr, {
			135140018478045,
			99526697557483,
			135140018478045, -- duplicate
			-5, -- invalid
			"bad" :: any, -- invalid
			115051552402325,
		})
		sert.eq(promptedItems ~= nil and #promptedItems, 3)
		sert.eq(promptedItems[1].Id, "135140018478045")
		sert.eq(promptedItems[2].Id, "99526697557483")
		sert.eq(promptedItems[3].Id, "115051552402325")
	end)

	test(
		"Unified tab-free Market orders Sets carousel, Animated newest-first, Emotes 3D preview, deduplicated Catalog, and direct support items",
		function()
			local ch = Harness.newEnv({ isClient = true })
			local UI = ch.env:require(ch.Client.UI)
			if UI.registerClasses then
				UI.registerClasses()
			end
			local MarketState = ch.env:require(ch.Client.MarketState)
			local Market = ch.env:require(ch.Client.Market)
			local Purchasables = ch.env:require(ch.Shared.VIP.Purchasables)
			local GroupCatalog = ch.env:require(ch.Shared.VIP.GroupCatalog)

			local mps = ch.env.game:GetService("MarketplaceService")
			local mpsMethods = rawget(mps :: any, "_methods") :: any
			mpsMethods.PlayerOwnsAssetAsync = function()
				return false
			end
			mpsMethods.UserOwnsGamePassAsync = function()
				return false
			end
			mpsMethods.GetProductInfoAsync = function()
				return { PriceInRobux = 100 }
			end

			local emoteAssetType = ch.env.globals.Enum.AvatarAssetType.EmoteAnimation.Value
			local prevSearcher = GroupCatalog.setSearcher(function(kw: string)
				local all = {
					{ id = 135140018478045, name = "Gold Aura", bundle = false, price = 150 },
					{ id = 99526697557483, name = "Gold Mantle", bundle = false, price = 120 },
					{
						id = 777001,
						name = "Kohl Groove",
						bundle = false,
						price = 75,
						assetType = emoteAssetType,
					},
					{
						id = 888003,
						name = "Chromatic Fluid",
						bundle = false,
						price = 160,
						assetType = ch.env.globals.Enum.AvatarAssetType.AvatarBackground.Value,
					},
					{ id = 888002, name = "Newest Hat", bundle = false, price = 60 },
					{ id = 888001, name = "Older Hat", bundle = false, price = 50 },
				}
				if kw == "" then
					return { items = all, finished = true }
				end
				local lower = string.lower(kw)
				local filtered = {}
				for _, entry in all do
					if string.find(string.lower(entry.name), lower, 1, true) then
						table.insert(filtered, entry)
					end
				end
				return { items = filtered, finished = true }
			end)
			sert.defer(function()
				GroupCatalog.setSearcher(prevSearcher)
				GroupCatalog.forget()
			end)
			GroupCatalog.forget()

			local bulkFired: any = nil
			local previewedEmoteId: number? = nil
			local playedEmoteName: string? = nil
			local activeEmoteSignal = UI.signal(nil)
			local emoteAccessAllowed = false

			local emoteItem = {
				emoteId = 777001,
				animationId = 999001,
				name = "Kohl Groove",
				nameLower = "kohl groove",
				canSell = true,
			}

			local cK: any = {
				UI = UI,
				DEBUG = false,
				IsStudio = false,
				LocalPlayer = ch.env.Players.LocalPlayer,
				Service = {
					Marketplace = mps,
					Players = ch.env.Players,
					AvatarEditor = { PromptSetFavorite = function() end },
				},
				Util = {
					Retry = function(fn: () -> any)
						return pcall(fn)
					end,
					String = {
						escapeRichText = function(s: string)
							return s
						end,
						trim = function(s: string)
							return s
						end,
					},
				},
				Registry = {
					commands = {
						emote = {
							env = {
								emoteId = activeEmoteSignal,
								hasEmoteAccess = function()
									return emoteAccessAllowed
								end,
								updatePreview = function(id: number)
									previewedEmoteId = id
								end,
								playEmoteItem = function(item: any)
									playedEmoteName = item.name
								end,
							},
						},
					},
				},
				Data = {
					settings = { vip = true, marketAnnouncements = true, cosmeticDiscovery = true },
					emotes = { emoteItem },
					emoteItemFromId = { [777001] = emoteItem },
					roles = {
						vip = { _key = "vip", _rank = 1, name = "VIP", color = "#0ff", gamepasses = { 101 } },
						mod = { _key = "mod", _rank = 2, name = "Moderator", color = "#0f0", gamepasses = { 202 } },
					},
					rolesList = {
						{ _key = "vip", _rank = 1, name = "VIP", color = "#0ff", gamepasses = { 101 } },
						{ _key = "mod", _rank = 2, name = "Moderator", color = "#0f0", gamepasses = { 202 } },
					},
				},
				VIP = {
					purchasables = Purchasables,
					groupCatalog = GroupCatalog,
					ORIGINAL_ASSET_ID = 110019084552349,
					SALE_ASSET_ID = 115444443724463,
					isOnSale = function()
						return false
					end,
					getActiveAssetId = function()
						return 110019084552349
					end,
				},
				Remote = {
					VIPCheck = { Fire = function() end },
					VIPUGCMethod = { Fire = function() end },
					PromptBulkPurchase = {
						Fire = function(_self: any, payload: any)
							bulkFired = payload
						end,
					},
					Title = { Fire = function() end },
					DonorTrail = { Fire = function() end },
				},
				client = {
					AllowThirdPartySales = true,
					settings = {
						vip = UI.signal(true),
						marketAnnouncements = UI.signal(true),
						cosmeticDiscovery = UI.signal(true),
					},
				},
				Notify = function() end,
				PromptPurchaseVIP = function() end,
				PromptBulkPurchase = function() end,
			}
			local function seedClientUtilRemotes(targetHarness: any)
				local instNew = targetHarness.env.globals.Instance.new
				local getUserInfoRF = instNew("RemoteFunction")
				getUserInfoRF.Name = "RemoteFunction"
				getUserInfoRF.Parent = targetHarness.Shared.Util.getUserInfo
				local remoteEvent = instNew("RemoteEvent")
				remoteEvent.Name = "RemoteEvent"
				remoteEvent:SetAttribute("ServerReady", true)
				remoteEvent.Parent = targetHarness.Shared.Util.Remote
				local remoteFunc = instNew("RemoteFunction")
				remoteFunc.Name = "RemoteFunction"
				remoteFunc.Parent = targetHarness.Shared.Util.Remote
				local unreliableEvent = instNew("UnreliableRemoteEvent")
				unreliableEvent.Name = "UnreliableRemoteEvent"
				unreliableEvent.Parent = targetHarness.Shared.Util.Remote
			end
			seedClientUtilRemotes(ch)
			local Title = ch.env:require(ch.Shared.VIP.Title)
			ch.env.globals.shared._KVIPTitle = Title
			ch.env.Players.LocalPlayer:SetAttribute("_KDonationLevel", 0)
			ch.env.Players.LocalPlayer:SetAttribute("_KWornUGC", "135140018478045,99526697557483")

			cK.client.marketState = MarketState.create(cK)
			local scroller = Market.new(cK)
			local screenGui = ch.env.globals.Instance.new("ScreenGui")
			screenGui.Parent = ch.env.Players.LocalPlayer.PlayerGui
			scroller._instance.Parent = screenGui
			scroller._instance.Visible = true
			ch.env:step(0.25)

			local m = scroller._instance
			-- Host developer GamePerks shows non-VIP configured role gamepass (Moderator pass 202)
			local gamePerks = m:FindFirstChild("GamePerks")
			sert.eq(gamePerks ~= nil and gamePerks.Visible, true)

			-- Support & donation items render directly without a collapsed toggle drawer,
			-- and all 7 title buttons preserve <stroke> text + UIGradient + tag after UI.batch flush
			local passes = m:FindFirstChild("GamePasses")
			sert.eq(passes ~= nil and passes.Visible, true)
			sert.eq(m:FindFirstChild("DonationsDrawer"), nil)
			local titleChecks: { [string]: boolean } = {}
			for _, child in passes:GetChildren() do
				if child:IsA("TextButton") then
					local content = child:FindFirstChild("UIContent")
					local titleLbl = content and content:FindFirstChild("Title") :: TextLabel?
					if titleLbl then
						local matchedName = string.match(titleLbl.Text, '<stroke thickness="1">([^<]+)</stroke>')
						if matchedName then
							local key = string.lower(matchedName)
							sert.eq(string.find(titleLbl.Text, "#000", 1, true), nil)
							sert.eq(titleLbl:FindFirstChildOfClass("UIGradient") ~= nil, true)
							sert.eq(content:HasTag("_K" .. key), true)
							local spacer = content:FindFirstChild("Spacer")
							sert.eq(spacer ~= nil and spacer.LayoutOrder, 3)
							titleChecks[key] = true
						end
					end
				end
			end
			for _, expectedTitle in { "patron", "elite", "epic", "hero", "legend", "mythic", "eternal" } do
				sert.eq(titleChecks[expectedTitle], true)
			end

			-- Tabs & In Server / EmotesPanel are removed
			local groupItems = m:FindFirstChild("GroupItems")
			sert.eq(groupItems ~= nil, true)
			sert.eq(groupItems:FindFirstChild("CategoryBar"), nil)
			sert.eq(groupItems:FindFirstChild("KindBar"), nil)
			sert.eq(groupItems:FindFirstChild("ServerPanel"), nil)
			sert.eq(groupItems:FindFirstChild("EmotesPanel"), nil)
			sert.eq(scroller.selectTab, nil)

			-- Vertical section ordering: Search -> SetsSection -> AnimatedSection -> EmotesSection -> CatalogSection -> GridStatus
			local search = groupItems:FindFirstChild("Search")
			local setsSection = groupItems:FindFirstChild("SetsSection")
			local animatedSection = groupItems:FindFirstChild("AnimatedSection")
			local emotesSection = groupItems:FindFirstChild("EmotesSection")
			local catalogSection = groupItems:FindFirstChild("CatalogSection")
			local gridStatusLabel = groupItems:FindFirstChild("GridStatus")
			sert.eq(search ~= nil and search.Visible, true)
			sert.eq(setsSection ~= nil and setsSection.Visible, true)
			sert.eq(animatedSection ~= nil and animatedSection.Visible, true)
			sert.eq(emotesSection ~= nil and emotesSection.Visible, true)
			sert.eq(catalogSection ~= nil and catalogSection.Visible, true)
			sert.eq(gridStatusLabel ~= nil, true)
			sert.eq(search.LayoutOrder < setsSection.LayoutOrder, true)
			sert.eq(setsSection.LayoutOrder < animatedSection.LayoutOrder, true)
			sert.eq(animatedSection.LayoutOrder < emotesSection.LayoutOrder, true)
			sert.eq(emotesSection.LayoutOrder < catalogSection.LayoutOrder, true)
			sert.eq(catalogSection.LayoutOrder < gridStatusLabel.LayoutOrder, true)

			-- Sets carousel is immediately visible and Buy Set triggers multi-item bulk purchase cart
			local setsCarousel = setsSection:FindFirstChild("SetsCarousel")
			sert.eq(setsCarousel ~= nil, true)
			local goldSetCard = setsCarousel and setsCarousel:FindFirstChild("Set_gold")
			sert.eq(goldSetCard ~= nil and goldSetCard.Visible, true)
			local buySetBtn
			for _, desc in goldSetCard:GetDescendants() do
				if desc:IsA("TextButton") then
					buySetBtn = desc
				end
			end
			sert.eq(buySetBtn ~= nil, true)
			buySetBtn.Activated:Fire()
			sert.eq(type(bulkFired), "table")
			sert.eq(#bulkFired, 5)

			-- AnimatedSection renders newest-first with strict weak ordering:
			-- page-1 catalog items (Gold Aura & Gold Mantle) sort strictly before unseen Shattered Aura, Crown, and legacy neon Wings
			local animatedGrid = animatedSection:FindFirstChild("AnimatedGrid")
			local auraCard = animatedGrid and animatedGrid:FindFirstChild("135140018478045")
			local mantleCard = animatedGrid and animatedGrid:FindFirstChild("99526697557483")
			local shatteredCard = animatedGrid and animatedGrid:FindFirstChild("81728951828101")
			local crownCard = animatedGrid and animatedGrid:FindFirstChild("18966788838")
			local legacyWingCard = animatedGrid and animatedGrid:FindFirstChild("133292294488871")
			sert.eq(
				auraCard ~= nil
					and mantleCard ~= nil
					and shatteredCard ~= nil
					and crownCard ~= nil
					and legacyWingCard ~= nil,
				true
			)
			sert.eq(auraCard:FindFirstChild("VFXBadge", true) ~= nil, true)
			sert.eq(auraCard.LayoutOrder < mantleCard.LayoutOrder, true)
			sert.eq(mantleCard.LayoutOrder < shatteredCard.LayoutOrder, true)
			sert.eq(shatteredCard.LayoutOrder < crownCard.LayoutOrder, true)
			sert.eq(crownCard.LayoutOrder < legacyWingCard.LayoutOrder, true)

			-- Competing TRY cards in the same slot reset the prior card's HIDE button
			local goldTryBtn: any = auraCard and auraCard:FindFirstChild("TryButton", true)
			local shatteredTryBtn: any = shatteredCard and shatteredCard:FindFirstChild("TryButton", true)
			sert.eq(goldTryBtn ~= nil and shatteredTryBtn ~= nil, true)
			goldTryBtn.Activated:Fire()
			UI.flush()
			sert.eq(goldTryBtn.Text, "<b>HIDE</b>")
			shatteredTryBtn.Activated:Fire()
			UI.flush()
			sert.eq(shatteredTryBtn.Text, "<b>HIDE</b>")
			sert.eq(goldTryBtn.Text, "<b>TRY</b>")
			sert.eq(goldTryBtn.Visible, false)
			shatteredTryBtn.Activated:Fire()
			UI.flush()
			sert.eq(shatteredTryBtn.Text, "<b>TRY</b>")

			-- Theme Set Wear/Hide synchronizes with individual Animated cards and competing sets
			ch.env.Players.LocalPlayer:SetAttribute("_KDonationLevel", 3)
			ch.env:step(0.1)
			local voidSetCard = setsCarousel and setsCarousel:FindFirstChild("Set_void")
			local voidWearBtn: any = nil
			for _, desc in voidSetCard:GetDescendants() do
				if desc:IsA("TextButton") then
					voidWearBtn = desc
				end
			end
			local voidAuraCard = animatedGrid and animatedGrid:FindFirstChild("98400558607987")
			local function findPrimaryCardBtn(card: Instance?): any
				if not card then
					return nil
				end
				for _, child in card:GetChildren() do
					if child:IsA("TextButton") and child.Name == "Button" then
						return child
					end
				end
				return nil
			end
			local goldAuraWearBtn: any = findPrimaryCardBtn(auraCard)
			local voidAuraWearBtn: any = findPrimaryCardBtn(voidAuraCard)
			sert.eq(goldAuraWearBtn ~= nil and voidAuraWearBtn ~= nil and voidWearBtn ~= nil, true)
			buySetBtn.Activated:Fire()
			UI.flush()
			sert.eq((buySetBtn:FindFirstChild("Label", true) :: any).Text, "<b>Hide Set</b>")
			sert.eq((goldAuraWearBtn:FindFirstChild("Label", true) :: any).Text, "<b>HIDE</b>")
			voidWearBtn.Activated:Fire()
			UI.flush()
			sert.eq((voidWearBtn:FindFirstChild("Label", true) :: any).Text, "<b>Hide Set</b>")
			sert.eq((voidAuraWearBtn:FindFirstChild("Label", true) :: any).Text, "<b>HIDE</b>")
			sert.eq((buySetBtn:FindFirstChild("Label", true) :: any).Text, "<b>Wear Set</b>")
			sert.eq((goldAuraWearBtn:FindFirstChild("Label", true) :: any).Text, "<b>WEAR</b>")
			voidWearBtn.Activated:Fire()
			UI.flush()
			sert.eq((voidWearBtn:FindFirstChild("Label", true) :: any).Text, "<b>Wear Set</b>")
			sert.eq((voidAuraWearBtn:FindFirstChild("Label", true) :: any).Text, "<b>WEAR</b>")

			-- VIP Global button preserves HIDE state when _KDonationLevel increases
			local vipBar = m:FindFirstChild("VIP")
			local vipGlobalBtn: any = vipBar and vipBar:FindFirstChild("Button")
			local vipGlobalPrice: any = vipGlobalBtn and vipGlobalBtn:FindFirstChild("Price", true)
			sert.eq(vipGlobalPrice ~= nil, true)
			sert.eq(vipGlobalPrice.Text, "<b>SHOW</b>")
			vipGlobalBtn.Activated:Fire()
			sert.eq(vipGlobalPrice.Text, "<b>HIDE</b>")
			sert.eq(vipGlobalPrice.TextTransparency, 0)
			ch.env.Players.LocalPlayer:SetAttribute("_KDonationLevel", 4)
			ch.env:step(0.05)
			sert.eq(vipGlobalPrice.Text, "<b>HIDE</b>")
			vipGlobalBtn.Activated:Fire()
			sert.eq(vipGlobalPrice.Text, "<b>SHOW</b>")
			sert.eq(vipGlobalPrice.TextTransparency, 0.5)

			-- EmotesSection renders first-class emote cards wired to the emotes command's 3D preview & playback
			local emotesGrid = emotesSection:FindFirstChild("EmotesGrid")
			local emoteCard = emotesGrid and emotesGrid:FindFirstChild("777001")
			sert.eq(emoteCard ~= nil, true)
			local previewBtn = emoteCard and emoteCard:FindFirstChild("PreviewButton", true)
			sert.eq(previewBtn ~= nil, true)
			previewBtn.Activated:Fire()
			sert.eq(previewedEmoteId, 777001)

			-- When emote access is granted, primary button calls playEmoteItem
			emoteAccessAllowed = true
			if cK.client.onEmotesUpdated then
				cK.client.onEmotesUpdated()
			end
			ch.env:step(0.1)
			emoteCard = emotesGrid and emotesGrid:FindFirstChild("777001")
			local actionBtn
			for _, child in emoteCard:GetChildren() do
				if child:IsA("TextButton") or child:FindFirstChild("Label", true) then
					local btn = if child:IsA("GuiButton") then child else child:FindFirstChildWhichIsA("GuiButton")
					if
						btn
						and btn.Name ~= "PreviewThumb"
						and btn.Name ~= "PreviewButton"
						and btn.Name ~= "FavoriteButton"
					then
						actionBtn = btn
					end
				end
			end
			sert.eq(actionBtn ~= nil, true)
			actionBtn.Activated:Fire()
			sert.eq(playedEmoteName, "Kohl Groove")

			-- CatalogSection preserves upload-date order and deduplicates scripted UGC + emotes
			local catalogGrid = catalogSection:FindFirstChild("Grid")
			sert.eq(catalogGrid ~= nil, true)
			sert.eq(catalogGrid:FindFirstChild("135140018478045"), nil)
			sert.eq(catalogGrid:FindFirstChild("99526697557483"), nil)
			sert.eq(catalogGrid:FindFirstChild("777001"), nil)
			local bgCard = catalogGrid:FindFirstChild("888003")
			local newestHat = catalogGrid:FindFirstChild("888002")
			local olderHat = catalogGrid:FindFirstChild("888001")
			sert.eq(bgCard ~= nil and newestHat ~= nil and olderHat ~= nil, true)
			sert.eq(bgCard.LayoutOrder < newestHat.LayoutOrder, true)
			sert.eq(newestHat.LayoutOrder < olderHat.LayoutOrder, true)
			-- Non-wearable AvatarBackground omits TRY while wearable accessories include it
			sert.eq(bgCard:FindFirstChild("TryButton", true), nil)
			sert.eq(newestHat:FindFirstChild("TryButton", true) ~= nil, true)

			-- Unified Search filters Sets, Animated, Emotes, and Catalog together
			local textBox = search:FindFirstChildWhichIsA("TextBox", true)
			sert.eq(textBox ~= nil, true)
			textBox.Text = "Groove"
			ch.env:step(0.5)
			sert.eq(setsSection.Visible, false)
			sert.eq(animatedSection.Visible, false)
			sert.eq(emotesSection.Visible, true)
			sert.eq(catalogSection.Visible, false)
		end
	)

	test("Title Heartbeat skips hidden GuiObject ancestors and resumes when visible", function()
		local ch = Harness.newEnv({ isClient = true })
		local instNew = ch.env.globals.Instance.new
		local getUserInfoRF = instNew("RemoteFunction")
		getUserInfoRF.Name = "RemoteFunction"
		getUserInfoRF.Parent = ch.Shared.Util.getUserInfo
		local remoteEvent = instNew("RemoteEvent")
		remoteEvent.Name = "RemoteEvent"
		remoteEvent:SetAttribute("ServerReady", true)
		remoteEvent.Parent = ch.Shared.Util.Remote
		local remoteFunc = instNew("RemoteFunction")
		remoteFunc.Name = "RemoteFunction"
		remoteFunc.Parent = ch.Shared.Util.Remote
		local unreliableEvent = instNew("UnreliableRemoteEvent")
		unreliableEvent.Name = "UnreliableRemoteEvent"
		unreliableEvent.Parent = ch.Shared.Util.Remote
		local Title = ch.env:require(ch.Shared.VIP.Title)
		sert.eq(type(Title.definition.eternal.getValue), "function")

		local screenGui = ch.env.globals.Instance.new("ScreenGui")
		screenGui.Enabled = true
		screenGui.Parent = ch.env.Players.LocalPlayer.PlayerGui

		local page = ch.env.globals.Instance.new("Frame")
		page.Visible = true
		page.Parent = screenGui

		local holder = ch.env.globals.Instance.new("Frame")
		holder.Visible = true
		holder.AbsoluteSize = ch.env.globals.Vector2.new(120, 32)
		holder.Parent = page

		local titleLabel = ch.env.globals.Instance.new("TextLabel")
		titleLabel.Name = "Title"
		titleLabel.Parent = holder

		local grad = ch.env.globals.Instance.new("UIGradient")
		local sentinel = ch.env.globals.ColorSequence.new(ch.env.globals.Color3.new(0, 0, 0))
		grad.Color = sentinel
		grad.Parent = titleLabel

		holder:AddTag("_Keternal")
		ch.env:step(0.05)
		sert.eq(grad.Color ~= sentinel, true)

		-- Hiding an ancestor page pauses updates even while holder stays parented with AbsoluteSize.Y > 2
		page.Visible = false
		grad.Color = sentinel
		ch.env:step(0.05)
		sert.eq(grad.Color, sentinel)

		-- Making the ancestor page visible again resumes updates
		page.Visible = true
		ch.env:step(0.05)
		sert.eq(grad.Color ~= sentinel, true)

		-- Non-GuiBase2d instance and holder missing Title/UIGradient do not error on Heartbeat
		local nonGui = ch.env.globals.Instance.new("Folder")
		nonGui.Parent = ch.env.workspace
		nonGui:AddTag("_Keternal")
		local emptyHolder = ch.env.globals.Instance.new("Frame")
		emptyHolder.Visible = true
		emptyHolder.AbsoluteSize = ch.env.globals.Vector2.new(120, 32)
		emptyHolder.Parent = page
		emptyHolder:AddTag("_Keternal")
		ch.env:step(0.05)
		nonGui:Destroy()
		emptyHolder:Destroy()

		-- _KA_NoFX, legacy KAH_NoFx, and GuiService.ReducedMotionEnabled pause Title Heartbeat
		local lp = ch.env.Players.LocalPlayer
		lp:SetAttribute("_KA_NoFX", true)
		grad.Color = sentinel
		ch.env:step(0.05)
		sert.eq(grad.Color, sentinel)
		lp:SetAttribute("_KA_NoFX", nil)
		ch.env:step(0.05)
		sert.eq(grad.Color ~= sentinel, true)

		lp:SetAttribute("KAH_NoFx", true)
		grad.Color = sentinel
		ch.env:step(0.05)
		sert.eq(grad.Color, sentinel)
		lp:SetAttribute("KAH_NoFx", nil)
		ch.env:step(0.05)
		sert.eq(grad.Color ~= sentinel, true)

		local guiSvc = ch.env.game:GetService("GuiService")
		guiSvc.ReducedMotionEnabled = true
		grad.Color = sentinel
		ch.env:step(0.05)
		sert.eq(grad.Color, sentinel)
		guiSvc.ReducedMotionEnabled = false
		ch.env:step(0.05)
		sert.eq(grad.Color ~= sentinel, true)

		screenGui:Destroy()
	end)

	test(
		"CatalogEquip shared slot cleanupKey, in-flight ownsAsset guard, load-before-tried, and restoreStashedWorn synergy",
		function()
			local sh = Harness.newEnv({ isStudio = false })
			local _K = sh:requireK()
			local g = sh.env.globals
			local VIP = _K.VIP

			local plr = sh.env:addPlayer(901, "CatalogTester")
			plr:SetAttribute("_KDonationLevel", 0)
			local char = g.Instance.new("Model")
			char.Name = "CatalogTester"
			local hum = g.Instance.new("Humanoid")
			hum.Parent = char
			local baseDesc = g.Instance.new("HumanoidDescription")
			baseDesc.Head = 10
			baseDesc.Parent = hum
			local origShirt = g.Instance.new("Shirt")
			origShirt.ShirtTemplate = "rbxassetid://111"
			origShirt.Parent = char
			char.Parent = sh.env.workspace
			plr.Character = char

			local mktMethods = rawget(_K.Service.Marketplace, "_methods") :: any
			local insertMethods = rawget(_K.Service.Insert, "_methods") :: any
			local assetMethods = rawget(_K.Service.Asset, "_methods") :: any
			local playersMethods = rawget(_K.Service.Players, "_methods") :: any

			mktMethods.GetProductInfoAsync = function(_self: any, _id: number, _infoType: any)
				return {
					IsForSale = true,
					Creator = { CreatorTargetId = VIP.groupCatalog.GROUP, CreatorType = "Group" },
				}
			end

			local ownedAssets: { [number]: boolean } = {}
			local ownedBundles: { [number]: boolean } = {}
			local assetGate: (() -> ())? = nil
			local ownsAssetCalls = 0
			mktMethods.PlayerOwnsAssetAsync = function(_self: any, _p: any, id: number)
				ownsAssetCalls += 1
				if id == 7003 and assetGate == nil then
					local thread = coroutine.running()
					assetGate = function()
						g.task.spawn(thread)
					end
					coroutine.yield()
				end
				return ownedAssets[id] == true
			end
			mktMethods.PlayerOwnsBundleAsync = function(_self: any, _p: any, id: number)
				return ownedBundles[id] == true
			end

			local failLoad7004 = true
			insertMethods.LoadAsset = function(_self: any, id: number)
				if id == 7004 and failLoad7004 then
					error("transient load failure")
				end
				local m = g.Instance.new("Model")
				local s = g.Instance.new("Shirt")
				s.ShirtTemplate = `rbxassetid://{id}`
				s.Parent = m
				return m
			end

			assetMethods.GetBundleDetailsAsync = function(_self: any, bundleId: number)
				return {
					BundleType = if bundleId == 8003 then "DynamicHead" else "BodyParts",
					Items = { { Type = "UserOutfit", Id = bundleId + 100 } },
				}
			end
			playersMethods.GetHumanoidDescriptionFromOutfitIdAsync = function(_self: any, outfitId: number)
				local d = g.Instance.new("HumanoidDescription")
				d.Head = outfitId
				return d
			end

			-- 1. Load failure does NOT burn userTried or clear existing shirt; retry succeeds
			VIP.Effect(plr, 7004, nil, true, nil, false)
			sert.eq(origShirt.ShirtTemplate, "rbxassetid://111")
			failLoad7004 = false
			VIP.Effect(plr, 7004, nil, true, nil, false)
			sert.eq(origShirt.ShirtTemplate, "rbxassetid://7004")

			-- 2. Replacing Shirt A (trial) with Shirt B (owned) shares cleanupKey "Shirt", cancels trial A timer, and updates userEffects["catalog:Shirt"]
			ownedAssets[7002] = true
			VIP.Effect(plr, 7002, nil, true, nil, false)
			sert.eq(origShirt.ShirtTemplate, "rbxassetid://7002")
			sert.eq(VIP.effects[plr.UserId]["catalog:Shirt"] ~= nil, true)
			-- Fast-forward past 15s: Shirt A's cancelled trial timer must NOT revert Shirt B
			sh.env:step(16)
			sert.eq(origShirt.ShirtTemplate, "rbxassetid://7002")
			-- Unequipping Shirt B restores original shirt
			VIP.Effect(plr, 7002, nil, false, nil, false)
			sert.eq(origShirt.ShirtTemplate, "rbxassetid://111")
			sert.eq(VIP.effects[plr.UserId]["catalog:Shirt"], nil)

			-- 3. Bundle trials/equips share "bundle" slot, while DynamicHead uses "dynamicHead" slot
			ownedBundles[8001] = true
			VIP.Effect(plr, 8001, nil, true, nil, true)
			sert.eq(VIP.effects[plr.UserId]["catalog:bundle"] ~= nil, true)
			-- Trying unowned Body Bundle 8002 replaces "bundle" slot and clears owned bundle userEffect
			VIP.Effect(plr, 8002, nil, true, nil, true)
			sert.eq(VIP.effects[plr.UserId]["catalog:bundle"], nil)
			-- DynamicHead 8003 uses separate "dynamicHead" slot
			ownedBundles[8003] = true
			VIP.Effect(plr, 8003, nil, true, nil, true)
			sert.eq(VIP.effects[plr.UserId]["catalog:dynamicHead"] ~= nil, true)

			-- 4. Concurrent ownsAsset in-flight check awaits instead of treating 2nd call as unowned trial
			sh.env:step(6) -- clear 5s groupThrottled window from earlier bundle lookups
			ownedAssets[7003] = true
			local callsBefore = ownsAssetCalls
			g.task.spawn(function()
				VIP.Effect(plr, 7003, nil, true, nil, false)
			end)
			g.task.spawn(function()
				VIP.Effect(plr, 7003, nil, true, nil, false)
			end)
			sert.eq(ownsAssetCalls - callsBefore, 1)
			if assetGate then
				(assetGate :: () -> ())()
			end
			sh.env:step(0.05)
			-- Owned shirt persists in userEffects and is NOT reverted after 15s
			sert.eq(VIP.effects[plr.UserId]["catalog:Shirt"] ~= nil, true)
			sh.env:step(16)
			sert.eq(origShirt.ShirtTemplate, "rbxassetid://7003")

			-- 5. restoreStashedWorn preserves _KWornUGC + Theme Set synergy when restoring stashed scripted UGC
			local goldWingsId = 136889868415494
			local goldStarId = 94966004016447
			local chromeWingsId = 93174615124972
			local goldWings = VIP.AlphaWings.Method(char, goldWingsId)
			sert.ok(goldWings)
			local starAcc = g.Instance.new("Accessory")
			starAcc.Name = "GoldStar"
			local starHandle = g.Instance.new("MeshPart")
			starHandle.Name = "Handle"
			starHandle.MeshId = "rbxassetid://83193251869274"
			starHandle.Parent = starAcc
			starAcc.Parent = char
			VIP.FloatHat.applyToAccessory(starAcc, "star", goldStarId)
			VIP.syncCharacterCosmetics(char)
			sert.eq(char:GetAttribute("_KSetSynergy"), "gold")
			sert.eq(char:GetAttribute("_KSetSynergyCount"), 2)

			-- Market-equip Chrome Wings (stashes worn Gold Wings), then Hide it to restore Gold Wings
			ownedAssets[chromeWingsId] = true
			VIP.Effect(plr, chromeWingsId, nil, true, nil, false)
			sert.eq(char:GetAttribute("_KSetSynergy"), nil)
			VIP.Effect(plr, chromeWingsId, nil, false, nil, false)
			sh.env:step(0.05)
			local restored = char:FindFirstChild("_KAlphaWings")
			sert.ok(restored)
			sert.eq(restored:GetAttribute("_KAssetId"), goldWingsId)
			sert.eq(char:GetAttribute("_KSetSynergy"), "gold")
			sert.eq(char:GetAttribute("_KSetSynergyCount"), 2)
			local wornStr = plr:GetAttribute("_KWornUGC")
			sert.eq(type(wornStr) == "string" and string.find(wornStr, tostring(goldWingsId), 1, true) ~= nil, true)
		end
	)

	test("AlphaWings and Crown rainbow removal restores local color and respects _KA_NoFX", function()
		local ch = Harness.newEnv({ isClient = true })
		local g = ch.env.globals
		local instNew = g.Instance.new
		local getUserInfoRF = instNew("RemoteFunction")
		getUserInfoRF.Name = "RemoteFunction"
		getUserInfoRF.Parent = ch.Shared.Util.getUserInfo
		local remoteEvent = instNew("RemoteEvent")
		remoteEvent.Name = "RemoteEvent"
		remoteEvent:SetAttribute("ServerReady", true)
		remoteEvent.Parent = ch.Shared.Util.Remote
		local remoteFunc = instNew("RemoteFunction")
		remoteFunc.Name = "RemoteFunction"
		remoteFunc.Parent = ch.Shared.Util.Remote
		local unreliableEvent = instNew("UnreliableRemoteEvent")
		unreliableEvent.Name = "UnreliableRemoteEvent"
		unreliableEvent.Parent = ch.Shared.Util.Remote
		local AlphaWings = ch.env:require(ch.Shared.VIP.UGC.AlphaWings)
		local Crown = ch.env:require(ch.Shared.VIP.UGC.Crown)

		local char = g.Instance.new("Model")
		char.Parent = ch.env.workspace
		local wings = AlphaWings.Method(char, 133292294488871)
		local crown = Crown.Method(char, "gold")
		sert.ok(wings)
		sert.ok(crown)

		local origWingColor = wings:GetAttribute("_KWingsColor")
		local origCrownColor = crown:GetAttribute("_KCrownColor")
		local origCrownFire = crown:GetAttribute("_KCrownFireColor")

		wings:AddTag("_KAlphaWingsRainbow")
		crown:AddTag("_KSuperCrownRainbow")
		ch.env:step(0.2)

		-- Removing rainbow tags restores local color immediately
		wings:RemoveTag("_KAlphaWingsRainbow")
		crown:RemoveTag("_KSuperCrownRainbow")
		sert.eq(wings:FindFirstChild("Wings").Color, origWingColor)
		sert.eq(crown:FindFirstChild("Handle").Color, origCrownColor)
		sert.eq(crown:FindFirstChild("Handle"):FindFirstChild("Fire").SecondaryColor, origCrownFire)

		-- Re-adding rainbow tags then setting _KA_NoFX restores static colors and pauses rainbow loop
		wings:AddTag("_KAlphaWingsRainbow")
		crown:AddTag("_KSuperCrownRainbow")
		ch.env:step(0.2)
		ch.env.Players.LocalPlayer:SetAttribute("_KA_NoFX", true)
		sert.eq(wings:FindFirstChild("Wings").Color, origWingColor)
		sert.eq(crown:FindFirstChild("Handle").Color, origCrownColor)
		ch.env:step(0.2)
		sert.eq(wings:FindFirstChild("Wings").Color, origWingColor)
		sert.eq(crown:FindFirstChild("Handle").Color, origCrownColor)
		ch.env.Players.LocalPlayer:SetAttribute("_KA_NoFX", nil)
		char:Destroy()
	end)
end)

return {}
