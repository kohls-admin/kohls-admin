--!strict
--[[
Self-hosted Luau 0.748 lexer, lossless parser, bytecode compiler, and sandboxed register VM in pure Luau.
Submodules (`Ast`, `Profiles`, `Tokens`, `Kinds`, `Compiler`, `Bytecode`, `VM`) load lazily on first property access.

```luau
local Ouro = require("./ouro")

local ok, value = Ouro.run("local x = ...; return x * 2 + 2", { preset = "strict" }, 20)
assert(ok and value == 42)
```

[Open Documentation](https://ouro.kohl.gg/guide/introduction/getting-started)
]]

local CallerError = require("@self/CallerError")
local Grammar = require("@self/Grammar")
local Types = require("@self/Types")

CallerError.registerSource()

--- @ignore
type ArenaModule = typeof(require("@self/Arena"))
--- @ignore
type AstModule = typeof(require("@self/Ast"))
--- @ignore
type BytecodeModule = typeof(require("@self/Bytecode"))
--- @ignore
type CompilerModule = typeof(require("@self/Compiler"))
--- @ignore
type ParserModule = typeof(require("@self/Parser"))
--- @ignore
type ProfilesModule = typeof(require("@self/Profiles"))
--- @ignore
type TokenModule = typeof(require("@self/Token"))
--- @ignore
type VMModule = typeof(require("@self/VM"))
--- @ignore
type KindsTable = typeof(require("@self/Arena").Kinds)

--[[
One-based node identifier inside a `ParseResult.arena` (`0` indicates an absent or null node).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type NodeId = Types.NodeId
--[[
One-based flat list identifier inside a `ParseResult.arena` (`0` indicates an empty list).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type ListId = Types.ListId
--[[
One-based identifier index into `Arena.symbols` (`0` indicates no symbol).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type SymbolId = Types.SymbolId
--[[
One-based local binding identifier into `Arena.bindings` (`0` indicates no binding).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type BindingId = Types.BindingId
--[[
Partial map of Luau 0.748 parser grammar flag names to boolean overrides, validated by `Ouro.Profiles.resolve`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#profiles)
]]
export type GrammarFlags = Types.GrammarFlags
--[[
Frozen map of every Luau 0.748 parser grammar flag resolved against upstream defaults.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#profiles)
]]
export type ResolvedFlags = Types.ResolvedFlags
--[[
Configuration options for `Ouro.parse`, `Ouro.parseExpression`, `Ouro.parseType`, and `Ouro.newContext`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#parse-options-statuses)
]]
export type ParseOptions = Types.ParseOptions
--[[
Syntax, parser-limit, or compile error span reported by `ParseResult` and `CompileResult`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#slicing-node-text-formatting-diagnostics)
]]
export type Diagnostic = Types.Diagnostic
--[[
Comment span recorded in `ParseResult.comments` when `captureComments` or `lossless` is enabled.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#lossless-reconstruction)
]]
export type Comment = Types.Comment
--[[
Directive comment (`--!...`) parsed from source headers and scopes into `ParseResult.hotcomments`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#parse-options-statuses)
]]
export type HotComment = Types.HotComment
--[[
Compact structure-of-arrays lexical tape captured when `ParseOptions.lossless` is `true`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#lossless-reconstruction)
]]
export type TokenTape = Types.TokenTape
--[[
Materialized AST table node returned by `Ouro.Ast.toTables`, with string node type and byte spans.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing)
]]
export type AstTable = Types.AstTable
--[[
Visitor callbacks for `ParseResult:visit`. Return `false` from `enter` to skip child traversal for that subtree.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/parsing-and-rewriting)
]]
export type AstVisitor = Types.AstVisitor
--[[
Flat arena node record whose kind-specific fields store `NodeId`, `ListId`, `SymbolId`, or `BindingId` references.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type Node = Types.Node
--[[
Local variable or parameter declaration record stored in `Arena.bindings`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type Binding = Types.Binding
--[[
Read-only flat AST arena owned by a `ParseResult`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type Arena = Types.Arena
--[[
Structured result returned by `Ouro.parse`, `Ouro.parseExpression`, and `Ouro.parseType`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing)
]]
export type ParseResult = Types.ParseResult
--[[
Reusable parser handle with pre-validated options, cooperative checkpoint lifecycle (`busy`, `reset`), and recycled scratch tables.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#yielding-checkpoints-parsercontext)
]]
export type ParserContext = Types.ParserContext
--[[
Constant value descriptor returned by `CompileOptions.libraryMemberConstantCb`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#optimization-directives-host-callbacks)
]]
export type CompileConstant = Types.CompileConstant
--[[
Constant table template encoded in `Proto.kValues` for `LBC_CONSTANT_TABLE` and `LBC_CONSTANT_TABLE_WITH_CONSTANTS`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type ProtoTableConstant = Types.ProtoTableConstant
--[[
Experimental class shape metadata encoded in `Proto.kValues` for `v100` class bytecode.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type ProtoClassConstant = Types.ProtoClassConstant
--[[
Decoded function prototype inside a `ProtoModule`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type Proto = Types.Proto
--[[
In-memory decoded bytecode module produced by `Ouro.Bytecode.deserialize` and `Ouro.Compiler.compileProto`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type ProtoModule = Types.ProtoModule
--[[
Custom instruction encoder function or `{ encode = fn }` table accepted by `CompileOptions.encoder` and `Ouro.Bytecode.serialize`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/precompiled-bytecode#custom-opcode-encoding)
]]
export type BytecodeEncoder = Types.BytecodeEncoder
--[[
Custom instruction decoder function or `{ decode = fn }` table reversing `BytecodeEncoder` in `Ouro.load`, `Ouro.run`, and `Ouro.Bytecode`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/precompiled-bytecode#custom-opcode-encoding)
]]
export type BytecodeDecoder = Types.BytecodeDecoder
--[[
Configuration options for `Ouro.compile`, `Ouro.compileResult`, and `Ouro.Compiler.compileProto`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#optimization-directives-host-callbacks)
]]
export type CompileOptions = Types.CompileOptions
--[[
Mutable bytecode builder returned on `CompileResult.builder` for dumping remarks, disassembly, and type info.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type BytecodeBuilder = Types.BytecodeBuilder
--[[
Opt-in allocation and regex-step caps enforced by sandboxed VM standard libraries and constructors.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#execution-guards)
]]
export type ResourceLimits = Types.ResourceLimits
--[[
Configuration options for `Ouro.VM.createEnvironment`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#manual-environments-vm-createenvironment-vm-forkenvironment)
]]
export type EnvironmentOptions = Types.EnvironmentOptions
--[[
Frame snapshot passed to `LoadOptions` debug callbacks (`onCall`, `onReturn`, `onLine`, `onBreak`).

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage)
]]
export type DebugFrameInfo = Types.DebugFrameInfo
--[[
Per-function line execution counts returned by `Ouro.VM.getCoverage`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage#collecting-line-coverage-coveragelevel)
]]
export type CoverageEntry = Types.CoverageEntry
--[[
Captured upvalue metadata returned by `Ouro.VM.getUpvalues`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage#inspecting-upvalues-guest-stack-traces)
]]
export type UpvalueInfo = Types.UpvalueInfo
--[[
Input interpretation mode accepted by `LoadOptions.mode`, `SandboxLoadOptions.mode`, and `RunOptions.mode`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#low-level-fast-loading-ouro-load)
]]
export type LoadMode = Types.LoadMode
--[[
Execution environment, resource budget, global hook, and debug hook options for `Ouro.load` and `Ouro.VM.load*`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#low-level-fast-loading-ouro-load)
]]
export type LoadOptions = Types.LoadOptions
--[[
Structured compilation outcome returned by `Ouro.compileResult` and `Ouro.Compiler.compileResult`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type CompileResult = Types.CompileResult
--[[
Named safety preset for `Ouro.sandbox` and `Ouro.run` (`"strict"`, `"balanced"`, or `"trusted"`).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#built-in-safety-presets-ouro-presets)
]]
export type SandboxPreset = Types.SandboxPreset
--[[
Transparent policy defaults backing each named `SandboxPreset` in `Ouro.PRESETS`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#built-in-safety-presets-ouro-presets)
]]
export type SandboxPresetConfig = Types.SandboxPresetConfig
--[[
Configuration options for `Ouro.sandbox` and `Sandbox:fork`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
]]
export type SandboxOptions = Types.SandboxOptions
--[[
Per-chunk override options for `Sandbox:load`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
]]
export type SandboxLoadOptions = Types.SandboxLoadOptions
--[[
Configuration options for one-shot safe execution via `Ouro.run`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
]]
export type RunOptions = Types.RunOptions
--[[
Reusable sandbox policy and isolated execution environment created by `Ouro.sandbox`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
]]
export type Sandbox = Types.Sandbox

local loadPublicModule: (name: string) -> any
local cachedPublic: { [string]: any } = {}
local cachedParser: ParserModule? = nil

local function getParser(): ParserModule
	if cachedParser == nil then
		cachedParser = require("@self/Parser")
	end
	return cachedParser :: ParserModule
end

local PUBLIC_LOADERS: { [string]: () -> any } = {
	Ast = function(): any
		return require("@self/Ast")
	end,
	Profiles = function(): any
		return require("@self/Profiles")
	end,
	Tokens = function(): any
		return require("@self/Token")
	end,
	Kinds = function(): any
		return (require("@self/Arena") :: ArenaModule).Kinds
	end,
	Compiler = function(): any
		return require("@self/Compiler")
	end,
	Bytecode = function(): any
		return require("@self/Bytecode")
	end,
	VM = function(): any
		return require("@self/VM")
	end,
	PRESETS = function(): any
		return (loadPublicModule("VM") :: VMModule).PRESETS
	end,
}

function loadPublicModule(name: string): any
	local mod = cachedPublic[name]
	if mod == nil then
		mod = PUBLIC_LOADERS[name]()
		cachedPublic[name] = mod
	end
	return mod
end

--- @ignore
type PublicApi = {
	--[[
	Package semantic version string.

	[Open Documentation](https://ouro.kohl.gg/guide/introduction/getting-started)
	]]
	version: string,
	--[[
	Pinned upstream Luau release version (`"0.748"`).

	[Open Documentation](https://ouro.kohl.gg/guide/development/upstream)
	]]
	luauVersion: string,
	--[[
	Pinned upstream Luau Git commit SHA from `UPSTREAM.json`.

	[Open Documentation](https://ouro.kohl.gg/guide/development/upstream)
	]]
	upstreamRevision: string,
	--[[
	Optional lossless AST table serializer (`Ast.toTables`).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing)
	]]
	Ast: typeof(require("@self/Ast")),
	--[[
	Built-in parser grammar flag profiles (`upstream`, `studio`, `experimental`) and validator.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#profiles)
	]]
	Profiles: typeof(require("@self/Profiles")),
	--[[
	Immutable map of token names (`Eof`, `Name`, `ReservedFunction`, ...) to numeric token kinds.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#lossless-reconstruction)
	]]
	Tokens: typeof(require("@self/Token")),
	--[[
	Immutable map of upstream AST node names (such as `AstStatBlock`) to numeric node kind tags.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
	]]
	Kinds: typeof(require("@self/Arena").Kinds),
	--[[
	Bytecode compiler submodule (`compile`, `compileResult`, `compileProto`, `CompilerFlags`).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling)
	]]
	Compiler: typeof(require("@self/Compiler")),
	--[[
	Bytecode codec, disassembler, verifier, and opcode lookup tables.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	Bytecode: typeof(require("@self/Bytecode")),
	--[[
	Sandboxed register VM, isolated environments, execution limits, and debug hooks.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm)
	]]
	VM: typeof(require("@self/VM")),
	--[[
	Frozen safety preset definitions (`strict`, `balanced`, `trusted`) used by `Ouro.run` and `Ouro.sandbox`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#built-in-safety-presets-ouro-presets)
	]]
	PRESETS: { [SandboxPreset]: SandboxPresetConfig },
	--[[
	Executes Luau source, binary bytecode, or a `ProtoModule` inside a fresh safe-by-default sandbox, returning `(ok, ...resultsOrErr)`.

	```luau
	local Ouro = require("./ouro")
	local ok, sum = Ouro.run("local a, b = ...; return a + b", { preset = "strict" }, 19, 23)
	assert(ok and sum == 42)
	```

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
	]]
	run: (string | buffer | ProtoModule, RunOptions?, ...any) -> (boolean, ...any),
	--[[
	Creates a reusable `Sandbox` policy and isolated environment handle (`:run`, `:load`, `:compile`, `:fork`, `:reset`, `:get`, `:set`).

	```luau
	local Ouro = require("./ouro")
	local box = Ouro.sandbox({ preset = "strict", globals = { clamp = math.clamp } })
	local ok, value = box:fork():run("return clamp(150, 0, 100)")
	assert(ok and value == 100)
	```

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
	]]
	sandbox: (SandboxOptions?) -> Sandbox,
	--[[
	Parses a Luau source chunk into an arena-backed `ParseResult`.

	```luau
	local Ouro = require("./ouro")
	local parsed = Ouro.parse("local x: number = 42\nreturn x", { profile = "studio" })
	assert(parsed.status == "ok" and parsed:kindName(parsed.root) == "AstStatBlock")
	```

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing)
	]]
	parse: (string, ParseOptions?) -> ParseResult,
	--[[
	Parses a standalone Luau expression into an arena-backed `ParseResult`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#expressions-types-declarations)
	]]
	parseExpression: (string, ParseOptions?) -> ParseResult,
	--[[
	Parses a standalone Luau type annotation into an arena-backed `ParseResult`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#expressions-types-declarations)
	]]
	parseType: (string, ParseOptions?) -> ParseResult,
	--[[
	Creates a reusable `ParserContext` with pre-validated options, yielding checkpoint lifecycle (`busy`, `reset`), and recycled scratch tables.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#yielding-checkpoints-parsercontext)
	]]
	newContext: (ParseOptions?) -> ParserContext,
	--[[
	Compiles Luau source or a `ParseResult` into binary bytecode, returning `(bytecode, nil)` or `(nil, err)`.

	```luau
	local Ouro = require("./ouro")
	local bytecode = assert(Ouro.compile("return 20 + 22", { optimizationLevel = 2 }))
	assert(#bytecode > 0)
	```

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling)
	]]
	compile: (string | ParseResult, CompileOptions?) -> (string?, string?),
	--[[
	Compiles Luau source or a `ParseResult` and returns a structured `CompileResult` with diagnostics and optional `BytecodeBuilder`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
	]]
	compileResult: (string | ParseResult, CompileOptions?) -> CompileResult,
	--[[
	Compiles or deserializes a Luau chunk and loads it into a callable sandboxed VM closure, returning `(fn, nil)` or `(nil, err)`.

	```luau
	local Ouro = require("./ouro")
	local fn = assert(Ouro.load("local n = ...; return n * 2", { instructionLimit = 10_000 }))
	assert(fn(21) == 42)
	```

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#low-level-fast-loading-ouro-load)
	]]
	load: (string | buffer | ProtoModule, LoadOptions?) -> (((...any) -> ...any)?, string?),
}

local package = {} :: any

--[[
Package semantic version string.

[Open Documentation](https://ouro.kohl.gg/guide/introduction/getting-started)
]]
package.version = "0.1.1"
--[[
Pinned upstream Luau release version (`"0.748"`).

[Open Documentation](https://ouro.kohl.gg/guide/development/upstream)
]]
package.luauVersion = Grammar.version
--[[
Pinned upstream Luau Git commit SHA from `UPSTREAM.json`.

[Open Documentation](https://ouro.kohl.gg/guide/development/upstream)
]]
package.upstreamRevision = Grammar.revision

--[[
Parses a Luau source chunk into an arena-backed `ParseResult`.

```luau
local Ouro = require("./ouro")
local parsed = Ouro.parse("local x: number = 42\nreturn x", { profile = "studio" })
assert(parsed.status == "ok" and parsed:kindName(parsed.root) == "AstStatBlock")
```

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing)
]]
function package.parse(source: string, options: ParseOptions?): ParseResult
	return getParser().parse(source, options)
end

--[[
Parses a standalone Luau expression into an arena-backed `ParseResult`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#expressions-types-declarations)
]]
function package.parseExpression(source: string, options: ParseOptions?): ParseResult
	return getParser().parseExpression(source, options)
end

--[[
Parses a standalone Luau type annotation into an arena-backed `ParseResult`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#expressions-types-declarations)
]]
function package.parseType(source: string, options: ParseOptions?): ParseResult
	return getParser().parseType(source, options)
end

--[[
Creates a reusable `ParserContext` with pre-validated options, yielding checkpoint lifecycle (`busy`, `reset`), and recycled scratch tables.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#yielding-checkpoints-parsercontext)
]]
function package.newContext(options: ParseOptions?): ParserContext
	return getParser().newContext(options)
end

local function compileFn(source: string | ParseResult, options: CompileOptions?): (string?, string?)
	return (loadPublicModule("Compiler") :: CompilerModule).compile(source, options)
end

local function compileResultFn(source: string | ParseResult, options: CompileOptions?): CompileResult
	return (loadPublicModule("Compiler") :: CompilerModule).compileResult(source, options)
end

local function loadFn(chunk: string | buffer | ProtoModule, options: LoadOptions?): (((...any) -> ...any)?, string?)
	return (loadPublicModule("VM") :: VMModule).load(chunk, options)
end

local function runFn(chunk: string | buffer | ProtoModule, options: RunOptions?, ...: any): (boolean, ...any)
	return (loadPublicModule("VM") :: VMModule).run(chunk, options, ...)
end

local function sandboxFn(options: SandboxOptions?): Sandbox
	return (loadPublicModule("VM") :: VMModule).sandbox(options)
end

--[[
Compiles Luau source or a `ParseResult` into binary bytecode, returning `(bytecode, nil)` or `(nil, err)`.

```luau
local Ouro = require("./ouro")
local bytecode = assert(Ouro.compile("return 20 + 22", { optimizationLevel = 2 }))
assert(#bytecode > 0)
```

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling)
]]
package.compile = compileFn
--[[
Compiles Luau source or a `ParseResult` and returns a structured `CompileResult` with diagnostics and optional `BytecodeBuilder`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
package.compileResult = compileResultFn
--[[
Compiles or deserializes a Luau chunk and loads it into a callable sandboxed VM closure, returning `(fn, nil)` or `(nil, err)`.

```luau
local Ouro = require("./ouro")
local fn = assert(Ouro.load("local n = ...; return n * 2", { instructionLimit = 10_000 }))
assert(fn(21) == 42)
```

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#low-level-fast-loading-ouro-load)
]]
package.load = loadFn
--[[
Executes Luau source, binary bytecode, or a `ProtoModule` inside a fresh safe-by-default sandbox, returning `(ok, ...resultsOrErr)`.

```luau
local Ouro = require("./ouro")
local ok, sum = Ouro.run("local a, b = ...; return a + b", { preset = "strict" }, 19, 23)
assert(ok and sum == 42)
```

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
]]
package.run = runFn
--[[
Creates a reusable `Sandbox` policy and isolated environment handle (`:run`, `:load`, `:compile`, `:fork`, `:reset`, `:get`, `:set`).

```luau
local Ouro = require("./ouro")
local box = Ouro.sandbox({ preset = "strict", globals = { clamp = math.clamp } })
local ok, value = box:fork():run("return clamp(150, 0, 100)")
assert(ok and value == 100)
```

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
]]
package.sandbox = sandboxFn

setmetatable(
	package,
	table.freeze({
		__index = function(_self: any, key: string): any
			local loader = PUBLIC_LOADERS[key]
			if loader then
				return loadPublicModule(key)
			end
			return nil
		end,
	})
)

return table.freeze(package :: any) :: PublicApi
