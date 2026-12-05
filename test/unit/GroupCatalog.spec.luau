local Harness = require("./Harness")
local sert = require("../sert")

-- Pure logic, run headless from source; Studio stages the module elsewhere, and the engine specs cover it there.
local resolved, GroupCatalog = pcall(require :: any, "../../src/Shared/VIP/GroupCatalog")
if not resolved then
	return {}
end

local describe, test = sert.describe, sert.test
local prop = sert.prop

type Item = { id: number, name: string, bundle: boolean, price: number? }

local function item(id: number, bundle: boolean?): Item
	return { id = id, name = `Item {id}`, bundle = bundle == true, price = 50 }
end

-- A stand-in catalog serving `pages` in order, counting searches and able to fail on demand.
local function fake(pages: { { Item } })
	local state = { searches = 0, fail = nil :: string?, failNext = nil :: string? }
	GroupCatalog.setSearcher(function(_keyword)
		state.searches += 1
		if state.fail then
			error(state.fail)
		end
		local index = 1
		return {
			items = table.clone(pages[1] or {}),
			finished = #pages <= 1,
			next = function()
				if state.failNext then
					error(state.failNext)
				end
				index += 1
				return table.clone(pages[index] or {}), index >= #pages
			end,
		}
	end)
	return state
end

local clock = 0
local function reset()
	clock = 0
	GroupCatalog.setClock(function()
		return clock
	end)
	GroupCatalog.forget()
end

describe("GroupCatalog · search", function()
	sert.afterEach(function()
		GroupCatalog.setSearcher(nil)
		GroupCatalog.setClock(nil)
		GroupCatalog.forget()
	end)

	test("keeps a search until it expires, ignoring keyword case", function()
		reset()
		local state = fake({ { item(1), item(2) } })
		local first = GroupCatalog.search("Crown")
		local second = GroupCatalog.search("crown")
		sert.eq(state.searches, 1)
		sert.eq(first, second)
		sert.eq(#(first :: any).items, 2)

		clock = 301
		GroupCatalog.search("crown")
		sert.eq(state.searches, 2)
	end)

	test("a throttled search makes the next one wait out the cooldown", function()
		reset()
		local state = fake({ { item(1) } })
		state.fail = "HTTP 429 (Too Many Requests)"
		local found, why = GroupCatalog.search("")
		sert.eq(found, nil)
		sert.eq(why ~= nil, true)

		state.fail = nil
		sert.eq(GroupCatalog.search(""), nil)
		sert.eq(state.searches, 1)

		clock = GroupCatalog.COOLDOWN + 0.1
		sert.eq((GroupCatalog.search("")) ~= nil, true)
		sert.eq(state.searches, 2)
	end)

	test("an ordinary failure can be retried at once", function()
		reset()
		local state = fake({ { item(1) } })
		state.fail = "connection reset"
		sert.eq(GroupCatalog.search(""), nil)
		state.fail = nil
		sert.eq((GroupCatalog.search("")) ~= nil, true)
	end)

	test("more appends the next page without duplicates and finishes", function()
		reset()
		fake({ { item(1), item(2) }, { item(2), item(3), item(3, true) } })
		local results = GroupCatalog.search("") :: any
		sert.eq(results.finished, false)
		sert.eq(GroupCatalog.more(results), true)
		sert.eq(#results.items, 4)
		sert.eq(results.finished, true)
		local again = GroupCatalog.more(results)
		sert.eq(again, false)
	end)

	test("a failed page leaves the results as they were", function()
		reset()
		local state = fake({ { item(1) }, { item(2) } })
		local results = GroupCatalog.search("") :: any
		state.failNext = "boom"
		local ok, why = GroupCatalog.more(results)
		sert.eq(ok, false)
		sert.eq(why ~= nil, true)
		sert.eq(#results.items, 1)
		sert.eq(results.finished, false)
	end)

	test("hides chat commands, lower chat commands, and donation UGC from search and pagination", function()
		reset()
		local Purchasables = require("../../src/Shared/VIP/Purchasables")
		local hiddenChat = Purchasables.chatCommands[1]
		local hiddenLower = Purchasables.chatCommandsLower[1]
		local hiddenDonation = Purchasables.donations[1].assetId
		fake({
			{ item(hiddenChat), item(50001), item(hiddenDonation) },
			{ item(hiddenLower), item(50002) },
		})
		local results = GroupCatalog.search("") :: any
		sert.eq(#results.items, 1)
		sert.eq(results.items[1].id, 50001)
		sert.eq(GroupCatalog.more(results), true)
		sert.eq(#results.items, 2)
		sert.eq(results.items[2].id, 50002)
	end)

	test("results from before forget() take no more pages", function()
		reset()
		fake({ { item(1) }, { item(2) } })
		local results = GroupCatalog.search("") :: any
		GroupCatalog.forget()
		sert.eq(GroupCatalog.more(results), false)
		sert.eq(#results.items, 1)
	end)

	test(
		"default catalog search leaves AssetTypes/BundleTypes unrestricted and resolves string AssetType names",
		function()
			local ch = Harness.newEnv({ isClient = true })
			local g = ch.env.globals
			local capturedParams: any = nil
			g.CatalogSearchParams = {
				new = function()
					return {}
				end,
			}
			local aes = {
				SearchCatalogAsync = function(_self: any, params: any)
					capturedParams = params
					return {
						IsFinished = true,
						GetCurrentPage = function()
							return {
								{
									Id = 96196344458177,
									Name = "Iridescent Glass Abstract - Chromatic Fluid",
									ItemType = "Asset",
									AssetType = "AvatarBackground",
									Price = 160,
								},
								{
									Id = 129760409821083, -- Tip donation T-Shirt (hiddenCatalogIds)
									Name = "Tip",
									ItemType = "Asset",
									AssetType = "TShirt",
									Price = 5,
								},
							}
						end,
					}
				end,
			}
			local origGetService = ch.env.game.GetService
			ch.env.game.GetService = function(self: any, name: string)
				if name == "AvatarEditorService" then
					return aes
				end
				return origGetService(self, name)
			end

			local LiveCatalog = ch.env:require(ch.Shared.VIP.GroupCatalog)
			LiveCatalog.forget()
			local found = LiveCatalog.search("") :: any
			sert.eq(capturedParams ~= nil, true)
			sert.eq(capturedParams.AssetTypes, nil)
			sert.eq(capturedParams.BundleTypes, nil)
			sert.eq(#found.items, 1)
			sert.eq(found.items[1].id, 96196344458177)
			sert.eq(found.items[1].assetType, g.Enum.AvatarAssetType.AvatarBackground.Value)
			sert.eq(found.items[1].price, 160)
		end
	)
end)

describe("GroupCatalog · sellable", function()
	local function info(overrides: { [string]: any }?)
		local base: { [string]: any } = {
			IsForSale = true,
			Creator = { CreatorTargetId = GroupCatalog.GROUP, CreatorType = "Group" },
		}
		for k, v in (overrides or {}) :: { [string]: any } do
			base[k] = v
		end
		return base
	end

	test("accepts only the group's items that are on sale", function()
		sert.eq(GroupCatalog.sellable(info()), true)
		sert.eq(GroupCatalog.sellable(info({ IsForSale = false })), false)
		sert.eq(GroupCatalog.sellable(info({ Creator = { CreatorTargetId = 1, CreatorType = "Group" } })), false)
		sert.eq(
			GroupCatalog.sellable(info({ Creator = { CreatorTargetId = GroupCatalog.GROUP, CreatorType = "User" } })),
			false
		)
		sert.eq(GroupCatalog.sellable(info({ Creator = false })), false)
		sert.eq(GroupCatalog.sellable(nil), false)
		sert.eq(GroupCatalog.sellable("item"), false)
		-- First-party Collectible on sale (IsForSale = false, CollectiblesItemDetails.IsForSale = true)
		sert.eq(
			GroupCatalog.sellable(info({
				IsForSale = false,
				CollectiblesItemDetails = { IsForSale = true },
			})),
			true
		)
		-- Resale-only Collectible (CollectiblesItemDetails.IsForSale = false) is rejected
		sert.eq(
			GroupCatalog.sellable(info({
				IsForSale = false,
				CollectiblesItemDetails = { IsForSale = false },
			})),
			false
		)
		-- Non-group Collectible is still rejected
		sert.eq(
			GroupCatalog.sellable(info({
				IsForSale = false,
				CollectiblesItemDetails = { IsForSale = true },
				Creator = { CreatorTargetId = 1, CreatorType = "Group" },
			})),
			false
		)
	end)
end)

describe("GroupCatalog · shouldAnnounce", function()
	local NOW = 1_800_000_000

	test("announces a fresh item the player hasn't seen", function()
		sert.eq(GroupCatalog.shouldAnnounce(5, NOW - 3600, nil, NOW), true)
		sert.eq(GroupCatalog.shouldAnnounce(5, NOW - 3600, 4, NOW), true)
	end)

	test("stays quiet for a seen item, an old item, or an unknown age", function()
		sert.eq(GroupCatalog.shouldAnnounce(5, NOW - 3600, 5, NOW), false)
		sert.eq(GroupCatalog.shouldAnnounce(5, NOW - GroupCatalog.FRESH - 1, nil, NOW), false)
		sert.eq(GroupCatalog.shouldAnnounce(5, nil, nil, NOW), false)
		sert.eq(GroupCatalog.shouldAnnounce(5, NOW + 2 * 86400, nil, NOW), false)
	end)

	prop("never announces past the freshness window", function(g)
		local age = g:int(GroupCatalog.FRESH + 1, GroupCatalog.FRESH * 10)
		sert.eq(GroupCatalog.shouldAnnounce(g:int(1, 1e6), NOW - age, nil, NOW), false)
	end, { runs = 60 })
end)

describe("GroupCatalog · thumbnail", function()
	test("uses the bundle thumbnail type for bundles", function()
		sert.eq((string.find(GroupCatalog.thumbnail(7), "type=Asset&id=7", 1, true)) ~= nil, true)
		sert.eq((string.find(GroupCatalog.thumbnail(7, true), "type=BundleThumbnail&id=7", 1, true)) ~= nil, true)
	end)
end)

describe("VIP · group item PromptBulkPurchase guard", function()
	test("validates ids, verifies and caches sellable group items, and throttles non-allowlisted prompts", function()
		local world = sert.sim.new({ backing = true })
		local server = world:server()
		local buyerClient = server:client(501, "Buyer")
		local sh = Harness.newPeerEnv(server, { isStudio = false })
		local _K = sh:requireK()
		local VIP = _K.VIP

		local E = sh.env.globals.Enum
		local mktMethods = rawget(_K.Service.Marketplace, "_methods")
		local prompts: { any } = {}
		local lookups = 0
		local failNext = false
		mktMethods.PromptBulkPurchase = function(_self: any, plr: any, items: any)
			table.insert(prompts, { plr = plr, items = items })
		end
		mktMethods.GetProductInfoAsync = function(_self: any, id: number, infoType: any)
			lookups += 1
			if failNext then
				error("transient failure")
			end
			if id == 111111 and infoType == E.InfoType.Asset then
				return {
					IsForSale = true,
					Creator = { CreatorTargetId = VIP.groupCatalog.GROUP, CreatorType = "Group" },
				}
			elseif id == 222222 and infoType == E.InfoType.Bundle then
				return {
					IsForSale = true,
					Creator = { CreatorTargetId = VIP.groupCatalog.GROUP, CreatorType = "Group" },
				}
			end
			return { IsForSale = false, Creator = { CreatorTargetId = 99, CreatorType = "User" } }
		end

		local buyerEnv = Harness.newPeerEnv(buyerClient, { isClient = true })
		local buyerRemote = buyerEnv:requireRemote()
		world:run(0.2)

		local function fire(id: any, bundle: any?)
			buyerRemote.PromptBulkPurchase:Fire(id, bundle)
			world:run(0.05)
		end

		-- Invalid ids are ignored before touching MarketplaceService
		fire("not-a-number")
		fire(0)
		fire(-5)
		fire(1.5)
		fire(2 ^ 53 + 2)
		sert.eq(lookups, 0)
		sert.eq(#prompts, 0)

		-- Failed lookup is not cached, so a subsequent lookup retries and succeeds
		failNext = true
		sert.eq(VIP.isGroupItem(111111, false), false)
		sert.eq(lookups, 1)
		failNext = false
		sert.eq(VIP.isGroupItem(111111, false), true)
		sert.eq(lookups, 2)
		-- Cached verdict does not re-query MarketplaceService
		sert.eq(VIP.isGroupItem(111111, false), true)
		sert.eq(lookups, 2)

		-- PromptBulkPurchase prompts sellable group asset & bundle, rejects non-group, and throttles after 3 calls
		fire(111111, false)
		fire(222222, true)
		fire(333333, false)
		sert.eq(#prompts, 2)
		sert.eq(prompts[1].items[1].Type, E.MarketplaceProductType.AvatarAsset)
		sert.eq(prompts[1].items[1].Id, "111111")
		sert.eq(prompts[2].items[1].Type, E.MarketplaceProductType.AvatarBundle)
		sert.eq(prompts[2].items[1].Id, "222222")

		-- 4th call within 5s window is throttled
		fire(111111, false)
		sert.eq(#prompts, 2)

		-- PlayerRemoving clears the player's throttle bucket
		local srvBuyer = sh.env.Players:GetPlayerByUserId(501)
		sh.env.Players.PlayerRemoving:Fire(srvBuyer)
		fire(111111, false)
		sert.eq(#prompts, 3)

		-- Cart checked cap: >20 leading invalid entries stops after MAX_BULK_CART (20) checks
		local oversizedCart = {}
		for i = 1, 25 do
			oversizedCart[i] = "invalid"
		end
		oversizedCart[26] = VIP.ORIGINAL_ASSET_ID
		local promptsBeforeCap = #prompts
		fire(oversizedCart)
		sert.eq(#prompts, promptsBeforeCap)

		-- Per-player groupThrottled enforced across VIPCheck and VIPUGCMethod (VIP.Effect) for uncached IDs
		sh.env.Players.PlayerRemoving:Fire(srvBuyer)
		local lookupsBeforeThrottle = lookups
		buyerRemote.VIPCheck:Fire(444401, false)
		buyerRemote.VIPCheck:Fire(444402, false)
		buyerRemote.VIPUGCMethod:Fire(444403, nil, true, nil, false)
		-- 4th uncached lookup in the 5s window is throttled before touching GetProductInfoAsync
		buyerRemote.VIPCheck:Fire(444404, false)
		buyerRemote.VIPUGCMethod:Fire(444405, nil, true, nil, false)
		world:run(0.1)
		sert.eq(lookups - lookupsBeforeThrottle, 3)

		-- In-flight dedup: concurrent isGroupItem calls for the same uncached ID share one GetProductInfoAsync call
		local origGetInfo = mktMethods.GetProductInfoAsync
		local dedupLookups = 0
		local gateResume: (() -> ())? = nil
		local shTask = sh.env.globals.task
		mktMethods.GetProductInfoAsync = function(_self: any, _id: number, _infoType: any)
			dedupLookups += 1
			local thread = coroutine.running()
			gateResume = function()
				shTask.spawn(thread)
			end
			coroutine.yield()
			return {
				IsForSale = true,
				Creator = { CreatorTargetId = VIP.groupCatalog.GROUP, CreatorType = "Group" },
			}
		end
		local resA, resB
		shTask.spawn(function()
			resA = VIP.isGroupItem(555555, false)
		end)
		shTask.spawn(function()
			resB = VIP.isGroupItem(555555, false)
		end)
		sert.eq(dedupLookups, 1)
		if gateResume then
			(gateResume :: () -> ())()
		end
		world:run(0.05)
		sert.eq(resA, true)
		sert.eq(resB, true)
		sert.eq(dedupLookups, 1)
		mktMethods.GetProductInfoAsync = origGetInfo
	end)
end)

return {}
