local sert = require("../sert")
local Harness = require("./Harness")
local ClientHarness = require("./ClientHarness")

local describe = sert.describe
local test = sert.test
local serverTest = sert.test.server
local clientTest = sert.test.client

describe("Startup · Performance & Lazy Boot Hygiene", function()
	test(
		"server startup performs 0 InsertService:LoadAsset calls, skips creatorId wait in public servers, and detaches AlphaWings lazily",
		function()
			local h = Harness.newEnv({ isStudio = false })
			local g = h.env.globals

			-- Simulate a Group-owned public server where GetGroupInfoAsync yields indefinitely
			h.env.game._props.CreatorType = g.Enum.CreatorType.Group
			h.env.game._props.CreatorId = 3403354
			local groupSvc = h.env.game:GetService("GroupService")
			local releaseGroupInfo: thread? = nil
			sert.spy(groupSvc, "GetGroupInfoAsync", function()
				releaseGroupInfo = coroutine.running()
				coroutine.yield()
				return { Owner = { Id = 1 } }
			end)

			local loadAssetCalls = 0
			local insertSvc = h.env.game:GetService("InsertService")
			local origLoadAsset = insertSvc.LoadAsset
			sert.spy(insertSvc, "LoadAsset", function(self, id)
				loadAssetCalls += 1
				return origLoadAsset(self, id)
			end)

			local _K = h:requireK()
			h.env.task.spawn(function()
				_K.initialize({
					userRoles = { creator = { 1 } },
					prefix = { ";" },
					roles = Harness.defaultRoles(),
				})
			end)
			h.env:step(0.1)
			h.env:step(0.1)

			-- 0 InsertService:LoadAsset calls during server require + initialize
			sert.eq(loadAssetCalls, 0)
			sert.eq(_K.ready, true)

			-- Data.initialize must NOT have stalled behind GroupService:GetGroupInfoAsync in a non-private server
			sert.eq(_K.Data.initialized, true)
			sert.eq(releaseGroupInfo ~= nil, true)

			-- AlphaWings server-only assets detached directly without requiring AlphaWings
			local alphaWingsModule = _K.script.Shared.VIP.UGC:FindFirstChild("AlphaWings")
			sert.eq(alphaWingsModule ~= nil, true)
			sert.eq(alphaWingsModule:FindFirstChild("Bones"), nil)
			sert.eq(alphaWingsModule:FindFirstChild("WingAnimation"), nil)
			sert.eq(_K.Server:FindFirstChild("Bones") ~= nil, true)
			sert.eq(_K.Server:FindFirstChild("WingAnimation") ~= nil, true)

			-- Static FloatHat meshes and Star fingerprints are pre-populated immediately
			local FloatHat = _K.VIP.FloatHat
			sert.eq(FloatHat.meshKinds["rbxassetid://83193251869274"], "star")
			sert.eq(FloatHat.meshKinds["rbxassetid://93842385502580"], "sigil")
			sert.eq(FloatHat.meshKinds["rbxassetid://131800365685618"], "mantle")
			sert.eq(FloatHat.meshKinds["rbxassetid://124305173371569"], "aura")
			sert.eq(FloatHat.meshKinds["rbxassetid://117628292606460"], "aura")
			sert.eq(#FloatHat.starFingerprints, 6)

			-- Real Kohl Star accessory matches statically with 0 LoadAsset calls
			local char = g.Instance.new("Model")
			char.Name = "StaticStarChar"
			char.Parent = h.env.workspace
			local acc = g.Instance.new("Accessory")
			local handle = g.Instance.new("MeshPart")
			handle.Name = "Handle"
			handle.MeshId = "rbxassetid://83193251869274"
			handle.Parent = acc
			acc.Parent = char
			_K.Data.settings.vip = true
			_K.VIP.EffectHandler(char)
			sert.eq(acc:HasTag(FloatHat.TAG), true)
			sert.eq(acc:GetAttribute("_KAnimatedKind"), "star")
			sert.eq(loadAssetCalls, 0)

			if releaseGroupInfo then
				h.env.task.spawn(releaseGroupInfo)
			end
		end
	)

	test(
		"Remote.Init responds to admins immediately without blocking on Logs_1..4 or Servers DataStore reads and streams them asynchronously",
		function()
			local world = sert.sim.new({ backing = true })
			local server = world:server()
			local client = server:client(1, "AdminPlayer")

			local srvMounted = Harness.newPeerEnv(server, { isStudio = true })
			local cliMounted = ClientHarness.setupClientEnv(client)

			local sK = srvMounted:requireK()
			server:spawn(function()
				sK.initialize({
					userRoles = { creator = { 1 } },
					prefix = { ";" },
					roles = Harness.defaultRoles(),
				})
			end)
			for _ = 1, 5 do
				world:step(0.1)
			end

			-- Force logsLoaded & serversLoaded false and gate DataStore.getAsync so Logs/Servers yield
			sK.Data.canSave = true
			sK.Data.logsLoaded = false
			sK.Data.serversLoaded = false

			local pendingReads: { thread } = {}
			local origGetAsync = sK.Data.Store.getAsync
			sK.Data.Store.getAsync = function(key: string)
				if string.sub(key, 1, 5) == "Logs_" or key == "Servers" then
					table.insert(pendingReads, coroutine.running())
					coroutine.yield()
					if key == "Servers" then
						return true, { lobby = { "access123", 123456 } }
					end
					return true, nil, nil
				end
				return origGetAsync(key)
			end

			local logsReceived = false
			local reservedReceived = false

			local cK = cliMounted:requireK()
			local origLogsConnect = cK.Remote.Logs.Connect
			cK.Remote.Logs:Connect(function()
				logsReceived = true
			end)
			cK.Remote.ReservedServers:Connect(function()
				reservedReceived = true
			end)
			local _ = origLogsConnect

			client:spawn(function()
				local okCli, errCli = pcall(cliMounted.env.require, cliMounted.env, cliMounted.Client)
				if not okCli and not string.find(tostring(errCli), "did not return exactly one value", 1, true) then
					error(errCli, 0)
				end
			end)
			for _ = 1, 4 do
				world:step(0.05)
			end

			-- Client is ALREADY ready while Logs_1..4 and Servers are still blocked in DataStore!
			sert.eq(cK.ready, true)
			sert.eq(#pendingReads >= 5, true) -- 4 log shards in parallel + 1 Servers read

			-- Release blocked DataStore reads -> client receives async Logs and ReservedServers
			local toRelease = table.clone(pendingReads)
			table.clear(pendingReads)
			for _, thread in toRelease do
				server:spawn(function()
					srvMounted.env.task.spawn(thread)
				end)
			end
			for _ = 1, 6 do
				world:step(0.05)
			end

			sert.eq(sK.Data.logsLoaded, true)
			sert.eq(sK.Data.serversLoaded, true)
			sert.eq(logsReceived, true)
			sert.eq(reservedReceived, true)
		end
	)

	test(
		"client startup defers Dashboard, CommandBar, Explorer, unused UI.Class, and Marketplace lookups while preserving deferred Market prefetch and non-blocking game.Loaded",
		function()
			local world = sert.sim.new({ backing = true })
			local server = world:server()
			local client = server:client(1, "Player1")

			local srvMounted = Harness.newPeerEnv(server, { isStudio = true })
			local cliMounted = ClientHarness.setupClientEnv(client)

			-- Simulate game not yet loaded so we prove client ready + topbar do NOT block on game.Loaded
			local isLoaded = false
			local loadedSignal = cliMounted.env.game.Loaded
			local gameMethods = rawget(cliMounted.env.game, "_methods") or {}
			gameMethods.IsLoaded = function()
				return isLoaded
			end
			rawset(cliMounted.env.game, "_methods", gameMethods)

			local taggedAddonRan = false
			local taggedAddon = cliMounted.env.Instance.new("ModuleScript")
			taggedAddon.Name = "LateTaggedAddon"
			taggedAddon.Parent = cliMounted.env.game:GetService("ReplicatedStorage")
			rawset(taggedAddon, "_factory", function()
				return function()
					taggedAddonRan = true
				end
			end)
			cliMounted.env.game:GetService("CollectionService"):AddTag(taggedAddon, "Kohl's Admin Addon")

			local sK = srvMounted:requireK()
			server:spawn(function()
				sK.initialize({
					userRoles = { creator = { 1 } },
					prefix = { ";" },
					vip = true,
					roles = Harness.defaultRoles(),
				})
			end)
			for _ = 1, 5 do
				world:step(0.1)
			end

			local marketInfoCalls = 0
			local ownsAssetCalls = 0
			local catalogSearches = 0
			local mkt = cliMounted.env.game:GetService("MarketplaceService")
			local origGetInfo = mkt.GetProductInfoAsync
			sert.spy(mkt, "GetProductInfoAsync", function(self, ...)
				marketInfoCalls += 1
				return origGetInfo(self, ...)
			end)
			sert.spy(mkt, "PlayerOwnsAssetAsync", function(_self, _plr, assetId)
				ownsAssetCalls += 1
				return assetId == 999001
			end)

			local cK = cliMounted:requireK()
			cK.VIP.groupCatalog.setSearcher(function(_keyword)
				catalogSearches += 1
				return {
					items = {
						{ id = 999001, name = "Prefetched Hat", bundle = false, price = 100 },
					},
					finished = true,
				}
			end)

			client:spawn(function()
				local okCli, errCli = pcall(cliMounted.env.require, cliMounted.env, cliMounted.Client)
				if not okCli and not string.find(tostring(errCli), "did not return exactly one value", 1, true) then
					error(errCli, 0)
				end
			end)
			for _ = 1, 4 do
				world:step(0.05)
			end

			-- 1. Client reached _K.ready immediately even while game:IsLoaded() == false
			sert.eq(cK.ready, true)
			sert.eq(taggedAddonRan, false)

			-- 2. Aggressive lazy UI state: Dashboard, CommandBar, Explorer, and heavy UI.Class modules remain unbuilt
			sert.eq(cK.client.dashboardReady, false)
			sert.eq(cK.client.commandBarReady, false)
			sert.eq(rawget(cK.UI.Class, "Window"), nil)
			sert.eq(rawget(cK.UI.Class, "Tabs"), nil)
			sert.eq(rawget(cK.UI.Class, "ScrollerFast"), nil)
			sert.eq(rawget(cK.UI.Class, "ColorPicker"), nil)
			sert.eq(rawget(cK.UI.Class, "Slider"), nil)
			sert.eq(rawget(cK.UI.Class, "Select"), nil)
			sert.eq(rawget(cK.UI.Class, "Menu"), nil)
			sert.eq(rawget(cK.UI.Class, "Input"), nil)
			sert.eq(rawget(cK.UI.Class, "Checkbox"), nil)
			sert.eq(rawget(cK.UI.Class, "Switch"), nil)
			sert.eq(rawget(cK.UI.Class, "List"), nil)

			-- 3. Zero synchronous Marketplace/Catalog network calls during startup
			sert.eq(marketInfoCalls, 0)
			sert.eq(catalogSearches, 0)

			-- 4. Topbar button is immediately mounted and visible on frame 1 (no 0.2s debounce wait)
			sert.eq(cK.client.dashboardButton ~= nil, true)
			sert.eq(cK.client.dashboardButton.Visible, true)

			-- 5. Firing game.Loaded loads CollectionService-tagged client addons without blocking earlier boot
			isLoaded = true
			loadedSignal:Fire()
			world:step(0.05)
			sert.eq(taggedAddonRan, true)

			-- 6. Deferred background Market ownership prefetch still runs after _KDonationLevel + 3s delay
			cliMounted.env.Players.LocalPlayer:SetAttribute("_KDonationLevel", 0)
			for _ = 1, 40 do
				world:step(0.1)
			end
			sert.eq(catalogSearches >= 1, true)
			sert.eq(cK.client.marketState.ownedCache["a999001"], true)
			sert.eq(ownsAssetCalls >= 1, true)
			-- Background prefetch must NOT have materialized Dashboard UI
			sert.eq(cK.client.dashboardReady, false)

			-- 7. Transparent lazy materialization on CommandBar.show() and Dashboard access
			cK.client.CommandBar.show()
			world:step(0.05)
			sert.eq(cK.client.commandBarReady, true)
			sert.eq(cK.client.CommandBar.Bar.Visible, true)
			sert.eq(cK.client.dashboardReady, false)

			local window = cK.client.dashboard.Window
			sert.eq(window ~= nil, true)
			sert.eq(cK.client.dashboardReady, true)
			sert.eq(rawget(cK.UI.Class, "Window") ~= nil, true)
			sert.eq(rawget(cK.UI.Class, "Tabs") ~= nil, true)

			cK.VIP.groupCatalog.setSearcher(nil)
			cK.VIP.groupCatalog.forget()
		end
	)

	test(
		"cold-start Remote.Init while loadStore yields does not prematurely latch Data.logsLoaded and streams Logs + ReservedServers once ready",
		function()
			local world = sert.sim.new({ backing = true })
			local server = world:server()
			local client = server:client(1, "ColdAdmin")

			local srvMounted = Harness.newPeerEnv(server, { isStudio = true })
			local cliMounted = ClientHarness.setupClientEnv(client)

			local sK = srvMounted:requireK()
			local origLoadStore = sK.Data.Store.loadStore
			local origGetAsync = sK.Data.Store.getAsync
			local releaseLoadStore: thread? = nil

			sK.Data.Store.loadStore = function(key: string, scope: string?)
				releaseLoadStore = coroutine.running()
				coroutine.yield()
				return origLoadStore(key, scope)
			end

			local historyBuf = sK.Z.ser(sK.Data.Schema.logs, {
				{ "cold-start-history", 1, 1000, 1, "ColdAdmin" },
			})
			sK.Data.Store.getAsync = function(key: string)
				if key == "Logs_1" then
					return true,
						historyBuf,
						{
							UpdatedTime = 1000,
							GetMetadata = function()
								return { version = 1 }
							end,
						}
				elseif key == "Servers" then
					return true, { coldLobby = { "code999", 555111 } }
				end
				return origGetAsync(key)
			end

			server:spawn(function()
				sK.initialize({
					userRoles = { creator = { 1 } },
					prefix = { ";" },
					roles = Harness.defaultRoles(),
				})
			end)
			for _ = 1, 4 do
				world:step(0.05)
			end

			-- Server is ready while DataStore.loadStore is still yielding (Data.canSave == nil)
			sert.eq(sK.ready, true)
			sert.eq(sK.Data.canSave, nil)
			sert.eq(releaseLoadStore ~= nil, true)

			local cK = cliMounted:requireK()
			client:spawn(function()
				local okCli, errCli = pcall(cliMounted.env.require, cliMounted.env, cliMounted.Client)
				if not okCli and not string.find(tostring(errCli), "did not return exactly one value", 1, true) then
					error(errCli, 0)
				end
			end)
			for _ = 1, 4 do
				world:step(0.05)
			end

			-- Client booted immediately and server did NOT prematurely latch logsLoaded while canSave == nil
			sert.eq(cK.ready, true)
			sert.eq(sK.Data.logsLoaded, false)
			sert.eq(sK.Data.serversLoaded, false)

			-- Release loadStore -> DataStore finishes and streams historical Logs + ReservedServers
			server:spawn(function()
				srvMounted.env.task.spawn(releaseLoadStore :: thread)
			end)
			for _ = 1, 8 do
				world:step(0.05)
			end

			sert.eq(sK.Data.canSave, true)
			sert.eq(sK.Data.logsLoaded, true)
			sert.eq(sK.Data.serversLoaded, true)

			local foundHistory = false
			for _, entry in cK.Data.logs do
				if entry[1] == "cold-start-history" then
					foundHistory = true
					break
				end
			end
			sert.eq(foundHistory, true)
			sert.eq(cK.Data.reservedServers.coldLobby ~= nil, true)
		end
	)

	test(
		"Remote.Logs deduplicates live logs and buffers pre-ready delivery, and Remote.Servers syncs eagerly while Dashboard is unbuilt",
		function()
			local world = sert.sim.new({ backing = true })
			local server = world:server()
			local client = server:client(1, "SyncAdmin")

			local srvMounted = Harness.newPeerEnv(server, { isStudio = true })
			local cliMounted = ClientHarness.setupClientEnv(client)

			local sK = srvMounted:requireK()
			server:spawn(function()
				sK.initialize({
					userRoles = { creator = { 1 } },
					prefix = { ";" },
					roles = Harness.defaultRoles(),
				})
			end)
			for _ = 1, 5 do
				world:step(0.1)
			end

			local cK = cliMounted:requireK()
			client:spawn(function()
				local okCli, errCli = pcall(cliMounted.env.require, cliMounted.env, cliMounted.Client)
				if not okCli and not string.find(tostring(errCli), "did not return exactly one value", 1, true) then
					error(errCli, 0)
				end
			end)
			for _ = 1, 4 do
				world:step(0.05)
			end

			sert.eq(cK.ready, true)
			sert.eq(cK.client.dashboardReady, false)

			local srvPlayer = srvMounted.env.Players:GetPlayers()[1]
			-- 1. Remote.Servers bulk + single delta + deletion sync eagerly before Dashboard builds
			sK.Remote.Servers:Fire(srvPlayer, nil, { jobA = { 101, 2, 1000 } })
			world:step(0.05)
			sert.eq(cK.Data.servers.jobA ~= nil, true)
			sert.eq(cK.client.servers:peek().jobA ~= nil, true)

			sK.Remote.Servers:Fire(srvPlayer, "jobB", { 202, 5, 1005 })
			world:step(0.05)
			sert.eq(cK.Data.servers.jobB ~= nil, true)

			sK.Remote.Servers:Fire(srvPlayer, "jobA", nil)
			world:step(0.05)
			sert.eq(cK.Data.servers.jobA, nil)
			sert.eq(cK.client.dashboardReady, false)

			-- 2. Remote.Logs deduplicates against live Remote.Log entries
			table.clear(cK.Data.logs)
			local t0 = 2000
			sK.Remote.Log:Fire(srvPlayer, { "live-entry", 1, t0, 1, "SyncAdmin" })
			world:step(0.05)

			local bulkBuf = sK.Z.ser(sK.Data.Schema.logsRemote, {
				{ "hist-entry", 1, t0 - 10, 1, "SyncAdmin" },
				{ "live-entry", 1, t0, 1, "SyncAdmin" },
			})
			sK.Remote.Logs:Fire(srvPlayer, bulkBuf)
			world:step(0.05)

			local liveCount, histCount = 0, 0
			for _, entry in cK.Data.logs do
				if entry[1] == "live-entry" then
					liveCount += 1
				elseif entry[1] == "hist-entry" then
					histCount += 1
				end
			end
			sert.eq(liveCount, 1)
			sert.eq(histCount, 1)
			sert.eq(cK.Data.logs[1][1], "hist-entry")
			sert.eq(cK.Data.logs[2][1], "live-entry")

			-- 3. Pre-ready Remote.Logs and Remote.Log events queue and flush on Hook.init
			cK.ready = false
			local queuedBuf = sK.Z.ser(sK.Data.Schema.logsRemote, {
				{ "queued-bulk-log", 1, t0 + 5, 1, "SyncAdmin" },
			})
			sK.Remote.Logs:Fire(srvPlayer, queuedBuf)
			sK.Remote.Log:Fire(srvPlayer, { "queued-live-log", 1, t0 + 6, 1, "SyncAdmin" })
			world:step(0.05)

			local beforeFlush = #cK.Data.logs
			sert.eq(beforeFlush, 2)

			cK.ready = true
			cK.Hook.init:Fire()
			world:step(0.05)

			local foundBulk, foundLive = false, false
			for _, entry in cK.Data.logs do
				if entry[1] == "queued-bulk-log" then
					foundBulk = true
				elseif entry[1] == "queued-live-log" then
					foundLive = true
				end
			end
			sert.eq(foundBulk, true)
			sert.eq(foundLive, true)
		end
	)

	test(
		"UI.Haptic stays lazy at require time and lazy UI.Sound/Haptic/Class survive caller Flux effect re-runs",
		function()
			local world = sert.sim.new({ backing = true })
			local server = world:server()
			local client = server:client(1, "UIPlayer")
			local cliMounted = ClientHarness.setupClientEnv(client, { mockRemote = true })

			local UI = cliMounted.env:require(cliMounted.Client.UI)

			-- All 3 HapticEffects and lazy Sound/Class entries remain uncreated at require(UI)
			sert.eq(rawget(UI.Haptic, "Hover"), nil)
			sert.eq(rawget(UI.Haptic, "Click"), nil)
			sert.eq(rawget(UI.Haptic, "Notification"), nil)
			sert.eq(rawget(UI.Sound, "Hover02"), nil)

			-- Accessing lazy singletons inside a transient Flux effect does not attach them to the effect owner
			local tick = UI.signal(0)
			local eff = UI.effect(UI.on(tick, function()
				local _ = UI.Sound.Hover02
				local _ = UI.Haptic.Notification
				local _ = UI.Class.Dialog
			end))
			UI.flush()
			tick(1)
			UI.flush()
			tick(2)
			UI.flush()
			UI.dispose(eff)

			sert.eq(UI.Sound.Hover02.Parent ~= nil, true)
			sert.eq(UI.Haptic.Notification.Parent ~= nil, true)

			-- Creating the first button lazily registers HoverHapticEffect / PressHapticEffect defaults
			local btn = UI.new "TextButton" {}
			sert.eq(btn.HoverHapticEffect, UI.Haptic.Hover)
			sert.eq(btn.PressHapticEffect, UI.Haptic.Click)
			sert.eq(rawget(UI.Haptic, "Hover") ~= nil, true)
			sert.eq(rawget(UI.Haptic, "Click") ~= nil, true)
		end
	)

	test(
		"cmdbar2 updateCommandInput, disabled CommandBar guard, Dashboard alias, and eager GetKA controller work before lazy UI builds",
		function()
			local world = sert.sim.new({ backing = true })
			local server = world:server()
			local client = server:client(1, "LazyClient")

			local srvMounted = Harness.newPeerEnv(server, { isStudio = true })
			local cliMounted = ClientHarness.setupClientEnv(client)

			local sK = srvMounted:requireK()
			server:spawn(function()
				sK.initialize({
					userRoles = { creator = { 1 } },
					prefix = { ";" },
					roles = Harness.defaultRoles(),
				})
			end)
			for _ = 1, 5 do
				world:step(0.1)
			end

			local cK = cliMounted:requireK()
			client:spawn(function()
				local okCli, errCli = pcall(cliMounted.env.require, cliMounted.env, cliMounted.Client)
				if not okCli and not string.find(tostring(errCli), "did not return exactly one value", 1, true) then
					error(errCli, 0)
				end
			end)
			for _ = 1, 4 do
				world:step(0.05)
			end

			sert.eq(cK.client.dashboardReady, false)
			sert.eq(cK.client.commandBarReady, false)

			-- 1. _K.client.Dashboard alias matches _K.client.dashboard before materialization
			sert.eq(cK.client.Dashboard, cK.client.dashboard)

			-- 2. Eager GetKA controller is ready before Dashboard opens
			sert.eq(type(cK.client.promptGetKA), "function")
			sert.eq(cK.client.ownsKAModel ~= nil, true)
			sert.eq(type(cK.client.ensureKAModelOwnership), "function")

			-- 3. UI-free _K.client.updateCommandInput formats ;cmdbar2 inputs without materializing CommandBar
			local fakeInput = {
				_input = { Text = "  help", CursorPosition = 1 },
				DisplayText = cK.UI.signal(""),
				SetValue = function(self, value)
					self._input.Text = value
				end,
			}
			cK.client.updateCommandInput(fakeInput)
			sert.eq(fakeInput._input.Text, ";help")
			sert.eq(fakeInput.DisplayText:peek(), ";help")
			sert.eq(cK.client.commandBarReady, false)

			fakeInput._input.Text = ";;fly"
			cK.client.updateCommandInput(fakeInput)
			sert.eq(fakeInput._input.Text, ";fly")
			sert.eq(cK.client.commandBarReady, false)

			-- 4. CommandBar.show() honors commandBarEnabled == false without building CommandBar
			cK.client.commandBarEnabled = false
			cK.client.CommandBar.show(";help")
			sert.eq(cK.client.commandBarReady, false)
			cK.client.commandBarEnabled = true

			-- 5. ensureKAModelOwnership retries after transient error and queues concurrent callers
			local origRetry = cK.Util.Retry
			cK.Util.Retry = function(fn, ...)
				return pcall(fn, ...)
			end
			local mkt = cliMounted.env.game:GetService("MarketplaceService")
			local ownsCalls = 0
			local pendingOwnerThread: thread? = nil
			sert.spy(mkt, "PlayerOwnsAssetAsync", function(_self, _plr, _assetId)
				ownsCalls += 1
				if ownsCalls == 1 then
					error("transient 503")
				end
				pendingOwnerThread = coroutine.running()
				coroutine.yield()
				return true
			end)

			local firstOk = cK.client.ensureKAModelOwnership()
			sert.eq(firstOk, false)
			sert.eq(ownsCalls, 1)
			sert.eq(cK.client.ownsKAModel:peek(), false)

			local resA: boolean?, resB: boolean? = nil, nil
			client:spawn(function()
				resA = cK.client.ensureKAModelOwnership()
			end)
			client:spawn(function()
				resB = cK.client.ensureKAModelOwnership()
			end)
			world:step(0.05)

			-- Both concurrent callers share the single in-flight RPC
			sert.eq(ownsCalls, 2)
			sert.eq(pendingOwnerThread ~= nil, true)
			sert.eq(resA, nil)
			sert.eq(resB, nil)

			client:spawn(function()
				cliMounted.env.task.spawn(pendingOwnerThread :: thread)
			end)
			world:step(0.05)

			sert.eq(resA, true)
			sert.eq(resB, true)
			sert.eq(cK.client.ownsKAModel:peek(), true)
			cK.Util.Retry = origRetry

			-- 6. Accessing _K.client.Dashboard materializes Dashboard and preserves alias identity
			local win = cK.client.Dashboard.Window
			sert.eq(win ~= nil, true)
			sert.eq(cK.client.dashboardReady, true)
			sert.eq(cK.client.Dashboard, cK.client.dashboard)
		end
	)

	test(
		"AlphaWings resolves _K.Server despite colliding ServerStorage.Server, custom client VIP/UGC loads, and VIP.CharacterAdded performs 0 LoadAsset calls",
		function()
			-- 1. Colliding host game ServerStorage.Server folder does not shadow _K.Server for lazy AlphaWings
			local h = Harness.newEnv({ isStudio = false })
			local g = h.env.globals
			local serverStorage = h.env.game:GetService("ServerStorage")
			local hostFolder = g.Instance.new("Folder")
			hostFolder.Name = "Server"
			hostFolder.Parent = serverStorage

			local loadAssetCalls = 0
			local insertSvc = h.env.game:GetService("InsertService")
			local origLoadAsset = insertSvc.LoadAsset
			sert.spy(insertSvc, "LoadAsset", function(self, id)
				loadAssetCalls += 1
				return origLoadAsset(self, id)
			end)

			local _K = h:requireK()
			h.env.task.spawn(function()
				_K.initialize({
					userRoles = { creator = { 1 } },
					prefix = { ";" },
					vip = true,
					roles = Harness.defaultRoles(),
				})
			end)
			h.env:step(0.1)
			h.env:step(0.1)

			sert.eq(serverStorage:FindFirstChild("Server"), hostFolder)
			sert.eq(hostFolder:FindFirstChild("Bones"), nil)
			sert.eq(_K.Server:FindFirstChild("Bones") ~= nil, true)

			local AlphaWings = _K.VIP.AlphaWings
			sert.eq(AlphaWings ~= nil, true)
			sert.eq(type(AlphaWings.Method), "function")

			-- 2. VIP.CharacterAdded with statically mapped FloatHat in HumanoidDescription before accessories parent does 0 LoadAsset calls
			local char = g.Instance.new("Model")
			char.Name = "SpawnChar"
			local hum = g.Instance.new("Humanoid")
			local desc = g.Instance.new("HumanoidDescription")
			local descMethods = rawget(desc, "_methods") or {}
			descMethods.GetAccessories = function()
				return {
					{ AssetId = 94966004016447, AccessoryType = g.Enum.AccessoryType.Hat },
				}
			end
			rawset(desc, "_methods", descMethods)
			local humMethods = rawget(hum, "_methods") or {}
			humMethods.GetAppliedDescription = function()
				return desc
			end
			rawset(hum, "_methods", humMethods)
			desc.Parent = hum
			hum.Parent = char
			char.Parent = h.env.workspace

			_K.Data.settings.vip = true
			_K.VIP.CharacterAdded(char)
			h.env:step(0.05)
			sert.eq(loadAssetCalls, 0)

			-- 3. Custom non-builtin third-party VIP/UGC ModuleScript loads automatically on client
			local world = sert.sim.new({ backing = true })
			local server = world:server()
			local client = server:client(2, "CustomUGCClient")
			local cliMounted = ClientHarness.setupClientEnv(client, { mockRemote = true })
			local customLoaded = false
			local customMod = cliMounted.env.Instance.new("ModuleScript")
			customMod.Name = "CustomClientUGC"
			customMod.Parent = cliMounted.Shared.VIP.UGC
			rawset(customMod, "_factory", function()
				customLoaded = true
				return { Name = "CustomClientUGC" }
			end)
			cliMounted.env:require(cliMounted.Shared.VIP)
			sert.eq(customLoaded, true)
		end
	)

	test(
		"lazy Dashboard/CommandBar proxies serialize concurrent yielding callers and PIC latch ignores custom channels",
		function()
			local world = sert.sim.new({ backing = true })
			local server = world:server()
			local client = server:client(1, "ConcurrentClient")
			local srvMounted = Harness.newPeerEnv(server, { isStudio = true })
			local cliMounted = ClientHarness.setupClientEnv(client)

			local sK = srvMounted:requireK()
			server:spawn(function()
				sK.initialize({
					userRoles = { creator = { 1 } },
					prefix = { ";" },
					vip = true,
					roles = Harness.defaultRoles(),
				})
			end)
			for _ = 1, 5 do
				world:step(0.1)
			end

			local cK = cliMounted:requireK()
			cK.VIP.groupCatalog.setSearcher(function()
				return { items = {}, finished = true }
			end)
			sert.defer(function()
				cK.VIP.groupCatalog.setSearcher(nil)
				cK.VIP.groupCatalog.forget()
			end)

			client:spawn(function()
				local okCli, errCli = pcall(cliMounted.env.require, cliMounted.env, cliMounted.Client)
				if not okCli and not string.find(tostring(errCli), "did not return exactly one value", 1, true) then
					error(errCli, 0)
				end
			end)
			for _ = 1, 4 do
				world:step(0.05)
			end
			sert.eq(cK.ready, true)

			-- 1. Concurrent ensureDashboard() & ensureCommandBar() across yielding requires wait cleanly
			local dashModule = cliMounted.Client:WaitForChild("Dashboard")
			local dashLoads = 0
			local releaseDash: thread? = nil
			local fakeDashWindow = { _instance = cliMounted.env.Instance.new("Frame") }
			rawset(dashModule, "_factory", function()
				dashLoads += 1
				releaseDash = coroutine.running()
				coroutine.yield()
				return {
					Window = fakeDashWindow,
					Tabs = { _pages = {}, _containerCache = {} },
					Bans = { _instance = cliMounted.env.Instance.new("Frame") },
					Logs = { _instance = cliMounted.env.Instance.new("Frame") },
					Members = { _instance = cliMounted.env.Instance.new("Frame") },
					Settings = { _instance = cliMounted.env.Instance.new("Frame") },
					Commands = { updateList = function() end },
				}
			end)

			local dashRes1, dashRes2
			client:spawn(function()
				dashRes1 = cK.client.ensureDashboard().Window
			end)
			client:spawn(function()
				dashRes2 = cK.client.ensureDashboard().Window
			end)
			world:step(0.05)
			sert.eq(dashLoads, 1)
			sert.ok(releaseDash)
			sert.eq(dashRes1, nil)
			sert.eq(dashRes2, nil)
			cliMounted.env.task.spawn(releaseDash)
			world:step(0.05)
			sert.eq(dashRes1, fakeDashWindow)
			sert.eq(dashRes2, fakeDashWindow)
			sert.eq(dashLoads, 1)

			local cbModule = cliMounted.Client:WaitForChild("CommandBar")
			local cbLoads = 0
			local releaseCB: thread? = nil
			local fakeBar = cliMounted.env.Instance.new("Frame")
			fakeBar.Visible = false
			rawset(cbModule, "_factory", function()
				cbLoads += 1
				releaseCB = coroutine.running()
				coroutine.yield()
				return {
					Bar = fakeBar,
					init = function() end,
					show = function()
						fakeBar.Visible = true
						return fakeBar
					end,
					hide = function()
						fakeBar.Visible = false
					end,
					updateCompletionData = function() end,
				}
			end)

			cK.client.commandBarEnabled = true
			local cbRes1, cbRes2
			client:spawn(function()
				cbRes1 = cK.client.CommandBar.show()
			end)
			client:spawn(function()
				cbRes2 = cK.client.CommandBar.show()
			end)
			world:step(0.05)
			sert.eq(cbLoads, 1)
			sert.ok(releaseCB)
			sert.eq(cbRes1, nil)
			sert.eq(cbRes2, nil)
			cliMounted.env.task.spawn(releaseCB)
			world:step(0.05)
			sert.eq(cbRes1, fakeBar)
			sert.eq(cbRes2, fakeBar)
			sert.eq(cbLoads, 1)

			-- 2. RBX* PIC latch: empty Text on custom channel does NOT latch; RBXGeneral DOES latch
			local origHasCmd = cK.Auth.hasCommand
			cK.Auth.hasCommand = function(_uid, cmd)
				if cmd == "logs" then
					return true
				end
				return origHasCmd(_uid, cmd)
			end
			sert.defer(function()
				cK.Auth.hasCommand = origHasCmd
			end)
			local logged: { string } = {}
			local origLog = cK.log
			cK.log = function(text: string, level: string)
				if level == "CHAT" then
					table.insert(logged, text)
				end
			end
			sert.defer(function()
				cK.log = origLog
			end)

			local tcs = cliMounted.env.game:GetService("TextChatService")
			local okStatus = cliMounted.env.globals.Enum.TextChatMessageStatus.Success
			tcs.MessageReceived:Fire({
				TextSource = { UserId = 2 },
				TextChannel = { Name = "CustomParty" },
				Status = okStatus,
				Metadata = "",
				Text = "",
			})
			world:step(0.05)
			sert.eq(cK.client.platformIntegratedChat == true, false)

			tcs.MessageReceived:Fire({
				TextSource = { UserId = 2 },
				TextChannel = { Name = "CustomParty" },
				Status = okStatus,
				Metadata = "",
				Text = "hello party",
			})
			world:step(0.05)
			sert.eq(logged, { "hello party" })

			tcs.MessageReceived:Fire({
				TextSource = { UserId = 2 },
				TextChannel = { Name = "RBXGeneral" },
				Status = okStatus,
				Metadata = "",
				Text = "",
			})
			world:step(0.05)
			sert.eq(cK.client.platformIntegratedChat, true)

			tcs.MessageReceived:Fire({
				TextSource = { UserId = 2 },
				TextChannel = { Name = "RBXGeneral" },
				Status = okStatus,
				Metadata = "",
				Text = "after latch",
			})
			world:step(0.05)
			sert.eq(logged, { "hello party" })
		end
	)

	serverTest("Studio · Server has pre-populated FloatHat static MeshIds and Star fingerprints", function()
		local _K = shared._K_INTERFACE
		sert.eq(_K ~= nil, true)
		local FloatHat = _K.VIP.FloatHat
		sert.eq(FloatHat.meshKinds["rbxassetid://83193251869274"], "star")
		sert.eq(FloatHat.meshKinds["rbxassetid://93842385502580"], "sigil")
		sert.eq(FloatHat.meshKinds["rbxassetid://131800365685618"], "mantle")
		sert.eq(FloatHat.meshKinds["rbxassetid://124305173371569"], "aura")
		sert.eq(FloatHat.meshKinds["rbxassetid://117628292606460"], "aura")
		sert.eq(#FloatHat.starFingerprints, 6)
	end)

	clientTest("Studio · Client exposes lazy proxies, MarketState, and ChatCommands cleanly", function()
		local _K = sert.waitFor(function()
			local k = shared._K_INTERFACE
			return if k and k.client and k.ready then k else nil
		end, 15, nil, "_K client ready")
		sert.eq(_K.client.marketState ~= nil, true)
		sert.eq(_K.client.chatCommands ~= nil, true)
		sert.eq(_K.client.dashboardButton ~= nil, true)
		sert.eq(_K.client.commandsButton ~= nil, true)
	end)
end)

return {}
