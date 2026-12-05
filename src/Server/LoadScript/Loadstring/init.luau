local Ouro = require((script.Parent :: Instance):WaitForChild("Ouro") :: ModuleScript) :: any

local compileOptions = {
	optimizationLevel = 2,
	parseOptions = {
		profile = "studio",
	},
}

local hostEnvOptions = {
	inheritHost = true,
}

local function getChunkName(env: any?): string
	if type(env) == "table" and env.script ~= nil then
		local ok, fullName = pcall(function()
			return env.script:GetFullName()
		end)
		if ok and type(fullName) == "string" and #fullName > 0 then
			return fullName
		end
	end
	return "::KA::Loadstring::"
end

return function(source: string, env: any?): (any, string?)
	if type(source) ~= "string" then
		return nil, "Expected string source"
	end

	local okCompile, result = pcall(Ouro.compileResult, source, compileOptions)
	if not okCompile then
		return nil, tostring(result)
	end
	if type(result) ~= "table" or result.status ~= "ok" or not result.bytecode then
		local err = if type(result) == "table" then result.error else nil
		if not err and type(result) == "table" and result.bytecode then
			err = Ouro.Bytecode.decodeError(result.bytecode)
		end
		return nil, err or "Compilation failed"
	end

	if env == "Bytecode" then
		return result.bytecode, nil
	end
	if not result.builder then
		return nil, "Compilation failed"
	end

	local chunkName = getChunkName(env)
	local protoModule = result.builder:toProtoModule()
	local targetEnv = if type(env) == "table" then env else Ouro.VM.createEnvironment(nil, hostEnvOptions)
	local fn, loadErr = Ouro.VM.loadProto(protoModule, {
		name = chunkName,
		env = targetEnv,
	})
	if not fn then
		return nil, loadErr
	end

	if env == "LuaC" then
		return fn, result.bytecode
	end
	return fn, nil
end
