local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")
local ServerStorage = game:GetService("ServerStorage")

local Loadstring = require(script.Loadstring)
local ouroModule = script:WaitForChild("Ouro")

local NATIVE_LOADSTRING = loadstring ~= nil and pcall(loadstring, "local a = 0")

local VM_FOLDER_NAME = "_KOuroVM"
local VM_MODULES = {
	"VM",
	"BytecodeCodec",
	"BytecodeDefs",
	"CallerError",
	"Types",
}

local function ensureVMFolder(container: Instance): Folder
	local existing = container:FindFirstChild(VM_FOLDER_NAME)
	if existing and existing:IsA("Folder") then
		return existing
	end
	local folder = Instance.new("Folder")
	folder.Name = VM_FOLDER_NAME
	for _, moduleName in VM_MODULES do
		ouroModule:WaitForChild(moduleName):Clone().Parent = folder
	end
	folder.Parent = container
	return folder
end

local BASE = {
	Client = script.ClientBase,
	Server = script.ServerBase,
}

local MAX_CACHED_SCRIPTS = 64
local bytecodeCache: { [string]: string } = {}
local cachedScripts = 0
local function Bytecode(source: string): (string?, string?)
	local cached = bytecodeCache[source]
	if cached then
		return cached, nil
	end
	local code, err = Loadstring(source, "Bytecode")
	if type(code) ~= "string" then
		return nil, err or "Compilation failed"
	end
	if cachedScripts >= MAX_CACHED_SCRIPTS then
		table.clear(bytecodeCache)
		cachedScripts = 0
	end
	bytecodeCache[source] = code
	cachedScripts += 1
	return code, nil
end

return function(source: string, base: "Client" | "Server", clientParent: Instance?)
	local scriptBase = BASE[base]
	if not scriptBase then
		return
	end

	if base == "Server" and NATIVE_LOADSTRING and not clientParent then
		if type(source) ~= "string" then
			error(`{base} Script unable to be created: Expected string source`, 2)
		end
		local fn, compileErr = loadstring(source)
		if not fn then
			error(`{base} Script unable to be created: {compileErr or "Compilation failed"}`, 2)
		end
		local new = scriptBase:Clone()
		new:SetAttribute("Source", source)
		new.Parent = ServerScriptService
		new.Enabled = true
		return new
	end

	local bytecode, compileErr = Bytecode(source)
	if not bytecode then
		error(`{base} Script unable to be created: {compileErr}`, 2)
	end

	ensureVMFolder(if base == "Client" then ReplicatedStorage else ServerStorage)

	local new = scriptBase:Clone()
	new:SetAttribute("Code", bytecode)
	new.Parent = clientParent or ServerScriptService
	new.Enabled = true

	return new
end
