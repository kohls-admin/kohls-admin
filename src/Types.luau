--!strict
--[[
Public type definitions shared across Ouro's parser, compiler, bytecode codec, and sandboxed register VM.

[Open Documentation](https://ouro.kohl.gg/guide/introduction)
]]

--[[
One-based node identifier inside a `ParseResult.arena` (`0` indicates an absent or null node).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type NodeId = number
--[[
One-based flat list identifier inside a `ParseResult.arena` (`0` indicates an empty list).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type ListId = number
--[[
One-based identifier index into `Arena.symbols` (`0` indicates no symbol).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type SymbolId = number
--[[
One-based local binding identifier into `Arena.bindings` (`0` indicates no binding).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type BindingId = number
--[[
Partial map of Luau 0.748 parser grammar flag names to boolean overrides, validated by `Ouro.Profiles.resolve`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#profiles)
]]
export type GrammarFlags = { [string]: boolean }
--[[
Frozen map of every Luau 0.748 parser grammar flag resolved against upstream defaults.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#profiles)
]]
export type ResolvedFlags = { [string]: boolean }

--[[
Configuration options for `Ouro.parse`, `Ouro.parseExpression`, `Ouro.parseType`, and `Ouro.newContext`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#parse-options-statuses)
]]
export type ParseOptions = {
	--[[ Built-in grammar profile name or explicit `GrammarFlags` override map (defaults to `"upstream"`). ]]
	profile: ("upstream" | "studio" | "experimental" | GrammarFlags)?,
	--[[ Retains the compact token and trivia tape required by `ParseResult:reconstruct()`. ]]
	lossless: boolean?,
	--[[ Collects comments into `ParseResult.comments` (auto-enabled when `lossless` is `true`). ]]
	captureComments: boolean?,
	--[[ Enables `.d.luau` `declare` syntax in chunk parses. ]]
	allowDeclarationSyntax: boolean?,
	--[[ Requires trailing end-of-file after fragment entrypoints (`parseExpression`, `parseType`). ]]
	requireEOF: boolean?,
	--[[ Disables the `errorLimit` cap when `true`. ]]
	noErrorLimit: boolean?,
	--[[ Maximum nested parser recursion depth before aborting (defaults to `1,000`). ]]
	recursionLimit: number?,
	--[[ Maximum items in a type list or union/intersection chain (defaults to `1,000`). ]]
	typeLengthLimit: number?,
	--[[ Maximum syntax diagnostics before aborting with `"limit"` status (defaults to `100`). ]]
	errorLimit: number?,
	--[[ Scanned byte interval between `checkpoint` calls (defaults to `4,096`). ]]
	checkpointInterval: number?,
	--[[ Cooperative yield or cancellation callback invoked every `checkpointInterval` bytes (`false` cancels). ]]
	checkpoint: ((offset: number) -> boolean?)?,
}

--[[
Syntax, parser-limit, or compile error span reported by `ParseResult` and `CompileResult`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#slicing-node-text-formatting-diagnostics)
]]
export type Diagnostic = {
	--[[ Zero-based inclusive start byte offset in `source`. ]]
	start: number,
	--[[ Zero-based exclusive end byte offset in `source`. ]]
	finish: number,
	--[[ Human-readable error description without line prefix. ]]
	message: string,
	--[[ Error category (`"syntax"`, `"limit"`, or `"compile"`). ]]
	code: "syntax" | "limit" | "compile",
}

--[[
Comment span recorded in `ParseResult.comments` when `captureComments` or `lossless` is enabled.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#lossless-reconstruction)
]]
export type Comment = {
	--[[ Numeric token kind (`Ouro.Tokens.Comment`, `BlockComment`, `BrokenComment`). ]]
	kind: number,
	--[[ Zero-based inclusive start byte offset in `source`. ]]
	start: number,
	--[[ Zero-based exclusive end byte offset in `source`. ]]
	finish: number,
}

--[[
Directive comment (`--!...`) parsed from source headers and scopes into `ParseResult.hotcomments`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#parse-options-statuses)
]]
export type HotComment = {
	--[[ `true` when the directive appeared in the leading header block before statements. ]]
	header: boolean,
	--[[ Directive body text after `--!` with surrounding whitespace trimmed. ]]
	content: string,
	--[[ Zero-based inclusive start byte offset in `source`. ]]
	start: number,
	--[[ Zero-based exclusive end byte offset in `source`. ]]
	finish: number,
}

--[[
Compact structure-of-arrays lexical tape captured when `ParseOptions.lossless` is `true`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#lossless-reconstruction)
]]
export type TokenTape = {
	--[[ Token kind IDs matching `Ouro.Tokens`, indexed `1..count`. ]]
	kinds: { number },
	--[[ Zero-based inclusive byte start offsets, indexed `1..count`. ]]
	starts: { number },
	--[[ Zero-based exclusive byte end offsets, indexed `1..count`. ]]
	finishes: { number },
	--[[ Total number of recorded tokens and trivia spans in the tape. ]]
	count: number,
}

--[[
Materialized AST table node returned by `Ouro.Ast.toTables`, with string node type and byte spans.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing)
]]
export type AstTable = {
	--[[ Upstream AST node class name (such as `"AstStatBlock"`). ]]
	type: string,
	--[[ Zero-based inclusive start byte offset in `source`. ]]
	start: number?,
	--[[ Zero-based exclusive end byte offset in `source`. ]]
	finish: number?,
	[string]: any,
}

--[[
Flat arena node record whose kind-specific fields store `NodeId`, `ListId`, `SymbolId`, or `BindingId` references.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type Node = {
	--[[ Numeric AST node kind tag matching `Ouro.Kinds`. ]]
	kind: number,
	--[[ Zero-based inclusive start byte offset in `source`. ]]
	start: number,
	--[[ Zero-based exclusive end byte offset in `source`. ]]
	finish: number,
	[string]: any,
}

--[[
Local variable or parameter declaration record stored in `Arena.bindings`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type Binding = {
	--[[ Symbol ID of the declared identifier in `Arena.symbols`. ]]
	name: SymbolId,
	--[[ Zero-based inclusive start byte offset of the identifier. ]]
	start: number,
	--[[ Zero-based exclusive end byte offset of the identifier. ]]
	finish: number,
	--[[ `NodeId` of the optional type annotation (`0` when unannotated). ]]
	annotation: NodeId,
	--[[ `BindingId` of an earlier binding shadowed by this declaration (`0` if none). ]]
	shadow: BindingId,
	--[[ Nesting depth of enclosing functions (`0` at chunk top level). ]]
	functionDepth: number,
	--[[ Nesting depth of enclosing loops. ]]
	loopDepth: number,
	--[[ Nesting depth of lexical blocks. ]]
	scopeDepth: number,
	--[[ `true` when declared with `const`. ]]
	isConst: boolean,
	--[[ `true` when exported by a declaration or scope rule. ]]
	isExported: boolean,
}

--[[
Visitor callbacks for `ParseResult:visit`. Return `false` from `enter` to skip child traversal for that subtree.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/parsing-and-rewriting)
]]
export type AstVisitor = {
	--[[ Invoked before visiting a node's children; return `false` to prune the subtree. ]]
	enter: ((nodeId: NodeId, kind: number, depth: number) -> boolean?)?,
	--[[ Invoked after all children of `nodeId` have been visited. ]]
	leave: ((nodeId: NodeId, kind: number, depth: number) -> ())?,
}

--[[
Opt-in allocation and regex-step caps enforced by sandboxed VM standard libraries and constructors.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#execution-guards)
]]
export type ResourceLimits = {
	--[[ Maximum string byte length produced by stdlib calls or string concatenation (`CONCAT`). ]]
	maxStringLength: number?,
	--[[ Maximum element count in table constructors and table helpers (`NEWTABLE`, `SETLIST`, `table.*`). ]]
	maxTableSize: number?,
	--[[ Maximum byte length allocated through `buffer` constructors. ]]
	maxBufferSize: number?,
	--[[ Maximum pattern byte length passed to `string.find`, `match`, `gmatch`, and `gsub`. ]]
	maxPatternLength: number?,
	--[[ Maximum matching and backtracking steps per pattern call (defaults to `100,000` when `resourceLimits` is active). ]]
	maxPatternSteps: number?,
	--[[ Cumulative estimated allocation budget in bytes across strings, buffers, tables, closures, and new table keys. ]]
	maxMemoryBytes: number?,
}

--[[
Read-only flat AST arena owned by a `ParseResult`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
]]
export type Arena = {
	--[[ Array of node records indexed by `NodeId`. ]]
	nodes: { Node },
	--[[ Parallel array of numeric node kind tags indexed by `NodeId`. ]]
	kinds: { number },
	--[[ Parallel array of zero-based inclusive start byte offsets indexed by `NodeId`. ]]
	starts: { number },
	--[[ Parallel array of zero-based exclusive end byte offsets indexed by `NodeId`. ]]
	finishes: { number },
	--[[ `true` when the parsed input contained any Luau type annotations. ]]
	hasTypeAnnotations: boolean,
	--[[ `true` when the parsed input contained experimental class declarations. ]]
	hasClasses: boolean,
	--[[ Start offsets into `listValues` indexed by `ListId`. ]]
	listFirsts: { number },
	--[[ Element counts indexed by `ListId`. ]]
	listCounts: { number },
	--[[ Packed contiguous storage holding all list elements across `ListId` slices. ]]
	listValues: { any },
	--[[ Local variable binding records indexed by `BindingId`. ]]
	bindings: { Binding },
	--[[ Interned identifier and string table indexed by `SymbolId`. ]]
	symbols: { string },
	--[[
	Returns the numeric `Ouro.Kinds` tag for `nodeId` (`0` if `nodeId` is invalid or `0`).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
	]]
	kind: (Arena, NodeId) -> number,
	--[[
	Returns the upstream AST node name (such as `"AstStatBlock"`) for `nodeId`, or `""` if invalid.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
	]]
	kindName: (Arena, NodeId) -> string,
	--[[
	Returns the number of items stored in `listId` (`0` if `listId` is `0` or out of bounds).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
	]]
	listCount: (Arena, ListId) -> number,
	--[[
	Returns the 1-based item at `index` inside `listId`, or `nil` when out of bounds.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
	]]
	listAt: (Arena, ListId, number) -> any,
	--[[
	Allocates and returns a fresh array copy of all elements in `listId`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
	]]
	listItems: (Arena, ListId) -> { any },
}

--[[
Structured result returned by `Ouro.parse`, `Ouro.parseExpression`, and `Ouro.parseType`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing)
]]
export type ParseResult = {
	--[[ Parse outcome (`root == 0` when `"limit"` or `"cancelled"`). ]]
	status: "ok" | "syntaxError" | "limit" | "cancelled",
	--[[ Root AST node ID (`0` when aborted by a limit or cancelled checkpoint). ]]
	root: NodeId,
	--[[ Flat structure-of-arrays AST arena owned by this parse result. ]]
	arena: Arena,
	--[[ Original Luau source string passed to the parser. ]]
	source: string,
	--[[ Ordered syntax, limit, or compile diagnostics produced during parsing. ]]
	diagnostics: { Diagnostic },
	--[[ Zero-based byte offsets where each LF-delimited line begins. ]]
	lineStarts: { number },
	--[[ Captured comments when `captureComments` or `lossless` is enabled. ]]
	comments: { Comment },
	--[[ Directive comments (`--!...`) extracted from the source. ]]
	hotcomments: { HotComment },
	--[[ Lossless lexical token and trivia tape when `lossless = true`. ]]
	tape: TokenTape?,
	--[[ Resolved grammar profile name (`"upstream"`, `"studio"`, `"experimental"`, or `"custom"`). ]]
	profile: "upstream" | "studio" | "experimental" | "custom",
	--[[ Frozen grammar boolean map active during the parse. ]]
	flags: ResolvedFlags,
	--[[
	Returns the numeric `Ouro.Kinds` tag for `nodeId` (`0` if `nodeId` is invalid or `0`).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
	]]
	kind: (ParseResult, NodeId) -> number,
	--[[
	Returns the upstream AST node name (such as `"AstStatBlock"`) for `nodeId`, or `""` if invalid.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
	]]
	kindName: (ParseResult, NodeId) -> string,
	--[[
	Returns the zero-based half-open byte span `(start, finish)` for `nodeId`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#slicing-node-text-formatting-diagnostics)
	]]
	range: (ParseResult, NodeId) -> (number, number),
	--[[
	Slices the source substring covered by `nodeId`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#slicing-node-text-formatting-diagnostics)
	]]
	text: (ParseResult, NodeId) -> string,
	--[[
	Converts a zero-based byte `offset` in `source` to `(line, column)` (`1`-based).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#slicing-node-text-formatting-diagnostics)
	]]
	position: (ParseResult, number) -> (number, number),
	--[[
	Converts a `1`-based `(line, column)` pair to a zero-based byte offset in `source`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#slicing-node-text-formatting-diagnostics)
	]]
	offset: (ParseResult, number, number) -> number,
	--[[
	Formats a single `Diagnostic` with source line, column, and caret underline context.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#slicing-node-text-formatting-diagnostics)
	]]
	formatDiagnostic: (ParseResult, Diagnostic) -> string,
	--[[
	Formats all entries in `diagnostics` joined by newlines, or `""` when empty.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#slicing-node-text-formatting-diagnostics)
	]]
	formatDiagnostics: (ParseResult) -> string,
	--[[
	Returns the number of direct child AST nodes under `nodeId`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
	]]
	childCount: (ParseResult, NodeId) -> number,
	--[[
	Returns the `1`-based child `NodeId` at `index` under `nodeId`, or `0` if out of bounds.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
	]]
	childAt: (ParseResult, NodeId, number) -> NodeId,
	--[[
	Iterates direct child `NodeId` values under `nodeId`; return `false` from the callback to stop early.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#walking-the-arena)
	]]
	forEachChild: (ParseResult, NodeId, (NodeId) -> boolean?) -> (),
	--[[
	Traverses the AST depth-first from `root` using an `AstVisitor` table or `enter` callback.

	[Open Documentation](https://ouro.kohl.gg/guide/cookbook/parsing-and-rewriting)
	]]
	visit: (ParseResult, AstVisitor | ((NodeId, number, number) -> boolean?)) -> (),
	--[[
	Rebuilds the exact source string from `tape` (requires `lossless = true` in `ParseOptions`).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#lossless-reconstruction)
	]]
	reconstruct: (ParseResult) -> string,
}

--[[
Reusable parser handle with pre-validated options, cooperative checkpoint lifecycle (`busy`, `reset`), and recycled scratch tables.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#yielding-checkpoints-parsercontext)
]]
export type ParserContext = {
	--[[ `true` while a parse (possibly suspended at a yielding `checkpoint`) is active on this context. ]]
	busy: boolean,
	--[[ Resolved `ParseOptions` bound to this context. ]]
	options: ParseOptions,
	--[[
	Clears `busy` state and resets internal scratch tables so an aborted or suspended context can be reused.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#yielding-checkpoints-parsercontext)
	]]
	reset: (ParserContext) -> (),
	--[[
	Parses a Luau source chunk using this context's options and recycled scratch buffers.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#yielding-checkpoints-parsercontext)
	]]
	parse: (ParserContext, string) -> ParseResult,
	--[[
	Parses a standalone Luau expression using this context's options and recycled scratch buffers.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#expressions-types-declarations)
	]]
	parseExpression: (ParserContext, string) -> ParseResult,
	--[[
	Parses a standalone Luau type annotation using this context's options and recycled scratch buffers.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/parsing#expressions-types-declarations)
	]]
	parseType: (ParserContext, string) -> ParseResult,
}

--[[
Constant value descriptor returned by `CompileOptions.libraryMemberConstantCb`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#optimization-directives-host-callbacks)
]]
export type CompileConstant =
	{ type: "nil" }
	| { type: "boolean", value: boolean }
	| { type: "number", value: number }
	| { type: "vectorf", value: { number } }
	| { type: "vectord", value: { number } }
	| { type: "string", value: string }
	| { type: "table", value: { [string]: CompileConstant } }

--[[
Constant table template encoded in `Proto.kValues` for `LBC_CONSTANT_TABLE` and `LBC_CONSTANT_TABLE_WITH_CONSTANTS`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type ProtoTableConstant = {
	--[[ One-based string table indices for constant table property keys. ]]
	keys: { number },
	--[[ Optional constant indices paired with `keys` for pre-populated table literals. ]]
	constants: { number }?,
	--[[ Number of array or hash entries in the constant template. ]]
	length: number,
}

--[[
Experimental class shape metadata encoded in `Proto.kValues` for `v100` class bytecode.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type ProtoClassConstant = {
	--[[ String table index of the class name. ]]
	className: number,
	--[[ Count of private instance property slots on the class shape. ]]
	numPrivateInstanceProps: number,
	--[[ Count of private static property slots on the class shape. ]]
	numPrivateStaticProps: number,
	--[[ String table indices of declared property names. ]]
	propertyNames: { number },
	--[[ String table indices of declared method names. ]]
	methodNames: { number },
}

--[[
Decoded function prototype inside a `ProtoModule`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type Proto = {
	--[[ Zero-based prototype index inside `ProtoModule.protos`. ]]
	id: number,
	--[[ Maximum register stack slots required by this function frame. ]]
	maxstacksize: number,
	--[[ Number of fixed positional parameters. ]]
	numparams: number,
	--[[ Number of upvalues captured by this prototype. ]]
	nups: number,
	--[[ `true` when the function accepts `...` varargs. ]]
	isvararg: boolean,
	--[[ Bitmask of `Ouro.Bytecode.ProtoFlags` (`LPF_*`). ]]
	flags: number,
	--[[ Array of 32-bit encoded Luau bytecode instruction words. ]]
	code: { number },
	--[[ Constant kind tags (`Ouro.Bytecode.Tags.LBC_CONSTANT_*`), 1-based matching `kValues`. ]]
	kTypes: { number },
	--[[ Decoded constant pool entries aligned with `kTypes`. ]]
	kValues: { any },
	--[[ Child prototype IDs referenced by `LOP_NEWCLOSURE` instructions. ]]
	p: { number },
	--[[ First `1`-based source line where the function is defined (`0` if stripped). ]]
	linedefined: number,
	--[[ Optional function debug name from `ProtoModule.strings`. ]]
	debugname: string?,
	--[[ Raw delta-encoded line info bytes decoded by `Ouro.Bytecode.decodeLineInfo`. ]]
	lineData: string?,
	--[[ Base-2 logarithm of the instruction span per baseline line entry. ]]
	linegaplog2: number?,
	--[[ Local variable debug scope records when `debugLevel >= 2`. ]]
	locvars: { { varname: string?, startpc: number, endpc: number, reg: number } }?,
	--[[ Captured upvalue debug names when `debugLevel >= 2`. ]]
	upvalues: { string? }?,
	--[[ Encoded Luau bytecode type-info payload when `typeInfoLevel` is enabled. ]]
	typeinfo: string?,
}

--[[
In-memory decoded bytecode module produced by `Ouro.Bytecode.deserialize` and `Ouro.Compiler.compileProto`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type ProtoModule = {
	--[[ Luau bytecode format version (`3..14`, or `100` for experimental class bytecode). ]]
	version: number,
	--[[ Encoded type-info sub-version (`1..3`, or `0` when absent). ]]
	typesversion: number,
	--[[ Interned string table referenced by constants and debug info. ]]
	strings: { string },
	--[[ All decoded `Proto` entries in the module, indexed `proto.id + 1`. ]]
	protos: { Proto },
	--[[ Zero-based prototype ID of the chunk entrypoint. ]]
	mainid: number,
	--[[ Custom host userdata type names registered during compilation. ]]
	userdataTypes: { string }?,
}

--[[
Custom instruction encoder function or `{ encode = fn }` table accepted by `CompileOptions.encoder` and `Ouro.Bytecode.serialize`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/precompiled-bytecode#custom-opcode-encoding)
]]
export type BytecodeEncoder = ((number) -> number) | { encode: (self: any, code: { number }) -> () }
--[[
Custom instruction decoder function or `{ decode = fn }` table reversing `BytecodeEncoder` in `Ouro.load`, `Ouro.run`, and `Ouro.Bytecode`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/precompiled-bytecode#custom-opcode-encoding)
]]
export type BytecodeDecoder = ((number) -> number) | { decode: (self: any, code: { number }) -> () }

--[[
Configuration options for `Ouro.compile`, `Ouro.compileResult`, and `Ouro.Compiler.compileProto`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#optimization-directives-host-callbacks)
]]
export type CompileOptions = {
	--[[ Optimization level: `0` = none, `1` = baseline folding & fastcalls (default), `2` = inlining & unrolling. ]]
	optimizationLevel: number?,
	--[[ Debug info level: `0` = stripped, `1` = line info & function names (default), `2` = locals & upvalues. ]]
	debugLevel: number?,
	--[[ Type info emission level: `0` = annotated functions only (default), `1` = all functions. ]]
	typeInfoLevel: number?,
	--[[ Line coverage instrumentation level: `0` = disabled (default), `1` = statements, `2` = statements & expressions. ]]
	coverageLevel: number?,
	--[[ Global library name for vector constructor lowering (for example `"Vector3"`). ]]
	vectorLib: string?,
	--[[ Constructor member name on `vectorLib` (for example `"new"`). ]]
	vectorCtor: string?,
	--[[ Vector type annotation name used for typed local specialization. ]]
	vectorType: string?,
	--[[ Vector constant precision: `0` = 32-bit float vectors (default), `1` = 64-bit doubles. ]]
	vectorPrecision: number?,
	--[[ Global names excluded from immutable builtin fastcall optimizations. ]]
	mutableGlobals: { string }?,
	--[[ Known host userdata type names for type-info emission. ]]
	userdataTypes: { string }?,
	--[[ Library names eligible for `libraryMemberTypeCb` and `libraryMemberConstantCb`. ]]
	librariesWithKnownMembers: { string }?,
	--[[ Callback returning an `Ouro.Bytecode.Types` tag (`0..255`) for a known library member. ]]
	libraryMemberTypeCb: ((library: string, member: string) -> number)?,
	--[[ Callback returning a folded `CompileConstant` for a known library member. ]]
	libraryMemberConstantCb: ((library: string, member: string) -> CompileConstant?)?,
	--[[ Builtin names or wildcards (`"math.*"`, `"*"`) excluded from builtin fastcall emission. ]]
	disabledBuiltins: { string }?,
	--[[ Custom instruction opcode encoder applied when serializing binary bytecode. ]]
	encoder: BytecodeEncoder?,
	--[[ Bitmask of `Ouro.Bytecode.DumpFlags` enabling compiler remarks and disassembly dumps. ]]
	dumpFlags: number?,
	--[[ Flag overrides matching keys in `Ouro.Compiler.CompilerFlags`. ]]
	flags: { [string]: boolean | number }?,
	--[[ Parser options forwarded when compiling Luau source text. ]]
	parseOptions: ParseOptions?,
	--[[ Maximum total instruction words emitted across all prototypes (defaults to `2,000,000`). ]]
	maxInstructions: number?,
	--[[ Allows `--!optimize`, `--!native`, and `@native` to raise levels above caller options (defaults `true` in `compile`/`load`; `false` in `"strict"`/`"balanced"` sandboxes). ]]
	allowDirectives: boolean?,
}

--[[
Mutable bytecode builder returned on `CompileResult.builder` for dumping remarks, disassembly, and type info.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type BytecodeBuilder = {
	--[[
	Returns the serialized binary bytecode string produced by this builder.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
	]]
	getBytecode: (self: BytecodeBuilder) -> string,
	--[[
	Converts the built prototypes directly into an in-memory `ProtoModule`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
	]]
	toProtoModule: (self: BytecodeBuilder) -> ProtoModule,
	--[[
	Attaches original Luau `source` text so subsequent dump calls include source lines and remarks.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
	]]
	setDumpSource: (self: BytecodeBuilder, source: string) -> (),
	--[[
	Returns formatted bytecode disassembly for a single zero-based prototype `fid`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	dumpFunction: (self: BytecodeBuilder, fid: number) -> string,
	--[[
	Returns full formatted bytecode disassembly across every prototype in the chunk.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	dumpEverything: (self: BytecodeBuilder) -> string,
	--[[
	Returns compiler optimization remarks interleaved with annotated source lines.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
	]]
	dumpSourceRemarks: (self: BytecodeBuilder) -> string,
	--[[
	Returns decoded type-info metadata dumped from compiled prototypes.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
	]]
	dumpTypeInfo: (self: BytecodeBuilder) -> string,
}

--[[
Configuration options for `Ouro.VM.createEnvironment`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#manual-environments-vm-createenvironment-vm-forkenvironment)
]]
export type EnvironmentOptions = {
	--[[ Inherits non-standard host or Roblox globals when `true` (defaults `false`; `script` and `loadstring` remain excluded). ]]
	inheritHost: boolean?,
	--[[ Standard library allowlist (`"base"`, `"bit32"`, `"buffer"`, `"coroutine"`, `"debug"`, `"math"`, `"os"`, `"string"`, `"table"`, `"utf8"`, `"vector"`). ]]
	libraries: { string }?,
	--[[ Freezes the created environment or wraps host fallback in a read-only proxy. ]]
	readOnly: boolean?,
	--[[ Opt-in stdlib and constructor allocation limits (`nil` avoids wrapper overhead). ]]
	resourceLimits: ResourceLimits?,
}

--[[
Frame snapshot passed to `LoadOptions` debug callbacks (`onCall`, `onReturn`, `onLine`, `onBreak`).

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage)
]]
export type DebugFrameInfo = {
	--[[ Formatted chunk source identifier (such as `"[string ...]"`, `"=chunk"`). ]]
	source: string,
	--[[ Current `1`-based source line number (`0` when line info is unavailable). ]]
	line: number,
	--[[ Function debug name when available. ]]
	name: string?,
	--[[ Fixed positional parameter count of the active closure. ]]
	numparams: number,
	--[[ `true` when the active closure accepts varargs. ]]
	isvararg: boolean,
	--[[ Current `1`-based guest call stack depth. ]]
	depth: number,
}

--[[
Per-function line execution counts returned by `Ouro.VM.getCoverage`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage#collecting-line-coverage-coveragelevel)
]]
export type CoverageEntry = {
	--[[ Optional function debug name. ]]
	name: string?,
	--[[ First `1`-based source line where the function is defined. ]]
	lineDefined: number,
	--[[ Map of `1`-based source line numbers to execution hit counts. ]]
	hits: { [number]: number },
	--[[ Sum of all recorded hits inside this prototype. ]]
	totalHits: number,
}

--[[
Captured upvalue metadata returned by `Ouro.VM.getUpvalues`.

[Open Documentation](https://ouro.kohl.gg/guide/cookbook/debugging-and-coverage#inspecting-upvalues-guest-stack-traces)
]]
export type UpvalueInfo = {
	--[[ One-based upvalue slot index. ]]
	index: number,
	--[[ Optional upvalue variable name when compiled with `debugLevel >= 2`. ]]
	name: string?,
	--[[ Current value held by the open or closed upvalue cell. ]]
	value: any,
}

--[[
Input interpretation mode accepted by `LoadOptions.mode`, `SandboxLoadOptions.mode`, and `RunOptions.mode`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#low-level-fast-loading-ouro-load)
]]
export type LoadMode = "text" | "binary" | "auto"

--[[
Execution environment, resource budget, global hook, and debug hook options for `Ouro.load` and `Ouro.VM.load*`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#low-level-fast-loading-ouro-load)
]]
export type LoadOptions = {
	--[[ Chunk name for stack traces (defaults to `"=chunk"` for binary inputs, `[string "..."]` for text). ]]
	name: string?,
	--[[ Custom global environment table (defaults to a fresh isolated `VM.createEnvironment()`). ]]
	env: { [any]: any }?,
	--[[ Compiler options applied when loading Luau source text. ]]
	compile: CompileOptions?,
	--[[ Reverses a custom `CompileOptions.encoder` on binary bytecode inputs. ]]
	decoder: BytecodeDecoder?,
	--[[ Input mode: `"text"`, `"binary"`, or `"auto"` header sniffing (defaults `"text"` for strings, `"binary"` for buffers). ]]
	mode: LoadMode?,
	--[[ Lazy wall-clock deadline in seconds (`os.clock()`) armed on first invocation. ]]
	timeout: number?,
	--[[ Maximum VM instructions executed before aborting. ]]
	instructionLimit: number?,
	--[[ Maximum active guest call frames across nested calls and coroutines. ]]
	callLimit: number?,
	--[[ Instruction interval between `interrupt` and `timeout` checks (defaults to `4,096`). ]]
	interruptInterval: number?,
	--[[ Periodic callback invoked every `interruptInterval` instructions; return `false`, yield, or error to abort. ]]
	interrupt: (() -> boolean?)?,
	--[[ Intercepts global reads (`GETGLOBAL`, unresolved `GETIMPORT`, `_G[k]`). ]]
	getGlobal: ((name: string, env: { [any]: any }) -> any)?,
	--[[ Intercepts global writes (`SETGLOBAL`, `_G[k] = v`). ]]
	setGlobal: ((name: string, value: any, env: { [any]: any }) -> ())?,
	--[[ Preserves fast paths on unmodified built-in roots present in `env` alongside `getGlobal`. ]]
	safeEnv: boolean?,
	--[[ Overrides `env` resource caps (`false` disables caps inherited from `env`). ]]
	resourceLimits: (ResourceLimits | false)?,
	--[[ Fires when entering a VM closure frame. ]]
	onCall: ((info: DebugFrameInfo) -> ())?,
	--[[ Fires before exiting a VM closure frame. ]]
	onReturn: ((info: DebugFrameInfo) -> ())?,
	--[[ Fires when execution advances to a different source line. ]]
	onLine: ((line: number, info: DebugFrameInfo) -> ())?,
	--[[ Fires on `LOP_BREAK` breakpoint instructions. ]]
	onBreak: ((line: number, info: DebugFrameInfo) -> ())?,
}

--[[
Named safety preset for `Ouro.sandbox` and `Ouro.run` (`"strict"`, `"balanced"`, or `"trusted"`).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#built-in-safety-presets-ouro-presets)
]]
export type SandboxPreset = "strict" | "balanced" | "trusted"

--[[
Transparent policy defaults backing each named `SandboxPreset` in `Ouro.PRESETS`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#built-in-safety-presets-ouro-presets)
]]
export type SandboxPresetConfig = {
	--[[ Stdlib allowlist (`nil` enables all standard libraries). ]]
	libraries: { string }?,
	--[[ Inherits non-standard host or Roblox globals when `true`. ]]
	inheritHost: boolean,
	--[[ Allows `--!optimize`, `--!native`, and `@native` escalation when `true`. ]]
	allowDirectives: boolean,
	--[[ Default VM instruction cap (`nil` for unlimited). ]]
	instructionLimit: number?,
	--[[ Default active guest call-frame cap (`nil` for default VM ceiling). ]]
	callLimit: number?,
	--[[ Default wall-clock deadline in seconds (`nil` for unlimited). ]]
	timeout: number?,
	--[[ Default compiler instruction-count cap (`nil` for compiler default). ]]
	maxInstructions: number?,
	--[[ Default stdlib, pattern, and memory caps (`nil` for zero wrapper overhead). ]]
	resourceLimits: ResourceLimits?,
}

--[[
Configuration options for `Ouro.sandbox` and `Sandbox:fork`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
]]
export type SandboxOptions = {
	--[[ Safety preset baseline: `"strict"`, `"balanced"` (default), or `"trusted"`. ]]
	preset: SandboxPreset?,
	--[[ Custom globals and host APIs exposed read-only in the sandbox base environment. ]]
	globals: { [string]: any }?,
	--[[ Stdlib allowlist overriding the preset (`"base"`, `"bit32"`, `"buffer"`, `"coroutine"`, `"debug"`, `"math"`, `"os"`, `"string"`, `"table"`, `"utf8"`, `"vector"`). ]]
	libraries: { string }?,
	--[[ Inherits non-standard host or Roblox globals (`script` and `loadstring` remain excluded). ]]
	inheritHost: boolean?,
	--[[ Locks the sandbox environment read-only so guest scripts cannot assign globals (defaults `false`). ]]
	readOnly: boolean?,
	--[[ Maximum VM instructions before aborting (`false` disables the preset limit). ]]
	instructionLimit: (number | false)?,
	--[[ Maximum active guest call frames (`false` disables the preset limit). ]]
	callLimit: (number | false)?,
	--[[ Wall-clock deadline in seconds (`false` disables the preset limit). ]]
	timeout: (number | false)?,
	--[[ Instruction interval between `interrupt` and `timeout` checks (defaults to `4,096`). ]]
	interruptInterval: number?,
	--[[ Periodic hook; return `false`, yield, or error to abort execution. ]]
	interrupt: (() -> boolean?)?,
	--[[ Overrides preset stdlib, pattern, and memory caps (`false` disables preset caps). ]]
	resourceLimits: (ResourceLimits | false)?,
	--[[ Compiler defaults merged with `allowDirectives` and preset `maxInstructions`. ]]
	compile: CompileOptions?,
	--[[ Explicit `--!optimize`/`--!native`/`@native` escalation policy overriding the preset. ]]
	allowDirectives: boolean?,
	--[[ Intercepts global reads (`GETGLOBAL`, unresolved `GETIMPORT`, `_G[k]`). ]]
	getGlobal: ((name: string, env: { [any]: any }) -> any)?,
	--[[ Intercepts global writes (`SETGLOBAL`, `_G[k] = v`). ]]
	setGlobal: ((name: string, value: any, env: { [any]: any }) -> ())?,
	--[[ Preserves fast paths on unmodified built-in roots alongside `getGlobal`. ]]
	safeEnv: boolean?,
	--[[ Fires when entering a VM closure frame. ]]
	onCall: ((info: DebugFrameInfo) -> ())?,
	--[[ Fires before exiting a VM closure frame. ]]
	onReturn: ((info: DebugFrameInfo) -> ())?,
	--[[ Fires when execution advances to a new source line. ]]
	onLine: ((line: number, info: DebugFrameInfo) -> ())?,
	--[[ Fires on `LOP_BREAK` breakpoint instructions. ]]
	onBreak: ((line: number, info: DebugFrameInfo) -> ())?,
}

--[[
Per-chunk override options for `Sandbox:load`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
]]
export type SandboxLoadOptions = {
	--[[ Chunk name for stack traces. ]]
	name: string?,
	--[[ Input mode: `"text"`, `"binary"`, or `"auto"` (defaults `"text"` for strings, `"binary"` for buffers). ]]
	mode: LoadMode?,
	--[[ Reverses a custom `CompileOptions.encoder` on binary bytecode inputs. ]]
	decoder: BytecodeDecoder?,
	--[[ Per-chunk compiler option overrides merged onto the sandbox compile policy. ]]
	compile: CompileOptions?,
	--[[ Overrides the sandbox directive escalation policy for this load. ]]
	allowDirectives: boolean?,
	--[[ Overrides the sandbox instruction cap (`false` disables). ]]
	instructionLimit: (number | false)?,
	--[[ Overrides the sandbox call-frame cap (`false` disables). ]]
	callLimit: (number | false)?,
	--[[ Overrides the sandbox timeout (`false` disables). ]]
	timeout: (number | false)?,
	--[[ Overrides the sandbox interrupt check interval. ]]
	interruptInterval: number?,
	--[[ Overrides the sandbox interrupt callback. ]]
	interrupt: (() -> boolean?)?,
	--[[ Overrides the sandbox resource limits (`false` disables). ]]
	resourceLimits: (ResourceLimits | false)?,
	--[[ Overrides the global read hook. ]]
	getGlobal: ((name: string, env: { [any]: any }) -> any)?,
	--[[ Overrides the global write hook. ]]
	setGlobal: ((name: string, value: any, env: { [any]: any }) -> ())?,
	--[[ Overrides the safe-root fast path policy alongside `getGlobal`. ]]
	safeEnv: boolean?,
	--[[ Overrides the frame entry debug hook. ]]
	onCall: ((info: DebugFrameInfo) -> ())?,
	--[[ Overrides the frame exit debug hook. ]]
	onReturn: ((info: DebugFrameInfo) -> ())?,
	--[[ Overrides the source-line debug hook. ]]
	onLine: ((line: number, info: DebugFrameInfo) -> ())?,
	--[[ Overrides the `LOP_BREAK` debug hook. ]]
	onBreak: ((line: number, info: DebugFrameInfo) -> ())?,
}

--[[
Configuration options for one-shot safe execution via `Ouro.run`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#high-level-execution-ouro-run-ouro-sandbox)
]]
export type RunOptions = {
	--[[ Chunk name for stack traces. ]]
	name: string?,
	--[[ Input mode: `"text"`, `"binary"`, or `"auto"` (defaults `"text"` for strings, `"binary"` for buffers). ]]
	mode: LoadMode?,
	--[[ Reverses a custom `CompileOptions.encoder` on binary bytecode inputs. ]]
	decoder: BytecodeDecoder?,
	--[[ Safety preset baseline: `"strict"`, `"balanced"` (default), or `"trusted"`. ]]
	preset: SandboxPreset?,
	--[[ Custom globals and host APIs exposed read-only in the sandbox environment. ]]
	globals: { [string]: any }?,
	--[[ Stdlib allowlist overriding the preset. ]]
	libraries: { string }?,
	--[[ Inherits non-standard host or Roblox globals (`script` and `loadstring` remain excluded). ]]
	inheritHost: boolean?,
	--[[ Locks the environment read-only so guest scripts cannot assign globals. ]]
	readOnly: boolean?,
	--[[ Maximum VM instructions before aborting (`false` disables the preset limit). ]]
	instructionLimit: (number | false)?,
	--[[ Maximum active guest call frames (`false` disables the preset limit). ]]
	callLimit: (number | false)?,
	--[[ Wall-clock deadline in seconds (`false` disables the preset limit). ]]
	timeout: (number | false)?,
	--[[ Instruction interval between `interrupt` and `timeout` checks (defaults to `4,096`). ]]
	interruptInterval: number?,
	--[[ Periodic hook; return `false`, yield, or error to abort execution. ]]
	interrupt: (() -> boolean?)?,
	--[[ Overrides preset stdlib, pattern, and memory caps (`false` disables preset caps). ]]
	resourceLimits: (ResourceLimits | false)?,
	--[[ Compiler defaults merged with `allowDirectives` and preset `maxInstructions`. ]]
	compile: CompileOptions?,
	--[[ Explicit `--!optimize`/`--!native`/`@native` escalation policy overriding the preset. ]]
	allowDirectives: boolean?,
	--[[ Intercepts global reads (`GETGLOBAL`, unresolved `GETIMPORT`, `_G[k]`). ]]
	getGlobal: ((name: string, env: { [any]: any }) -> any)?,
	--[[ Intercepts global writes (`SETGLOBAL`, `_G[k] = v`). ]]
	setGlobal: ((name: string, value: any, env: { [any]: any }) -> ())?,
	--[[ Preserves fast paths on unmodified built-in roots alongside `getGlobal`. ]]
	safeEnv: boolean?,
	--[[ Fires when entering a VM closure frame. ]]
	onCall: ((info: DebugFrameInfo) -> ())?,
	--[[ Fires before exiting a VM closure frame. ]]
	onReturn: ((info: DebugFrameInfo) -> ())?,
	--[[ Fires when execution advances to a new source line. ]]
	onLine: ((line: number, info: DebugFrameInfo) -> ())?,
	--[[ Fires on `LOP_BREAK` breakpoint instructions. ]]
	onBreak: ((line: number, info: DebugFrameInfo) -> ())?,
}

--[[
Reusable sandbox policy and isolated execution environment created by `Ouro.sandbox`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
]]
export type Sandbox = {
	--[[ Active safety preset (`"strict"`, `"balanced"`, or `"trusted"`). ]]
	preset: SandboxPreset,
	--[[ Isolated global environment table owned by this sandbox. ]]
	env: { [any]: any },
	--[[ `true` when guest global writes and `Sandbox:set` are blocked. ]]
	readOnly: boolean,
	--[[ `true` when `--!optimize`, `--!native`, and `@native` escalation is permitted. ]]
	allowDirectives: boolean,
	--[[
	Compiles or loads `chunk` and executes it in `self.env`, returning `(ok, ...resultsOrErr)` without throwing on guest errors.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
	]]
	run: (self: Sandbox, chunk: string | buffer | ProtoModule, ...any) -> (boolean, ...any),
	--[[
	Compiles or deserializes `chunk` into a callable sandboxed VM closure bound to `self.env`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
	]]
	load: (
		self: Sandbox,
		chunk: string | buffer | ProtoModule,
		options: SandboxLoadOptions?
	) -> (((...any) -> ...any)?, string?),
	--[[
	Compiles Luau source or a `ParseResult` using this sandbox's compiler policy, returning `(bytecode, nil)` or `(nil, err)`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
	]]
	compile: (self: Sandbox, source: string | ParseResult, options: CompileOptions?) -> (string?, string?),
	--[[
	Creates a child `Sandbox` sharing the same base policy with an isolated writable overlay environment and fresh `PCG32` RNG state.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
	]]
	fork: (self: Sandbox, overrides: SandboxOptions?) -> Sandbox,
	--[[
	Clears mutable guest globals written to this sandbox overlay and resets its RNG state while preserving base policy globals.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
	]]
	reset: (self: Sandbox) -> (),
	--[[
	Reads a global value from `self.env` (walking inherited base tables when forked).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
	]]
	get: (self: Sandbox, name: string) -> any,
	--[[
	Writes `value` to `name` in `self.env` (errors if `self.readOnly` is `true`).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/vm#sandbox-handle-methods)
	]]
	set: (self: Sandbox, name: string, value: any) -> (),
}

--[[
Structured compilation outcome returned by `Ouro.compileResult` and `Ouro.Compiler.compileResult`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#compiling-from-an-arena-inspecting-ir)
]]
export type CompileResult = {
	--[[ Outcome status (`"ok"`, `"parseError"`, or `"compileError"`). ]]
	status: "ok" | "parseError" | "compileError",
	--[[ Compiled binary bytecode, or a status-zero encoded error readable via `Ouro.Bytecode.decodeError`. ]]
	bytecode: string,
	--[[ Mutable `BytecodeBuilder` handle present when `status == "ok"`. ]]
	builder: BytecodeBuilder?,
	--[[ Formatted error string when `status ~= "ok"`. ]]
	error: string?,
	--[[ Parse or compile diagnostics collected during compilation. ]]
	diagnostics: { Diagnostic },
	--[[ Underlying `ParseResult` produced or consumed during compilation. ]]
	parseResult: ParseResult,
}

return {}
