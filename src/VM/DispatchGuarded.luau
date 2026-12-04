--!strict
-- Guarded @native register-VM dispatch for limits, resource caps, and debug hooks.
-- Upstream Luau is MIT licensed. See ../../LICENSE.md and ../../UPSTREAM.json.
local BytecodeDefs = require("../BytecodeDefs")
local Fastcalls = require("./Fastcalls")
local RuntimeEnv = require("./RuntimeEnv")
local Verifier = require("./Verifier")

type PredecodedProto = RuntimeEnv.PredecodedProto
type ModuleContext = RuntimeEnv.ModuleContext
type ClosureMeta = RuntimeEnv.ClosureMeta
type FrameState = RuntimeEnv.FrameState
type ThreadState = RuntimeEnv.ThreadState

export type GuardBridge = {
	stackOverflowMsg: (ctx: ModuleContext) -> string,
	ensureTimeoutClock: (ctx: ModuleContext) -> number,
	getPredecoded: (ctx: ModuleContext, proto: any) -> PredecodedProto,
	closeUpvals: (frame: FrameState, fromReg: number) -> (),
	spawnChildClosure: (frame: FrameState, pc: number, a: number, childFid: number, isDupClosure: boolean?) -> number,
	execCall: (tstate: ThreadState, frame: FrameState, a: number, b: number, nresults: number) -> (),
	execForGLoopSlow: (frame: FrameState, pc: number, a: number, nvars: number, targetPc: number) -> number,
	execForGPrep: (frame: FrameState, op: number, a: number, targetPc: number) -> number,
	execForNPrep: (frame: FrameState, pc: number, a: number, skipPc: number) -> number,
	execConcat: (
		stack: { [number]: any },
		a: number,
		b: number,
		c: number,
		maxStrLen: number?,
		ctx: ModuleContext?
	) -> (),
	resolveNamecall: (meta: ClosureMeta, obj: any, methodName: any) -> any,
	stepColdOpcode: (frame: FrameState, pc: number, op: number, a: number) -> number,
	pushCalleeFrame: (
		tstate: ThreadState,
		callerFrame: FrameState,
		callerStack: { [number]: any },
		a: number,
		b: number,
		fn: (...any) -> ...any,
		meta: ClosureMeta
	) -> FrameState,
	pushInVmPcallFrame: (
		tstate: ThreadState,
		callerFrame: FrameState,
		callerStack: { [number]: any },
		a: number,
		callArgs: number,
		nresults: number,
		returnPc: number,
		argFn: (...any) -> ...any,
		argMeta: ClosureMeta
	) -> FrameState,
	returnFromPcallFrame: (
		tstate: ThreadState,
		calleeFrame: FrameState,
		calleeStack: { [number]: any },
		retA: number,
		retB: number,
		pcallCf: FrameState
	) -> FrameState,
	popCalleeAndCopyReturns: (
		tstate: ThreadState,
		calleeFrame: FrameState,
		calleeStack: { [number]: any },
		retA: number,
		retB: number
	) -> FrameState,
	unpackAndReleaseEntryFrame: (
		tstate: ThreadState,
		frame: FrameState,
		stack: { [number]: any },
		a: number,
		b: number
	) -> ...any,
	unwindFrames: (tstate: ThreadState, targetDepth: number, co: thread?) -> (),
	popCFrame: (tstate: ThreadState, savedDepth: number, cf: FrameState) -> (),
}

-- Dense remapped VM opcodes (Tier 0..5); verified against `RuntimeEnv.VOP`.
local VOP_MOVE = 0
local VOP_LOADN = 1
local VOP_LOADK = 2
local VOP_ADDK = 3
local VOP_SUBK = 4
local VOP_MULK = 5
local VOP_MODK = 6
local VOP_FORNLOOP = 7
local VOP_GETTABLEKS = 8
local VOP_SETTABLEKS = 9
local VOP_CALL = 10
local VOP_NAMECALL_CALL = 11
local VOP_GETTABLEKS_CALL = 12
local VOP_GETIMPORT_CALL = 13
local VOP_RETURN = 14
local VOP_ADD = 15
local VOP_SUB = 16
local VOP_MUL = 17
local VOP_MOD = 18
local VOP_JUMPIFNOT = 19
local VOP_JUMPIF = 20
local VOP_JUMP = 21
local VOP_JUMPBACK = 22
local VOP_JUMPIFLT = 23
local VOP_JUMPIFLE = 24
local VOP_JUMPIFEQ = 25
local VOP_JUMPIFNOTEQ = 26
local VOP_JUMPIFNOTLE = 27
local VOP_GETIMPORT = 29
local VOP_GETTABLE = 30
local VOP_SETTABLE = 31
local VOP_GETTABLEN = 32
local VOP_SETTABLEN = 33
local VOP_GETUPVAL = 34
local VOP_SETUPVAL = 35
local VOP_GETGLOBAL = 36
local VOP_SETGLOBAL = 37
local VOP_NAMECALL = 38
local VOP_FASTCALL1 = 39
local VOP_FASTCALL2 = 40
local VOP_FASTCALL2K = 41
local VOP_FASTCALL3 = 42
local VOP_FASTCALL = 43
local VOP_NEWCLOSURE = 44
local VOP_CLOSEUPVALS = 46
local VOP_FORGLOOP = 47
local VOP_DUPTABLE = 48
local VOP_NEWTABLE = 49
local VOP_SETLIST = 50
local VOP_FORNPREP = 51
local VOP_FORGPREP = 52
local VOP_FASTPCALL = 53
local VOP_LOADNIL = 54
local VOP_LOADB = 55
local VOP_DIV = 56
local VOP_POW = 57
local VOP_IDIV = 58
local VOP_DIVK = 59
local VOP_POWK = 60
local VOP_IDIVK = 61
local VOP_AND = 62
local VOP_OR = 63
local VOP_ANDK = 64
local VOP_NOT = 66
local VOP_MINUS = 67
local VOP_LENGTH = 68
local VOP_CONCAT = 69
local VOP_PREPVARARGS = 70
local VOP_JUMPXEQKNIL = 71
local VOP_JUMPXEQKB = 72
local VOP_JUMPXEQKN = 73
local VOP_JUMPXEQKS = 74
local VOP_GETVARARGS = 77

local LBF_MATH_ABS = 2
local LBF_MATH_CEIL = 7
local LBF_MATH_COS = 9
local LBF_MATH_FLOOR = 12
local LBF_MATH_MAX = 18
local LBF_MATH_MIN = 19
local LBF_MATH_SIN = 24
local LBF_MATH_SQRT = 25
local LBF_BIT32_BAND = 29
local LBF_BIT32_BNOT = 30
local LBF_BIT32_BOR = 31
local LBF_BIT32_BXOR = 32
local LBF_BIT32_BTEST = 33
local LBF_BIT32_LSHIFT = 36
local LBF_BIT32_RSHIFT = 39
local LBF_TYPE = 40
local LBF_STRING_BYTE = 41
local LBF_STRING_LEN = 43
local LBF_TYPEOF = 44
local LBF_STRING_SUB = 45
local LBF_MATH_CLAMP = 46
local LBF_MATH_SIGN = 47
local LBF_MATH_ROUND = 48
local LBF_RAWEQUAL = 51
local LBF_TABLE_INSERT = 52
local LBF_SELECT_VARARG = 57
local LBF_GETMETATABLE = 60
local LBF_SETMETATABLE = 61
local LBF_TONUMBER = 62
local LBF_TOSTRING = 63
local LBF_TABLE_CREATE = 133

do
	local VOP = RuntimeEnv.VOP
	local Builtins = BytecodeDefs.Builtins
	assert(
		VOP.MOVE == VOP_MOVE
			and VOP.LOADN == VOP_LOADN
			and VOP.LOADK == VOP_LOADK
			and VOP.ADDK == VOP_ADDK
			and VOP.SUBK == VOP_SUBK
			and VOP.MULK == VOP_MULK
			and VOP.MODK == VOP_MODK
			and VOP.FORNLOOP == VOP_FORNLOOP
			and VOP.GETTABLEKS == VOP_GETTABLEKS
			and VOP.SETTABLEKS == VOP_SETTABLEKS
			and VOP.CALL == VOP_CALL
			and VOP.NAMECALL_CALL == VOP_NAMECALL_CALL
			and VOP.GETTABLEKS_CALL == VOP_GETTABLEKS_CALL
			and VOP.GETIMPORT_CALL == VOP_GETIMPORT_CALL
			and VOP.RETURN == VOP_RETURN
			and VOP.ADD == VOP_ADD
			and VOP.SUB == VOP_SUB
			and VOP.MUL == VOP_MUL
			and VOP.MOD == VOP_MOD
			and VOP.JUMPIFNOT == VOP_JUMPIFNOT
			and VOP.JUMPIF == VOP_JUMPIF
			and VOP.JUMP == VOP_JUMP
			and VOP.JUMPBACK == VOP_JUMPBACK
			and VOP.JUMPIFLT == VOP_JUMPIFLT
			and VOP.JUMPIFLE == VOP_JUMPIFLE
			and VOP.JUMPIFEQ == VOP_JUMPIFEQ
			and VOP.JUMPIFNOTEQ == VOP_JUMPIFNOTEQ
			and VOP.JUMPIFNOTLE == VOP_JUMPIFNOTLE
			and VOP.GETIMPORT == VOP_GETIMPORT
			and VOP.GETTABLE == VOP_GETTABLE
			and VOP.SETTABLE == VOP_SETTABLE
			and VOP.GETTABLEN == VOP_GETTABLEN
			and VOP.SETTABLEN == VOP_SETTABLEN
			and VOP.GETUPVAL == VOP_GETUPVAL
			and VOP.SETUPVAL == VOP_SETUPVAL
			and VOP.GETGLOBAL == VOP_GETGLOBAL
			and VOP.SETGLOBAL == VOP_SETGLOBAL
			and VOP.NAMECALL == VOP_NAMECALL
			and VOP.FASTCALL1 == VOP_FASTCALL1
			and VOP.FASTCALL2 == VOP_FASTCALL2
			and VOP.FASTCALL2K == VOP_FASTCALL2K
			and VOP.FASTCALL3 == VOP_FASTCALL3
			and VOP.FASTCALL == VOP_FASTCALL
			and VOP.NEWCLOSURE == VOP_NEWCLOSURE
			and VOP.CLOSEUPVALS == VOP_CLOSEUPVALS
			and VOP.FORGLOOP == VOP_FORGLOOP
			and VOP.DUPTABLE == VOP_DUPTABLE
			and VOP.NEWTABLE == VOP_NEWTABLE
			and VOP.SETLIST == VOP_SETLIST
			and VOP.FORNPREP == VOP_FORNPREP
			and VOP.FORGPREP == VOP_FORGPREP
			and VOP.FASTPCALL == VOP_FASTPCALL
			and VOP.LOADNIL == VOP_LOADNIL
			and VOP.LOADB == VOP_LOADB
			and VOP.DIV == VOP_DIV
			and VOP.POW == VOP_POW
			and VOP.IDIV == VOP_IDIV
			and VOP.DIVK == VOP_DIVK
			and VOP.POWK == VOP_POWK
			and VOP.IDIVK == VOP_IDIVK
			and VOP.AND == VOP_AND
			and VOP.OR == VOP_OR
			and VOP.ANDK == VOP_ANDK
			and VOP.NOT == VOP_NOT
			and VOP.MINUS == VOP_MINUS
			and VOP.LENGTH == VOP_LENGTH
			and VOP.CONCAT == VOP_CONCAT
			and VOP.PREPVARARGS == VOP_PREPVARARGS
			and VOP.JUMPXEQKNIL == VOP_JUMPXEQKNIL
			and VOP.JUMPXEQKB == VOP_JUMPXEQKB
			and VOP.JUMPXEQKN == VOP_JUMPXEQKN
			and VOP.JUMPXEQKS == VOP_JUMPXEQKS
			and VOP.GETVARARGS == VOP_GETVARARGS,
		"DispatchGuarded VOP mismatch"
	)
	assert(
		Builtins.LBF_MATH_ABS == LBF_MATH_ABS
			and Builtins.LBF_MATH_CEIL == LBF_MATH_CEIL
			and Builtins.LBF_MATH_COS == LBF_MATH_COS
			and Builtins.LBF_MATH_FLOOR == LBF_MATH_FLOOR
			and Builtins.LBF_MATH_MAX == LBF_MATH_MAX
			and Builtins.LBF_MATH_MIN == LBF_MATH_MIN
			and Builtins.LBF_MATH_SIN == LBF_MATH_SIN
			and Builtins.LBF_MATH_SQRT == LBF_MATH_SQRT
			and Builtins.LBF_BIT32_BAND == LBF_BIT32_BAND
			and Builtins.LBF_BIT32_BNOT == LBF_BIT32_BNOT
			and Builtins.LBF_BIT32_BOR == LBF_BIT32_BOR
			and Builtins.LBF_BIT32_BXOR == LBF_BIT32_BXOR
			and Builtins.LBF_BIT32_BTEST == LBF_BIT32_BTEST
			and Builtins.LBF_BIT32_LSHIFT == LBF_BIT32_LSHIFT
			and Builtins.LBF_BIT32_RSHIFT == LBF_BIT32_RSHIFT
			and Builtins.LBF_TYPE == LBF_TYPE
			and Builtins.LBF_STRING_BYTE == LBF_STRING_BYTE
			and Builtins.LBF_STRING_LEN == LBF_STRING_LEN
			and Builtins.LBF_TYPEOF == LBF_TYPEOF
			and Builtins.LBF_STRING_SUB == LBF_STRING_SUB
			and Builtins.LBF_MATH_CLAMP == LBF_MATH_CLAMP
			and Builtins.LBF_MATH_SIGN == LBF_MATH_SIGN
			and Builtins.LBF_MATH_ROUND == LBF_MATH_ROUND
			and Builtins.LBF_RAWEQUAL == LBF_RAWEQUAL
			and Builtins.LBF_TABLE_INSERT == LBF_TABLE_INSERT
			and Builtins.LBF_SELECT_VARARG == LBF_SELECT_VARARG
			and Builtins.LBF_GETMETATABLE == LBF_GETMETATABLE
			and Builtins.LBF_SETMETATABLE == LBF_SETMETATABLE
			and Builtins.LBF_TONUMBER == LBF_TONUMBER
			and Builtins.LBF_TOSTRING == LBF_TOSTRING
			and Builtins.LBF_TABLE_CREATE == LBF_TABLE_CREATE,
		"DispatchGuarded builtin mismatch"
	)
	local _, sample = pcall(function()
		error("@", 1)
	end)
	local s = tostring(sample)
	local pfx = string.match(s, "^(.*):%d+: @$") or ""
	RuntimeEnv.registerVmChunkPrefix(pfx)
end

local EMPTY_VARARGS = table.freeze({}) :: { any }
local MAX_ACTIVE_STACK_SLOTS = 1_000_000
local typeofFn: (any) -> string = (typeof or type) :: any
local closureMeta = RuntimeEnv.closureMeta
local HOST_WRAPPERS = RuntimeEnv.HOST_WRAPPERS
local wrapExtractedValue = RuntimeEnv.wrapExtractedValue
local chargeMemory = RuntimeEnv.chargeMemory
local isReadOnlyProxy = RuntimeEnv.isReadOnlyProxy
local ROOT_BIT_PCALL = RuntimeEnv.ROOT_BIT_PCALL
local SAFE_INVALIDATION_KEYS = RuntimeEnv.SAFE_INVALIDATION_KEYS
local hostError = RuntimeEnv.hostError
local vmError = RuntimeEnv.vmError
local hostPcall = RuntimeEnv.hostPcall
local hostNext = RuntimeEnv.hostNext
local vmNext = RuntimeEnv.vmNext
local resolveShadowedInstanceMethod = RuntimeEnv.resolveShadowedInstanceMethod
local inext = Fastcalls.inext
local execFastcallOp = Fastcalls.execFastcallOp
local getActiveCalls = RuntimeEnv.getActiveCalls
local addActiveCall = RuntimeEnv.addActiveCall
local getLineForPc = RuntimeEnv.getLineForPc
local invalidateEnvRoot = RuntimeEnv.invalidateEnvRoot
local invalidateEnvAll = RuntimeEnv.invalidateEnvAll
local isTrackedEnv = RuntimeEnv.isTrackedEnv
local recordLockedMetatable = RuntimeEnv.recordLockedMetatable
local buildDebugFrameInfo = RuntimeEnv.buildDebugFrameInfo
local resolveGetImportSlow = RuntimeEnv.resolveGetImportSlow
local cloneDuptableSeed = Verifier.cloneDuptableSeed

local function createRunner(bridge: GuardBridge)
	local stackOverflowMsg = bridge.stackOverflowMsg
	local ensureTimeoutClock = bridge.ensureTimeoutClock
	local getPredecoded = bridge.getPredecoded
	local closeUpvals = bridge.closeUpvals
	local spawnChildClosure = bridge.spawnChildClosure
	local execCall = bridge.execCall
	local execForGLoopSlow = bridge.execForGLoopSlow
	local execForGPrep = bridge.execForGPrep
	local execForNPrep = bridge.execForNPrep
	local execConcat = bridge.execConcat
	local resolveNamecall = bridge.resolveNamecall
	local stepColdOpcode = bridge.stepColdOpcode
	local pushCalleeFrame = bridge.pushCalleeFrame
	local pushInVmPcallFrame = bridge.pushInVmPcallFrame
	local returnFromPcallFrame = bridge.returnFromPcallFrame
	local popCalleeAndCopyReturns = bridge.popCalleeAndCopyReturns
	local unpackAndReleaseEntryFrame = bridge.unpackAndReleaseEntryFrame
	local unwindFrames = bridge.unwindFrames
	local popCFrame = bridge.popCFrame

	@native
	local function computeCheckThreshold(ctx: ModuleContext): number
		local insnLimit = ctx.insnLimit or math.huge
		if ctx.timeout ~= nil or ctx.interrupt ~= nil then
			local ni = ctx.nextInterrupt
			if ni < insnLimit + 1 then
				return ni
			end
		end
		return insnLimit + 1
	end

	local function checkBudgetSlow(ctx: ModuleContext, frame: FrameState, pc: number, checkIntr: boolean)
		if ctx.interrupted then
			frame.pc = pc
			error(ctx.budgetAbortErr or "execution interrupted", 0)
		end
		local count = ctx.insnCount
		local limit = ctx.insnLimit
		if limit and count > limit then
			frame.pc = pc
			error("instruction limit exceeded", 0)
		end
		if checkIntr and count >= ctx.nextInterrupt then
			ctx.nextInterrupt = count + ctx.interruptInterval
			local timeout = ctx.timeout
			if timeout ~= nil and (os.clock() - ensureTimeoutClock(ctx)) > timeout then
				frame.pc = pc
				error("execution timeout exceeded", 0)
			end
			local intr = ctx.interrupt
			if intr then
				frame.pc = pc
				local okIntr, intrRes = hostPcall(intr)
				if not okIntr then
					ctx.interrupted = true
					ctx.budgetAbortErr = intrRes
					error(intrRes, 0)
				elseif intrRes == false then
					ctx.interrupted = true
					ctx.budgetAbortErr = "execution interrupted"
					error("execution interrupted", 0)
				end
			end
		end
	end

	@native
	local function reloadBudget(
		ctx: ModuleContext,
		frame: FrameState,
		pc: number,
		curInsnCount: number,
		checkIntr: boolean
	): (number, number)
		ctx.insnCount = curInsnCount
		frame.pc = pc
		checkBudgetSlow(ctx, frame, pc, checkIntr)
		return ctx.insnCount, computeCheckThreshold(ctx)
	end

	@native
	local function syncAfterExternal(
		ctx: ModuleContext,
		frame: FrameState,
		pc: number,
		checkThreshold: number
	): (number, number)
		local afterCount = ctx.insnCount
		if ctx.interrupted or afterCount >= checkThreshold then
			return reloadBudget(ctx, frame, pc, afterCount, true)
		end
		return afterCount, checkThreshold
	end

	local function fireOnCallHook(
		ctx: ModuleContext,
		frame: FrameState,
		depth: number,
		pc: number,
		hasLimits: boolean,
		insnCount: number,
		checkThreshold: number
	): (number, number)
		local onCallHook = ctx.onCall
		if onCallHook then
			if hasLimits then
				ctx.insnCount = insnCount
			end
			onCallHook(buildDebugFrameInfo(frame, depth, pc))
			if hasLimits then
				return ctx.insnCount, computeCheckThreshold(ctx)
			end
		end
		return insnCount, checkThreshold
	end

	local function fireOnLineHook(
		ctx: ModuleContext,
		frame: FrameState,
		depth: number,
		pc: number,
		hasLimits: boolean,
		insnCount: number,
		checkThreshold: number
	): (number, number)
		frame.pc = pc
		local line = getLineForPc(frame.meta.proto, pc)
		if line > 0 and line ~= frame.lastLine then
			frame.lastLine = line
			local onLineHook = ctx.onLine
			if onLineHook then
				if hasLimits then
					ctx.insnCount = insnCount
				end
				onLineHook(line, buildDebugFrameInfo(frame, depth, pc))
				if hasLimits then
					return ctx.insnCount, computeCheckThreshold(ctx)
				end
			end
		end
		return insnCount, checkThreshold
	end

	@native
	local function execArithSlow(
		ctx: ModuleContext,
		frame: FrameState,
		pc: number,
		op: number,
		lhs: any,
		rhs: any,
		hasLimits: boolean,
		insnCount: number,
		checkThreshold: number
	): (any, number, number)
		frame.pc = pc
		if hasLimits then
			ctx.insnCount = insnCount
		end
		local res: any
		if op == VOP_ADDK or op == VOP_ADD then
			res = lhs + rhs
		elseif op == VOP_SUBK or op == VOP_SUB then
			res = lhs - rhs
		elseif op == VOP_MULK or op == VOP_MUL then
			res = lhs * rhs
		elseif op == VOP_MODK or op == VOP_MOD then
			res = lhs % rhs
		elseif op == VOP_DIV or op == VOP_DIVK then
			res = lhs / rhs
		elseif op == VOP_IDIV or op == VOP_IDIVK then
			res = lhs // rhs
		elseif op == VOP_POW then
			res = lhs ^ rhs
		elseif op == VOP_POWK then
			res = if rhs == 0.5 and type(lhs) == "number" then math.sqrt(lhs) else lhs ^ rhs
		elseif op == VOP_MINUS then
			res = -lhs
		else -- VOP_LENGTH
			res = #lhs
		end
		if hasLimits and (ctx.insnCount ~= insnCount or ctx.interrupted) then
			insnCount, checkThreshold = syncAfterExternal(ctx, frame, pc, checkThreshold)
		end
		return res, insnCount, checkThreshold
	end

	@native
	local function execCompareSlow(
		ctx: ModuleContext,
		frame: FrameState,
		pc: number,
		op: number,
		lhs: any,
		rhs: any,
		hasLimits: boolean,
		insnCount: number,
		checkThreshold: number
	): (boolean, number, number)
		frame.pc = pc
		if hasLimits then
			ctx.insnCount = insnCount
		end
		local taken: boolean
		if op <= 25 then
			if op == VOP_JUMPIFLT then
				taken = lhs < rhs
			elseif op == VOP_JUMPIFLE then
				taken = lhs <= rhs
			else -- VOP_JUMPIFEQ
				taken = lhs == rhs
			end
		else
			if op == VOP_JUMPIFNOTEQ then
				taken = lhs ~= rhs
			elseif op == VOP_JUMPIFNOTLE then
				taken = not (lhs <= rhs)
			else -- VOP_JUMPIFNOTLT
				taken = not (lhs < rhs)
			end
		end
		if hasLimits and (ctx.insnCount ~= insnCount or ctx.interrupted) then
			insnCount, checkThreshold = syncAfterExternal(ctx, frame, pc, checkThreshold)
		end
		return taken, insnCount, checkThreshold
	end

	@native
	local function tryInVmPcallError(
		tstate: ThreadState,
		entryDepth: number,
		frame: FrameState,
		stack: { [number]: any },
		ctx: ModuleContext,
		pc: number,
		a: number,
		b: number,
		hasLimits: boolean,
		insnCount: number
	): FrameState?
		if
			tstate.pcallDepth <= entryDepth
			or tstate.xpcallCaptureDepth ~= 0
			or ctx.hasDebugHooks
			or ctx.interrupted
			or ctx.budgetAbortErr ~= nil
		then
			return nil
		end
		local frames = tstate.frames
		local pcallDepth = tstate.pcallDepth
		local pcallCf = frames[pcallDepth]
		local realCaller = frames[pcallDepth - 1]
		local callArgs = if b == 0 then (frame.top - (a + 1)) else (b - 1)
		local rawLvl = if callArgs >= 2 then stack[a + 2] else 1
		if
			pcallCf == nil
			or not pcallCf.isPcall
			or realCaller == nil
			or realCaller.isCFrame
			or realCaller.meta == nil
			or realCaller.meta.ctx ~= ctx
			or callArgs > 2
			or not (callArgs < 2 or rawLvl == nil or rawLvl == 0 or rawLvl == 1)
		then
			return nil
		end
		local msg = if callArgs >= 1 then stack[a + 1] else nil
		local formatted: any
		if (type(msg) ~= "string" and type(msg) ~= "number") or rawLvl == 0 then
			formatted = msg
		else
			local msgStr = if type(msg) == "string" then msg :: string else tostring(msg)
			local maxStr = ctx.maxStringLength
			if maxStr ~= nil and #msgStr > maxStr then
				frame.pc = pc
				if hasLimits then
					ctx.insnCount = insnCount
				end
				error("string length limit exceeded", 0)
			end
			local line = getLineForPc(frame.meta.proto, pc)
			formatted = if line > 0 then string.format("%s:%d: %s", ctx.shortSrc, line, msgStr) else msgStr
			if maxStr ~= nil and #formatted > math.max(maxStr, 128) then
				frame.pc = pc
				if hasLimits then
					ctx.insnCount = insnCount
				end
				error("string length limit exceeded", 0)
			end
			if ctx.maxMemoryBytes ~= nil and #formatted > 0 then
				frame.pc = pc
				if hasLimits then
					ctx.insnCount = insnCount
				end
				chargeMemory(ctx, #formatted)
			end
		end
		frame.pc = pc
		unwindFrames(tstate, pcallDepth, tstate.thread)
		local realStack = realCaller.stack
		local pA = pcallCf.callA
		local pNRes = pcallCf.callNResults
		if pNRes == 1 then
			realStack[pA] = false
		elseif pNRes == 2 then
			realStack[pA] = false
			realStack[pA + 1] = formatted
		elseif pNRes > 2 then
			realStack[pA] = false
			realStack[pA + 1] = formatted
			for i = 2, pNRes - 1 do
				realStack[pA + i] = nil
			end
		elseif pNRes < 0 then
			realStack[pA] = false
			realStack[pA + 1] = formatted
			realCaller.top = pA + 2
		end
		if pcallCf.savedXpcallDepth ~= nil then
			tstate.xpcallCaptureDepth = pcallCf.savedXpcallDepth
			tstate.xpcallSnapshot = pcallCf.savedXpcallSnapshot
			tstate.xpcallSnapshotInsertDepth = pcallCf.savedXpcallInsertDepth or 0
		end
		local retPc = pcallCf.returnPc
		popCFrame(tstate, pcallDepth - 1, pcallCf)
		realCaller.pc = retPc
		return realCaller
	end

	@native
	local function execGetTableSlow(
		ctx: ModuleContext,
		meta: ClosureMeta,
		frame: FrameState,
		pc: number,
		tbl: any,
		k: any,
		hasLimits: boolean,
		insnCount: number,
		checkThreshold: number
	): (any, number, number)
		frame.pc = pc
		if ctx.blockStringMethods and type(tbl) == "string" then
			error("attempt to index string with '" .. tostring(k) .. "'", 0)
		end
		local curEnv = meta.env
		if hasLimits then
			ctx.insnCount = insnCount
		end
		local val: unknown
		if tbl ~= curEnv then
			val = tbl[k]
		else
			local getGlobalHook = ctx.getGlobal
			val = if getGlobalHook ~= nil and type(k) == "string" then getGlobalHook(k, curEnv) else tbl[k]
		end
		if hasLimits and (ctx.insnCount ~= insnCount or ctx.interrupted) then
			insnCount, checkThreshold = syncAfterExternal(ctx, frame, pc, checkThreshold)
		end
		if val ~= nil then
			local wr = ctx.resourceLimitWrappers
			if
				(wr ~= nil or ctx.needsHostWrappers or tbl == curEnv)
				and (type(val) == "function" or type(val) == "table")
			then
				val = wrapExtractedValue(val, wr)
			end
		end
		return val, insnCount, checkThreshold
	end

	@native
	local function execSetTableSlow(
		ctx: ModuleContext,
		meta: ClosureMeta,
		frame: FrameState,
		pc: number,
		tbl: any,
		k: any,
		val: any,
		invFlag: number,
		hasLimits: boolean,
		insnCount: number,
		checkThreshold: number
	): (number, number)
		frame.pc = pc
		local curEnv = meta.env
		local chargeNewKey = ctx.maxMemoryBytes ~= nil
			and type(tbl) == "table"
			and val ~= nil
			and k ~= nil
			and k == k
			and rawget(tbl, k) == nil
		if hasLimits then
			ctx.insnCount = insnCount
		end
		if tbl == curEnv then
			if invFlag > 0 or (invFlag < 0 and SAFE_INVALIDATION_KEYS[k] ~= nil) then
				invalidateEnvRoot(ctx, curEnv, k)
			end
			if
				not ctx.needsHostWrappers
				and (type(val) == "function" or type(val) == "table")
				and HOST_WRAPPERS[val] ~= nil
			then
				ctx.needsHostWrappers = true
			end
			local setGlobalHook = ctx.setGlobal
			if setGlobalHook ~= nil and type(k) == "string" then
				setGlobalHook(k, val, curEnv)
			else
				tbl[k] = val
			end
		else
			if
				(invFlag > 0 or (invFlag < 0 and type(k) == "string" and SAFE_INVALIDATION_KEYS[k] ~= nil))
				and isTrackedEnv(tbl)
			then
				invalidateEnvRoot(nil, tbl, k)
			end
			tbl[k] = val
		end
		if hasLimits and (ctx.insnCount ~= insnCount or ctx.interrupted) then
			insnCount, checkThreshold = syncAfterExternal(ctx, frame, pc, checkThreshold)
		end
		if chargeNewKey then
			chargeMemory(ctx, 32)
		end
		return insnCount, checkThreshold
	end

	@native
	local function execGetGlobalSlow(
		ctx: ModuleContext,
		meta: ClosureMeta,
		frame: FrameState,
		pc: number,
		key: any,
		invAllFlag: number,
		hasLimits: boolean,
		insnCount: number,
		checkThreshold: number
	): (any, number, number)
		frame.pc = pc
		local curEnv = meta.env
		if invAllFlag ~= 0 then
			invalidateEnvAll(ctx, curEnv)
		end
		if hasLimits then
			ctx.insnCount = insnCount
		end
		local getGlobalHook = ctx.getGlobal
		local v = if getGlobalHook ~= nil then getGlobalHook(key, curEnv) else curEnv[key]
		if hasLimits and (ctx.insnCount ~= insnCount or ctx.interrupted) then
			insnCount, checkThreshold = syncAfterExternal(ctx, frame, pc, checkThreshold)
		end
		if v ~= nil and (type(v) == "function" or type(v) == "table") then
			v = wrapExtractedValue(v, ctx.resourceLimitWrappers)
		end
		return v, insnCount, checkThreshold
	end

	@native
	local function execSetGlobalSlow(
		ctx: ModuleContext,
		meta: ClosureMeta,
		frame: FrameState,
		pc: number,
		key: any,
		val: any,
		invFlag: number,
		hasLimits: boolean,
		insnCount: number,
		checkThreshold: number
	): (number, number)
		frame.pc = pc
		local curEnv = meta.env
		local chargeNewKey = ctx.maxMemoryBytes ~= nil
			and val ~= nil
			and key ~= nil
			and key == key
			and rawget(curEnv, key) == nil
		if hasLimits then
			ctx.insnCount = insnCount
		end
		if invFlag ~= 0 then
			invalidateEnvRoot(ctx, curEnv, key)
		end
		if
			not ctx.needsHostWrappers
			and (type(val) == "function" or type(val) == "table")
			and HOST_WRAPPERS[val] ~= nil
		then
			ctx.needsHostWrappers = true
		end
		local setGlobalHook = ctx.setGlobal
		if setGlobalHook ~= nil then
			setGlobalHook(key, val, curEnv)
		else
			curEnv[key] = val
		end
		if hasLimits and (ctx.insnCount ~= insnCount or ctx.interrupted) then
			insnCount, checkThreshold = syncAfterExternal(ctx, frame, pc, checkThreshold)
		end
		if chargeNewKey then
			chargeMemory(ctx, 32)
		end
		return insnCount, checkThreshold
	end

	@native
	local function execNamecallSlow(
		ctx: ModuleContext,
		meta: ClosureMeta,
		frame: FrameState,
		pc: number,
		obj: any,
		methodName: any,
		hasLimits: boolean,
		insnCount: number,
		checkThreshold: number
	): (any, number, number)
		frame.pc = pc
		local curEnv = meta.env
		if hasLimits then
			ctx.insnCount = insnCount
		end
		local resolved: any
		if type(obj) == "table" and obj ~= curEnv then
			resolved = obj[methodName]
			if resolved ~= nil then
				if type(resolved) == "function" or type(resolved) == "table" then
					resolved = wrapExtractedValue(resolved, ctx.resourceLimitWrappers)
				elseif type(resolved) == "userdata" and typeofFn(resolved) == "Instance" then
					resolved = resolveShadowedInstanceMethod(obj, methodName, resolved)
				end
			else
				resolved = resolveNamecall(meta, obj, methodName)
			end
		else
			resolved = resolveNamecall(meta, obj, methodName)
		end
		if hasLimits and (ctx.insnCount ~= insnCount or ctx.interrupted) then
			insnCount, checkThreshold = syncAfterExternal(ctx, frame, pc, checkThreshold)
		end
		return resolved, insnCount, checkThreshold
	end

	@native
	local function runLoopGuarded(
		tstate: ThreadState,
		entryDepth: number,
		nestedCaller: boolean?,
		resumed: boolean?
	): ...any
		local frames = tstate.frames
		local frame = frames[tstate.depth]
		local curClosure = frame.closure
		local meta = frame.meta
		local ctx = meta.ctx
		local stack = frame.stack
		local upvals = meta.upvals
		local pdata = meta.pdata :: PredecodedProto
		local ops = pdata.ops
		local argA = pdata.argA
		local argB = pdata.argB
		local argC = pdata.argC
		local argD = pdata.argD
		local auxVal = pdata.auxVal
		local fcRa = pdata.fcRa
		local pc = frame.pc
		local hasLimits = ctx.hasLimits
		local insnCount = ctx.insnCount
		local checkThreshold = computeCheckThreshold(ctx)
		local hasLineHook = ctx.hasLineHook
		local blockStartPc = pc
		if ctx.hasDebugHooks and not resumed then
			insnCount, checkThreshold =
				fireOnCallHook(ctx, frame, tstate.depth, pc, hasLimits, insnCount, checkThreshold)
		end

		while true do
			if hasLineHook then
				insnCount, checkThreshold =
					fireOnLineHook(ctx, frame, tstate.depth, pc, hasLimits, insnCount, checkThreshold)
			end
			local op = ops[pc]
			local a = argA[pc]

			if op <= 15 then
				if op <= 7 then
					if op <= 3 then
						if op == VOP_MOVE then
							stack[a] = stack[argB[pc]]
							pc += 1
						elseif op == VOP_LOADN then
							stack[a] = argD[pc]
							pc += 1
						elseif op == VOP_LOADK then
							stack[a] = auxVal[pc]
							pc += 1
						else -- VOP_ADDK
							local lhs = stack[argB[pc]]
							local rhs = auxVal[pc]
							if type(lhs) == "number" then
								stack[a] = lhs + rhs
							else
								stack[a], insnCount, checkThreshold =
									execArithSlow(ctx, frame, pc, op, lhs, rhs, hasLimits, insnCount, checkThreshold)
							end
							pc += 1
						end
					else
						if op == VOP_SUBK then
							local lhs = stack[argB[pc]]
							local rhs = auxVal[pc]
							if type(lhs) == "number" then
								stack[a] = lhs - rhs
							else
								stack[a], insnCount, checkThreshold =
									execArithSlow(ctx, frame, pc, op, lhs, rhs, hasLimits, insnCount, checkThreshold)
							end
							pc += 1
						elseif op == VOP_MULK then
							local lhs = stack[argB[pc]]
							local rhs = auxVal[pc]
							if type(lhs) == "number" then
								stack[a] = lhs * rhs
							else
								stack[a], insnCount, checkThreshold =
									execArithSlow(ctx, frame, pc, op, lhs, rhs, hasLimits, insnCount, checkThreshold)
							end
							pc += 1
						elseif op == VOP_MODK then
							local lhs = stack[argB[pc]]
							local rhs = auxVal[pc]
							if type(lhs) == "number" then
								stack[a] = lhs % rhs
							else
								stack[a], insnCount, checkThreshold =
									execArithSlow(ctx, frame, pc, op, lhs, rhs, hasLimits, insnCount, checkThreshold)
							end
							pc += 1
						else -- VOP_FORNLOOP
							local step = stack[a + 1]
							local idx = stack[a + 2] + step
							stack[a + 2] = idx
							if if step > 0 then idx <= stack[a] else stack[a] <= idx then
								local target = argD[pc]
								if hasLimits then
									local steps = pc - blockStartPc + 1
									insnCount += if steps > 0 then steps else 1
									if insnCount >= checkThreshold then
										insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, true)
									end
									blockStartPc = target
								end
								pc = target
							else
								pc += 1
							end
						end
					end
				elseif op <= 9 then
					if op == VOP_GETTABLEKS then
						local tbl = stack[argB[pc]]
						local k = auxVal[pc]
						if type(tbl) == "table" and tbl ~= meta.env then
							local val = rawget(tbl, k)
							if val ~= nil then
								if
									(ctx.needsHostWrappers or ctx.resourceLimitWrappers ~= nil)
									and (type(val) == "function" or type(val) == "table")
								then
									val = wrapExtractedValue(val, ctx.resourceLimitWrappers)
								end
								stack[a] = val
							elseif getmetatable(tbl :: any) == nil then
								stack[a] = nil
							else
								stack[a], insnCount, checkThreshold =
									execGetTableSlow(ctx, meta, frame, pc, tbl, k, hasLimits, insnCount, checkThreshold)
							end
						else
							stack[a], insnCount, checkThreshold =
								execGetTableSlow(ctx, meta, frame, pc, tbl, k, hasLimits, insnCount, checkThreshold)
						end
						pc += 2
					else -- VOP_SETTABLEKS
						local tbl = stack[argB[pc]]
						local k = auxVal[pc]
						local val = stack[a]
						if
							type(tbl) == "table"
							and tbl ~= meta.env
							and ctx.maxMemoryBytes == nil
							and argC[pc] == 0
							and (rawget(tbl, k) ~= nil or getmetatable(tbl :: any) == nil)
						then
							frame.pc = pc
							tbl[k] = val
						else
							insnCount, checkThreshold = execSetTableSlow(
								ctx,
								meta,
								frame,
								pc,
								tbl,
								k,
								val,
								argC[pc],
								hasLimits,
								insnCount,
								checkThreshold
							)
						end
						pc += 2
					end
				elseif op <= 13 then
					if op ~= VOP_CALL then
						if op == VOP_NAMECALL_CALL then
							local obj = stack[argB[pc]]
							local methodName = auxVal[pc]
							if type(obj) == "table" and obj ~= meta.env then
								local resolved = rawget(obj, methodName)
								if resolved ~= nil then
									if type(resolved) == "function" or type(resolved) == "table" then
										resolved = wrapExtractedValue(resolved, ctx.resourceLimitWrappers)
									elseif type(resolved) == "userdata" and typeofFn(resolved) == "Instance" then
										resolved = resolveShadowedInstanceMethod(obj, methodName, resolved)
									end
									stack[a + 1] = obj
									stack[a] = resolved
								elseif getmetatable(obj :: any) == nil then
									frame.pc = pc
									stack[a + 1] = obj
									stack[a] = resolveNamecall(meta, obj, methodName)
								else
									stack[a + 1] = obj
									stack[a], insnCount, checkThreshold = execNamecallSlow(
										ctx,
										meta,
										frame,
										pc,
										obj,
										methodName,
										hasLimits,
										insnCount,
										checkThreshold
									)
								end
							else
								stack[a + 1] = obj
								stack[a], insnCount, checkThreshold = execNamecallSlow(
									ctx,
									meta,
									frame,
									pc,
									obj,
									methodName,
									hasLimits,
									insnCount,
									checkThreshold
								)
							end
						elseif op == VOP_GETTABLEKS_CALL then
							local tbl = stack[argB[pc]]
							local k = auxVal[pc]
							if type(tbl) == "table" and tbl ~= meta.env then
								local val = rawget(tbl, k)
								if val ~= nil then
									if
										(ctx.needsHostWrappers or ctx.resourceLimitWrappers ~= nil)
										and (type(val) == "function" or type(val) == "table")
									then
										val = wrapExtractedValue(val, ctx.resourceLimitWrappers)
									end
									stack[a] = val
								elseif getmetatable(tbl :: any) == nil then
									stack[a] = nil
								else
									stack[a], insnCount, checkThreshold = execGetTableSlow(
										ctx,
										meta,
										frame,
										pc,
										tbl,
										k,
										hasLimits,
										insnCount,
										checkThreshold
									)
								end
							else
								stack[a], insnCount, checkThreshold =
									execGetTableSlow(ctx, meta, frame, pc, tbl, k, hasLimits, insnCount, checkThreshold)
							end
						else -- VOP_GETIMPORT_CALL
							local v = if ctx.safeenv then pdata.kVals[argD[pc]] else nil
							if v ~= nil then
								stack[a] = v
							else
								frame.pc = pc
								if hasLimits then
									ctx.insnCount = insnCount
								end
								stack[a] = resolveGetImportSlow(frame, ctx, pdata, pc)
								if hasLimits and (ctx.insnCount ~= insnCount or ctx.interrupted) then
									insnCount, checkThreshold = syncAfterExternal(ctx, frame, pc, checkThreshold)
								end
							end
						end
						pc += 2
						if hasLineHook then
							continue
						end
					end
					if hasLimits then
						local steps = pc - blockStartPc + 1
						insnCount += if steps > 0 then steps else 1
						if insnCount >= checkThreshold then
							insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, true)
						end
					end
					local fn = stack[a]
					local b = argB[pc]
					local nresults = argC[pc]
					local calleeMeta = if fn == curClosure then meta elseif fn ~= nil then closureMeta[fn] else nil
					if calleeMeta ~= nil then
						local calleeCtx = calleeMeta.ctx
						local calleeProto = calleeMeta.proto
						if not calleeProto.isvararg and b > 0 then
							local curDepth = tstate.depth
							local newDepth = curDepth + 1
							local limitBound = ctx.effectiveCallLimit + tstate.callLimitHeadroom
							if calleeCtx == ctx then
								if
									if ctx.callLimit ~= nil
										then (newDepth > limitBound or (ctx.activeCallCount >= limitBound and getActiveCalls(
											ctx
										) >= limitBound))
										else newDepth >= limitBound
								then
									frame.pc = pc
									if hasLimits then
										ctx.insnCount = insnCount
									end
									error(stackOverflowMsg(ctx), 0)
								end
							else
								local calleeLimitBound = calleeCtx.effectiveCallLimit + tstate.callLimitHeadroom
								if calleeCtx.interrupted then
									frame.pc = pc
									if hasLimits then
										ctx.insnCount = insnCount
									end
									error(calleeCtx.budgetAbortErr or "execution interrupted", 0)
								elseif ctx.interrupted then
									frame.pc = pc
									if hasLimits then
										ctx.insnCount = insnCount
									end
									error(ctx.budgetAbortErr or "execution interrupted", 0)
								end
								if
									(
										if calleeCtx.callLimit ~= nil
											then (
												newDepth > calleeLimitBound
												or (
													calleeCtx.activeCallCount >= calleeLimitBound
													and getActiveCalls(calleeCtx) >= calleeLimitBound
												)
											)
											else newDepth >= calleeLimitBound
									)
									or (
										if ctx.callLimit ~= nil
											then (
												newDepth > limitBound
												or (
													ctx.activeCallCount >= limitBound
													and getActiveCalls(ctx) >= limitBound
												)
											)
											else newDepth >= limitBound
									)
								then
									frame.pc = pc
									if hasLimits then
										ctx.insnCount = insnCount
									end
									error(
										if ctx.callLimit ~= nil or calleeCtx.callLimit ~= nil
											then "call stack overflow"
											else "stack overflow",
										0
									)
								end
							end
							local maxstack = calleeProto.maxstacksize
							if tstate.activeStackSlots + maxstack > MAX_ACTIVE_STACK_SLOTS then
								frame.pc = pc
								if hasLimits then
									ctx.insnCount = insnCount
								end
								error("call stack overflow", 0)
							end
							tstate.activeStackSlots += maxstack
							local calleePdata = calleeMeta.pdata
							if not calleePdata then
								calleePdata = getPredecoded(calleeCtx, calleeProto)
								calleeMeta.pdata = calleePdata
							end
							frame.pc = pc
							frame.returnPc = argD[pc]
							frame.callA = a
							frame.callNResults = nresults

							local callArgs = b - 1
							local numparams = calleeProto.numparams
							tstate.depth = newDepth
							local calleeFrame = frames[newDepth]
							local calleeStack
							if calleeFrame then
								calleeStack = calleeFrame.stack
								if calleeFrame.stackCap == 0 or calleeFrame.stackCap < maxstack then
									local stackCap = if maxstack <= 16
										then 16
										elseif maxstack <= 32 then 32
										else maxstack
									calleeStack = table.create(stackCap)
									calleeFrame.stack = calleeStack
									calleeFrame.stackCap = stackCap
								end
								calleeFrame.meta = calleeMeta
								calleeFrame.closure = fn
								calleeFrame.stackSlots = maxstack
								calleeFrame.top = numparams + 1
								calleeFrame.pc = 1
								calleeFrame.lastLine = 0
							else
								local stackCap = if maxstack <= 16 then 16 elseif maxstack <= 32 then 32 else maxstack
								calleeStack = table.create(stackCap)
								calleeFrame = {
									isCFrame = false,
									isPcall = false,
									cFunc = false,
									cName = false,
									meta = calleeMeta,
									closure = fn,
									stack = calleeStack,
									stackCap = stackCap,
									stackSlots = maxstack,
									varargs = EMPTY_VARARGS,
									varargsBuf = nil,
									varargsCap = 0,
									nvarargs = 0,
									top = numparams + 1,
									openUvRegs = nil,
									openUvObjs = nil,
									openUvCount = 0,
									hasOpenUpvals = false,
									pc = 1,
									returnPc = 1,
									callA = 1,
									callNResults = 0,
									lastLine = 0,
									savedPcallDepth = nil,
									savedXpcallDepth = nil,
									savedXpcallSnapshot = nil,
									savedXpcallInsertDepth = nil,
								} :: FrameState
								frames[newDepth] = calleeFrame
							end
							local copyParams = if callArgs < numparams then callArgs else numparams
							if copyParams == 1 then
								calleeStack[1] = stack[a + 1]
							elseif copyParams == 2 then
								calleeStack[1] = stack[a + 1]
								calleeStack[2] = stack[a + 2]
							elseif copyParams > 2 then
								for i = 1, copyParams do
									calleeStack[i] = stack[a + i]
								end
							end
							if calleeCtx.callLimit ~= nil then
								addActiveCall(calleeCtx, tstate.thread, 1)
							end
							frame = calleeFrame
							stack = calleeStack
							curClosure = fn
							if calleeMeta ~= meta then
								meta = calleeMeta
								if calleeCtx ~= ctx then
									if hasLimits then
										ctx.insnCount = insnCount
									end
									ctx = calleeCtx
									hasLimits = ctx.hasLimits
									insnCount = ctx.insnCount
									checkThreshold = computeCheckThreshold(ctx)
									hasLineHook = ctx.hasLineHook
								end
								upvals = calleeMeta.upvals
								pdata = calleePdata :: PredecodedProto
								ops = pdata.ops
								argA = pdata.argA
								argB = pdata.argB
								argC = pdata.argC
								argD = pdata.argD
								auxVal = pdata.auxVal
								fcRa = pdata.fcRa
							end
							pc = 1
							if hasLimits then
								blockStartPc = 1
							end
							if ctx.hasDebugHooks then
								insnCount, checkThreshold =
									fireOnCallHook(ctx, frame, newDepth, 1, hasLimits, insnCount, checkThreshold)
							end
							continue
						end
						frame.pc = pc
						frame.returnPc = argD[pc]
						frame.callA = a
						frame.callNResults = nresults
						if hasLimits then
							ctx.insnCount = insnCount
						end
						frame = pushCalleeFrame(tstate, frame, stack, a, b, fn, calleeMeta)
						stack = frame.stack
						curClosure = fn
						if calleeMeta ~= meta then
							meta = calleeMeta
							if calleeCtx ~= ctx then
								ctx = calleeCtx
								hasLimits = ctx.hasLimits
								insnCount = ctx.insnCount
								checkThreshold = computeCheckThreshold(ctx)
								hasLineHook = ctx.hasLineHook
							end
							upvals = calleeMeta.upvals
							pdata = meta.pdata :: PredecodedProto
							ops = pdata.ops
							argA = pdata.argA
							argB = pdata.argB
							argC = pdata.argC
							argD = pdata.argD
							auxVal = pdata.auxVal
							fcRa = pdata.fcRa
						elseif hasLimits then
							insnCount = ctx.insnCount
						end
						pc = 1
						if hasLimits then
							blockStartPc = 1
						end
						if ctx.hasDebugHooks then
							insnCount, checkThreshold =
								fireOnCallHook(ctx, frame, tstate.depth, 1, hasLimits, insnCount, checkThreshold)
						end
						continue
					elseif fn == hostPcall then
						local callArgs = if b == 0 then (frame.top - (a + 1)) else (b - 1)
						local argFn = if callArgs >= 1 then stack[a + 1] else nil
						if argFn ~= nil and (type(argFn) == "function" or type(argFn) == "table") then
							argFn = wrapExtractedValue(argFn, ctx.resourceLimitWrappers)
						end
						local argMeta = if type(argFn) == "function" then closureMeta[argFn] else nil
						if argMeta ~= nil then
							frame.pc = pc
							if hasLimits then
								ctx.insnCount = insnCount
							end
							frame = pushInVmPcallFrame(
								tstate,
								frame,
								stack,
								a,
								callArgs,
								nresults,
								argD[pc],
								argFn,
								argMeta
							)
							stack = frame.stack
							curClosure = argFn
							if argMeta ~= meta then
								meta = argMeta
								local calleeCtx = argMeta.ctx
								if calleeCtx ~= ctx then
									ctx = calleeCtx
									hasLimits = ctx.hasLimits
									insnCount = ctx.insnCount
									checkThreshold = computeCheckThreshold(ctx)
									hasLineHook = ctx.hasLineHook
								end
								upvals = argMeta.upvals
								pdata = meta.pdata :: PredecodedProto
								ops = pdata.ops
								argA = pdata.argA
								argB = pdata.argB
								argC = pdata.argC
								argD = pdata.argD
								auxVal = pdata.auxVal
								fcRa = pdata.fcRa
							elseif hasLimits then
								insnCount = ctx.insnCount
							end
							pc = 1
							if hasLimits then
								blockStartPc = 1
							end
							if ctx.hasDebugHooks then
								insnCount, checkThreshold =
									fireOnCallHook(ctx, frame, tstate.depth, 1, hasLimits, insnCount, checkThreshold)
							end
							continue
						end
					elseif fn == vmError or fn == hostError then
						local recovered =
							tryInVmPcallError(tstate, entryDepth, frame, stack, ctx, pc, a, b, hasLimits, insnCount)
						if recovered ~= nil then
							if nestedCaller and tstate.depth <= entryDepth then
								if hasLimits then
									ctx.insnCount = insnCount
								end
								return
							end
							frame = recovered
							stack = frame.stack
							curClosure = frame.closure
							local callerMeta = frame.meta
							if callerMeta ~= meta then
								meta = callerMeta
								upvals = meta.upvals
								pdata = meta.pdata :: PredecodedProto
								ops = pdata.ops
								argA = pdata.argA
								argB = pdata.argB
								argC = pdata.argC
								argD = pdata.argD
								auxVal = pdata.auxVal
								fcRa = pdata.fcRa
							end
							pc = frame.pc
							if hasLimits then
								blockStartPc = pc
							end
							continue
						end
					end
					frame.pc = pc
					if hasLimits then
						ctx.insnCount = insnCount
					end
					execCall(tstate, frame, a, b, nresults)
					if hasLimits then
						insnCount = ctx.insnCount
						checkThreshold = computeCheckThreshold(ctx)
					end
					if ctx.interrupted then
						error(ctx.budgetAbortErr or "execution interrupted", 0)
					end
					if ctx.insnLimit ~= nil and insnCount > ctx.insnLimit then
						error("instruction limit exceeded", 0)
					end
					if ctx.timeout ~= nil and (os.clock() - ensureTimeoutClock(ctx)) > ctx.timeout then
						error("execution timeout exceeded", 0)
					end
					pc = argD[pc]
					if hasLimits then
						blockStartPc = pc
					end
				elseif op == VOP_RETURN then
					if hasLimits then
						local steps = pc - blockStartPc + 1
						insnCount += if steps > 0 then steps else 1
						if insnCount >= checkThreshold then
							insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, false)
						end
					end
					if ctx.hasDebugHooks then
						local onReturnHook = ctx.onReturn
						if onReturnHook then
							frame.pc = pc
							if hasLimits then
								ctx.insnCount = insnCount
							end
							onReturnHook(buildDebugFrameInfo(frame, tstate.depth, pc))
							if hasLimits then
								insnCount = ctx.insnCount
								checkThreshold = computeCheckThreshold(ctx)
							end
						end
					end
					if frame.hasOpenUpvals then
						closeUpvals(frame, 1)
					end
					local retB = argB[pc]
					local curDepth = tstate.depth
					if curDepth > entryDepth + 1 or (nestedCaller and curDepth >= entryDepth + 1) then
						local callerFrame = frames[curDepth - 1]
						if callerFrame.isPcall then
							frame = returnFromPcallFrame(tstate, frame, stack, a, retB, callerFrame)
							if nestedCaller and tstate.depth <= entryDepth then
								if hasLimits then
									ctx.insnCount = insnCount
								end
								return
							end
							stack = frame.stack
							curClosure = frame.closure
							local callerMeta = frame.meta
							if callerMeta ~= meta then
								meta = callerMeta
								local callerCtx = meta.ctx
								if callerCtx ~= ctx then
									if hasLimits then
										ctx.insnCount = insnCount
									end
									ctx = callerCtx
									hasLimits = ctx.hasLimits
									insnCount = ctx.insnCount
									checkThreshold = computeCheckThreshold(ctx)
									hasLineHook = ctx.hasLineHook
								end
								upvals = meta.upvals
								pdata = meta.pdata :: PredecodedProto
								ops = pdata.ops
								argA = pdata.argA
								argB = pdata.argB
								argC = pdata.argC
								argD = pdata.argD
								auxVal = pdata.auxVal
								fcRa = pdata.fcRa
							end
							pc = frame.pc
							if hasLimits then
								blockStartPc = pc
							end
							continue
						end
						local callNResults = callerFrame.callNResults
						if callNResults == 1 then
							local callerStack = callerFrame.stack
							local callA = callerFrame.callA
							if retB == 1 then
								callerStack[callA] = nil
							elseif retB == 0 then
								callerStack[callA] = if frame.top - a >= 1 then stack[a] else nil
							else
								callerStack[callA] = stack[a]
							end
						elseif callNResults ~= 0 then
							frame = popCalleeAndCopyReturns(tstate, frame, stack, a, retB)
							if nestedCaller and tstate.depth <= entryDepth then
								if hasLimits then
									ctx.insnCount = insnCount
								end
								return
							end
							stack = frame.stack
							curClosure = frame.closure
							local callerMeta = frame.meta
							if callerMeta ~= meta then
								meta = callerMeta
								local callerCtx = meta.ctx
								if callerCtx ~= ctx then
									if hasLimits then
										ctx.insnCount = insnCount
									end
									ctx = callerCtx
									hasLimits = ctx.hasLimits
									insnCount = ctx.insnCount
									checkThreshold = computeCheckThreshold(ctx)
									hasLineHook = ctx.hasLineHook
								end
								upvals = meta.upvals
								pdata = meta.pdata :: PredecodedProto
								ops = pdata.ops
								argA = pdata.argA
								argB = pdata.argB
								argC = pdata.argC
								argD = pdata.argD
								auxVal = pdata.auxVal
								fcRa = pdata.fcRa
							end
							pc = frame.pc
							if hasLimits then
								blockStartPc = pc
							end
							continue
						end
						local slots = frame.stackSlots
						if not pdata.hasOpenTop and slots <= 8 then
							for r = 1, slots do
								stack[r] = nil
							end
						else
							table.clear(stack)
						end
						if ctx.callLimit ~= nil then
							addActiveCall(ctx, tstate.thread, -1)
						end
						tstate.activeStackSlots -= slots
						frame.stackSlots = 0
						tstate.depth = curDepth - 1
						frame.meta = nil :: any
						frame.closure = nil
						local nva = frame.nvarargs
						if nva > 0 then
							local va = frame.varargs
							if va == frame.varargsBuf then
								for i = 1, nva do
									va[i] = nil
								end
							end
							frame.varargs = EMPTY_VARARGS
							frame.nvarargs = 0
						end
						local retPc = callerFrame.returnPc
						callerFrame.pc = retPc
						if nestedCaller and tstate.depth <= entryDepth then
							if hasLimits then
								ctx.insnCount = insnCount
							end
							return
						end
						frame = callerFrame
						stack = callerFrame.stack
						curClosure = callerFrame.closure
						local callerMeta = callerFrame.meta
						if callerMeta ~= meta then
							meta = callerMeta
							local callerCtx = meta.ctx
							if callerCtx ~= ctx then
								if hasLimits then
									ctx.insnCount = insnCount
								end
								ctx = callerCtx
								hasLimits = ctx.hasLimits
								insnCount = ctx.insnCount
								checkThreshold = computeCheckThreshold(ctx)
								hasLineHook = ctx.hasLineHook
							end
							upvals = meta.upvals
							pdata = meta.pdata :: PredecodedProto
							ops = pdata.ops
							argA = pdata.argA
							argB = pdata.argB
							argC = pdata.argC
							argD = pdata.argD
							auxVal = pdata.auxVal
							fcRa = pdata.fcRa
						end
						pc = retPc
						if hasLimits then
							blockStartPc = pc
						end
						continue
					end
					if hasLimits then
						ctx.insnCount = insnCount
					end
					return unpackAndReleaseEntryFrame(tstate, frame, stack, a, retB)
				else -- VOP_ADD
					local lhs = stack[argB[pc]]
					local rhs = stack[argC[pc]]
					if type(lhs) == "number" and type(rhs) == "number" then
						stack[a] = lhs + rhs
					else
						stack[a], insnCount, checkThreshold =
							execArithSlow(ctx, frame, pc, op, lhs, rhs, hasLimits, insnCount, checkThreshold)
					end
					pc += 1
				end
			elseif op <= 47 then
				if op <= 31 then
					if op <= 22 then
						if op <= 18 then
							local lhs = stack[argB[pc]]
							local rhs = stack[argC[pc]]
							if type(lhs) == "number" and type(rhs) == "number" then
								if op == VOP_SUB then
									stack[a] = lhs - rhs
								elseif op == VOP_MUL then
									stack[a] = lhs * rhs
								else -- VOP_MOD
									stack[a] = lhs % rhs
								end
							else
								stack[a], insnCount, checkThreshold =
									execArithSlow(ctx, frame, pc, op, lhs, rhs, hasLimits, insnCount, checkThreshold)
							end
							pc += 1
						elseif op == VOP_JUMPIFNOT then
							if not stack[a] then
								local target = argD[pc]
								if hasLimits then
									local steps = pc - blockStartPc + 1
									insnCount += if steps > 0 then steps else 1
									if insnCount >= checkThreshold then
										insnCount, checkThreshold =
											reloadBudget(ctx, frame, pc, insnCount, target <= pc)
									end
									blockStartPc = target
								end
								pc = target
							else
								pc += 1
							end
						elseif op == VOP_JUMPIF then
							if stack[a] then
								local target = argD[pc]
								if hasLimits then
									local steps = pc - blockStartPc + 1
									insnCount += if steps > 0 then steps else 1
									if insnCount >= checkThreshold then
										insnCount, checkThreshold =
											reloadBudget(ctx, frame, pc, insnCount, target <= pc)
									end
									blockStartPc = target
								end
								pc = target
							else
								pc += 1
							end
						elseif op == VOP_JUMP then
							local target = argD[pc]
							if hasLimits then
								local steps = pc - blockStartPc + 1
								insnCount += if steps > 0 then steps else 1
								if insnCount >= checkThreshold then
									insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, target <= pc)
								end
								blockStartPc = target
							end
							pc = target
						else -- VOP_JUMPBACK
							local target = argD[pc]
							if hasLimits then
								local steps = pc - blockStartPc + 1
								insnCount += if steps > 0 then steps else 1
								if insnCount >= checkThreshold then
									insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, true)
								end
								blockStartPc = target
							end
							pc = target
						end
					elseif op <= 28 then
						local lhs = stack[a]
						local rhs = stack[argC[pc]]
						local taken: boolean
						if type(lhs) == "number" and type(rhs) == "number" then
							if op <= 25 then
								if op == VOP_JUMPIFLT then
									taken = lhs < rhs
								elseif op == VOP_JUMPIFLE then
									taken = lhs <= rhs
								else -- VOP_JUMPIFEQ
									taken = lhs == rhs
								end
							else
								if op == VOP_JUMPIFNOTEQ then
									taken = lhs ~= rhs
								elseif op == VOP_JUMPIFNOTLE then
									taken = not (lhs <= rhs)
								else -- VOP_JUMPIFNOTLT
									taken = not (lhs < rhs)
								end
							end
						else
							taken, insnCount, checkThreshold =
								execCompareSlow(ctx, frame, pc, op, lhs, rhs, hasLimits, insnCount, checkThreshold)
						end
						if taken then
							local target = argD[pc]
							if hasLimits then
								local steps = pc - blockStartPc + 1
								insnCount += if steps > 0 then steps else 1
								if insnCount >= checkThreshold then
									insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, target <= pc)
								end
								blockStartPc = target
							end
							pc = target
						else
							pc += 2
						end
					else
						if op == VOP_GETIMPORT then
							local v = if ctx.safeenv then pdata.kVals[argD[pc]] else nil
							if v ~= nil then
								stack[a] = v
							else
								frame.pc = pc
								if hasLimits then
									ctx.insnCount = insnCount
								end
								stack[a] = resolveGetImportSlow(frame, ctx, pdata, pc)
								if hasLimits and (ctx.insnCount ~= insnCount or ctx.interrupted) then
									insnCount, checkThreshold = syncAfterExternal(ctx, frame, pc, checkThreshold)
								end
							end
							pc += 2
						elseif op == VOP_GETTABLE then
							local tbl = stack[argB[pc]]
							local k = stack[argC[pc]]
							if type(tbl) == "table" and tbl ~= meta.env then
								local val = rawget(tbl, k)
								if val ~= nil then
									if
										(ctx.needsHostWrappers or ctx.resourceLimitWrappers ~= nil)
										and (type(val) == "function" or type(val) == "table")
									then
										val = wrapExtractedValue(val, ctx.resourceLimitWrappers)
									end
									stack[a] = val
								elseif getmetatable(tbl :: any) == nil then
									stack[a] = nil
								else
									stack[a], insnCount, checkThreshold = execGetTableSlow(
										ctx,
										meta,
										frame,
										pc,
										tbl,
										k,
										hasLimits,
										insnCount,
										checkThreshold
									)
								end
							else
								stack[a], insnCount, checkThreshold =
									execGetTableSlow(ctx, meta, frame, pc, tbl, k, hasLimits, insnCount, checkThreshold)
							end
							pc += 1
						else -- VOP_SETTABLE
							local tbl = stack[argB[pc]]
							local k = stack[argC[pc]]
							local val = stack[a]
							if
								type(tbl) == "table"
								and type(k) == "number"
								and tbl ~= meta.env
								and ctx.maxMemoryBytes == nil
								and (rawget(tbl, k) ~= nil or getmetatable(tbl :: any) == nil)
							then
								frame.pc = pc
								tbl[k] = val
							else
								insnCount, checkThreshold = execSetTableSlow(
									ctx,
									meta,
									frame,
									pc,
									tbl,
									k,
									val,
									-1,
									hasLimits,
									insnCount,
									checkThreshold
								)
							end
							pc += 1
						end
					end
				elseif op <= 38 then
					if op <= 35 then
						if op == VOP_GETTABLEN then
							local tbl = stack[argB[pc]]
							local k = argC[pc]
							if type(tbl) == "table" and tbl ~= meta.env then
								local val = rawget(tbl, k)
								if val ~= nil then
									if
										(ctx.needsHostWrappers or ctx.resourceLimitWrappers ~= nil)
										and (type(val) == "function" or type(val) == "table")
									then
										val = wrapExtractedValue(val, ctx.resourceLimitWrappers)
									end
									stack[a] = val
								elseif getmetatable(tbl :: any) == nil then
									stack[a] = nil
								else
									stack[a], insnCount, checkThreshold = execGetTableSlow(
										ctx,
										meta,
										frame,
										pc,
										tbl,
										k,
										hasLimits,
										insnCount,
										checkThreshold
									)
								end
							else
								stack[a], insnCount, checkThreshold =
									execGetTableSlow(ctx, meta, frame, pc, tbl, k, hasLimits, insnCount, checkThreshold)
							end
							pc += 1
						elseif op == VOP_SETTABLEN then
							local tbl = stack[argB[pc]]
							local k = argC[pc]
							local val = stack[a]
							if
								type(tbl) == "table"
								and ctx.maxMemoryBytes == nil
								and (rawget(tbl, k) ~= nil or getmetatable(tbl :: any) == nil)
							then
								frame.pc = pc
								tbl[k] = val
							else
								insnCount, checkThreshold = execSetTableSlow(
									ctx,
									meta,
									frame,
									pc,
									tbl,
									k,
									val,
									0,
									hasLimits,
									insnCount,
									checkThreshold
								)
							end
							pc += 1
						elseif op == VOP_GETUPVAL then
							local uv = upvals[argB[pc]]
							stack[a] = uv[1][uv[2]]
							pc += 1
						else -- VOP_SETUPVAL
							local uv = upvals[argB[pc]]
							uv[1][uv[2]] = stack[a]
							pc += 1
						end
					else
						if op == VOP_GETGLOBAL then
							local key = auxVal[pc]
							local curEnv = meta.env
							if argC[pc] == 0 and ctx.getGlobal == nil then
								local v = rawget(curEnv, key)
								if v ~= nil then
									if type(v) == "function" or type(v) == "table" then
										v = wrapExtractedValue(v, ctx.resourceLimitWrappers)
									end
									stack[a] = v
									pc += 2
									continue
								elseif getmetatable(curEnv :: any) == nil then
									stack[a] = nil
									pc += 2
									continue
								end
							end
							stack[a], insnCount, checkThreshold = execGetGlobalSlow(
								ctx,
								meta,
								frame,
								pc,
								key,
								argC[pc],
								hasLimits,
								insnCount,
								checkThreshold
							)
							pc += 2
						elseif op == VOP_SETGLOBAL then
							local key = auxVal[pc]
							local val = stack[a]
							local curEnv = meta.env
							if
								argC[pc] == 0
								and ctx.setGlobal == nil
								and ctx.maxMemoryBytes == nil
								and (rawget(curEnv, key) ~= nil or getmetatable(curEnv :: any) == nil)
								and (ctx.needsHostWrappers or (type(val) ~= "function" and type(val) ~= "table"))
							then
								frame.pc = pc
								curEnv[key] = val
							else
								insnCount, checkThreshold = execSetGlobalSlow(
									ctx,
									meta,
									frame,
									pc,
									key,
									val,
									argC[pc],
									hasLimits,
									insnCount,
									checkThreshold
								)
							end
							pc += 2
						else -- VOP_NAMECALL
							local obj = stack[argB[pc]]
							local methodName = auxVal[pc]
							if type(obj) == "table" and obj ~= meta.env then
								local resolved = rawget(obj, methodName)
								if resolved ~= nil then
									if type(resolved) == "function" or type(resolved) == "table" then
										resolved = wrapExtractedValue(resolved, ctx.resourceLimitWrappers)
									elseif type(resolved) == "userdata" and typeofFn(resolved) == "Instance" then
										resolved = resolveShadowedInstanceMethod(obj, methodName, resolved)
									end
									stack[a + 1] = obj
									stack[a] = resolved
								elseif getmetatable(obj :: any) == nil then
									frame.pc = pc
									stack[a + 1] = obj
									stack[a] = resolveNamecall(meta, obj, methodName)
								else
									stack[a + 1] = obj
									stack[a], insnCount, checkThreshold = execNamecallSlow(
										ctx,
										meta,
										frame,
										pc,
										obj,
										methodName,
										hasLimits,
										insnCount,
										checkThreshold
									)
								end
							else
								stack[a + 1] = obj
								stack[a], insnCount, checkThreshold = execNamecallSlow(
									ctx,
									meta,
									frame,
									pc,
									obj,
									methodName,
									hasLimits,
									insnCount,
									checkThreshold
								)
							end
							pc += 2
						end
					end
				elseif op <= 43 then
					if op <= VOP_FASTCALL2K then
						if ctx.safeenv and fcRa ~= nil then
							local ra = fcRa[pc]
							if ra ~= nil then
								if op == VOP_FASTCALL1 then
									local v1 = stack[argB[pc]]
									if a == LBF_MATH_ABS then
										if type(v1) == "number" then
											stack[ra] = math.abs(v1)
											pc = argD[pc]
											continue
										end
									elseif a == LBF_MATH_FLOOR then
										if type(v1) == "number" then
											stack[ra] = math.floor(v1)
											pc = argD[pc]
											continue
										end
									elseif a == LBF_MATH_CEIL then
										if type(v1) == "number" then
											stack[ra] = math.ceil(v1)
											pc = argD[pc]
											continue
										end
									elseif a == LBF_MATH_SQRT then
										if type(v1) == "number" then
											stack[ra] = math.sqrt(v1)
											pc = argD[pc]
											continue
										end
									elseif a == LBF_MATH_ROUND then
										if type(v1) == "number" then
											stack[ra] = math.round(v1)
											pc = argD[pc]
											continue
										end
									elseif a == LBF_MATH_SIN then
										if type(v1) == "number" then
											stack[ra] = math.sin(v1)
											pc = argD[pc]
											continue
										end
									elseif a == LBF_MATH_COS then
										if type(v1) == "number" then
											stack[ra] = math.cos(v1)
											pc = argD[pc]
											continue
										end
									elseif a == LBF_MATH_SIGN then
										if type(v1) == "number" then
											stack[ra] = math.sign(v1)
											pc = argD[pc]
											continue
										end
									elseif a == LBF_BIT32_BNOT then
										if type(v1) == "number" then
											stack[ra] = bit32.bnot(v1)
											pc = argD[pc]
											continue
										end
									elseif a == LBF_STRING_LEN then
										if type(v1) == "string" then
											stack[ra] = #v1
											pc = argD[pc]
											continue
										end
									elseif a == LBF_STRING_BYTE then
										if type(v1) == "string" then
											local res = string.byte(v1)
											if res ~= nil then
												stack[ra] = res
												pc = argD[pc]
												continue
											end
										end
									elseif a == LBF_TYPE then
										stack[ra] = type(v1)
										pc = argD[pc]
										continue
									elseif a == LBF_TYPEOF then
										stack[ra] = typeofFn(v1)
										pc = argD[pc]
										continue
									elseif a == LBF_SELECT_VARARG then
										if v1 == "#" or (type(v1) == "string" and string.byte(v1, 1) == 35) then
											stack[ra] = frame.nvarargs
											pc = argD[pc]
											continue
										elseif type(v1) == "number" then
											local idx = if v1 >= 0 then math.floor(v1) else math.ceil(v1)
											if idx >= 1 and idx <= frame.nvarargs then
												stack[ra] = frame.varargs[idx]
												pc = argD[pc]
												continue
											end
										end
									elseif a == LBF_GETMETATABLE then
										stack[ra] = if type(v1) == "string"
											then "The metatable is locked"
											else getmetatable(v1 :: any)
										pc = argD[pc]
										continue
									elseif a == LBF_TOSTRING then
										local isObj = type(v1) == "table" or type(v1) == "userdata"
										if isObj then
											frame.pc = pc
											if hasLimits then
												ctx.insnCount = insnCount
											end
										end
										local strRes = tostring(v1)
										if isObj and hasLimits and (ctx.insnCount ~= insnCount or ctx.interrupted) then
											insnCount, checkThreshold =
												syncAfterExternal(ctx, frame, pc, checkThreshold)
										end
										if type(strRes) == "string" then
											local maxStr = ctx.maxStringLength
											if maxStr ~= nil and #strRes > maxStr then
												frame.pc = pc
												error("string length limit exceeded", 0)
											end
											if isObj and ctx.maxMemoryBytes ~= nil then
												frame.pc = pc
												chargeMemory(ctx, #strRes)
											end
										end
										stack[ra] = strRes
										pc = argD[pc]
										continue
									elseif a == LBF_TONUMBER then
										stack[ra] = tonumber(v1)
										pc = argD[pc]
										continue
									elseif
										a == LBF_TABLE_CREATE
										and ctx.maxTableSize == nil
										and ctx.maxMemoryBytes == nil
									then
										if type(v1) == "number" and v1 == v1 and v1 > -1 and v1 <= 65536 then
											stack[ra] = table.create(if v1 >= 0 then math.floor(v1) else 0)
											pc = argD[pc]
											continue
										end
									end
								else
									local v1 = stack[argB[pc]]
									local v2 = if op == VOP_FASTCALL2 then stack[argC[pc]] else auxVal[pc]
									if ra == 0 then
										if
											a == LBF_TABLE_INSERT
											and ctx.maxTableSize == nil
											and ctx.maxMemoryBytes == nil
										then
											if
												type(v1) == "table"
												and not table.isfrozen(v1)
												and getmetatable(v1 :: any) == nil
												and not isReadOnlyProxy(v1)
											then
												table.insert(v1, v2)
												pc = argD[pc]
												continue
											end
										elseif a == LBF_SETMETATABLE then
											if
												type(v1) == "table"
												and not table.isfrozen(v1)
												and (v2 == nil or type(v2) == "table")
											then
												local cur = getmetatable(v1 :: any)
												if
													cur == nil
													or (type(cur) == "table" and rawget(cur, "__metatable") == nil)
												then
													local curEnv = meta.env
													if v1 == curEnv or v1 == ctx.env or isTrackedEnv(v1) then
														invalidateEnvAll(
															if v1 == curEnv or v1 == ctx.env then ctx else nil,
															v1 :: any
														)
													end
													setmetatable(v1 :: any, v2 :: any)
													if v2 ~= nil and rawget(v2, "__metatable") ~= nil then
														recordLockedMetatable(v1, v2)
													elseif v2 == nil and cur ~= nil then
														recordLockedMetatable(v1, nil)
													end
													pc = argD[pc]
													continue
												end
											end
										end
									elseif a == LBF_STRING_BYTE then
										if type(v1) == "string" and type(v2) == "number" then
											local res = string.byte(v1, v2)
											if res ~= nil then
												stack[ra] = res
												pc = argD[pc]
												continue
											end
										end
									elseif a == LBF_STRING_SUB then
										if type(v1) == "string" and type(v2) == "number" then
											stack[ra] = string.sub(v1, v2)
											pc = argD[pc]
											continue
										end
									elseif a == LBF_RAWEQUAL then
										stack[ra] = rawequal(v1, v2)
										pc = argD[pc]
										continue
									elseif
										a == LBF_TABLE_CREATE
										and ctx.maxTableSize == nil
										and ctx.maxMemoryBytes == nil
									then
										if type(v1) == "number" and v1 == v1 and v1 > -1 and v1 <= 65536 then
											stack[ra] = table.create((if v1 >= 0 then math.floor(v1) else 0), v2)
											pc = argD[pc]
											continue
										end
									elseif a == LBF_SETMETATABLE then
										if
											type(v1) == "table"
											and not table.isfrozen(v1)
											and (v2 == nil or type(v2) == "table")
										then
											local cur = getmetatable(v1 :: any)
											if
												cur == nil
												or (type(cur) == "table" and rawget(cur, "__metatable") == nil)
											then
												local curEnv = meta.env
												if v1 == curEnv or v1 == ctx.env or isTrackedEnv(v1) then
													invalidateEnvAll(
														if v1 == curEnv or v1 == ctx.env then ctx else nil,
														v1 :: any
													)
												end
												local res = setmetatable(v1 :: any, v2 :: any)
												if v2 ~= nil and rawget(v2, "__metatable") ~= nil then
													recordLockedMetatable(v1, v2)
												elseif v2 == nil and cur ~= nil then
													recordLockedMetatable(v1, nil)
												end
												stack[ra] = res
												pc = argD[pc]
												continue
											end
										end
									elseif type(v1) == "number" and type(v2) == "number" then
										if a == LBF_BIT32_BXOR then
											stack[ra] = bit32.bxor(v1, v2)
											pc = argD[pc]
											continue
										elseif a == LBF_BIT32_BAND then
											stack[ra] = bit32.band(v1, v2)
											pc = argD[pc]
											continue
										elseif a == LBF_BIT32_BOR then
											stack[ra] = bit32.bor(v1, v2)
											pc = argD[pc]
											continue
										elseif a == LBF_BIT32_LSHIFT then
											stack[ra] = bit32.lshift(v1, v2)
											pc = argD[pc]
											continue
										elseif a == LBF_BIT32_RSHIFT then
											stack[ra] = bit32.rshift(v1, v2)
											pc = argD[pc]
											continue
										elseif a == LBF_BIT32_BTEST then
											stack[ra] = bit32.btest(v1, v2)
											pc = argD[pc]
											continue
										elseif a == LBF_MATH_MIN then
											stack[ra] = math.min(v1, v2)
											pc = argD[pc]
											continue
										elseif a == LBF_MATH_MAX then
											stack[ra] = math.max(v1, v2)
											pc = argD[pc]
											continue
										end
									end
								end
							end
						end
						frame.pc = pc
						local nextPc = execFastcallOp(frame, pc, op)
						if hasLimits and nextPc > pc + 2 then
							local steps = pc - blockStartPc + 1
							insnCount += if steps > 0 then steps else 1
							if insnCount >= checkThreshold then
								insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, false)
							end
							blockStartPc = nextPc
						end
						pc = nextPc
					elseif op == VOP_FASTCALL3 then
						if ctx.safeenv and fcRa ~= nil then
							local ra = fcRa[pc]
							if ra ~= nil then
								local v1 = stack[argB[pc]]
								local v2 = stack[argC[pc]]
								local v3 = stack[argB[pc + 1]]
								if a == LBF_STRING_SUB then
									if type(v1) == "string" and type(v2) == "number" and type(v3) == "number" then
										stack[ra] = string.sub(v1, v2, v3)
										pc = argD[pc]
										continue
									end
								elseif a == LBF_MATH_CLAMP then
									if
										type(v1) == "number"
										and type(v2) == "number"
										and type(v3) == "number"
										and v2 <= v3
									then
										stack[ra] = math.clamp(v1, v2, v3)
										pc = argD[pc]
										continue
									end
								end
							end
						end
						frame.pc = pc
						local nextPc = execFastcallOp(frame, pc, op)
						if hasLimits and nextPc > pc + 2 then
							local steps = pc - blockStartPc + 1
							insnCount += if steps > 0 then steps else 1
							if insnCount >= checkThreshold then
								insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, false)
							end
							blockStartPc = nextPc
						end
						pc = nextPc
					else -- VOP_FASTCALL
						frame.pc = pc
						local nextPc = execFastcallOp(frame, pc, op)
						if hasLimits and nextPc > pc + 2 then
							local steps = pc - blockStartPc + 1
							insnCount += if steps > 0 then steps else 1
							if insnCount >= checkThreshold then
								insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, false)
							end
							blockStartPc = nextPc
						end
						pc = nextPc
					end
				else
					if op == VOP_NEWCLOSURE then
						frame.pc = pc
						if hasLimits then
							local steps = pc - blockStartPc + 1
							insnCount += if steps > 0 then steps else 1
							if insnCount >= checkThreshold then
								insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, false)
							end
						end
						pc = spawnChildClosure(frame, pc, a, argD[pc], false)
						if hasLimits then
							blockStartPc = pc
						end
					elseif op == VOP_FORGLOOP then
						frame.pc = pc
						local gen = stack[a]
						local nvars = argC[pc]
						local targetPc = argD[pc]
						local tbl = stack[a + 1]
						if gen == inext and nvars <= 2 and type(tbl) == "table" then
							local nextIdx = (stack[a + 2] or 0) + 1
							local v2 = rawget(tbl, nextIdx)
							if v2 ~= nil then
								stack[a + 3] = nextIdx
								if nvars == 2 then
									local wr = ctx.resourceLimitWrappers
									if
										(wr ~= nil or ctx.needsHostWrappers)
										and (type(v2) == "function" or type(v2) == "table")
									then
										v2 = wrapExtractedValue(v2, wr)
									end
									stack[a + 4] = v2
								end
								stack[a + 2] = nextIdx
								if hasLimits then
									local steps = pc - blockStartPc + 1
									insnCount += if steps > 0 then steps else 1
									if insnCount >= checkThreshold then
										insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, true)
									end
									blockStartPc = targetPc
								end
								pc = targetPc
							else
								stack[a + 3] = nil
								pc += 2
							end
						elseif (gen == hostNext or gen == vmNext) and nvars <= 2 and type(tbl) == "table" then
							local k1, v2 = hostNext(tbl, stack[a + 2])
							if k1 ~= nil then
								local rawK1 = k1
								local wr = ctx.resourceLimitWrappers
								if type(k1) == "function" or type(k1) == "table" then
									k1 = wrapExtractedValue(k1, wr)
								end
								stack[a + 3] = k1
								if nvars == 2 then
									if v2 ~= nil and (type(v2) == "function" or type(v2) == "table") then
										v2 = wrapExtractedValue(v2, wr)
									end
									stack[a + 4] = v2
								end
								stack[a + 2] = rawK1
								if hasLimits then
									local steps = pc - blockStartPc + 1
									insnCount += if steps > 0 then steps else 1
									if insnCount >= checkThreshold then
										insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, true)
									end
									blockStartPc = targetPc
								end
								pc = targetPc
							else
								stack[a + 3] = nil
								pc += 2
							end
						else
							if hasLimits then
								ctx.insnCount = insnCount
							end
							local nextPc = execForGLoopSlow(frame, pc, a, nvars, targetPc)
							if hasLimits then
								insnCount = ctx.insnCount
								if nextPc ~= pc + 2 then
									local steps = pc - blockStartPc + 1
									insnCount += if steps > 0 then steps else 1
									if ctx.interrupted or insnCount >= checkThreshold then
										insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, true)
									end
									blockStartPc = nextPc
								end
							end
							pc = nextPc
						end
					else
						frame.pc = pc
						if hasLimits then
							local steps = pc - blockStartPc + 1
							insnCount += if steps > 0 then steps else 1
							ctx.insnCount = insnCount
							if ctx.interrupted or insnCount >= checkThreshold then
								checkBudgetSlow(ctx, frame, pc, false)
							end
						end
						pc = stepColdOpcode(frame, pc, op, a)
						if hasLimits then
							insnCount = ctx.insnCount
							checkThreshold = computeCheckThreshold(ctx)
							blockStartPc = pc
						end
					end
				end
			else
				if op <= 65 then
					if op <= 55 then
						if op == VOP_DUPTABLE then
							local maxTbl = ctx.maxTableSize
							local tc = pdata.kValues[argD[pc]]
							local kLen = if type(tc) == "table" then (tc :: { length: number }).length else 0
							if maxTbl ~= nil and kLen > maxTbl then
								frame.pc = pc
								error("table size limit exceeded", 0)
							end
							if ctx.maxMemoryBytes ~= nil then
								frame.pc = pc
								chargeMemory(ctx, kLen * 32 + 64)
							end
							stack[a] = table.clone(auxVal[pc])
							pc += 1
						elseif op == VOP_NEWTABLE then
							local maxTbl = ctx.maxTableSize
							local alloc = argD[pc]
							local bRaw = argB[pc] - 1
							local hashSize = if bRaw > 0 then bit32.lshift(1, bRaw - 1) else 0
							if maxTbl ~= nil then
								local rawAux = pdata.code[pc + 1] or 0
								if rawAux > maxTbl or hashSize > maxTbl or rawAux + hashSize > maxTbl then
									frame.pc = pc
									error("table size limit exceeded", 0)
								end
							end
							if ctx.maxMemoryBytes ~= nil then
								frame.pc = pc
								chargeMemory(ctx, (alloc + hashSize) * 16 + 64)
							end
							if alloc > 0 then
								stack[a] = table.create(alloc)
							elseif bRaw > 0 then
								stack[a] = cloneDuptableSeed(bit32.lshift(1, bRaw - 1))
							else
								stack[a] = {}
							end
							pc += 2
						elseif op == VOP_SETLIST then
							frame.pc = pc
							local bBase = argB[pc]
							local cRaw = argC[pc]
							local aux = argD[pc]
							local cnt = if cRaw == 0 then (frame.top - bBase) else (cRaw - 1)
							local maxTbl = ctx.maxTableSize
							if maxTbl ~= nil and cnt > 0 and (cnt > maxTbl or (aux + cnt - 1) > maxTbl) then
								error("table size limit exceeded", 0)
							end
							if ctx.maxMemoryBytes ~= nil and cnt > 0 then
								chargeMemory(ctx, cnt * 16)
							end
							local tbl = stack[a]
							for i = 0, cnt - 1 do
								tbl[aux + i] = stack[bBase + i]
							end
							pc += 2
						elseif op == VOP_FORNPREP then
							frame.pc = pc
							local nextPc = execForNPrep(frame, pc, a, argD[pc])
							if hasLimits then
								local steps = pc - blockStartPc + 1
								insnCount += if steps > 0 then steps else 1
								if insnCount >= checkThreshold then
									insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, nextPc <= pc)
								end
								blockStartPc = nextPc
							end
							pc = nextPc
						elseif op == VOP_FORGPREP then
							frame.pc = pc
							if hasLimits then
								ctx.insnCount = insnCount
							end
							local nextPc = execForGPrep(frame, op, a, argD[pc])
							if hasLimits then
								local afterCount = ctx.insnCount
								local metaRan = afterCount ~= insnCount or ctx.interrupted
								if metaRan then
									insnCount = afterCount
								end
								local steps = pc - blockStartPc + 1
								insnCount += if steps > 0 then steps else 1
								if ctx.interrupted or insnCount >= checkThreshold then
									insnCount, checkThreshold =
										reloadBudget(ctx, frame, pc, insnCount, nextPc <= pc or metaRan)
								end
								blockStartPc = nextPc
							end
							pc = nextPc
						elseif op == VOP_FASTPCALL then
							if a == 0 and bit32.btest(ctx.safeRootsMask, ROOT_BIT_PCALL) then
								local ra = auxVal[pc]
								local callB = argB[pc]
								local callNresults = argC[pc]
								local afterCallPc = argD[pc]
								local callArgs = if callB == 0 then (frame.top - (ra + 1)) else (callB - 1)
								local argFn = if callArgs >= 1 then stack[ra + 1] else nil
								if argFn ~= nil and (type(argFn) == "function" or type(argFn) == "table") then
									argFn = wrapExtractedValue(argFn, ctx.resourceLimitWrappers)
								end
								local argMeta = if type(argFn) == "function" then closureMeta[argFn] else nil
								if argMeta ~= nil then
									if hasLimits then
										local steps = pc - blockStartPc + 1
										insnCount += if steps > 0 then steps else 1
										if insnCount >= checkThreshold then
											insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, true)
										else
											ctx.insnCount = insnCount
										end
									end
									frame.pc = pc
									frame = pushInVmPcallFrame(
										tstate,
										frame,
										stack,
										ra,
										callArgs,
										callNresults,
										afterCallPc,
										argFn,
										argMeta
									)
									stack = frame.stack
									curClosure = argFn
									if argMeta ~= meta then
										meta = argMeta
										local calleeCtx = argMeta.ctx
										if calleeCtx ~= ctx then
											ctx = calleeCtx
											hasLimits = ctx.hasLimits
											insnCount = ctx.insnCount
											checkThreshold = computeCheckThreshold(ctx)
											hasLineHook = ctx.hasLineHook
										end
										upvals = argMeta.upvals
										pdata = meta.pdata :: PredecodedProto
										ops = pdata.ops
										argA = pdata.argA
										argB = pdata.argB
										argC = pdata.argC
										argD = pdata.argD
										auxVal = pdata.auxVal
										fcRa = pdata.fcRa
									end
									pc = 1
									if hasLimits then
										blockStartPc = 1
									end
									if ctx.hasDebugHooks then
										insnCount, checkThreshold = fireOnCallHook(
											ctx,
											frame,
											tstate.depth,
											1,
											hasLimits,
											insnCount,
											checkThreshold
										)
									end
									continue
								end
							end
							pc += 1
						elseif op == VOP_LOADNIL then
							stack[a] = nil
							pc += 1
						else -- VOP_LOADB
							if hasLimits then
								local steps = pc - blockStartPc + 1
								insnCount += if steps > 0 then steps else 1
								if insnCount >= checkThreshold then
									insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, false)
								end
								blockStartPc = argC[pc]
							end
							stack[a] = argB[pc] ~= 0
							pc = argC[pc]
						end
					elseif op <= 61 then
						local lhs = stack[argB[pc]]
						local rhs = if op <= 58 then stack[argC[pc]] else auxVal[pc]
						if type(lhs) == "number" and type(rhs) == "number" then
							if op == VOP_DIV then
								stack[a] = lhs / rhs
							elseif op == VOP_IDIV then
								stack[a] = lhs // rhs
							elseif op == VOP_DIVK then
								stack[a] = lhs / rhs
							elseif op == VOP_IDIVK then
								stack[a] = lhs // rhs
							elseif op == VOP_POW then
								stack[a] = lhs ^ rhs
							else -- VOP_POWK
								stack[a] = if rhs == 0.5 then math.sqrt(lhs) else lhs ^ rhs
							end
						else
							stack[a], insnCount, checkThreshold =
								execArithSlow(ctx, frame, pc, op, lhs, rhs, hasLimits, insnCount, checkThreshold)
						end
						pc += 1
					else
						if op == VOP_AND then
							stack[a] = stack[argB[pc]] and stack[argC[pc]]
						elseif op == VOP_OR then
							stack[a] = stack[argB[pc]] or stack[argC[pc]]
						elseif op == VOP_ANDK then
							stack[a] = stack[argB[pc]] and auxVal[pc]
						else -- VOP_ORK
							stack[a] = stack[argB[pc]] or auxVal[pc]
						end
						pc += 1
					end
				elseif op <= 74 then
					if op <= 70 then
						if op == VOP_NOT then
							stack[a] = not stack[argB[pc]]
							pc += 1
						elseif op == VOP_MINUS then
							local v = stack[argB[pc]]
							if type(v) == "number" then
								stack[a] = -v
							else
								stack[a], insnCount, checkThreshold =
									execArithSlow(ctx, frame, pc, op, v, nil, hasLimits, insnCount, checkThreshold)
							end
							pc += 1
						elseif op == VOP_LENGTH then
							local v = stack[argB[pc]]
							if type(v) == "string" or (type(v) == "table" and getmetatable(v :: any) == nil) then
								stack[a] = #v
							else
								stack[a], insnCount, checkThreshold =
									execArithSlow(ctx, frame, pc, op, v, nil, hasLimits, insnCount, checkThreshold)
							end
							pc += 1
						elseif op == VOP_CONCAT then
							frame.pc = pc
							if hasLimits then
								ctx.insnCount = insnCount
							end
							execConcat(stack, a, argB[pc], argC[pc], ctx.maxStringLength, ctx)
							if hasLimits and (ctx.insnCount ~= insnCount or ctx.interrupted) then
								insnCount, checkThreshold = syncAfterExternal(ctx, frame, pc, checkThreshold)
							end
							pc += 1
						else -- VOP_PREPVARARGS
							pc += 1
						end
					else
						frame.pc = pc
						local taken: boolean
						local notFlag = argC[pc] ~= 0
						if op == VOP_JUMPXEQKNIL then
							taken = (stack[a] == nil) ~= notFlag
						else
							taken = (stack[a] == auxVal[pc]) ~= notFlag
						end
						if taken then
							local target = argD[pc]
							if hasLimits then
								local steps = pc - blockStartPc + 1
								insnCount += if steps > 0 then steps else 1
								if insnCount >= checkThreshold then
									insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, target <= pc)
								end
								blockStartPc = target
							end
							pc = target
						else
							pc += 2
						end
					end
				elseif op == VOP_GETVARARGS then
					local b = argB[pc]
					local nvarargs = frame.nvarargs
					local varargs = frame.varargs
					local cnt = if b == 0 then nvarargs else (b - 1)
					for i = 1, cnt do
						stack[a + i - 1] = varargs[i]
					end
					if b == 0 then
						frame.top = a + nvarargs
					end
					pc += 1
				else
					frame.pc = pc
					if hasLimits then
						ctx.insnCount = insnCount
					end
					local nextPc = stepColdOpcode(frame, pc, op, a)
					if hasLimits then
						insnCount = ctx.insnCount
						checkThreshold = computeCheckThreshold(ctx)
						if nextPc ~= pc + 1 and nextPc ~= pc + 2 then
							local steps = pc - blockStartPc + 1
							insnCount += if steps > 0 then steps else 1
							if ctx.interrupted or insnCount >= checkThreshold then
								insnCount, checkThreshold = reloadBudget(ctx, frame, pc, insnCount, nextPc <= pc)
							end
							blockStartPc = nextPc
						end
					end
					pc = nextPc
				end
			end
		end
	end

	return runLoopGuarded
end

return table.freeze({
	createRunner = createRunner,
})
