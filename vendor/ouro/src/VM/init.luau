--!strict
--[[
Pure-Luau Luau 0.748 register VM with isolated environments, execution budgets, and debug hooks (`Ouro.VM`).
Pairs dual `@native` unguarded and guarded dispatch loops with static bytecode verification.

```luau
local Ouro = require("./ouro")

local bytecode = assert(Ouro.compile("return math.abs(-42)"))
local env = Ouro.VM.createEnvironment({ libraries = { "base", "math" }, readOnly = true })
local fn = assert(Ouro.VM.loadBytecode(bytecode, { env = env, instructionLimit = 10_000 }))
assert(fn() == 42)
```

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm)
]]
-- Upstream Luau is MIT licensed. See ../../LICENSE.md and ../../UPSTREAM.json.
local BytecodeCodec = require("./BytecodeCodec")
local BytecodeDefs = require("./BytecodeDefs")
local Dispatch = require("@self/Dispatch")
local RuntimeEnv = require("@self/RuntimeEnv")
local Types = require("./Types")
local Verifier = require("@self/Verifier")

--- @ignore
type Proto = Types.Proto
--- @ignore
type ProtoModule = Types.ProtoModule
--- @ignore
type CompileOptions = Types.CompileOptions
--- @ignore
type BytecodeDecoder = Types.BytecodeDecoder
--- @ignore
type LoadMode = Types.LoadMode
--- @ignore
type LoadOptions = Types.LoadOptions
--- @ignore
type EnvironmentOptions = Types.EnvironmentOptions
--- @ignore
type ResourceLimits = Types.ResourceLimits
--- @ignore
type DebugFrameInfo = Types.DebugFrameInfo
--- @ignore
type CoverageEntry = Types.CoverageEntry
--- @ignore
type UpvalueInfo = Types.UpvalueInfo
--- @ignore
type SandboxPreset = Types.SandboxPreset
--- @ignore
type SandboxPresetConfig = Types.SandboxPresetConfig
--- @ignore
type SandboxOptions = Types.SandboxOptions
--- @ignore
type RunOptions = Types.RunOptions
--- @ignore
type SandboxHandle = Types.Sandbox

--- @ignore
type ProtoTemplate = RuntimeEnv.ProtoTemplate
--- @ignore
type PredecodedProto = RuntimeEnv.PredecodedProto
--- @ignore
type ModuleContext = RuntimeEnv.ModuleContext

local Tags = BytecodeDefs.Tags
local LBC_CONSTANT_VECTOR = Tags.LBC_CONSTANT_VECTOR
local LBC_CONSTANT_VECTORD = Tags.LBC_CONSTANT_VECTORD
local LBC_CONSTANT_TABLE = Tags.LBC_CONSTANT_TABLE
local LBC_CONSTANT_TABLE_WITH_CONSTANTS = Tags.LBC_CONSTANT_TABLE_WITH_CONSTANTS
local LBC_CONSTANT_CLASS_SHAPE = Tags.LBC_CONSTANT_CLASS_SHAPE

local protoModuleCache: { [ProtoModule]: { [number]: ProtoTemplate } } = setmetatable({}, { __mode = "k" }) :: any

local formatChunkSrc = RuntimeEnv.formatChunkSrc
local validateLoadOptions = RuntimeEnv.validateLoadOptions
local argError = RuntimeEnv.argError

RuntimeEnv.registerCallerErrorSource()

local function isPlainFrozenTable(t: any): boolean
	return type(t) == "table" and getmetatable(t) == nil and table.isfrozen(t)
end

local function isDeepFrozenModule(mod: ProtoModule, protos: { Proto }): boolean
	if not (isPlainFrozenTable(mod) and isPlainFrozenTable(protos)) then
		return false
	end
	if mod.strings ~= nil and not isPlainFrozenTable(mod.strings) then
		return false
	end
	if mod.userdataTypes ~= nil and not isPlainFrozenTable(mod.userdataTypes) then
		return false
	end
	for i = 1, #protos do
		local p = protos[i]
		if not isPlainFrozenTable(p) then
			return false
		end
		local kTypes = p.kTypes
		local kValues = p.kValues
		if
			not (
				isPlainFrozenTable(p.code)
				and isPlainFrozenTable(kTypes)
				and isPlainFrozenTable(kValues)
				and isPlainFrozenTable(p.p)
				and (p.upvalues == nil or isPlainFrozenTable(p.upvalues))
			)
		then
			return false
		end
		for ki = 1, #kTypes do
			local kt = kTypes[ki]
			if kt == LBC_CONSTANT_VECTOR or kt == LBC_CONSTANT_VECTORD then
				if not isPlainFrozenTable(kValues[ki]) then
					return false
				end
			elseif kt == LBC_CONSTANT_TABLE then
				local kv = kValues[ki]
				if not (isPlainFrozenTable(kv) and isPlainFrozenTable(kv.keys)) then
					return false
				end
			elseif kt == LBC_CONSTANT_TABLE_WITH_CONSTANTS then
				local kv = kValues[ki]
				if
					not (isPlainFrozenTable(kv) and isPlainFrozenTable(kv.keys) and isPlainFrozenTable(kv.constants))
				then
					return false
				end
			elseif kt == LBC_CONSTANT_CLASS_SHAPE then
				local kv = kValues[ki]
				if
					not (
						isPlainFrozenTable(kv)
						and isPlainFrozenTable(kv.propertyNames)
						and isPlainFrozenTable(kv.methodNames)
					)
				then
					return false
				end
			end
		end
	end
	return true
end

local function snapshotProtoKValues(kTypes: { number }, kValues: { any }): { any }
	local out = table.clone(kValues)
	for ki = 1, #kTypes do
		local kt = kTypes[ki]
		local kv = out[ki]
		if type(kv) == "table" then
			if (kt == LBC_CONSTANT_VECTOR or kt == LBC_CONSTANT_VECTORD) and not table.isfrozen(kv) then
				out[ki] = table.clone(kv)
			elseif kt == LBC_CONSTANT_TABLE and (not table.isfrozen(kv) or not table.isfrozen(kv.keys)) then
				local cloned = table.clone(kv)
				cloned.keys = table.clone(kv.keys)
				out[ki] = cloned
			elseif
				kt == LBC_CONSTANT_TABLE_WITH_CONSTANTS
				and (
					not table.isfrozen(kv)
					or not table.isfrozen(kv.keys)
					or (type(kv.constants) == "table" and not table.isfrozen(kv.constants))
				)
			then
				local cloned = table.clone(kv)
				cloned.keys = table.clone(kv.keys)
				if type(kv.constants) == "table" then
					cloned.constants = table.clone(kv.constants)
				end
				out[ki] = cloned
			end
		end
	end
	return out
end

local function snapshotMutableProtos(protos: { Proto }): { Proto }
	local clonedProtos = table.create(#protos) :: { Proto }
	for i = 1, #protos do
		local p = protos[i]
		local cp: Proto = {
			id = p.id,
			maxstacksize = p.maxstacksize,
			numparams = p.numparams,
			nups = p.nups,
			isvararg = p.isvararg,
			flags = p.flags,
			code = table.clone(p.code),
			kTypes = table.clone(p.kTypes),
			kValues = snapshotProtoKValues(p.kTypes, p.kValues),
			p = table.clone(p.p),
			linedefined = p.linedefined,
			debugname = p.debugname,
			lineData = p.lineData,
			linegaplog2 = p.linegaplog2,
			locvars = if p.locvars ~= nil then table.clone(p.locvars) else nil,
			upvalues = if p.upvalues ~= nil then table.clone(p.upvalues) else nil,
			typeinfo = p.typeinfo,
		}
		clonedProtos[i] = cp
	end
	return clonedProtos
end

local function loadProtoInternal(
	protoModule: ProtoModule,
	chunkname: string?,
	customEnv: { [any]: any }?,
	loadOpts: LoadOptions?,
	trusted: boolean,
	ephemeral: boolean,
	fromBinary: boolean?
): (((...any) -> ...any)?, string?)
	if type(protoModule) ~= "table" or getmetatable(protoModule :: any) ~= nil then
		return nil, "invalid proto module"
	end
	if chunkname ~= nil and type(chunkname) ~= "string" then
		return nil, "invalid chunk name"
	end
	if loadOpts ~= nil and type(loadOpts) ~= "table" then
		return nil, "invalid load options"
	end
	if customEnv ~= nil and type(customEnv) ~= "table" then
		return nil, "invalid env table"
	end
	if protoModule.version == Tags.LBC_VERSION_CLASSES then
		return nil, "unsupported experimental class bytecode (v100)"
	end
	local protos = protoModule.protos
	local mainid = protoModule.mainid
	if type(protos) ~= "table" or getmetatable(protos :: any) ~= nil or #protos == 0 then
		return nil, "invalid protos table"
	end
	if type(mainid) ~= "number" or mainid ~= math.floor(mainid) or mainid < 0 or mainid >= #protos then
		return nil, "invalid main proto id"
	end
	local mainProto = protos[mainid + 1]
	if not mainProto then
		return nil, "invalid main proto id"
	end
	local shortSrc: string = formatChunkSrc(chunkname or "=chunk")

	local mainTmpl: ProtoTemplate? = nil
	local cached = if not ephemeral then protoModuleCache[protoModule] else nil
	local templates: { [number]: ProtoTemplate }
	if cached ~= nil then
		templates = cached
	elseif ephemeral and fromBinary then
		if mainProto.nups ~= 0 then
			return nil, "main proto cannot have upvalues"
		end
		local nprotos = #protos
		templates = {}
		local tmpl, verifyErr = Verifier.verifyAndPredecodeProto(mainProto, protos, true)
		if not tmpl then
			return nil, verifyErr
		end
		mainTmpl = tmpl
		templates[mainProto.id + 1] = tmpl
		for i = 1, nprotos do
			local p = protos[i]
			if p ~= mainProto then
				local pErr = Verifier.verifyProtoBody(p, protos, true)
				if pErr then
					return nil, pErr
				end
			end
		end
	elseif not ephemeral and isDeepFrozenModule(protoModule, protos) then
		local verifyErr = Verifier.verifyModule(protoModule, trusted, fromBinary)
		if verifyErr then
			return nil, verifyErr
		end
		local freshTemplates: { [number]: ProtoTemplate } = {}
		protoModuleCache[protoModule] = freshTemplates
		templates = freshTemplates
	else
		local verifyErr = Verifier.verifyModule(protoModule, trusted, fromBinary)
		if verifyErr then
			return nil, verifyErr
		end
		if not trusted and not fromBinary then
			protos = snapshotMutableProtos(protos)
			mainProto = protos[mainid + 1]
		end
		templates = {}
		if not ephemeral then
			for i = 1, #protos do
				local p = protos[i]
				templates[p.id + 1] = Verifier.predecodeProtoTemplate(p)
			end
		end
	end

	local env: { [any]: any }
	local safeRootsMask: number
	local needsHostWrappers = false
	if customEnv ~= nil then
		env = customEnv
		safeRootsMask = RuntimeEnv.computeSafeRootsMask(env, loadOpts)
		needsHostWrappers = RuntimeEnv.envNeedsHostWrappers(env) or (loadOpts ~= nil and loadOpts.getGlobal ~= nil)
	else
		local rawRl = if loadOpts ~= nil then loadOpts.resourceLimits else nil
		local envOpts: EnvironmentOptions? = if rawRl ~= nil and (rawRl :: any) ~= false
			then { resourceLimits = rawRl :: ResourceLimits }
			else nil
		env = RuntimeEnv.createEnvironment(nil, envOpts)
		safeRootsMask = RuntimeEnv.computeDefaultSafeRootsMask(loadOpts)
		needsHostWrappers = loadOpts ~= nil and loadOpts.getGlobal ~= nil
	end
	local ctx: ModuleContext = RuntimeEnv.createModuleContext(
		protos,
		mainProto,
		templates,
		shortSrc,
		env,
		safeRootsMask,
		needsHostWrappers,
		loadOpts,
		true
	)
	local mainIdx = mainProto.id + 1
	if not mainTmpl then
		mainTmpl = templates[mainIdx]
		if not mainTmpl then
			mainTmpl = Verifier.predecodeProtoTemplate(mainProto)
			templates[mainIdx] = mainTmpl
		end
	end
	ctx.predecoded[mainIdx] =
		Verifier.instantiatePredecoded(mainTmpl :: ProtoTemplate, mainProto, env, ctx.safeRootsMask)

	return Dispatch.instantiateClosure(ctx, mainProto, Dispatch.EMPTY_UPVALS, env), nil
end

local function loadProto(protoModule: ProtoModule, options: LoadOptions?): (((...any) -> ...any)?, string?)
	validateLoadOptions(options, 3)
	if type(protoModule) ~= "table" then
		argError("bad argument #1 to 'loadProto' (ProtoModule table expected, got " .. type(protoModule) .. ")", 2)
	end
	local chunkname = if options then options.name else nil
	local customEnv = if options then options.env else nil
	local ok, closureOrErr, loadErr =
		pcall(loadProtoInternal, protoModule, chunkname, customEnv, options, false, false, false)
	if not ok then
		return nil, tostring(closureOrErr)
	end
	return closureOrErr, loadErr
end

local function loadBytecodeInternal(
	bytecode: string | buffer,
	options: LoadOptions?,
	defaultName: string?
): (((...any) -> ...any)?, string?)
	local chunkType = type(bytecode)
	if chunkType == "buffer" then
		local buf = bytecode :: buffer
		local len = buffer.len(buf)
		if len == 0 then
			return nil, "empty bytecode"
		end
		if buffer.readu8(buf, 0) == 0 then
			return nil, buffer.readstring(buf, 1, len - 1)
		end
	elseif chunkType == "string" then
		local str = bytecode :: string
		if #str == 0 then
			return nil, "empty bytecode"
		end
		local firstByte = string.byte(str, 1)
		if firstByte == 0 then
			return nil, string.sub(str, 2)
		end
	end
	local decoder = if options then options.decoder else nil
	local protoMod, deserErr = BytecodeCodec._deserializeMutable(bytecode, decoder)
	if not protoMod then
		return nil, deserErr or "invalid bytecode"
	end
	local chunkname = (if options then options.name else nil) or defaultName
	local env = if options then options.env else nil
	local okLoad, closureOrErr, loadErr =
		pcall(loadProtoInternal, protoMod, chunkname, env, options, false, true, decoder == nil)
	if not okLoad then
		return nil, tostring(closureOrErr)
	end
	return closureOrErr, loadErr
end

local function loadBytecode(bytecode: string | buffer, options: LoadOptions?): (((...any) -> ...any)?, string?)
	validateLoadOptions(options, 3)
	local chunkType = type(bytecode)
	if chunkType ~= "buffer" and chunkType ~= "string" then
		argError("bad argument #1 to 'loadBytecode' (string or buffer expected, got " .. chunkType .. ")", 2)
	end
	return loadBytecodeInternal(bytecode, options, nil)
end

local lazyCompiler: any = nil

local function getCompiler(): any?
	if lazyCompiler == nil then
		local requireFn: any = require
		local ok, mod = pcall(requireFn, "./Compiler")
		if ok and mod ~= nil then
			lazyCompiler = mod
		end
	end
	return lazyCompiler
end

local function formatCompileError(chunkname: string?, source: string, err: string?): string
	local msg = err or "compile error"
	local src = formatChunkSrc(chunkname or source)
	if string.sub(msg, 1, 1) == ":" then
		return src .. msg
	end
	return src .. ": " .. msg
end

local function loadValidated(
	chunk: string | buffer | ProtoModule,
	options: LoadOptions?
): (((...any) -> ...any)?, string?)
	local chunkname = if options then options.name else nil
	local mode = if options then options.mode else nil
	local chunkType = type(chunk)
	if chunkType == "table" then
		if mode == "text" then
			argError("ProtoModule cannot be loaded in text mode", 3)
		end
		local customEnv = if options then options.env else nil
		local ok, closureOrErr, loadErr =
			pcall(loadProtoInternal, chunk :: ProtoModule, chunkname, customEnv, options, false, false, false)
		if not ok then
			return nil, tostring(closureOrErr)
		end
		return closureOrErr, loadErr
	elseif chunkType == "buffer" then
		if mode == "text" then
			argError("buffer cannot be loaded in text mode", 3)
		end
		return loadBytecodeInternal(chunk :: buffer, options, nil)
	elseif chunkType ~= "string" then
		argError(
			"bad argument #1 to 'load' (expected source string, bytecode buffer, or ProtoModule, got "
				.. chunkType
				.. ")",
			3
		)
	end

	local str = chunk :: string
	if mode == "binary" then
		return loadBytecodeInternal(str, options, nil)
	elseif mode == "auto" and #str > 0 then
		local b = string.byte(str, 1)
		local b2 = string.byte(str, 2)
		if
			b == 0
			or b == 3
			or (
				((b >= 4 and b <= Tags.LBC_VERSION_MAX) or b == Tags.LBC_VERSION_CLASSES)
				and b2 ~= nil
				and b2 >= Tags.LBC_TYPE_VERSION_MIN
				and b2 <= Tags.LBC_TYPE_VERSION_MAX
			)
		then
			return loadBytecodeInternal(str, options, nil)
		end
	end

	local compiler = getCompiler()
	if not compiler then
		return nil, "Compiler module is not available in standalone VM mode; pass precompiled bytecode"
	end
	local compileOpts: CompileOptions? = if options then options.compile else nil
	if compileOpts ~= nil and compileOpts.encoder ~= nil then
		local compileFn: (string, CompileOptions?) -> (string?, string?) = compiler.compile
		local bc, err = compileFn(str, compileOpts)
		if not bc then
			return nil, formatCompileError(chunkname, str, err)
		end
		return loadBytecodeInternal(bc, options, chunkname or str)
	end
	local compileProtoFn: (string, CompileOptions?) -> (ProtoModule?, string?) = compiler.compileProto
	local pm, err = compileProtoFn(str, compileOpts)
	if not pm then
		return nil, formatCompileError(chunkname, str, err)
	end
	local env = if options then options.env else nil
	local okLoad, closureOrErr, loadErr =
		pcall(loadProtoInternal, pm, chunkname or str, env, options, true, true, false)
	if not okLoad then
		return nil, tostring(closureOrErr)
	end
	return closureOrErr, loadErr
end

local function load(chunk: string | buffer | ProtoModule, options: LoadOptions?): (((...any) -> ...any)?, string?)
	validateLoadOptions(options, 3)
	return loadValidated(chunk, options)
end

local STRICT_LIBRARIES: { string } = table.freeze({
	"base",
	"bit32",
	"math",
	"string",
	"table",
	"utf8",
	"vector",
})

local BALANCED_LIBRARIES: { string } = table.freeze({
	"base",
	"bit32",
	"buffer",
	"coroutine",
	"math",
	"os",
	"string",
	"table",
	"utf8",
	"vector",
})

local STRICT_RESOURCE_LIMITS: ResourceLimits = table.freeze({
	maxStringLength = 65_536,
	maxTableSize = 4_096,
	maxBufferSize = 65_536,
	maxPatternLength = 128,
	maxPatternSteps = 25_000,
	maxMemoryBytes = 4_194_304,
}) :: ResourceLimits

local PRESETS: { [SandboxPreset]: SandboxPresetConfig } = table.freeze({
	strict = table.freeze({
		libraries = STRICT_LIBRARIES,
		inheritHost = false,
		allowDirectives = false,
		instructionLimit = 250_000,
		callLimit = 64,
		timeout = 0.05,
		maxInstructions = 100_000,
		resourceLimits = STRICT_RESOURCE_LIMITS,
	}) :: SandboxPresetConfig,
	balanced = table.freeze({
		libraries = BALANCED_LIBRARIES,
		inheritHost = false,
		allowDirectives = false,
		instructionLimit = 1_000_000,
		callLimit = 128,
		timeout = 0.5,
		maxInstructions = 500_000,
		resourceLimits = RuntimeEnv.DEFAULT_RESOURCE_LIMITS,
	}) :: SandboxPresetConfig,
	trusted = table.freeze({
		libraries = nil,
		inheritHost = false,
		allowDirectives = true,
		instructionLimit = nil,
		callLimit = nil,
		timeout = nil,
		maxInstructions = nil,
		resourceLimits = nil,
	}) :: SandboxPresetConfig,
}) :: any

local cachedSandboxMod: any = nil
local function getSandboxMod(): any
	local m = cachedSandboxMod
	if m == nil then
		m = require("@self/Sandbox")
		m.init(loadValidated, getCompiler, PRESETS)
		cachedSandboxMod = m
	end
	return m
end

local function run(chunk: string | buffer | ProtoModule, options: RunOptions?, ...: any): (boolean, ...any)
	return getSandboxMod().run(chunk, options, ...)
end

local function createSandbox(options: SandboxOptions?): SandboxHandle
	return getSandboxMod().new(options)
end

local function createEnvironment(overrides: { [any]: any }?, options: EnvironmentOptions?): { [any]: any }
	return RuntimeEnv.createEnvironment(overrides, options)
end

local function forkEnvironment(baseEnv: { [any]: any }?, overrides: { [any]: any }?): { [any]: any }
	return RuntimeEnv.sandbox(baseEnv, overrides)
end

local function traceback(threadOrMsg: (thread | string)?, messageOrLevel: (string | number)?, level: number?): string
	return RuntimeEnv.vmTraceback(threadOrMsg, messageOrLevel, level)
end

local function getCoverage(fn: any): { CoverageEntry }?
	return RuntimeEnv.vmGetCoverage(fn)
end

local function cloneFunction(fn: any, newEnv: { [any]: any }?, loadOptions: LoadOptions?): ((...any) -> ...any)?
	return Dispatch.cloneFunction(fn, newEnv, loadOptions)
end

local function getUpvalues(fn: any): { UpvalueInfo }?
	return RuntimeEnv.vmGetUpvalues(fn)
end

local function setUpvalue(fn: any, index: number, value: any): boolean
	return RuntimeEnv.vmSetUpvalue(fn, index, value)
end

local function resetBudget(fn: any): boolean
	return RuntimeEnv.vmResetBudget(fn)
end

return table.freeze({
	--[[
	Frozen definitions of the built-in sandbox safety presets (`strict`, `balanced`, `trusted`).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#built-in-safety-presets-ouro-presets)
	]]
	PRESETS = PRESETS :: { [SandboxPreset]: SandboxPresetConfig },
	--[[
	Baseline resource limits used by the `"balanced"` sandbox preset and available for opt-in `LoadOptions.resourceLimits`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#execution-guards)
	]]
	DEFAULT_RESOURCE_LIMITS = RuntimeEnv.DEFAULT_RESOURCE_LIMITS,
	--[[
	Executes source, binary bytecode, or a `ProtoModule` inside a fresh safe-by-default sandbox, returning `(ok, ...resultsOrErr)`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
	]]
	run = run,
	--[[
	Creates a reusable `Sandbox` policy and isolated environment handle (`:run`, `:load`, `:compile`, `:fork`, `:reset`, `:get`, `:set`).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
	]]
	sandbox = createSandbox,
	--[[
	Compiles or deserializes a Luau chunk (source, binary bytecode, or `ProtoModule`) into a callable sandboxed VM closure, returning `(fn, nil)` or `(nil, err)`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#low-level-fast-loading-ouro-load)
	]]
	load = load,
	--[[
	Deserializes binary Luau bytecode (`string` or `buffer`) and loads it into a callable closure without invoking the compiler.

	```luau
	local Ouro = require("./ouro")

	local bytecode = assert(Ouro.compile("return ... + 1"))
	local fn = assert(Ouro.VM.loadBytecode(bytecode))
	assert(fn(41) == 42)
	```

	[Open Documentation](https://ouro.kohl.gg/guide/cookbook/precompiled-bytecode#fast-unguarded-execution-via-vm-loadbytecode)
	]]
	loadBytecode = loadBytecode,
	--[[
	Validates and instantiates a callable closure from an in-memory `ProtoModule`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#precompiled-loading-coverage-debugging)
	]]
	loadProto = loadProto,
	--[[
	Builds an isolated VM global environment table with pure Luau standard libraries or optional host fallbacks.

	```luau
	local Ouro = require("./ouro")

	local env = Ouro.VM.createEnvironment({ greet = function(n: string) return "hi " .. n end }, { libraries = { "base" } })
	local fn = assert(Ouro.load("return greet('world')", { env = env }))
	assert(fn() == "hi world")
	```

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#manual-environments-vm-createenvironment-vm-forkenvironment)
	]]
	createEnvironment = createEnvironment,
	--[[
	Creates a writable per-chunk overlay table backed read-only by `baseEnv` with isolated `PCG32` RNG state.

	```luau
	local Ouro = require("./ouro")

	local base = Ouro.VM.createEnvironment({ sharedVal = 40 })
	local fork = Ouro.VM.forkEnvironment(base, { delta = 2 })
	local fn = assert(Ouro.load("return sharedVal + delta", { env = fork }))
	assert(fn() == 42)
	```

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#manual-environments-vm-createenvironment-vm-forkenvironment)
	]]
	forkEnvironment = forkEnvironment,
	--[[
	Formats a guest VM stack trace matching upstream `luaL_traceback`.

	[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage#inspecting-upvalues-guest-stack-traces)
	]]
	traceback = traceback,
	--[[
	Returns per-proto line execution counts for VM closures compiled with `coverageLevel` `1` or `2`, or `nil` when coverage is disabled.

	```luau
	local Ouro = require("./ouro")

	local fn = assert(Ouro.load("local x = 1\nreturn x + 1", { compile = { coverageLevel = 1 } }))
	assert(fn() == 2)
	local entries = assert(Ouro.VM.getCoverage(fn))
	assert(entries[1].totalHits > 0)
	```

	[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage#collecting-line-coverage-coveragelevel)
	]]
	getCoverage = getCoverage,
	--[[
	Clones a VM closure sharing upvalue references with optional new environment and `LoadOptions` overrides.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#precompiled-loading-coverage-debugging)
	]]
	cloneFunction = cloneFunction,
	--[[
	Inspects captured upvalues (`1`-based) on a VM closure, returning `nil` for non-VM functions.

	[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage#inspecting-upvalues-guest-stack-traces)
	]]
	getUpvalues = getUpvalues,
	--[[
	Mutates an open or closed upvalue slot (`1`-based) on a VM closure, returning `true` on success.

	[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage#inspecting-upvalues-guest-stack-traces)
	]]
	setUpvalue = setUpvalue,
	--[[
	Resets the instruction counter, memory counter, and lazy `timeout` timer for the module context owning `fn`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#execution-guards)
	]]
	resetBudget = resetBudget,
})
