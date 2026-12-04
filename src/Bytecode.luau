--!strict
--[[
Bytecode codec, static verifier, disassembler, opcode tables, and instruction helpers for Luau `v3`–`v14` bytecode (`Ouro.Bytecode`).

```luau
local Ouro = require("./ouro")

local bytecode = assert(Ouro.compile("return 20 + 22"))
assert(Ouro.Bytecode.verify(bytecode))
local listing = assert(Ouro.Bytecode.disassemble(bytecode))
assert(string.find(listing, "RETURN", 1, true) ~= nil)
```

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]

local BytecodeBuilder = require("./BytecodeBuilder")
local BytecodeCodec = require("./BytecodeCodec")
local BytecodeDefs = require("./BytecodeDefs")
local BytecodeDisassembler = require("./BytecodeDisassembler")
local CallerError = require("./CallerError")
local Types = require("./Types")

CallerError.registerSource()

--- @ignore
type BytecodeDecoder = Types.BytecodeDecoder
--- @ignore
type BytecodeEncoder = Types.BytecodeEncoder
--- @ignore
type Proto = Types.Proto
--- @ignore
type ProtoModule = Types.ProtoModule

local cachedVerifier: { verify: (string | buffer | ProtoModule, BytecodeDecoder?) -> (boolean, string?) }? = nil

local Bytecode = {
	--[[
	Map of upstream `LOP_*` instruction names to numeric opcodes.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	Opcodes = BytecodeDefs.Opcodes,
	--[[
	Reverse lookup table mapping numeric opcodes to instruction names without the `LOP_` prefix.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	opcodeNames = BytecodeDefs.opcodeNames,
	--[[
	Instruction word length (`1` or `2` 32-bit words) keyed by numeric opcode.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	opLengths = BytecodeDefs.opLengths,
	--[[
	Map of upstream `LBF_*` fastcall builtin names to numeric builtin IDs.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	Builtins = BytecodeDefs.Builtins,
	--[[
	Reverse lookup table mapping numeric builtin IDs to upstream `LBF_*` names.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	builtinNames = BytecodeDefs.builtinNames,
	--[[
	Bytecode format version limits and constant/type tag constants (`LBC_*`).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	Tags = BytecodeDefs.Tags,
	--[[
	Encoded bytecode type tags (`LBC_TYPE_*`) returned by `CompileOptions.libraryMemberTypeCb`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	Types = BytecodeDefs.Types,
	--[[
	Upvalue capture mode tags (`LCT_*`) emitted by `LOP_CAPTURE`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	Captures = BytecodeDefs.Captures,
	--[[
	Function prototype flag bitmasks (`LPF_*`) stored on `Proto.flags`.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	ProtoFlags = BytecodeDefs.ProtoFlags,
	--[[
	Inline feedback entry type tags (`LFT_*`).

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	FeedbackTypes = BytecodeDefs.FeedbackTypes,
	--[[
	Bitmask flags controlling `Bytecode.disassemble` and `CompileOptions.dumpFlags` output.

	[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
	]]
	DumpFlags = BytecodeBuilder.DumpFlags,
}

--[[
Disassembles binary Luau bytecode or a `ProtoModule` into human-readable listings, returning `(listing, nil)` or `(nil, err)`.
Throws a caller-framed error if `input`, `dumpFlags`, `source`, or `decoder` has an invalid type.

```luau
local Ouro = require("./ouro")

local bytecode = assert(Ouro.compile("local a = 1; return a"))
local listing = assert(Ouro.Bytecode.disassemble(bytecode))
assert(#listing > 0)
```

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.disassemble(
	input: string | buffer | ProtoModule,
	dumpFlags: number?,
	source: string?,
	decoder: BytecodeDecoder?
): (string?, string?)
	return BytecodeDisassembler.disassemble(input, dumpFlags, source, decoder)
end

--[[
Decodes binary Luau bytecode (`v3`–`v14` and `v100`) into an immutable `ProtoModule`, returning `(module, nil)` or `(nil, err)`.
Throws a caller-framed error if `bytecode` is not a `string` or `buffer`, or if `decoder` is malformed.

```luau
local Ouro = require("./ouro")

local bytecode = assert(Ouro.compile("return 42"))
local mod = assert(Ouro.Bytecode.deserialize(bytecode))
assert(#mod.protos >= 1)
```

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.deserialize(bytecode: string | buffer, decoder: BytecodeDecoder?): (ProtoModule?, string?)
	return BytecodeCodec.deserialize(bytecode, decoder)
end

--[[
Encodes a `ProtoModule` back into binary Luau bytecode with an optional `BytecodeEncoder`, returning `(bytecode, nil)` or `(nil, err)`.
Throws a caller-framed error if `protoModule` is not a table or `encoder` is malformed.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.serialize(protoModule: ProtoModule, encoder: BytecodeEncoder?): (string?, string?)
	return BytecodeCodec.serialize(protoModule, encoder)
end

--[[
Statically validates binary bytecode or a `ProtoModule` without instantiating a closure, returning `(true, nil)` or `(false, err)`.

```luau
local Ouro = require("./ouro")

local bytecode = assert(Ouro.compile("return 1 + 2"))
local ok, err = Ouro.Bytecode.verify(bytecode)
assert(ok and err == nil)
```

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.verify(input: string | buffer | ProtoModule, decoder: BytecodeDecoder?): (boolean, string?)
	if cachedVerifier == nil then
		cachedVerifier = require("./VM/Verifier") :: any
	end
	return (cachedVerifier :: any).verify(input, decoder)
end

--[[
Unpacks delta-encoded line numbers and per-proto baseline offsets for `proto`, returning `(lineInfo, absInfo)` or `(nil, nil)` when stripped.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.decodeLineInfo(proto: Proto): ({ number }?, { number }?)
	return BytecodeCodec.decodeLineInfo(proto)
end

--[[
Formats a compiler or parser error message as a status-zero binary bytecode payload (`"\0" .. message`).

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.encodeError(message: string): string
	return BytecodeCodec.encodeError(message)
end

--[[
Extracts the error message from a status-zero bytecode payload, returning `nil` for valid or empty bytecode.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.decodeError(bytecode: string | buffer): string?
	return BytecodeCodec.decodeError(bytecode)
end

--[[
Computes the Luau bytecode string hash for an identifier or string constant.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.getStringHash(str: string): number
	return BytecodeBuilder.getStringHash(str)
end

--[[
Packs `1` to `3` string constant indices into a 32-bit `LOP_GETIMPORT` identifier.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.getImportId(id0: number, id1: number?, id2: number?): number
	return BytecodeBuilder.getImportId(id0, id1, id2)
end

--[[
Unpacks a 32-bit `LOP_GETIMPORT` identifier into `(count, id0, id1, id2)`.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.decomposeImportId(ids: number): (number, number, number, number)
	return BytecodeCodec.decomposeImportId(ids)
end

--[[
Extracts the opcode byte (`0..255`) from a 32-bit bytecode instruction word.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.insnOp(insn: number): number
	return BytecodeCodec.insnOp(insn)
end

--[[
Extracts operand `A` (`8`-bit unsigned) from a 32-bit bytecode instruction word.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.insnA(insn: number): number
	return BytecodeCodec.insnA(insn)
end

--[[
Extracts operand `B` (`8`-bit unsigned) from a 32-bit bytecode instruction word.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.insnB(insn: number): number
	return BytecodeCodec.insnB(insn)
end

--[[
Extracts operand `C` (`8`-bit unsigned) from a 32-bit bytecode instruction word.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.insnC(insn: number): number
	return BytecodeCodec.insnC(insn)
end

--[[
Extracts signed `16`-bit operand `D` from a 32-bit bytecode instruction word.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.insnD(insn: number): number
	return BytecodeCodec.insnD(insn)
end

--[[
Extracts signed `24`-bit operand `E` from a 32-bit bytecode instruction word.

[Open Documentation](https://ouro.kohl.gg/guide/pipeline/compiling#bytecode-codec-and-disassembly)
]]
function Bytecode.insnE(insn: number): number
	return BytecodeCodec.insnE(insn)
end

return table.freeze(Bytecode)
