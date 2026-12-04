--!strict
-- Pure-Luau step-budgeted Luau 0.748 pattern matcher with O(N) literal fast paths.
-- Upstream Luau is MIT licensed. See ../../LICENSE.md and ../../UPSTREAM.json.

export type PatternBudget = {
	maxPatternLength: number?,
	maxPatternSteps: number?,
	maxStringLength: number?,
	chargeMemory: ((bytes: number) -> ())?,
	checkTimeout: (() -> ())?,
}

local bor = bit32.bor
local btest = bit32.btest
local lshift = bit32.lshift
local sb = string.byte
local ssub = string.sub
local sfind = string.find
local typeofFn: (any) -> string = (typeof or type) :: any
local hostError: (any, number?) -> never = error :: any

local MAX_CAPTURES = 32
local MAX_CALLS = 200
local DEFAULT_MAX_STEPS = 100_000
local CAP_UNFINISHED = -1
local CAP_POSITION = -2

local BIT_ALPHA = lshift(1, 0)
local BIT_CNTRL = lshift(1, 1)
local BIT_DIGIT = lshift(1, 2)
local BIT_GRAPH = lshift(1, 3)
local BIT_LOWER = lshift(1, 4)
local BIT_PUNCT = lshift(1, 5)
local BIT_SPACE = lshift(1, 6)
local BIT_UPPER = lshift(1, 7)
local BIT_ALNUM = lshift(1, 8)
local BIT_XDIGIT = lshift(1, 9)
local BIT_ZERO = lshift(1, 10)

local CLASS_MASK_BUF = buffer.create(512)
local SPECIALS_BUF = buffer.create(256)
local CLASS_LOWER_BIT: { [number]: number } = {}
local CLASS_UPPER_BIT: { [number]: number } = {}

do
	for c = 0, 255 do
		local isLower = c >= 97 and c <= 122
		local isUpper = c >= 65 and c <= 90
		local isAlpha = isLower or isUpper
		local isDigit = c >= 48 and c <= 57
		local isAlnum = isAlpha or isDigit
		local isCntrl = (c >= 0 and c <= 31) or c == 127
		local isGraph = c >= 33 and c <= 126
		local isPunct = isGraph and not isAlnum
		local isSpace = (c >= 9 and c <= 13) or c == 32
		local isXdigit = isDigit or (c >= 65 and c <= 70) or (c >= 97 and c <= 102)
		local mask = 0
		if isAlpha then
			mask = bor(mask, BIT_ALPHA)
		end
		if isCntrl then
			mask = bor(mask, BIT_CNTRL)
		end
		if isDigit then
			mask = bor(mask, BIT_DIGIT)
		end
		if isGraph then
			mask = bor(mask, BIT_GRAPH)
		end
		if isLower then
			mask = bor(mask, BIT_LOWER)
		end
		if isPunct then
			mask = bor(mask, BIT_PUNCT)
		end
		if isSpace then
			mask = bor(mask, BIT_SPACE)
		end
		if isUpper then
			mask = bor(mask, BIT_UPPER)
		end
		if isAlnum then
			mask = bor(mask, BIT_ALNUM)
		end
		if isXdigit then
			mask = bor(mask, BIT_XDIGIT)
		end
		if c == 0 then
			mask = bor(mask, BIT_ZERO)
		end
		buffer.writeu16(CLASS_MASK_BUF, c * 2, mask)
	end

	-- Value 1 = SPECIALS ("^$*+?.([%-"), Value 2 = ')'
	local specials = "^$*+?.([%-"
	for i = 1, #specials do
		buffer.writeu8(SPECIALS_BUF, sb(specials, i), 1)
	end
	buffer.writeu8(SPECIALS_BUF, 41, 2) -- ')'

	CLASS_LOWER_BIT[97] = BIT_ALPHA -- 'a'
	CLASS_LOWER_BIT[99] = BIT_CNTRL -- 'c'
	CLASS_LOWER_BIT[100] = BIT_DIGIT -- 'd'
	CLASS_LOWER_BIT[103] = BIT_GRAPH -- 'g'
	CLASS_LOWER_BIT[108] = BIT_LOWER -- 'l'
	CLASS_LOWER_BIT[112] = BIT_PUNCT -- 'p'
	CLASS_LOWER_BIT[115] = BIT_SPACE -- 's'
	CLASS_LOWER_BIT[117] = BIT_UPPER -- 'u'
	CLASS_LOWER_BIT[119] = BIT_ALNUM -- 'w'
	CLASS_LOWER_BIT[120] = BIT_XDIGIT -- 'x'
	CLASS_LOWER_BIT[122] = BIT_ZERO -- 'z'

	CLASS_UPPER_BIT[65] = BIT_ALPHA -- 'A'
	CLASS_UPPER_BIT[67] = BIT_CNTRL -- 'C'
	CLASS_UPPER_BIT[68] = BIT_DIGIT -- 'D'
	CLASS_UPPER_BIT[71] = BIT_GRAPH -- 'G'
	CLASS_UPPER_BIT[76] = BIT_LOWER -- 'L'
	CLASS_UPPER_BIT[80] = BIT_PUNCT -- 'P'
	CLASS_UPPER_BIT[83] = BIT_SPACE -- 'S'
	CLASS_UPPER_BIT[85] = BIT_UPPER -- 'U'
	CLASS_UPPER_BIT[87] = BIT_ALNUM -- 'W'
	CLASS_UPPER_BIT[88] = BIT_XDIGIT -- 'X'
	CLASS_UPPER_BIT[90] = BIT_ZERO -- 'Z'
end

type MatchState = {
	s: string,
	sLen: number,
	pat: string,
	pLen: number,
	matchDepth: number,
	level: number,
	capInit: { number },
	capLen: { number },
	stepsLeft: number,
	timeoutTick: number,
	checkTimeout: (() -> ())?,
}

local function checkStrArg(val: unknown, argIdx: number, fnName: string): string
	if type(val) == "string" then
		return val :: string
	elseif type(val) == "number" then
		return tostring(val)
	end
	hostError(string.format("bad argument #%d to '%s' (string expected, got %s)", argIdx, fnName, typeofFn(val)), 3)
	return ""
end

local function optIntArg(val: unknown, defaultVal: number, argIdx: number, fnName: string): number
	if val == nil then
		return defaultVal
	end
	local n = if type(val) == "number" then val else tonumber(val)
	if n == nil or n ~= n then
		hostError(string.format("bad argument #%d to '%s' (number expected, got %s)", argIdx, fnName, typeofFn(val)), 3)
	end
	local num = n :: number
	return if num < 0 then math.ceil(num) else math.floor(num)
end

local function posRelat(pos: number, len: number): number
	if pos < 0 then
		pos += len + 1
	end
	return if pos >= 0 then pos else 0
end

@native
local function hasNoSpecials(pat: string): boolean
	local pLen = #pat
	for i = 1, pLen do
		local b: number = sb(pat, i) :: number
		if buffer.readu8(SPECIALS_BUF, b) == 1 then
			return false
		end
	end
	return true
end

@native
local function isLiteralPattern(pat: string): boolean
	local pLen = #pat
	if pLen == 0 then
		return false
	end
	for i = 1, pLen do
		local b: number = sb(pat, i) :: number
		if buffer.readu8(SPECIALS_BUF, b) ~= 0 then
			return false
		end
	end
	return true
end

@native
local function consumeStep(ms: MatchState)
	local left = ms.stepsLeft - 1
	if left < 0 then
		hostError("pattern complexity limit exceeded", 0)
	end
	ms.stepsLeft = left
	local tick = ms.timeoutTick + 1
	if tick >= 4096 then
		ms.timeoutTick = 0
		local check = ms.checkTimeout
		if check ~= nil then
			check()
		end
	else
		ms.timeoutTick = tick
	end
end

@native
local function matchClass(c: number, cl: number): boolean
	local lowerBit = CLASS_LOWER_BIT[cl]
	if lowerBit ~= nil then
		return btest(buffer.readu16(CLASS_MASK_BUF, c * 2), lowerBit)
	end
	local upperBit = CLASS_UPPER_BIT[cl]
	if upperBit ~= nil then
		return not btest(buffer.readu16(CLASS_MASK_BUF, c * 2), upperBit)
	end
	return cl == c
end

@native
local function classEnd(ms: MatchState, pPos: number): number
	local pat = ms.pat
	local pLen = ms.pLen
	local c = sb(pat, pPos)
	pPos += 1
	if c == 37 then -- '%'
		if pPos > pLen then
			hostError("malformed pattern (ends with '%')", 0)
		end
		return pPos + 1
	elseif c == 91 then -- '['
		if pPos <= pLen and sb(pat, pPos) == 94 then -- '^'
			pPos += 1
		end
		while true do
			if pPos > pLen then
				hostError("malformed pattern (missing ']')", 0)
			end
			local ch = sb(pat, pPos)
			pPos += 1
			if ch == 37 and pPos <= pLen then
				pPos += 1
			end
			if pPos <= pLen and sb(pat, pPos) == 93 then -- ']'
				return pPos + 1
			end
		end
	end
	return pPos
end

@native
local function matchBracketClass(c: number, pat: string, pPos: number, ecPos: number): boolean
	local sig = true
	local idx = pPos + 1
	if sb(pat, idx) == 94 then -- '^'
		sig = false
		idx += 1
	end
	while idx < ecPos do
		local ch = sb(pat, idx)
		if ch == 37 then -- '%'
			idx += 1
			if matchClass(c, sb(pat, idx)) then
				return sig
			end
		elseif sb(pat, idx + 1) == 45 and idx + 2 < ecPos then -- '-'
			local hi = sb(pat, idx + 2)
			idx += 2
			if ch <= c and c <= hi then
				return sig
			end
		elseif ch == c then
			return sig
		end
		idx += 1
	end
	return not sig
end

@native
local function singleMatch(ms: MatchState, sPos: number, pPos: number, epPos: number): boolean
	if sPos > ms.sLen then
		return false
	end
	local c = sb(ms.s, sPos)
	local pChar = sb(ms.pat, pPos)
	if pChar == 46 then -- '.'
		return true
	elseif pChar == 37 then -- '%'
		return matchClass(c, sb(ms.pat, pPos + 1))
	elseif pChar == 91 then -- '['
		return matchBracketClass(c, ms.pat, pPos, epPos - 1)
	end
	return pChar == c
end

@native
local function matchBalance(ms: MatchState, sPos: number, pPos: number): number?
	if pPos >= ms.pLen then
		hostError("malformed pattern (missing arguments to '%b')", 0)
	end
	local s = ms.s
	local sLen = ms.sLen
	if sPos > sLen then
		return nil
	end
	local b = sb(ms.pat, pPos)
	local e = sb(ms.pat, pPos + 1)
	if sb(s, sPos) ~= b then
		return nil
	end
	local cont = 1
	local cur = sPos + 1
	while cur <= sLen do
		consumeStep(ms)
		local ch = sb(s, cur)
		if ch == e then
			cont -= 1
			if cont == 0 then
				return cur + 1
			end
		elseif ch == b then
			cont += 1
		end
		cur += 1
	end
	return nil
end

local function checkCapture(ms: MatchState, lChar: number): number
	local idx = lChar - 49 -- '1'
	if idx < 0 or idx >= ms.level or ms.capLen[idx + 1] == CAP_UNFINISHED then
		hostError("invalid capture index %" .. tostring(idx + 1), 0)
	end
	return idx + 1
end

local function captureToClose(ms: MatchState): number
	for level = ms.level, 1, -1 do
		if ms.capLen[level] == CAP_UNFINISHED then
			return level
		end
	end
	hostError("invalid pattern capture", 0)
	return 0
end

@native
local function matchCapture(ms: MatchState, sPos: number, lChar: number): number?
	local idx = checkCapture(ms, lChar)
	local len = ms.capLen[idx]
	if ms.sLen - sPos + 1 >= len then
		local initPos = ms.capInit[idx]
		if len == 0 or ssub(ms.s, initPos, initPos + len - 1) == ssub(ms.s, sPos, sPos + len - 1) then
			return sPos + len
		end
	end
	return nil
end

local matchRec: (ms: MatchState, sPos: number, pPos: number) -> number?

@native
local function maxExpand(ms: MatchState, sPos: number, pPos: number, epPos: number): number?
	local i = 0
	while singleMatch(ms, sPos + i, pPos, epPos) do
		consumeStep(ms)
		i += 1
	end
	while i >= 0 do
		consumeStep(ms)
		local res = matchRec(ms, sPos + i, epPos + 1)
		if res ~= nil then
			return res
		end
		i -= 1
	end
	return nil
end

@native
local function minExpand(ms: MatchState, sPos: number, pPos: number, epPos: number): number?
	while true do
		consumeStep(ms)
		local res = matchRec(ms, sPos, epPos + 1)
		if res ~= nil then
			return res
		elseif singleMatch(ms, sPos, pPos, epPos) then
			sPos += 1
		else
			return nil
		end
	end
end

@native
local function startCapture(ms: MatchState, sPos: number, pPos: number, what: number): number?
	local level = ms.level
	if level >= MAX_CAPTURES then
		hostError("too many captures", 0)
	end
	local slot = level + 1
	ms.capInit[slot] = sPos
	ms.capLen[slot] = what
	ms.level = slot
	local res = matchRec(ms, sPos, pPos)
	if res == nil then
		ms.level = level
	end
	return res
end

@native
local function endCapture(ms: MatchState, sPos: number, pPos: number): number?
	local slot = captureToClose(ms)
	ms.capLen[slot] = sPos - ms.capInit[slot]
	local res = matchRec(ms, sPos, pPos)
	if res == nil then
		ms.capLen[slot] = CAP_UNFINISHED
	end
	return res
end

@native
function matchRec(ms: MatchState, sPos: number, pPos: number): number?
	if ms.matchDepth <= 0 then
		hostError("pattern too complex", 0)
	end
	ms.matchDepth -= 1
	consumeStep(ms)

	local pat = ms.pat
	local pLen = ms.pLen
	local res: number? = sPos

	while true do
		if pPos > pLen then
			res = sPos
			break
		end
		local pChar = sb(pat, pPos)
		if pChar == 40 then -- '('
			if sb(pat, pPos + 1) == 41 then -- ')'
				res = startCapture(ms, sPos, pPos + 2, CAP_POSITION)
			else
				res = startCapture(ms, sPos, pPos + 1, CAP_UNFINISHED)
			end
			break
		elseif pChar == 41 then -- ')'
			res = endCapture(ms, sPos, pPos + 1)
			break
		elseif pChar == 36 and pPos == pLen then -- '$' at end
			res = if sPos == ms.sLen + 1 then sPos else nil
			break
		elseif pChar == 37 then -- '%'
			local esc = sb(pat, pPos + 1)
			if esc == 98 then -- '%b'
				local nextS = matchBalance(ms, sPos, pPos + 2)
				if nextS ~= nil then
					sPos = nextS
					pPos += 4
					continue
				end
				res = nil
				break
			elseif esc == 102 then -- '%f'
				pPos += 2
				if pPos > pLen or sb(pat, pPos) ~= 91 then -- '['
					hostError("missing '[' after '%f' in pattern", 0)
				end
				local epPos = classEnd(ms, pPos)
				local prevByte = if sPos <= 1 then 0 else sb(ms.s, sPos - 1)
				local curByte = if sPos > ms.sLen then 0 else sb(ms.s, sPos)
				if
					not matchBracketClass(prevByte, pat, pPos, epPos - 1)
					and matchBracketClass(curByte, pat, pPos, epPos - 1)
				then
					pPos = epPos
					continue
				end
				res = nil
				break
			elseif esc ~= nil and esc >= 48 and esc <= 57 then -- '%0'-'%9'
				local nextS = matchCapture(ms, sPos, esc)
				if nextS ~= nil then
					sPos = nextS
					pPos += 2
					continue
				end
				res = nil
				break
			end
		end

		local epPos = classEnd(ms, pPos)
		local suffix = if epPos <= pLen then sb(pat, epPos) else 0
		if not singleMatch(ms, sPos, pPos, epPos) then
			if suffix == 42 or suffix == 63 or suffix == 45 then -- '*', '?', '-'
				pPos = epPos + 1
				continue
			end
			res = nil
			break
		else
			if suffix == 63 then -- '?'
				local subRes = matchRec(ms, sPos + 1, epPos + 1)
				if subRes ~= nil then
					res = subRes
					break
				end
				pPos = epPos + 1
				continue
			elseif suffix == 43 then -- '+'
				res = maxExpand(ms, sPos + 1, pPos, epPos)
				break
			elseif suffix == 42 then -- '*'
				res = maxExpand(ms, sPos, pPos, epPos)
				break
			elseif suffix == 45 then -- '-'
				res = minExpand(ms, sPos, pPos, epPos)
				break
			else
				sPos += 1
				pPos = epPos
				continue
			end
		end
	end

	ms.matchDepth += 1
	return res
end

local function newMatchState(s: string, pat: string, budget: PatternBudget?): MatchState
	return {
		s = s,
		sLen = #s,
		pat = pat,
		pLen = #pat,
		matchDepth = MAX_CALLS,
		level = 0,
		capInit = table.create(MAX_CAPTURES, 0),
		capLen = table.create(MAX_CAPTURES, 0),
		stepsLeft = if budget ~= nil and budget.maxPatternSteps ~= nil
			then budget.maxPatternSteps
			else DEFAULT_MAX_STEPS,
		timeoutTick = 0,
		checkTimeout = if budget ~= nil then budget.checkTimeout else nil,
	}
end

local function resetMatchState(ms: MatchState, budget: PatternBudget?)
	ms.level = 0
	ms.matchDepth = MAX_CALLS
	ms.stepsLeft = if budget ~= nil and budget.maxPatternSteps ~= nil then budget.maxPatternSteps else DEFAULT_MAX_STEPS
	ms.timeoutTick = 0
end

local function getOneCapture(ms: MatchState, idx0: number, sPos: number, ePos: number): string | number
	if idx0 >= ms.level then
		if idx0 == 0 then
			return if ePos <= sPos then "" else ssub(ms.s, sPos, ePos - 1)
		end
		hostError("invalid capture index", 0)
	end
	local slot = idx0 + 1
	local len = ms.capLen[slot]
	if len == CAP_UNFINISHED then
		hostError("unfinished capture", 0)
	elseif len == CAP_POSITION then
		return ms.capInit[slot]
	end
	local initPos = ms.capInit[slot]
	if len == 0 then
		return ""
	end
	return ssub(ms.s, initPos, initPos + len - 1)
end

local function pushCaptures(ms: MatchState, sPos: number?, ePos: number?): ...any
	local nlevels = if ms.level == 0 and sPos ~= nil then 1 else ms.level
	if nlevels == 0 then
		return
	elseif nlevels == 1 then
		return getOneCapture(ms, 0, sPos or 1, ePos or 1)
	end
	local out = table.create(nlevels)
	local sIdx = sPos or 1
	local eIdx = ePos or 1
	for i = 0, nlevels - 1 do
		out[i + 1] = getOneCapture(ms, i, sIdx, eIdx)
	end
	return table.unpack(out, 1, nlevels)
end

local function checkPatternBudgetLen(patStr: string, budget: PatternBudget?)
	if budget ~= nil and budget.maxPatternLength ~= nil and #patStr > budget.maxPatternLength then
		hostError("pattern length limit exceeded", 3)
	end
end

local function findOrMatchAux(
	isFind: boolean,
	sVal: unknown,
	patVal: unknown,
	initVal: unknown?,
	plainVal: unknown?,
	budget: PatternBudget?
): ...any
	local fnName = if isFind then "find" else "match"
	local sStr = checkStrArg(sVal, 1, fnName)
	local patStr = checkStrArg(patVal, 2, fnName)
	checkPatternBudgetLen(patStr, budget)
	local sLen = #sStr
	local init = posRelat(optIntArg(initVal, 1, 3, fnName), sLen)
	if init < 1 then
		init = 1
	elseif init > sLen + 1 then
		return nil
	end

	if isFind and ((plainVal ~= nil and plainVal ~= false) or hasNoSpecials(patStr)) then
		return sfind(sStr, patStr, init, true)
	elseif not isFind and isLiteralPattern(patStr) then
		local found = sfind(sStr, patStr, init, true)
		if found ~= nil then
			return patStr
		end
		return nil
	end

	local anchor = sb(patStr, 1) == 94 -- '^'
	local matchPat = if anchor then ssub(patStr, 2) else patStr
	local ms = newMatchState(sStr, matchPat, budget)
	local s1 = init
	while s1 <= sLen + 1 do
		ms.level = 0
		ms.matchDepth = MAX_CALLS
		local res = matchRec(ms, s1, 1)
		if res ~= nil then
			if isFind then
				return s1, res - 1, pushCaptures(ms, nil, nil)
			end
			return pushCaptures(ms, s1, res)
		end
		if anchor then
			break
		end
		s1 += 1
		consumeStep(ms)
	end
	return nil
end

local function find(
	sVal: unknown,
	patVal: unknown,
	initVal: unknown?,
	plainVal: unknown?,
	budget: PatternBudget?
): ...any
	return findOrMatchAux(true, sVal, patVal, initVal, plainVal, budget)
end

local function match(sVal: unknown, patVal: unknown, initVal: unknown?, budget: PatternBudget?): ...any
	return findOrMatchAux(false, sVal, patVal, initVal, nil, budget)
end

local function gmatch(sVal: unknown, patVal: unknown, budget: PatternBudget?): () -> ...any
	local sStr = checkStrArg(sVal, 1, "gmatch")
	local patStr = checkStrArg(patVal, 2, "gmatch")
	checkPatternBudgetLen(patStr, budget)

	local curPos = 1
	local sLen = #sStr
	if isLiteralPattern(patStr) then
		return function(): ...any
			if curPos > sLen then
				return nil
			end
			local mStart, mEnd = sfind(sStr, patStr, curPos, true)
			if mStart == nil then
				curPos = sLen + 2
				return nil
			end
			curPos = (mEnd :: number) + 1
			return patStr
		end
	end

	local ms = newMatchState(sStr, patStr, budget)
	return function(): ...any
		local pos = curPos
		resetMatchState(ms, budget)
		while pos <= sLen + 1 do
			ms.level = 0
			ms.matchDepth = MAX_CALLS
			local ePos = matchRec(ms, pos, 1)
			if ePos ~= nil then
				local newStart = ePos
				if ePos == pos then
					newStart += 1
				end
				curPos = newStart
				return pushCaptures(ms, pos, ePos)
			end
			pos += 1
			consumeStep(ms)
		end
		curPos = sLen + 2
		return nil
	end
end

local function pushSubOut(
	parts: { string },
	partCount: number,
	outBytes: number,
	piece: string,
	maxStr: number?,
	chargeMemory: ((number) -> ())?
): (number, number)
	local pieceLen = #piece
	if pieceLen == 0 then
		return partCount, outBytes
	end
	local nextBytes = outBytes + pieceLen
	if maxStr ~= nil and nextBytes > maxStr then
		hostError("string length limit exceeded", 0)
	end
	if chargeMemory ~= nil then
		chargeMemory(pieceLen)
	end
	partCount += 1
	parts[partCount] = piece
	return partCount, nextBytes
end

local function addStrRepl(
	ms: MatchState,
	replStr: string,
	sPos: number,
	ePos: number,
	parts: { string },
	partCount: number,
	outBytes: number,
	maxStr: number?,
	chargeMemory: ((number) -> ())?
): (number, number)
	local rLen = #replStr
	local i = 1
	local litStart = 1
	while i <= rLen do
		if sb(replStr, i) ~= 37 then -- '%'
			i += 1
		else
			if i > litStart then
				partCount, outBytes =
					pushSubOut(parts, partCount, outBytes, ssub(replStr, litStart, i - 1), maxStr, chargeMemory)
			end
			i += 1
			local ch = sb(replStr, i)
			if ch == nil or ch < 48 or ch > 57 then
				if ch ~= 37 then
					hostError("invalid use of '%' in replacement string", 0)
				end
				partCount, outBytes = pushSubOut(parts, partCount, outBytes, "%", maxStr, chargeMemory)
			elseif ch == 48 then -- '0'
				local seg = if ePos > sPos then ssub(ms.s, sPos, ePos - 1) else ""
				partCount, outBytes = pushSubOut(parts, partCount, outBytes, seg, maxStr, chargeMemory)
			else
				local capVal = getOneCapture(ms, ch - 49, sPos, ePos)
				local capStr = if type(capVal) == "string" then capVal :: string else tostring(capVal)
				partCount, outBytes = pushSubOut(parts, partCount, outBytes, capStr, maxStr, chargeMemory)
			end
			i += 1
			litStart = i
		end
	end
	if litStart <= rLen then
		partCount, outBytes =
			pushSubOut(parts, partCount, outBytes, ssub(replStr, litStart, rLen), maxStr, chargeMemory)
	end
	return partCount, outBytes
end

local function addValueRepl(
	ms: MatchState,
	replType: string,
	replVal: unknown,
	replStr: string,
	plainRepl: boolean,
	sPos: number,
	ePos: number,
	parts: { string },
	partCount: number,
	outBytes: number,
	maxStr: number?,
	chargeMemory: ((number) -> ())?
): (number, number)
	if replType == "string" or replType == "number" then
		if plainRepl then
			return pushSubOut(parts, partCount, outBytes, replStr, maxStr, chargeMemory)
		end
		return addStrRepl(ms, replStr, sPos, ePos, parts, partCount, outBytes, maxStr, chargeMemory)
	end

	local res: unknown
	if replType == "function" then
		res = (replVal :: (...any) -> any)(pushCaptures(ms, sPos, ePos))
	else -- table
		local key = getOneCapture(ms, 0, sPos, ePos)
		res = (replVal :: { [any]: any })[key]
	end
	local resStr: string
	if not res then
		resStr = if ePos > sPos then ssub(ms.s, sPos, ePos - 1) else ""
	elseif type(res) == "string" then
		resStr = res :: string
	elseif type(res) == "number" then
		resStr = tostring(res)
	else
		hostError("invalid replacement value (a " .. typeofFn(res) .. ")", 0)
	end
	return pushSubOut(parts, partCount, outBytes, resStr, maxStr, chargeMemory)
end

local function gsub(
	sVal: unknown,
	patVal: unknown,
	replVal: unknown,
	nVal: unknown?,
	budget: PatternBudget?
): (string, number)
	local sStr = checkStrArg(sVal, 1, "gsub")
	local patStr = checkStrArg(patVal, 2, "gsub")
	local replType = type(replVal)
	if replType ~= "number" and replType ~= "string" and replType ~= "function" and replType ~= "table" then
		hostError(
			string.format("bad argument #3 to 'gsub' (string/function/table expected, got %s)", typeofFn(replVal)),
			3
		)
	end
	checkPatternBudgetLen(patStr, budget)

	local sLen = #sStr
	local maxS = optIntArg(nVal, sLen + 1, 4, "gsub")
	local maxStr = if budget ~= nil then budget.maxStringLength else nil
	local chargeMemory = if budget ~= nil then budget.chargeMemory else nil

	local replStr = if replType == "string"
		then replVal :: string
		elseif replType == "number" then tostring(replVal)
		else ""
	local plainRepl = (replType == "string" or replType == "number") and sfind(replStr, "%", 1, true) == nil

	local anchor = sb(patStr, 1) == 94 -- '^'
	local matchPat = if anchor then ssub(patStr, 2) else patStr
	local ms = newMatchState(sStr, matchPat, budget)

	local parts: { string } = {}
	local partCount = 0
	local outBytes = 0
	local count = 0
	local srcPos = 1

	if not anchor and isLiteralPattern(matchPat) then
		local patLen = #matchPat
		local s1 = srcPos
		while count < maxS and s1 <= sLen do
			consumeStep(ms)
			local mStart = sfind(sStr, matchPat, s1, true)
			if mStart == nil then
				break
			end
			count += 1
			if mStart > s1 then
				partCount, outBytes =
					pushSubOut(parts, partCount, outBytes, ssub(sStr, s1, mStart - 1), maxStr, chargeMemory)
			end
			partCount, outBytes = addValueRepl(
				ms,
				replType,
				replVal,
				replStr,
				plainRepl,
				mStart,
				mStart + patLen,
				parts,
				partCount,
				outBytes,
				maxStr,
				chargeMemory
			)
			s1 = mStart + patLen
		end
		srcPos = s1
	else
		while count < maxS do
			ms.level = 0
			ms.matchDepth = MAX_CALLS
			local ePos = matchRec(ms, srcPos, 1)
			if ePos ~= nil then
				count += 1
				partCount, outBytes = addValueRepl(
					ms,
					replType,
					replVal,
					replStr,
					plainRepl,
					srcPos,
					ePos,
					parts,
					partCount,
					outBytes,
					maxStr,
					chargeMemory
				)
			end
			if ePos ~= nil and ePos > srcPos then
				srcPos = ePos
			elseif srcPos <= sLen then
				partCount, outBytes =
					pushSubOut(parts, partCount, outBytes, ssub(sStr, srcPos, srcPos), maxStr, chargeMemory)
				srcPos += 1
			else
				break
			end
			if anchor then
				break
			end
			consumeStep(ms)
		end
	end

	if srcPos <= sLen then
		partCount, outBytes = pushSubOut(parts, partCount, outBytes, ssub(sStr, srcPos, sLen), maxStr, chargeMemory)
	end
	if partCount == 0 then
		return "", count
	elseif partCount == 1 then
		return parts[1], count
	end
	return table.concat(parts), count
end

local chunkPrefix = ""
do
	local _, sample = pcall(function()
		error("@", 1)
	end)
	chunkPrefix = string.match(tostring(sample), "^(.*):%d+: @$") or ""
end

return table.freeze({
	find = find,
	match = match,
	gmatch = gmatch,
	gsub = gsub,
	chunkPrefix = chunkPrefix,
})
