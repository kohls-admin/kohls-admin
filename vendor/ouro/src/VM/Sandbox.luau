--!strict
-- High-level safe-by-default execution (`Ouro.run`) and reusable `Sandbox` handles (`Ouro.sandbox`).
-- Upstream Luau is MIT licensed. See ../../LICENSE.md and ../../UPSTREAM.json.
local RuntimeEnv = require("./RuntimeEnv")
local Types = require("../Types")

type ProtoModule = Types.ProtoModule
type ParseResult = Types.ParseResult
type CompileOptions = Types.CompileOptions
type BytecodeDecoder = Types.BytecodeDecoder
type DebugFrameInfo = Types.DebugFrameInfo
type LoadMode = Types.LoadMode
type LoadOptions = Types.LoadOptions
type ResourceLimits = Types.ResourceLimits
type SandboxPreset = Types.SandboxPreset
type SandboxPresetConfig = Types.SandboxPresetConfig
type SandboxOptions = Types.SandboxOptions
type SandboxLoadOptions = Types.SandboxLoadOptions
type RunOptions = Types.RunOptions
type Sandbox = Types.Sandbox
type ModuleContext = RuntimeEnv.ModuleContext

type LoadFn = (chunk: string | buffer | ProtoModule, options: LoadOptions?) -> (((...any) -> ...any)?, string?)
type GetCompilerFn = () -> any?

RuntimeEnv.registerCallerErrorSource()

local argError = RuntimeEnv.argError
local hostPcall = RuntimeEnv.hostPcall
local closureMeta = RuntimeEnv.closureMeta
local createEnvironment = RuntimeEnv.createEnvironment
local forkEnvironment = RuntimeEnv.sandbox
local cloneReadOnlyEnv = RuntimeEnv.cloneReadOnlyEnv
local hideEnvKey = RuntimeEnv.hideEnvKey
local unhideEnvKey = RuntimeEnv.unhideEnvKey
local isValidLibraryName = RuntimeEnv.isValidLibraryName
local validateCompileOptions = RuntimeEnv.validateCompileOptions
local resetModuleContext = RuntimeEnv.resetModuleContext
local invalidateEnvRoot = RuntimeEnv.invalidateEnvRoot

local PRESET_LOOKUP: { [any]: SandboxPresetConfig } = nil :: any
local PRESET_BALANCED: SandboxPresetConfig = nil :: any

local VALID_SANDBOX_OPTION_KEYS: { [any]: boolean } = table.freeze({
	preset = true,
	globals = true,
	libraries = true,
	inheritHost = true,
	readOnly = true,
	instructionLimit = true,
	callLimit = true,
	timeout = true,
	interruptInterval = true,
	interrupt = true,
	resourceLimits = true,
	compile = true,
	allowDirectives = true,
	getGlobal = true,
	setGlobal = true,
	safeEnv = true,
	onCall = true,
	onReturn = true,
	onLine = true,
	onBreak = true,
}) :: any

local VALID_SANDBOX_LOAD_KEYS: { [any]: boolean } = table.freeze({
	name = true,
	mode = true,
	decoder = true,
	compile = true,
	allowDirectives = true,
	instructionLimit = true,
	callLimit = true,
	timeout = true,
	interruptInterval = true,
	interrupt = true,
	resourceLimits = true,
	getGlobal = true,
	setGlobal = true,
	safeEnv = true,
	onCall = true,
	onReturn = true,
	onLine = true,
	onBreak = true,
}) :: any

local VALID_RUN_OPTION_KEYS: { [any]: boolean } = table.freeze({
	name = true,
	mode = true,
	decoder = true,
	preset = true,
	globals = true,
	libraries = true,
	inheritHost = true,
	readOnly = true,
	instructionLimit = true,
	callLimit = true,
	timeout = true,
	interruptInterval = true,
	interrupt = true,
	resourceLimits = true,
	compile = true,
	allowDirectives = true,
	getGlobal = true,
	setGlobal = true,
	safeEnv = true,
	onCall = true,
	onReturn = true,
	onLine = true,
	onBreak = true,
}) :: any

local VALID_RESOURCE_LIMIT_KEYS: { [any]: boolean } = table.freeze({
	maxStringLength = true,
	maxTableSize = true,
	maxBufferSize = true,
	maxPatternLength = true,
	maxPatternSteps = true,
	maxMemoryBytes = true,
}) :: any

local WEAK_KEY_META = table.freeze({ __mode = "k" })

local PRESET_COMPILE_STRICT: CompileOptions = table.freeze({
	allowDirectives = false,
	maxInstructions = 100_000,
}) :: CompileOptions

local PRESET_COMPILE_BALANCED: CompileOptions = table.freeze({
	allowDirectives = false,
	maxInstructions = 500_000,
}) :: CompileOptions

local PRESET_COMPILE_TRUSTED: CompileOptions = table.freeze({
	allowDirectives = true,
}) :: CompileOptions

local PRESET_COMPILE_OPTS: { [SandboxPreset]: CompileOptions } = table.freeze({
	strict = PRESET_COMPILE_STRICT,
	balanced = PRESET_COMPILE_BALANCED,
	trusted = PRESET_COMPILE_TRUSTED,
}) :: any

local cachedPresetBaseEnvs: { [SandboxPreset]: { [any]: any } } = {}

local function getPresetBaseEnv(preset: SandboxPreset): { [any]: any }
	local env = cachedPresetBaseEnvs[preset]
	if env == nil then
		local cfg = PRESET_LOOKUP[preset]
		env = createEnvironment(nil, {
			libraries = cfg.libraries,
			inheritHost = cfg.inheritHost,
			readOnly = true,
			resourceLimits = cfg.resourceLimits,
		})
		cachedPresetBaseEnvs[preset] = env
	end
	return env
end

local vmLoadFn: LoadFn = nil :: any
local getCompilerFn: GetCompilerFn = nil :: any

local function init(loadFn: LoadFn, getCompFn: GetCompilerFn, presetsTable: { [SandboxPreset]: SandboxPresetConfig })
	vmLoadFn = loadFn
	getCompilerFn = getCompFn
	PRESET_LOOKUP = presetsTable :: any
	PRESET_BALANCED = (presetsTable :: any).balanced
end

local function checkFiniteNonNegOrFalse(val: any, name: string, errLevel: number)
	if val == nil or val == false then
		return
	end
	if type(val) ~= "number" or val ~= val or val < 0 or val == math.huge then
		argError("invalid " .. name .. ": expected non-negative finite number or false", errLevel)
	end
end

local function checkOptionalBoolean(val: any, name: string, errLevel: number)
	if val ~= nil and type(val) ~= "boolean" then
		argError("invalid " .. name .. ": expected boolean", errLevel)
	end
end

local function checkOptionalFunction(val: any, name: string, errLevel: number)
	if val ~= nil and type(val) ~= "function" then
		argError("invalid " .. name .. ": expected function", errLevel)
	end
end

local function validateResourceLimitsTable(raw: any, errLevel: number): ResourceLimits
	if type(raw) ~= "table" then
		argError("resourceLimits must be a table or false", errLevel)
	end
	for k in raw :: { [any]: any } do
		if not VALID_RESOURCE_LIMIT_KEYS[k] then
			argError("unknown resourceLimits option: " .. tostring(k), errLevel)
		end
		local v = raw[k]
		if v ~= nil and (type(v) ~= "number" or v ~= v or v < 0 or v == math.huge) then
			argError("invalid " .. tostring(k) .. ": expected non-negative finite number", errLevel)
		end
	end
	return raw :: ResourceLimits
end

local function mergeResourceLimits(base: ResourceLimits?, override: (ResourceLimits | false)?): ResourceLimits?
	if override == false then
		return nil
	elseif override == nil then
		return base
	end
	local ov = override :: ResourceLimits
	if base == nil then
		return table.freeze({
			maxStringLength = ov.maxStringLength,
			maxTableSize = ov.maxTableSize,
			maxBufferSize = ov.maxBufferSize,
			maxPatternLength = ov.maxPatternLength,
			maxPatternSteps = ov.maxPatternSteps,
			maxMemoryBytes = ov.maxMemoryBytes,
		}) :: ResourceLimits
	end
	return table.freeze({
		maxStringLength = if ov.maxStringLength ~= nil then ov.maxStringLength else base.maxStringLength,
		maxTableSize = if ov.maxTableSize ~= nil then ov.maxTableSize else base.maxTableSize,
		maxBufferSize = if ov.maxBufferSize ~= nil then ov.maxBufferSize else base.maxBufferSize,
		maxPatternLength = if ov.maxPatternLength ~= nil then ov.maxPatternLength else base.maxPatternLength,
		maxPatternSteps = if ov.maxPatternSteps ~= nil then ov.maxPatternSteps else base.maxPatternSteps,
		maxMemoryBytes = if ov.maxMemoryBytes ~= nil then ov.maxMemoryBytes else base.maxMemoryBytes,
	}) :: ResourceLimits
end

local function validatePreset(raw: any, errLevel: number): SandboxPreset
	if raw == nil then
		return "balanced"
	end
	if type(raw) ~= "string" or PRESET_LOOKUP[raw] == nil then
		argError(
			"unknown sandbox preset: " .. tostring(raw) .. ' (expected "strict", "balanced", or "trusted")',
			errLevel
		)
	end
	return raw :: SandboxPreset
end

local function validateChunkArg(chunk: any, fnName: string, mode: LoadMode?, errLevel: number)
	local t = type(chunk)
	if t == "table" then
		if mode == "text" then
			argError("ProtoModule cannot be loaded in text mode", errLevel)
		end
		return
	elseif t == "buffer" then
		if mode == "text" then
			argError("buffer cannot be loaded in text mode", errLevel)
		end
		return
	elseif t ~= "string" then
		argError(
			"bad argument #1 to '"
				.. fnName
				.. "' (expected source string, bytecode buffer, or ProtoModule, got "
				.. t
				.. ")",
			errLevel
		)
	end
end

local function validateCommonPolicyOptions(raw: any, validKeys: { [any]: boolean }, label: string, errLevel: number)
	if raw == nil then
		return
	end
	local nextLevel = if errLevel > 0 then errLevel + 1 else 0
	if type(raw) ~= "table" then
		argError("invalid " .. label .. ": expected table", errLevel)
	end
	for k in raw :: { [any]: any } do
		if not validKeys[k] then
			argError("unknown " .. label .. " key: " .. tostring(k), errLevel)
		end
	end
	if raw.preset ~= nil then
		validatePreset(raw.preset, nextLevel)
	end
	if raw.name ~= nil and type(raw.name) ~= "string" then
		argError("invalid chunk name: expected string", errLevel)
	end
	if raw.mode ~= nil and raw.mode ~= "text" and raw.mode ~= "binary" and raw.mode ~= "auto" then
		argError("invalid load mode: " .. tostring(raw.mode), errLevel)
	end
	if raw.decoder ~= nil then
		local dt = type(raw.decoder)
		if dt ~= "function" and (dt ~= "table" or type(raw.decoder.decode) ~= "function") then
			argError("invalid decoder: expected function or table with decode method", errLevel)
		end
	end
	if raw.globals ~= nil and type(raw.globals) ~= "table" then
		argError("invalid globals: expected table", errLevel)
	end
	if raw.libraries ~= nil then
		if type(raw.libraries) ~= "table" then
			argError("invalid libraries: expected array of library names", errLevel)
		end
		local libs = raw.libraries :: { [any]: any }
		local libLen = #libs
		local libCount = 0
		for idx, libName in libs do
			if type(idx) ~= "number" or idx < 1 or idx > libLen or math.floor(idx) ~= idx then
				argError("invalid libraries: expected array of library names", errLevel)
			end
			if not isValidLibraryName(libName) then
				argError("unknown standard library: " .. tostring(libName), errLevel)
			end
			libCount += 1
		end
		if libCount ~= libLen then
			argError("invalid libraries: expected array of library names", errLevel)
		end
	end
	checkOptionalBoolean(raw.inheritHost, "inheritHost", nextLevel)
	checkOptionalBoolean(raw.readOnly, "readOnly", nextLevel)
	checkOptionalBoolean(raw.allowDirectives, "allowDirectives", nextLevel)
	checkOptionalBoolean(raw.safeEnv, "safeEnv", nextLevel)
	checkFiniteNonNegOrFalse(raw.instructionLimit, "instructionLimit", nextLevel)
	checkFiniteNonNegOrFalse(raw.callLimit, "callLimit", nextLevel)
	checkFiniteNonNegOrFalse(raw.timeout, "timeout", nextLevel)
	if raw.interruptInterval ~= nil then
		local ii = raw.interruptInterval
		if type(ii) ~= "number" or ii ~= ii or ii < 1 or ii == math.huge or math.floor(ii) ~= ii then
			argError("invalid interruptInterval: expected positive finite integer", errLevel)
		end
	end
	if raw.compile ~= nil then
		validateCompileOptions(raw.compile, nextLevel)
	end
	if raw.resourceLimits ~= nil and raw.resourceLimits ~= false then
		validateResourceLimitsTable(raw.resourceLimits, nextLevel)
	end
	checkOptionalFunction(raw.interrupt, "interrupt", nextLevel)
	checkOptionalFunction(raw.getGlobal, "getGlobal", nextLevel)
	checkOptionalFunction(raw.setGlobal, "setGlobal", nextLevel)
	checkOptionalFunction(raw.onCall, "onCall", nextLevel)
	checkOptionalFunction(raw.onReturn, "onReturn", nextLevel)
	checkOptionalFunction(raw.onLine, "onLine", nextLevel)
	checkOptionalFunction(raw.onBreak, "onBreak", nextLevel)
end

local function buildEffectiveCompileOptions(
	baseCompile: CompileOptions?,
	overrideCompile: CompileOptions?,
	allowDirectives: boolean,
	defaultMaxInstructions: number?
): CompileOptions
	local out: { [string]: any } = if baseCompile ~= nil then table.clone(baseCompile :: any) else {}
	if overrideCompile ~= nil then
		for k, v in overrideCompile :: { [string]: any } do
			out[k] = v
		end
	end
	out.allowDirectives = allowDirectives
	if out.maxInstructions == nil and defaultMaxInstructions ~= nil then
		out.maxInstructions = defaultMaxInstructions
	end
	return (table.freeze(out) :: unknown) :: CompileOptions
end

local function cloneGlobalsMap(base: { [string]: any }?, extra: { [string]: any }?): { [string]: any }?
	if base == nil and extra == nil then
		return nil
	end
	local out: { [string]: any } = if base ~= nil then table.clone(base) else {}
	if extra ~= nil then
		for k, v in extra do
			out[k] = v
		end
	end
	return out
end

type SandboxInternal = {
	preset: SandboxPreset,
	env: { [any]: any },
	readOnly: boolean,
	allowDirectives: boolean,
	_baseEnv: { [any]: any }?,
	_globals: { [string]: any }?,
	_hiddenGlobals: { [string]: boolean }?,
	_libraries: { string }?,
	_inheritHost: boolean,
	_instructionLimit: number?,
	_callLimit: number?,
	_timeout: number?,
	_interruptInterval: number?,
	_interrupt: (() -> boolean?)?,
	_resourceLimits: ResourceLimits?,
	_compile: CompileOptions?,
	_maxInstructions: number?,
	_getGlobal: ((name: string, env: { [any]: any }) -> any)?,
	_setGlobal: ((name: string, value: any, env: { [any]: any }) -> ())?,
	_safeEnv: boolean?,
	_onCall: ((info: DebugFrameInfo) -> ())?,
	_onReturn: ((info: DebugFrameInfo) -> ())?,
	_onLine: ((line: number, info: DebugFrameInfo) -> ())?,
	_onBreak: ((line: number, info: DebugFrameInfo) -> ())?,
	_contexts: { [ModuleContext]: boolean }?,
	_loadOptsTemplate: LoadOptions,
	run: (self: Sandbox, chunk: string | buffer | ProtoModule, ...any) -> (boolean, ...any),
	load: (
		self: Sandbox,
		chunk: string | buffer | ProtoModule,
		options: SandboxLoadOptions?
	) -> (((...any) -> ...any)?, string?),
	compile: (self: Sandbox, source: string | ParseResult, options: CompileOptions?) -> (string?, string?),
	fork: (self: Sandbox, overrides: SandboxOptions?) -> Sandbox,
	reset: (self: Sandbox) -> (),
	get: (self: Sandbox, name: string) -> any,
	set: (self: Sandbox, name: string, value: any) -> (),
}

local SandboxMt: { [string]: any } = {}
SandboxMt.__index = SandboxMt

local function ensureBaseEnv(self: SandboxInternal): { [any]: any }
	local base = self._baseEnv
	if base ~= nil then
		return base
	end
	local cfg = PRESET_LOOKUP[self.preset]
	if
		self._globals == nil
		and self._libraries == cfg.libraries
		and self._inheritHost == cfg.inheritHost
		and self._resourceLimits == cfg.resourceLimits
	then
		base = getPresetBaseEnv(self.preset)
	else
		base = createEnvironment(self._globals, {
			libraries = self._libraries,
			inheritHost = self._inheritHost,
			readOnly = true,
			resourceLimits = self._resourceLimits,
		})
	end
	self._baseEnv = base
	return base :: { [any]: any }
end

local function makeLoadOptsTemplate(self: SandboxInternal): LoadOptions
	local presetCfg = PRESET_LOOKUP[self.preset]
	local compileOpts: CompileOptions = if self._compile == nil
			and self.allowDirectives == presetCfg.allowDirectives
			and self._maxInstructions == presetCfg.maxInstructions
		then PRESET_COMPILE_OPTS[self.preset]
		else buildEffectiveCompileOptions(self._compile, nil, self.allowDirectives, self._maxInstructions)
	local opts: LoadOptions = {
		env = self.env,
		compile = compileOpts,
		instructionLimit = self._instructionLimit,
		callLimit = self._callLimit,
		timeout = self._timeout,
		interruptInterval = self._interruptInterval,
		interrupt = self._interrupt,
		resourceLimits = if self._resourceLimits ~= nil then self._resourceLimits else false,
		getGlobal = self._getGlobal,
		setGlobal = self._setGlobal,
		safeEnv = self._safeEnv,
		onCall = self._onCall,
		onReturn = self._onReturn,
		onLine = self._onLine,
		onBreak = self._onBreak,
	}
	return opts
end

local function makeSandboxInstance(
	preset: SandboxPreset,
	baseEnv: { [any]: any }?,
	env: { [any]: any },
	readOnly: boolean,
	allowDirectives: boolean,
	globals: { [string]: any }?,
	libraries: { string }?,
	inheritHost: boolean,
	instructionLimit: number?,
	callLimit: number?,
	timeout: number?,
	interruptInterval: number?,
	interrupt: (() -> boolean?)?,
	resourceLimits: ResourceLimits?,
	compile: CompileOptions?,
	maxInstructions: number?,
	getGlobal: ((name: string, env: { [any]: any }) -> any)?,
	setGlobal: ((name: string, value: any, env: { [any]: any }) -> ())?,
	safeEnv: boolean?,
	onCall: ((info: DebugFrameInfo) -> ())?,
	onReturn: ((info: DebugFrameInfo) -> ())?,
	onLine: ((line: number, info: DebugFrameInfo) -> ())?,
	onBreak: ((line: number, info: DebugFrameInfo) -> ())?,
	hiddenGlobals: { [string]: boolean }?
): Sandbox
	local self: SandboxInternal = {
		preset = preset,
		env = env,
		readOnly = readOnly,
		allowDirectives = allowDirectives,
		_baseEnv = baseEnv,
		_globals = globals,
		_hiddenGlobals = hiddenGlobals,
		_libraries = libraries,
		_inheritHost = inheritHost,
		_instructionLimit = instructionLimit,
		_callLimit = callLimit,
		_timeout = timeout,
		_interruptInterval = interruptInterval,
		_interrupt = interrupt,
		_resourceLimits = resourceLimits,
		_compile = compile,
		_maxInstructions = maxInstructions,
		_getGlobal = getGlobal,
		_setGlobal = setGlobal,
		_safeEnv = safeEnv,
		_onCall = onCall,
		_onReturn = onReturn,
		_onLine = onLine,
		_onBreak = onBreak,
		_contexts = nil,
		_loadOptsTemplate = nil :: any,
		run = nil :: any,
		load = nil :: any,
		compile = nil :: any,
		fork = nil :: any,
		reset = nil :: any,
		get = nil :: any,
		set = nil :: any,
	}
	self._loadOptsTemplate = makeLoadOptsTemplate(self)
	return (setmetatable(self, SandboxMt) :: unknown) :: Sandbox
end

local function assertSandboxSelf(self: any, methodName: string): SandboxInternal
	if type(self) ~= "table" or getmetatable(self) ~= SandboxMt then
		argError("invalid Sandbox receiver for '" .. methodName .. "'", 3)
	end
	return self :: SandboxInternal
end

local function trackContext(sb: SandboxInternal, fn: (...any) -> ...any)
	local meta = closureMeta[fn]
	if meta == nil then
		return
	end
	local ctx = meta.ctx
	if not ctx.hasLimits and not ctx.hasResourceLimits then
		return
	end
	local contexts = sb._contexts
	if contexts == nil then
		contexts = setmetatable({}, WEAK_KEY_META :: any) :: any
		sb._contexts = contexts
	end
	(contexts :: { [ModuleContext]: boolean })[ctx] = true
end

function SandboxMt:get(name: string): any
	local sb = assertSandboxSelf(self, "get")
	if type(name) ~= "string" then
		argError("bad argument #1 to 'Sandbox:get' (string expected, got " .. type(name) .. ")", 2)
	end
	return sb.env[name]
end

function SandboxMt:set(name: string, value: any)
	local sb = assertSandboxSelf(self, "set")
	if type(name) ~= "string" then
		argError("bad argument #1 to 'Sandbox:set' (string expected, got " .. type(name) .. ")", 2)
	end
	if sb.readOnly then
		argError("cannot modify a read-only sandbox", 2)
	end
	if value == nil then
		sb.env[name] = nil
		if sb._globals ~= nil and sb._globals[name] ~= nil then
			local nextGlobals = table.clone(sb._globals)
			nextGlobals[name] = nil
			sb._globals = if next(nextGlobals) ~= nil then nextGlobals else nil
		end
		if sb.env[name] ~= nil then
			hideEnvKey(sb.env, name)
			local hidden = if sb._hiddenGlobals ~= nil then table.clone(sb._hiddenGlobals) else {}
			hidden[name] = true
			sb._hiddenGlobals = hidden
		end
	else
		if sb._hiddenGlobals ~= nil and sb._hiddenGlobals[name] then
			unhideEnvKey(sb.env, name)
			local hidden = table.clone(sb._hiddenGlobals)
			hidden[name] = nil
			sb._hiddenGlobals = if next(hidden) ~= nil then hidden else nil
		end
		sb.env[name] = value
		local nextGlobals: { [string]: any } = if sb._globals ~= nil then table.clone(sb._globals) else {}
		nextGlobals[name] = value
		sb._globals = nextGlobals
	end
	sb._baseEnv = nil
	invalidateEnvRoot(nil, sb.env, name)
end

function SandboxMt:reset()
	local sb = assertSandboxSelf(self, "reset")
	local contexts = sb._contexts
	if contexts ~= nil then
		for ctx in contexts do
			resetModuleContext(ctx)
		end
	end
end

function SandboxMt:compile(source: string | ParseResult, options: CompileOptions?): (string?, string?)
	local sb = assertSandboxSelf(self, "compile")
	if options ~= nil then
		validateCompileOptions(options, 3)
	end
	local compiler = getCompilerFn()
	if not compiler then
		return nil, "Compiler module is not available in standalone VM mode"
	end
	local effAllowDir = if options ~= nil and options.allowDirectives ~= nil
		then options.allowDirectives
		else sb.allowDirectives
	local merged = buildEffectiveCompileOptions(sb._compile, options, effAllowDir, sb._maxInstructions)
	return compiler.compile(source, merged)
end

function SandboxMt:load(
	chunk: string | buffer | ProtoModule,
	options: SandboxLoadOptions?
): (((...any) -> ...any)?, string?)
	local sb = assertSandboxSelf(self, "load")
	validateCommonPolicyOptions(options, VALID_SANDBOX_LOAD_KEYS, "sandbox load option", 3)
	local mode: LoadMode? = if options ~= nil then options.mode else nil
	validateChunkArg(chunk, "Sandbox:load", mode, 3)

	local loadOpts: LoadOptions
	if options == nil then
		loadOpts = sb._loadOptsTemplate
	else
		local effAllowDir = if options.allowDirectives ~= nil
			then options.allowDirectives
			elseif
				options.compile ~= nil and options.compile.allowDirectives ~= nil
			then options.compile.allowDirectives
			else sb.allowDirectives
		local effCompile = if options.compile ~= nil or options.allowDirectives ~= nil
			then buildEffectiveCompileOptions(sb._compile, options.compile, effAllowDir, sb._maxInstructions)
			else sb._loadOptsTemplate.compile
		local effRl = mergeResourceLimits(sb._resourceLimits, options.resourceLimits)
		local builtOpts: LoadOptions = {
			name = options.name,
			mode = options.mode,
			decoder = options.decoder,
			env = sb.env,
			compile = effCompile,
			instructionLimit = if options.instructionLimit == false
				then nil
				elseif options.instructionLimit ~= nil then options.instructionLimit :: number
				else sb._instructionLimit,
			callLimit = if options.callLimit == false
				then nil
				elseif options.callLimit ~= nil then options.callLimit :: number
				else sb._callLimit,
			timeout = if options.timeout == false
				then nil
				elseif options.timeout ~= nil then options.timeout :: number
				else sb._timeout,
			interruptInterval = if options.interruptInterval ~= nil
				then options.interruptInterval
				else sb._interruptInterval,
			interrupt = if options.interrupt ~= nil then options.interrupt else sb._interrupt,
			resourceLimits = if effRl ~= nil then effRl else false,
			getGlobal = if options.getGlobal ~= nil then options.getGlobal else sb._getGlobal,
			setGlobal = if options.setGlobal ~= nil then options.setGlobal else sb._setGlobal,
			safeEnv = if options.safeEnv ~= nil then options.safeEnv else sb._safeEnv,
			onCall = if options.onCall ~= nil then options.onCall else sb._onCall,
			onReturn = if options.onReturn ~= nil then options.onReturn else sb._onReturn,
			onLine = if options.onLine ~= nil then options.onLine else sb._onLine,
			onBreak = if options.onBreak ~= nil then options.onBreak else sb._onBreak,
		}
		loadOpts = builtOpts
	end

	local fn, err = vmLoadFn(chunk, loadOpts)
	if fn ~= nil then
		trackContext(sb, fn)
	end
	return fn, err
end

function SandboxMt:run(chunk: string | buffer | ProtoModule, ...: any): (boolean, ...any)
	local sb = assertSandboxSelf(self, "run")
	validateChunkArg(chunk, "Sandbox:run", nil, 3)
	local fn, err = vmLoadFn(chunk, sb._loadOptsTemplate)
	if fn == nil then
		return false, err
	end
	trackContext(sb, fn)
	return hostPcall(fn, ...)
end

function SandboxMt:fork(overrides: SandboxOptions?): Sandbox
	local sb = assertSandboxSelf(self, "fork")
	validateCommonPolicyOptions(overrides, VALID_SANDBOX_OPTION_KEYS, "sandbox option", 3)

	local parentBaseEnv = ensureBaseEnv(sb)
	if overrides == nil then
		local childHidden: { [string]: boolean }? = if sb._hiddenGlobals ~= nil
			then table.clone(sb._hiddenGlobals)
			else nil
		local childEnv: { [any]: any }
		if sb.readOnly then
			childEnv = if sb._inheritHost
				then createEnvironment(sb._globals, {
					libraries = sb._libraries,
					inheritHost = true,
					readOnly = true,
					resourceLimits = sb._resourceLimits,
				})
				else cloneReadOnlyEnv(parentBaseEnv, nil, childHidden)
			if sb._inheritHost and childHidden ~= nil then
				for hk in childHidden do
					hideEnvKey(childEnv, hk)
				end
			end
		else
			childEnv = forkEnvironment(parentBaseEnv)
			if childHidden ~= nil then
				for hk in childHidden do
					if childEnv[hk] ~= nil then
						hideEnvKey(childEnv, hk)
					end
				end
			end
		end
		return makeSandboxInstance(
			sb.preset,
			parentBaseEnv,
			childEnv,
			sb.readOnly,
			sb.allowDirectives,
			sb._globals,
			sb._libraries,
			sb._inheritHost,
			sb._instructionLimit,
			sb._callLimit,
			sb._timeout,
			sb._interruptInterval,
			sb._interrupt,
			sb._resourceLimits,
			sb._compile,
			sb._maxInstructions,
			sb._getGlobal,
			sb._setGlobal,
			sb._safeEnv,
			sb._onCall,
			sb._onReturn,
			sb._onLine,
			sb._onBreak,
			childHidden
		)
	end

	local presetChanged = overrides.preset ~= nil and overrides.preset ~= sb.preset
	local preset: SandboxPreset = if overrides.preset ~= nil then validatePreset(overrides.preset, 3) else sb.preset
	local cfg = PRESET_LOOKUP[preset]

	local libraries: { string }? = if overrides.libraries ~= nil
		then table.freeze(table.clone(overrides.libraries))
		elseif presetChanged then cfg.libraries
		else sb._libraries
	local inheritHost: boolean = if overrides.inheritHost ~= nil
		then overrides.inheritHost
		elseif presetChanged then cfg.inheritHost
		else sb._inheritHost
	local readOnly: boolean = if overrides.readOnly ~= nil then overrides.readOnly else sb.readOnly
	local baseRl = if presetChanged then cfg.resourceLimits else sb._resourceLimits
	local resourceLimits = mergeResourceLimits(baseRl, overrides.resourceLimits)

	local instructionLimit: number? = if overrides.instructionLimit == false
		then nil
		elseif overrides.instructionLimit ~= nil then overrides.instructionLimit :: number
		elseif presetChanged then cfg.instructionLimit
		else sb._instructionLimit
	local callLimit: number? = if overrides.callLimit == false
		then nil
		elseif overrides.callLimit ~= nil then overrides.callLimit :: number
		elseif presetChanged then cfg.callLimit
		else sb._callLimit
	local timeout: number? = if overrides.timeout == false
		then nil
		elseif overrides.timeout ~= nil then overrides.timeout :: number
		elseif presetChanged then cfg.timeout
		else sb._timeout
	local maxInstructions: number? = if presetChanged then cfg.maxInstructions else sb._maxInstructions

	local mergedCompile: CompileOptions? = sb._compile
	if overrides.compile ~= nil then
		local c: { [string]: any } = if sb._compile ~= nil then table.clone(sb._compile :: any) else {}
		for k, v in overrides.compile :: { [string]: any } do
			c[k] = v
		end
		mergedCompile = (table.freeze(c) :: unknown) :: CompileOptions
	end

	local allowDirectives: boolean = if overrides.allowDirectives ~= nil
		then overrides.allowDirectives
		elseif
			overrides.compile ~= nil and overrides.compile.allowDirectives ~= nil
		then overrides.compile.allowDirectives
		elseif presetChanged then cfg.allowDirectives
		else sb.allowDirectives

	local mergedGlobals = cloneGlobalsMap(sb._globals, overrides.globals)
	local childHidden: { [string]: boolean }? = nil
	if sb._hiddenGlobals ~= nil then
		local ch = table.clone(sb._hiddenGlobals)
		if overrides.globals ~= nil then
			for k in overrides.globals do
				ch[k] = nil
			end
		end
		if next(ch) ~= nil then
			childHidden = ch
		end
	end
	local baseChanged = presetChanged
		or overrides.libraries ~= nil
		or overrides.inheritHost ~= nil
		or overrides.resourceLimits ~= nil

	local childBaseEnv: { [any]: any }?
	local childEnv: { [any]: any }
	if not baseChanged and not readOnly then
		if overrides.globals == nil then
			childBaseEnv = parentBaseEnv
			childEnv = forkEnvironment(parentBaseEnv)
		else
			-- Fast O(1) overlay: reuse parentBaseEnv directly and materialize childBaseEnv lazily only if child:fork() is called.
			childBaseEnv = nil
			childEnv = forkEnvironment(parentBaseEnv, overrides.globals)
		end
		if childHidden ~= nil then
			for hk in childHidden do
				if childEnv[hk] ~= nil then
					hideEnvKey(childEnv, hk)
				end
			end
		end
	elseif not baseChanged and readOnly and not inheritHost then
		childBaseEnv = if overrides.globals == nil then parentBaseEnv else nil
		childEnv = cloneReadOnlyEnv(parentBaseEnv, overrides.globals, childHidden)
	else
		local freshBase = createEnvironment(mergedGlobals, {
			libraries = libraries,
			inheritHost = inheritHost,
			readOnly = true,
			resourceLimits = resourceLimits,
		})
		childBaseEnv = freshBase
		if readOnly then
			if inheritHost then
				childEnv = freshBase
				if childHidden ~= nil then
					for hk in childHidden do
						hideEnvKey(childEnv, hk)
					end
				end
			elseif childHidden ~= nil then
				childEnv = cloneReadOnlyEnv(freshBase, nil, childHidden)
			else
				childEnv = freshBase
			end
		else
			childEnv = forkEnvironment(freshBase)
			if childHidden ~= nil then
				for hk in childHidden do
					if childEnv[hk] ~= nil then
						hideEnvKey(childEnv, hk)
					end
				end
			end
		end
	end

	return makeSandboxInstance(
		preset,
		childBaseEnv,
		childEnv,
		readOnly,
		allowDirectives,
		mergedGlobals,
		libraries,
		inheritHost,
		instructionLimit,
		callLimit,
		timeout,
		if overrides.interruptInterval ~= nil then overrides.interruptInterval else sb._interruptInterval,
		if overrides.interrupt ~= nil then overrides.interrupt else sb._interrupt,
		resourceLimits,
		mergedCompile,
		maxInstructions,
		if overrides.getGlobal ~= nil then overrides.getGlobal else sb._getGlobal,
		if overrides.setGlobal ~= nil then overrides.setGlobal else sb._setGlobal,
		if overrides.safeEnv ~= nil then overrides.safeEnv else sb._safeEnv,
		if overrides.onCall ~= nil then overrides.onCall else sb._onCall,
		if overrides.onReturn ~= nil then overrides.onReturn else sb._onReturn,
		if overrides.onLine ~= nil then overrides.onLine else sb._onLine,
		if overrides.onBreak ~= nil then overrides.onBreak else sb._onBreak,
		childHidden
	)
end

--- Creates a reusable `Sandbox` policy and isolated environment handle.
local function newSandbox(options: SandboxOptions?): Sandbox
	validateCommonPolicyOptions(options, VALID_SANDBOX_OPTION_KEYS, "sandbox option", 3)
	local preset: SandboxPreset = validatePreset(if options ~= nil then options.preset else nil, 3)
	local cfg = PRESET_LOOKUP[preset]

	if options == nil then
		local baseEnv = getPresetBaseEnv(preset)
		local env = forkEnvironment(baseEnv)
		return makeSandboxInstance(
			preset,
			baseEnv,
			env,
			false,
			cfg.allowDirectives,
			nil,
			cfg.libraries,
			cfg.inheritHost,
			cfg.instructionLimit,
			cfg.callLimit,
			cfg.timeout,
			nil,
			nil,
			cfg.resourceLimits,
			nil,
			cfg.maxInstructions,
			nil,
			nil,
			nil,
			nil,
			nil,
			nil,
			nil
		)
	end

	local libraries: { string }? = if options.libraries ~= nil
		then table.freeze(table.clone(options.libraries))
		else cfg.libraries
	local inheritHost: boolean = if options.inheritHost ~= nil then options.inheritHost else cfg.inheritHost
	local readOnly: boolean = if options.readOnly ~= nil then options.readOnly else false
	local resourceLimits = mergeResourceLimits(cfg.resourceLimits, options.resourceLimits)
	local globals = cloneGlobalsMap(nil, options.globals)

	local instructionLimit: number? = if options.instructionLimit == false
		then nil
		elseif options.instructionLimit ~= nil then options.instructionLimit :: number
		else cfg.instructionLimit
	local callLimit: number? = if options.callLimit == false
		then nil
		elseif options.callLimit ~= nil then options.callLimit :: number
		else cfg.callLimit
	local timeout: number? = if options.timeout == false
		then nil
		elseif options.timeout ~= nil then options.timeout :: number
		else cfg.timeout
	local compile: CompileOptions? = if options.compile ~= nil
		then (table.freeze(table.clone(options.compile :: any)) :: unknown) :: CompileOptions
		else nil
	local allowDirectives: boolean = if options.allowDirectives ~= nil
		then options.allowDirectives
		elseif options.compile ~= nil and options.compile.allowDirectives ~= nil then options.compile.allowDirectives
		else cfg.allowDirectives

	local usePresetBase = options.libraries == nil
		and inheritHost == cfg.inheritHost
		and resourceLimits == cfg.resourceLimits

	local baseEnv: { [any]: any }?
	local env: { [any]: any }
	if usePresetBase and readOnly then
		local cachedBase = getPresetBaseEnv(preset)
		baseEnv = if globals == nil then cachedBase else nil
		env = cloneReadOnlyEnv(cachedBase, globals)
	elseif usePresetBase and globals == nil then
		local cachedBase = getPresetBaseEnv(preset)
		baseEnv = cachedBase
		env = forkEnvironment(cachedBase)
	elseif usePresetBase and globals ~= nil then
		-- Fast path: overlay custom globals directly on cached preset base; materialize baseEnv lazily on :fork().
		baseEnv = nil
		env = forkEnvironment(getPresetBaseEnv(preset), globals)
	else
		local builtBase = createEnvironment(globals, {
			libraries = libraries,
			inheritHost = inheritHost,
			readOnly = true,
			resourceLimits = resourceLimits,
		})
		baseEnv = builtBase
		env = if readOnly then builtBase else forkEnvironment(builtBase)
	end

	return makeSandboxInstance(
		preset,
		baseEnv,
		env,
		readOnly,
		allowDirectives,
		globals,
		libraries,
		inheritHost,
		instructionLimit,
		callLimit,
		timeout,
		options.interruptInterval,
		options.interrupt,
		resourceLimits,
		compile,
		cfg.maxInstructions,
		options.getGlobal,
		options.setGlobal,
		options.safeEnv,
		options.onCall,
		options.onReturn,
		options.onLine,
		options.onBreak
	)
end

--- Executes Luau source, binary bytecode, or a `ProtoModule` inside a fresh safe-by-default sandbox,
--- returning pcall-style `(ok, ...resultsOrErr)`.
local function run(chunk: string | buffer | ProtoModule, options: RunOptions?, ...: any): (boolean, ...any)
	validateCommonPolicyOptions(options, VALID_RUN_OPTION_KEYS, "run option", 3)
	local mode: LoadMode? = if options ~= nil then options.mode else nil
	validateChunkArg(chunk, "run", mode, 3)

	if options == nil then
		local baseEnv = getPresetBaseEnv("balanced")
		local env = forkEnvironment(baseEnv)
		local fn, err = vmLoadFn(chunk, {
			env = env,
			compile = PRESET_COMPILE_BALANCED,
			instructionLimit = PRESET_BALANCED.instructionLimit,
			callLimit = PRESET_BALANCED.callLimit,
			timeout = PRESET_BALANCED.timeout,
			resourceLimits = PRESET_BALANCED.resourceLimits,
		})
		if fn == nil then
			return false, err
		end
		return hostPcall(fn, ...)
	end

	local preset: SandboxPreset = validatePreset(options.preset, 3)
	local cfg = PRESET_LOOKUP[preset]
	local libraries: { string }? = if options.libraries ~= nil then options.libraries else cfg.libraries
	local inheritHost: boolean = if options.inheritHost ~= nil then options.inheritHost else cfg.inheritHost
	local readOnly: boolean = if options.readOnly ~= nil then options.readOnly else false
	local resourceLimits = mergeResourceLimits(cfg.resourceLimits, options.resourceLimits)

	local env: { [any]: any }
	if options.libraries == nil and inheritHost == cfg.inheritHost and resourceLimits == cfg.resourceLimits then
		if readOnly then
			env = cloneReadOnlyEnv(getPresetBaseEnv(preset), options.globals)
		else
			env = forkEnvironment(getPresetBaseEnv(preset), options.globals)
		end
	else
		local base = createEnvironment(options.globals, {
			libraries = libraries,
			inheritHost = inheritHost,
			readOnly = true,
			resourceLimits = resourceLimits,
		})
		env = if readOnly then base else forkEnvironment(base)
	end

	local allowDirectives: boolean = if options.allowDirectives ~= nil
		then options.allowDirectives
		elseif options.compile ~= nil and options.compile.allowDirectives ~= nil then options.compile.allowDirectives
		else cfg.allowDirectives
	local compileOpts: CompileOptions = if options.compile == nil and allowDirectives == cfg.allowDirectives
		then PRESET_COMPILE_OPTS[preset]
		else buildEffectiveCompileOptions(nil, options.compile, allowDirectives, cfg.maxInstructions)

	local loadOpts: LoadOptions = {
		name = options.name,
		mode = options.mode,
		decoder = options.decoder,
		env = env,
		compile = compileOpts,
		instructionLimit = if options.instructionLimit == false
			then nil
			elseif options.instructionLimit ~= nil then options.instructionLimit :: number
			else cfg.instructionLimit,
		callLimit = if options.callLimit == false
			then nil
			elseif options.callLimit ~= nil then options.callLimit :: number
			else cfg.callLimit,
		timeout = if options.timeout == false
			then nil
			elseif options.timeout ~= nil then options.timeout :: number
			else cfg.timeout,
		interruptInterval = options.interruptInterval,
		interrupt = options.interrupt,
		resourceLimits = if resourceLimits ~= nil then resourceLimits else false,
		getGlobal = options.getGlobal,
		setGlobal = options.setGlobal,
		safeEnv = options.safeEnv,
		onCall = options.onCall,
		onReturn = options.onReturn,
		onLine = options.onLine,
		onBreak = options.onBreak,
	}

	local fn, err = vmLoadFn(chunk, loadOpts)
	if fn == nil then
		return false, err
	end
	return hostPcall(fn, ...)
end

return table.freeze({
	init = init,
	new = newSandbox,
	run = run,
})
