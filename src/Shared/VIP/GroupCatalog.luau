--!strict
--[[
	The Kohl group's avatar catalog, searched live for the Market tab, so an item uploaded to the group shows in every
	game without a release.

	- `search(keyword)` finds the first page (it yields) and `more(results)` adds the next. Results are kept for
	  `CACHE_TTL` seconds, callers asking for the same search at once share one request, and a search refused for
	  asking too often makes the next wait `COOLDOWN` seconds.
	- `sellable(info)` is the server's check before it prompts an id the client sent: the item must be the group's
	  and on sale.
	- `shouldAnnounce(...)` decides whether the newest item is news to this player.
	- `setSearcher(fn)` and `setClock(fn)` stand in for Roblox and the clock in specs; `forget()` empties the cache.
]]

local Purchasables = if script then require(script.Parent:WaitForChild("Purchasables")) else require("./Purchasables")

local GroupCatalog = {}

GroupCatalog.GROUP = 3403354
GroupCatalog.PAGE = 30
GroupCatalog.DEBOUNCE = 0.4
GroupCatalog.COOLDOWN = 5
-- An item older than this is never announced, so a first join long after an upload stays quiet.
GroupCatalog.FRESH = 7 * 86400
local CACHE_LIMIT, CACHE_TTL, RESULT_LIMIT = 12, 300, 300

export type Item = {
	id: number,
	name: string,
	bundle: boolean,
	price: number?,
	assetType: number?,
}

-- One search's results so far, and how to get the next page (`next() -> (items, finished)`, which may raise).
export type Results = { items: { Item }, finished: boolean, limited: boolean?, next: (() -> ({ Item }, boolean))? }
export type Searcher = (keyword: string) -> Results

local function resolveAssetType(raw: any): number?
	if type(raw) == "number" then
		return raw
	elseif typeof(raw) == "EnumItem" then
		return raw.Value
	elseif type(raw) == "string" then
		local enumItem = Enum.AvatarAssetType:FromName(raw) or Enum.AssetType:FromName(raw)
		return if enumItem then enumItem.Value else nil
	end
	return nil
end

local function key(item: Item): string
	return (if item.bundle then "b" else "a") .. item.id
end

local function isHidden(item: Item): boolean
	return not item.bundle and Purchasables.hiddenCatalogIds[item.id] == true
end

local function filterItems(items: { Item }): { Item }
	local filtered: { Item } = {}
	for _, item in items do
		if not isHidden(item) then
			table.insert(filtered, item)
		end
	end
	return filtered
end

-- Searches Roblox's catalog for the group's items: the first page, and the way to the next.
local function roblox(keyword: string): Results
	local params = CatalogSearchParams.new()
	params.SearchKeyword = keyword
	params.Limit = GroupCatalog.PAGE
	params.CreatorId = GroupCatalog.GROUP
	params.CreatorType = Enum.CreatorTypeFilter.Group
	params.SortType = if keyword == "" then Enum.CatalogSortType.RecentlyCreated else Enum.CatalogSortType.Relevance

	local pages = game:GetService("AvatarEditorService"):SearchCatalogAsync(params)
	local function page(): { Item }
		local items: { Item } = {}
		for _, entry in pages:GetCurrentPage() do
			if type(entry) == "table" and type(entry.Id) == "number" and entry.IsPurchasable ~= false then
				local bundle: boolean = entry.ItemType == "Bundle"
				if not bundle and Purchasables.hiddenCatalogIds[entry.Id] then
					continue
				end
				table.insert(items, {
					id = entry.Id,
					name = tostring(entry.Name or entry.Id),
					bundle = bundle :: boolean,
					price = if type(entry.Price) == "number" then entry.Price else nil,
					assetType = resolveAssetType(entry.AssetType),
				})
			end
		end
		return items
	end
	return {
		items = page(),
		finished = pages.IsFinished,
		next = function(): ({ Item }, boolean)
			pages:AdvanceToNextPageAsync()
			return page(), pages.IsFinished
		end,
	}
end

type Cached = { results: Results, touched: number, expires: number }
local searcher: Searcher? = nil
local now: () -> number = os.clock
local cache: { [string]: Cached } = {}
local resultEpoch: { [Results]: number } = setmetatable({}, { __mode = "k" }) :: any
local paging: { [Results]: { thread } } = setmetatable({}, { __mode = "k" }) :: any
local inFlight: { [string]: { thread } } = {}
local coolUntil = 0
local epoch = 0
local touch = 0

local WAIT = "The catalog asks for a moment between searches. Try again in a few seconds."

function GroupCatalog.setSearcher(fn: Searcher?): Searcher?
	local previous = searcher
	searcher = fn
	return previous
end

function GroupCatalog.setClock(fn: (() -> number)?)
	now = fn or os.clock
end

function GroupCatalog.forget()
	table.clear(cache)
	table.clear(inFlight)
	coolUntil = 0
	epoch += 1
end

-- Why a search failed, in a sentence, and whether it was for asking too often.
local function failure(problem: unknown): (string, boolean)
	local text = string.lower(tostring(problem))
	if
		string.find(text, "429", 1, true)
		or string.find(text, "too many", 1, true)
		or string.find(text, "throttl", 1, true)
	then
		return WAIT, true
	end
	return "The catalog didn't answer. Try again.", false
end

-- The group's items matching `keyword` (newest first when it is empty). Nil and why when it failed or must wait.
function GroupCatalog.search(keyword: string): (Results?, string?)
	local cacheKey = string.lower(keyword)
	local kept = cache[cacheKey]
	if kept and kept.expires > now() then
		touch += 1
		kept.touched = touch
		return kept.results, nil
	end
	cache[cacheKey] = nil
	local waiting = inFlight[cacheKey]
	if waiting then
		table.insert(waiting, coroutine.running())
		return coroutine.yield()
	end
	if now() < coolUntil then
		return nil, WAIT
	end
	local mine: { thread } = {}
	inFlight[cacheKey] = mine
	local started = epoch
	local ok, results = pcall(searcher or roblox, keyword)
	local found: Results?, why: string? = nil, nil
	if not ok or type(results) ~= "table" then
		local throttled
		why, throttled = failure(results)
		if throttled then
			coolUntil = now() + GroupCatalog.COOLDOWN
		end
	elseif started ~= epoch then
		why = "The catalog changed. Search again."
	else
		results.items = filterItems(results.items)
		found = results
		resultEpoch[results] = epoch
		touch += 1
		cache[cacheKey] = { results = results, touched = touch, expires = now() + CACHE_TTL }
		local count, oldest, age = 0, nil :: string?, math.huge
		for cachedKey, entry in cache do
			count += 1
			if entry.touched < age then
				oldest, age = cachedKey, entry.touched
			end
		end
		if count > CACHE_LIMIT and oldest then
			cache[oldest] = nil
		end
	end
	if inFlight[cacheKey] == mine then
		inFlight[cacheKey] = nil
	end
	for _, thread in mine do
		task.spawn(thread, found, why)
	end
	return found, why
end

-- Adds the next page onto `results` (it yields). False and why when there is none or it failed.
function GroupCatalog.more(results: Results): (boolean, string?)
	if resultEpoch[results] ~= epoch then
		return false, "The catalog changed. Search again."
	end
	local waiting = paging[results]
	if waiting then
		table.insert(waiting, coroutine.running())
		return coroutine.yield()
	end
	local nextPage = results.next
	if results.finished or nextPage == nil then
		return false, "That's everything."
	end
	if now() < coolUntil then
		return false, WAIT
	end
	local mine: { thread } = {}
	paging[results] = mine
	local started = epoch
	local ok, items, finished = pcall(nextPage)
	local accepted, why = false, nil :: string?
	if started ~= epoch then
		why = "The catalog changed. Search again."
	elseif not ok then
		local throttled
		why, throttled = failure(items)
		if throttled then
			coolUntil = now() + GroupCatalog.COOLDOWN
		end
	else
		local seen: { [string]: boolean } = {}
		for _, item in results.items do
			seen[key(item)] = true
		end
		for _, item in items do
			if isHidden(item) then
				continue
			end
			local itemKey = key(item)
			if not seen[itemKey] and #results.items < RESULT_LIMIT then
				seen[itemKey] = true
				table.insert(results.items, item)
			end
		end
		results.limited = finished ~= true and #results.items >= RESULT_LIMIT
		results.finished = finished == true or results.limited == true
		accepted = true
	end
	paging[results] = nil
	for _, thread in mine do
		task.spawn(thread, accepted, why)
	end
	return accepted, why
end

function GroupCatalog.thumbnail(id: number, bundle: boolean?): string
	return if bundle
		then `rbxthumb://type=BundleThumbnail&id={id}&w=150&h=150`
		else `rbxthumb://type=Asset&id={id}&w=150&h=150`
end

-- Whether product info describes an item of the group's that is on sale: the server only prompts these.
function GroupCatalog.sellable(info: any): boolean
	if type(info) ~= "table" then
		return false
	end
	local collectibles = info.CollectiblesItemDetails
	local onSale = info.IsForSale == true or (type(collectibles) == "table" and collectibles.IsForSale == true)
	if not onSale then
		return false
	end
	local creator = info.Creator
	return type(creator) == "table" and creator.CreatorTargetId == GroupCatalog.GROUP and creator.CreatorType == "Group"
end

--[[
	Whether the group's newest item is news to a player: it isn't the one they last saw, and it was created within
	`FRESH` seconds of `at` (both in Unix seconds). A missing creation time is never news.
]]
function GroupCatalog.shouldAnnounce(newestId: number, created: number?, lastSeen: number?, at: number): boolean
	if newestId == lastSeen or created == nil then
		return false
	end
	return at - created <= GroupCatalog.FRESH and created <= at + 86400
end

return GroupCatalog
