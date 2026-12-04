--!strict
--[[
Shared Roblox and standalone Luau entrypoint re-exporting Ouro's public API and type definitions.

[Open Documentation](https://ouro.kohl.gg/guide/introduction/getting-started)
]]

-- @self addresses children of init.luau.
local Ouro = require("@self/src")

--[[
One-based node identifier inside a `ParseResult.arena` (`0` indicates an absent or null node).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type NodeId = Ouro.NodeId
--[[
One-based flat list identifier inside a `ParseResult.arena` (`0` indicates an empty list).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type ListId = Ouro.ListId
--[[
One-based identifier index into `Arena.symbols` (`0` indicates no symbol).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type SymbolId = Ouro.SymbolId
--[[
One-based local binding identifier into `Arena.bindings` (`0` indicates no binding).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type BindingId = Ouro.BindingId
--[[
Partial map of Luau 0.748 parser grammar flag names to boolean overrides, validated by `Ouro.Profiles.resolve`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#profiles)
]]
export type GrammarFlags = Ouro.GrammarFlags
--[[
Frozen map of every Luau 0.748 parser grammar flag resolved against upstream defaults.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#profiles)
]]
export type ResolvedFlags = Ouro.ResolvedFlags
--[[
Configuration options for `Ouro.parse`, `Ouro.parseExpression`, `Ouro.parseType`, and `Ouro.newContext`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#parse-options-statuses)
]]
export type ParseOptions = Ouro.ParseOptions
--[[
Syntax, parser-limit, or compile error span reported by `ParseResult` and `CompileResult`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#slicing-node-text-formatting-diagnostics)
]]
export type Diagnostic = Ouro.Diagnostic
--[[
Comment span recorded in `ParseResult.comments` when `captureComments` or `lossless` is enabled.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#lossless-reconstruction)
]]
export type Comment = Ouro.Comment
--[[
Directive comment (`--!...`) parsed from source headers and scopes into `ParseResult.hotcomments`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#parse-options-statuses)
]]
export type HotComment = Ouro.HotComment
--[[
Compact structure-of-arrays lexical tape captured when `ParseOptions.lossless` is `true`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#lossless-reconstruction)
]]
export type TokenTape = Ouro.TokenTape
--[[
Materialized AST table node returned by `Ouro.Ast.toTables`, with string node type and byte spans.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing)
]]
export type AstTable = Ouro.AstTable
--[[
Visitor callbacks for `ParseResult:visit`. Return `false` from `enter` to skip child traversal for that subtree.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/parsing-and-rewriting)
]]
export type AstVisitor = Ouro.AstVisitor
--[[
Flat arena node record whose kind-specific fields store `NodeId`, `ListId`, `SymbolId`, or `BindingId` references.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type Node = Ouro.Node
--[[
Local variable or parameter declaration record stored in `Arena.bindings`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type Binding = Ouro.Binding
--[[
Read-only flat AST arena owned by a `ParseResult`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type Arena = Ouro.Arena
--[[
Structured result returned by `Ouro.parse`, `Ouro.parseExpression`, and `Ouro.parseType`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing)
]]
export type ParseResult = Ouro.ParseResult
--[[
Reusable parser handle with pre-validated options, cooperative checkpoint lifecycle (`busy`, `reset`), and recycled scratch tables.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#yielding-checkpoints-parsercontext)
]]
export type ParserContext = Ouro.ParserContext
--[[
Constant value descriptor returned by `CompileOptions.libraryMemberConstantCb`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#optimization-directives-host-callbacks)
]]
export type CompileConstant = Ouro.CompileConstant
--[[
Constant table template encoded in `Proto.kValues` for `LBC_CONSTANT_TABLE` and `LBC_CONSTANT_TABLE_WITH_CONSTANTS`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type ProtoTableConstant = Ouro.ProtoTableConstant
--[[
Experimental class shape metadata encoded in `Proto.kValues` for `v100` class bytecode.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type ProtoClassConstant = Ouro.ProtoClassConstant
--[[
Decoded function prototype inside a `ProtoModule`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type Proto = Ouro.Proto
--[[
In-memory decoded bytecode module produced by `Ouro.Bytecode.deserialize` and `Ouro.Compiler.compileProto`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type ProtoModule = Ouro.ProtoModule
--[[
Custom instruction encoder function or `{ encode = fn }` table accepted by `CompileOptions.encoder` and `Ouro.Bytecode.serialize`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/precompiled-bytecode#custom-opcode-encoding)
]]
export type BytecodeEncoder = Ouro.BytecodeEncoder
--[[
Custom instruction decoder function or `{ decode = fn }` table reversing `BytecodeEncoder` in `Ouro.load`, `Ouro.run`, and `Ouro.Bytecode`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/precompiled-bytecode#custom-opcode-encoding)
]]
export type BytecodeDecoder = Ouro.BytecodeDecoder
--[[
Configuration options for `Ouro.compile`, `Ouro.compileResult`, and `Ouro.Compiler.compileProto`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#optimization-directives-host-callbacks)
]]
export type CompileOptions = Ouro.CompileOptions
--[[
Structured compilation outcome returned by `Ouro.compileResult` and `Ouro.Compiler.compileResult`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type CompileResult = Ouro.CompileResult
--[[
Mutable bytecode builder returned on `CompileResult.builder` for dumping remarks, disassembly, and type info.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type BytecodeBuilder = Ouro.BytecodeBuilder
--[[
Opt-in allocation and regex-step caps enforced by sandboxed VM standard libraries and constructors.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#execution-guards)
]]
export type ResourceLimits = Ouro.ResourceLimits
--[[
Configuration options for `Ouro.VM.createEnvironment`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#manual-environments-vm-createenvironment-vm-forkenvironment)
]]
export type EnvironmentOptions = Ouro.EnvironmentOptions
--[[
Frame snapshot passed to `LoadOptions` debug callbacks (`onCall`, `onReturn`, `onLine`, `onBreak`).

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage)
]]
export type DebugFrameInfo = Ouro.DebugFrameInfo
--[[
Per-function line execution counts returned by `Ouro.VM.getCoverage`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage#collecting-line-coverage-coveragelevel)
]]
export type CoverageEntry = Ouro.CoverageEntry
--[[
Captured upvalue metadata returned by `Ouro.VM.getUpvalues`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage#inspecting-upvalues-guest-stack-traces)
]]
export type UpvalueInfo = Ouro.UpvalueInfo
--[[
Input interpretation mode accepted by `LoadOptions.mode`, `SandboxLoadOptions.mode`, and `RunOptions.mode`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#low-level-fast-loading-ouro-load)
]]
export type LoadMode = Ouro.LoadMode
--[[
Execution environment, resource budget, global hook, and debug hook options for `Ouro.load` and `Ouro.VM.load*`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#low-level-fast-loading-ouro-load)
]]
export type LoadOptions = Ouro.LoadOptions
--[[
Named safety preset for `Ouro.sandbox` and `Ouro.run` (`"strict"`, `"balanced"`, or `"trusted"`).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#built-in-safety-presets-ouro-presets)
]]
export type SandboxPreset = Ouro.SandboxPreset
--[[
Transparent policy defaults backing each named `SandboxPreset` in `Ouro.PRESETS`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#built-in-safety-presets-ouro-presets)
]]
export type SandboxPresetConfig = Ouro.SandboxPresetConfig
--[[
Configuration options for `Ouro.sandbox` and `Sandbox:fork`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
]]
export type SandboxOptions = Ouro.SandboxOptions
--[[
Per-chunk override options for `Sandbox:load`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
]]
export type SandboxLoadOptions = Ouro.SandboxLoadOptions
--[[
Configuration options for one-shot safe execution via `Ouro.run`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
]]
export type RunOptions = Ouro.RunOptions
--[[
Reusable sandbox policy and isolated execution environment created by `Ouro.sandbox`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
]]
export type Sandbox = Ouro.Sandbox

return Ouro
