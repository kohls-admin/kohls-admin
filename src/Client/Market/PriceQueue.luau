local DEFAULT_PRICE_FETCH_INTERVAL = 0.2

local PriceQueue = {}

export type PriceQueueController = {
	getCached: (id: number) -> number?,
	getPriceSignal: (id: number) -> any,
	seedPrice: (id: number, price: number) -> (),
	requestPrice: (id: number) -> (),
	stop: () -> (),
}

function PriceQueue.create(_K: any, UI: any, interval: number?): PriceQueueController
	local fetchInterval = if type(interval) == "number" then interval else DEFAULT_PRICE_FETCH_INTERVAL
	local priceCache: { [number]: number } = {}
	local priceSignals: { [number]: any } = {}
	local queued: { [number]: true } = {}
	local queue: { number } = {}
	local pumping = false
	local stopped = false

	local function getCached(id: number): number?
		return priceCache[id]
	end

	local function getPriceSignal(id: number): any
		local sig = priceSignals[id]
		if not sig then
			sig = UI.signal(priceCache[id])
			priceSignals[id] = sig
		end
		return sig
	end

	local function seedPrice(id: number, price: number)
		if type(price) ~= "number" then
			return
		end
		priceCache[id] = price
		queued[id] = nil
		local sig = priceSignals[id]
		if sig and sig:peek() ~= price then
			sig(price)
		end
	end

	local function pump()
		if pumping or stopped then
			return
		end
		pumping = true
		task.spawn(function()
			while not stopped and queue[1] do
				local id = table.remove(queue, 1) :: number
				if not queued[id] then
					continue
				end
				queued[id] = nil
				if priceCache[id] ~= nil then
					local sig = priceSignals[id]
					if sig and sig:peek() ~= priceCache[id] then
						sig(priceCache[id])
					end
					continue
				end
				local ok, info = pcall(function()
					return _K.Service.Marketplace:GetProductInfoAsync(id, Enum.InfoType.Asset)
				end)
				if stopped then
					break
				end
				if ok and type(info) == "table" and type(info.PriceInRobux) == "number" then
					seedPrice(id, info.PriceInRobux)
				end
				if not stopped and queue[1] and fetchInterval > 0 then
					task.wait(fetchInterval)
				end
			end
			pumping = false
		end)
	end

	local function requestPrice(id: number)
		if stopped or priceCache[id] ~= nil or queued[id] then
			return
		end
		queued[id] = true
		table.insert(queue, id)
		pump()
	end

	local function stop()
		stopped = true
		table.clear(queue)
		table.clear(queued)
	end

	return {
		getCached = getCached,
		getPriceSignal = getPriceSignal,
		seedPrice = seedPrice,
		requestPrice = requestPrice,
		stop = stop,
	}
end

return PriceQueue
