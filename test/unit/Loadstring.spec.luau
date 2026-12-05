local Harness = require("./Harness")
local sert = require("../sert")

local describe, test = sert.describe, sert.test
local prop = sert.prop
local serverTest = sert.test.server

describe("Server · LoadScript & Loadstring (Ouro)", function()
	local OPS = { "+", "-", "*" }

	local function getLoadModules()
		local h = Harness.shared()
		local LoadScriptMod = h.Server:WaitForChild("LoadScript")
		local Loadstring = h.env:require(LoadScriptMod:WaitForChild("Loadstring"))
		local LoadScript = h.env:require(LoadScriptMod)
		return Loadstring, LoadScript
	end

	test("compiles and executes closures, upvalues, loops, tables, varargs, Luau syntax, and bytecode dump", function()
		local Loadstring, LoadScript = getLoadModules()
		local source = [[
			local function makeCounter(start: number, step: number): (...number) -> number
				local acc = start
				return function(...: number): number
					for i = 1, select("#", ...) do
						acc += select(i, ...) * step
					end
					return acc
				end
			end
			local c = makeCounter(10, 2)
			local arr = { 1, 2, 3, 4 }
			local skipSum = 0
			for _, v in arr do
				if v == 2 then
					continue
				end
				skipSum += v
			end
			local t = { a = c(1, 2, 3), b = c(4) }
			local tag = `val={if skipSum == 8 then "ok" else "bad"}`
			assert(tag == "val=ok")
			return t.a * 100 + t.b
		]]

		local envTable = setmetatable({}, { __index = _G })
		local fnProto, errProto = Loadstring(source, envTable)
		sert.eq(errProto, nil)
		sert.eq(type(fnProto), "function")
		sert.eq(fnProto(), 2230)

		-- Also test the "LuaC" bytecode dump + loadBytecode path
		local fnBc, bytecode = Loadstring(source, "LuaC")
		sert.eq(type(fnBc), "function")
		sert.eq(type(bytecode), "string")
		sert.eq((string.byte(bytecode, 1) or 0) > 0, true)

		-- Bytecode-only path returns raw bytecode without loading a VM closure
		local bcOnly, bcOnlyErr = Loadstring(source, "Bytecode")
		sert.eq(bcOnlyErr, nil)
		sert.eq(type(bcOnly), "string")
		sert.eq(bcOnly, bytecode)

		-- Non-string inputs return (nil, err) without throwing
		for _, badInput in { nil, 123, true, {} } do
			local nonStrFn, nonStrErr = Loadstring(badInput :: any, envTable)
			sert.eq(nonStrFn, nil)
			sert.eq(type(nonStrErr), "string")
		end

		-- Invalid syntax returns nil + error string from Loadstring and throws from LoadScript
		local badFn, badErr = Loadstring("local x = == invalid syntax", envTable)
		sert.eq(badFn, nil)
		sert.eq(type(badErr), "string")
		sert.throws(function()
			LoadScript("local x = == invalid syntax", "Server")
		end, "Script unable to be created")
	end)

	test("LoadScript reuses shared _KOuroVM folders and skips Ouro when native loadstring is enabled", function()
		-- 1. With native loadstring enabled: Server skips Ouro bytecode and _KOuroVM creation
		local hNative = Harness.newEnv()
		local serverStorageNative = hNative.env.game:GetService("ServerStorage")
		local repStorageNative = hNative.env.game:GetService("ReplicatedStorage")
		local loadScriptNative = hNative.env:require(hNative.Server:WaitForChild("LoadScript"))

		local nativeServer = loadScriptNative("return 1 + 1", "Server")
		sert.eq(nativeServer ~= nil, true)
		sert.eq(nativeServer:GetAttribute("Source"), "return 1 + 1")
		sert.eq(nativeServer:GetAttribute("Code"), nil)
		sert.eq(nativeServer:FindFirstChild("OuroVM"), nil)
		sert.eq(nativeServer:FindFirstChild("Ouro"), nil)
		sert.eq(serverStorageNative:FindFirstChild("_KOuroVM"), nil)
		sert.throws(function()
			loadScriptNative(123 :: any, "Server")
		end, "Script unable to be created")

		-- Client always publishes and reuses a single shared _KOuroVM in ReplicatedStorage
		local clientParent = hNative.env.Instance.new("Folder")
		local client1 = loadScriptNative("return 10", "Client", clientParent)
		local client2 = loadScriptNative("return 20", "Client", clientParent)
		sert.eq(type(client1:GetAttribute("Code")), "string")
		sert.eq(client1:GetAttribute("Source"), nil)
		sert.eq(client1:FindFirstChild("OuroVM"), nil)
		sert.eq(client2:FindFirstChild("OuroVM"), nil)
		local clientVm = repStorageNative:FindFirstChild("_KOuroVM")
		sert.eq(clientVm ~= nil, true)
		sert.eq(clientVm:FindFirstChild("VM") ~= nil, true)
		sert.eq(clientVm:FindFirstChild("BytecodeCodec") ~= nil, true)
		sert.eq(clientVm:FindFirstChild("BytecodeDefs") ~= nil, true)
		sert.eq(clientVm:FindFirstChild("CallerError") ~= nil, true)
		sert.eq(clientVm:FindFirstChild("Types") ~= nil, true)
		sert.eq(clientVm:FindFirstChild("Compiler"), nil)
		local clientVmCount = 0
		for _, child in repStorageNative:GetChildren() do
			if child.Name == "_KOuroVM" then
				clientVmCount += 1
			end
		end
		sert.eq(clientVmCount, 1)

		-- 2. Server Ouro path (when clientParent is supplied): publishes and reuses a single shared _KOuroVM in ServerStorage
		local serverParent = hNative.env.Instance.new("Folder")
		local ouroServer1 = loadScriptNative("return 1 + 1", "Server", serverParent)
		local serverVm1 = serverStorageNative:FindFirstChild("_KOuroVM")
		sert.eq(ouroServer1 ~= nil, true)
		sert.eq(ouroServer1.Parent, serverParent)
		sert.eq(type(ouroServer1:GetAttribute("Code")), "string")
		sert.eq(ouroServer1:GetAttribute("Source"), nil)
		sert.eq(ouroServer1:FindFirstChild("OuroVM"), nil)
		sert.eq(ouroServer1:FindFirstChild("Ouro"), nil)
		sert.eq(serverVm1 ~= nil, true)
		sert.eq(serverVm1:FindFirstChild("VM") ~= nil, true)
		sert.eq(serverVm1:FindFirstChild("BytecodeCodec") ~= nil, true)
		sert.eq(serverVm1:FindFirstChild("BytecodeDefs") ~= nil, true)
		sert.eq(serverVm1:FindFirstChild("CallerError") ~= nil, true)
		sert.eq(serverVm1:FindFirstChild("Types") ~= nil, true)
		sert.eq(serverVm1:FindFirstChild("Compiler"), nil)

		local ouroServer2 = loadScriptNative("return 2 + 2", "Server", serverParent)
		sert.eq(ouroServer2 ~= nil, true)
		sert.eq(serverStorageNative:FindFirstChild("_KOuroVM"), serverVm1)
		local serverVmCount = 0
		for _, child in serverStorageNative:GetChildren() do
			if child.Name == "_KOuroVM" then
				serverVmCount += 1
			end
		end
		sert.eq(serverVmCount, 1)
		sert.throws(function()
			loadScriptNative("local x = == invalid syntax", "Client", clientParent)
		end, "Script unable to be created")
	end)

	test("Loadstring catches unexpected compiler throws and Bytecode skips VM loading", function()
		local h = Harness.newEnv()
		local loadScriptMod = h.Server:WaitForChild("LoadScript")
		local ouroMod = loadScriptMod:WaitForChild("Ouro")
		local realOuro = h.env:require(ouroMod)
		local vmLoadCalls = 0
		local throwNext = false
		local fakeOuro = {
			compileResult = function(src: string, opts: any)
				if throwNext then
					error("simulated compiler crash")
				end
				return realOuro.compileResult(src, opts)
			end,
			Bytecode = realOuro.Bytecode,
			VM = {
				createEnvironment = function(...)
					vmLoadCalls += 1
					return realOuro.VM.createEnvironment(...)
				end,
				loadProto = function(...)
					vmLoadCalls += 1
					return realOuro.VM.loadProto(...)
				end,
			},
		}
		if type((h.env :: any).preload) == "function" then
			(h.env :: any):preload(ouroMod, fakeOuro)
		else
			(h.env :: any)._loaded[ouroMod] = fakeOuro
		end
		local Loadstring = h.env:require(loadScriptMod:WaitForChild("Loadstring"))

		local bc, bcErr = Loadstring("return 42", "Bytecode")
		sert.eq(bcErr, nil)
		sert.eq(type(bc), "string")
		sert.eq(vmLoadCalls, 0)

		throwNext = true
		local failFn, failErr = Loadstring("return 1")
		sert.eq(failFn, nil)
		sert.eq(string.find(tostring(failErr), "simulated compiler crash", 1, true) ~= nil, true)
	end)

	test(
		"ServerBase and ClientBase execute via native loadstring or shared _KOuroVM and surface compile errors",
		function()
			-- 1. ServerBase native loadstring: executes valid source, runs compiled fn, and errors on compile failure
			local hNative = Harness.newEnv()
			local loadScriptMod = hNative.Server:WaitForChild("LoadScript")
			local serverBase = loadScriptMod:WaitForChild("ServerBase")
			local sss = hNative.env.game:GetService("ServerScriptService")

			local function runBaseScript(env: any, scriptInst: Instance)
				local ok, err = pcall(env.require, env, scriptInst)
				if not ok and string.find(tostring(err), "did not return exactly one value", 1, true) == nil then
					error(err, 0)
				end
			end

			local okClone = serverBase:Clone()
			okClone:SetAttribute("Source", "local x = 77; assert(x == 77)")
			okClone.Parent = sss
			runBaseScript(hNative.env, okClone)
			sert.eq(okClone:GetAttribute("Source"), nil)

			local runClone = serverBase:Clone()
			runClone:SetAttribute("Source", 'error("native_exec_marker")')
			runClone.Parent = sss
			sert.throws(function()
				runBaseScript(hNative.env, runClone)
			end, "native_exec_marker")

			local badClone = serverBase:Clone()
			badClone:SetAttribute("Source", "local x = == broken")
			badClone.Parent = sss
			sert.throws(function()
				runBaseScript(hNative.env, badClone)
			end)

			-- 2. ServerBase Ouro fallback and ClientBase execute via shared _KOuroVM without detaching it
			local realOuro = hNative.env:require(loadScriptMod:WaitForChild("Ouro"))
			local loadScript = hNative.env:require(loadScriptMod)
			local serverStorage = hNative.env.game:GetService("ServerStorage")
			local repStorage = hNative.env.game:GetService("ReplicatedStorage")
			local loaded = (hNative.env :: any)._loaded

			local sParent = hNative.env.Instance.new("Folder")
			local sScript = loadScript("local a = 123; assert(a == 123)", "Server", sParent)
			local sVmFolder = serverStorage:FindFirstChild("_KOuroVM")
			sert.eq(sVmFolder ~= nil, true)
			loaded[sVmFolder:WaitForChild("VM")] = realOuro.VM
			runBaseScript(hNative.env, sScript)
			sert.eq(sVmFolder.Parent, serverStorage)
			sert.eq(sScript:GetAttribute("Code"), nil)

			local sErrScript = loadScript('error("ouro_server_exec_marker")', "Server", sParent)
			sert.throws(function()
				runBaseScript(hNative.env, sErrScript)
			end, "ouro_server_exec_marker")
			sert.eq(sVmFolder.Parent, serverStorage)

			local cParent = hNative.env.Instance.new("Folder")
			local cScript = loadScript("local b = 456; assert(b == 456)", "Client", cParent)
			local cVmFolder = repStorage:FindFirstChild("_KOuroVM")
			sert.eq(cVmFolder ~= nil, true)
			loaded[cVmFolder:WaitForChild("VM")] = realOuro.VM
			runBaseScript(hNative.env, cScript)
			sert.eq(cVmFolder.Parent, repStorage)
			sert.eq(cScript:GetAttribute("Code"), nil)

			local cErrScript = loadScript('error("ouro_client_exec_marker")', "Client", cParent)
			sert.throws(function()
				runBaseScript(hNative.env, cErrScript)
			end, "ouro_client_exec_marker")
			sert.eq(cVmFolder.Parent, repStorage)
		end
	)

	prop("differential oracle: Ouro matches native Luau loadstring on generated programs", function(g)
		local Loadstring = getLoadModules()
		local a = g:int(-50, 50)
		local b = g:int(-50, 50)
		local c = g:int(1, 15)
		local loopN = g:int(1, 8)
		local op = g:pick(OPS)

		local program = string.format(
			[[
			local x = %d
			local y = %d
			local z = %d
			local sum = 0
			for i = 1, %d do
				if (i %% 2) == 0 then
					sum = sum + (x %s i)
				else
					sum = sum - (y + z)
				end
			end
			local tbl = { sum, x + y, z * 2 }
			return tbl[1] + tbl[2] - tbl[3]
		]],
			a,
			b,
			c,
			loopN,
			op
		)

		local envTable = setmetatable({}, { __index = _G })
		local kaFn, kaErr = Loadstring(program, envTable)
		sert.eq(kaErr, nil)
		local nativeFn = assert((loadstring :: any)(program))

		sert.eq(kaFn(), nativeFn())
	end, { runs = 60 })

	test("LoadScript caches up to 64 compiled scripts before clearing cache", function()
		local h = Harness.newEnv()
		local LoadScriptMod = h.Server:WaitForChild("LoadScript")
		local LoadstringMod = LoadScriptMod:WaitForChild("Loadstring")
		local realLoadstring = h.env:require(LoadstringMod)
		local compileCount = 0
		local lastMode: any = nil
		local loaded = (h.env :: any)._loaded
		loaded[LoadstringMod] = function(source: string, env: any?)
			compileCount += 1
			lastMode = env
			return realLoadstring(source, env)
		end
		local LoadScript = h.env:require(LoadScriptMod)
		local clientParent = h.env.Instance.new("Folder")

		for i = 1, 64 do
			local created = LoadScript(`return {i}`, "Client", clientParent)
			sert.eq(created ~= nil, true)
		end
		sert.eq(compileCount, 64)
		sert.eq(lastMode, "Bytecode")

		-- 64th cached entry must still hit without clearing or recompiling
		LoadScript("return 1", "Client", clientParent)
		sert.eq(compileCount, 64)

		-- Adding a 65th unique source evicts the cache, so a previously cached source recompiles
		LoadScript("return 65", "Client", clientParent)
		sert.eq(compileCount, 65)
		LoadScript("return 65", "Client", clientParent)
		sert.eq(compileCount, 65)
		LoadScript("return 1", "Client", clientParent)
		sert.eq(compileCount, 66)
	end)

	serverTest("executes ServerBase and ClientBase scripts via Ouro in live Roblox Studio", function()
		local _K = shared._K_INTERFACE
		local Players = game:GetService("Players")
		local ReplicatedStorage = game:GetService("ReplicatedStorage")
		sert.eq(ReplicatedStorage:WaitForChild("Kohl's Admin Source"):FindFirstChild("Ouro"), nil)

		shared._KA_OURO_SERVER_RESULT = nil
		sert.defer(function()
			shared._KA_OURO_SERVER_RESULT = nil
		end)

		local serverSource = [[
			type Acc = { value: number }
			local acc: Acc = { value = 5 }
			acc.value += 10
			local matched = string.match("ouro-15", "%d+")
			local okErr, errMsg = pcall(function()
				error("ouro_err_probe")
			end)
			task.wait()
			shared._KA_OURO_SERVER_RESULT = {
				total = acc.value,
				tag = `server={acc.value}`,
				matched = matched,
				errOk = okErr == false and string.find(tostring(errMsg), "ouro_err_probe", 1, true) ~= nil,
				noVm = script:FindFirstChild("OuroVM") == nil,
			}
		]]
		local serverScript = _K.LoadScript(serverSource, "Server")
		sert.defer(function()
			if serverScript then
				serverScript:Destroy()
			end
		end)
		sert.eq(serverScript ~= nil, true)

		local serverResult = sert.waitFor(function()
			return shared._KA_OURO_SERVER_RESULT
		end, 10, nil, "ServerBase Ouro result")
		sert.eq(serverResult.total, 15)
		sert.eq(serverResult.tag, "server=15")
		sert.eq(serverResult.matched, "15")
		sert.eq(serverResult.errOk, true)
		sert.eq(serverResult.noVm, true)
		sert.eq(serverScript:FindFirstChild("OuroVM"), nil)
		sert.eq(serverScript:GetAttribute("Code"), nil)

		local player = Players:GetPlayers()[1]
		sert.eq(player ~= nil, true)
		local playerGui = player:WaitForChild("PlayerGui")

		local probe = Instance.new("RemoteEvent")
		probe.Name = "_KA_OuroClientProbe"
		probe.Parent = ReplicatedStorage

		local clientResult: any = nil
		local probeConn = probe.OnServerEvent:Connect(function(sender, payload)
			if sender == player then
				clientResult = payload
			end
		end)
		sert.defer(function()
			probeConn:Disconnect()
			probe:Destroy()
		end)

		local clientSource = [[
			type Acc = { value: number }
			local Players = game:GetService("Players")
			local ReplicatedStorage = game:GetService("ReplicatedStorage")
			local probe = ReplicatedStorage:WaitForChild("_KA_OuroClientProbe", 10) :: RemoteEvent
			local acc: Acc = { value = 7 }
			acc.value += 18
			local matched = string.match("ouro-25", "%d+")
			local okErr, errMsg = pcall(function()
				error("ouro_client_err")
			end)
			task.wait()
			probe:FireServer({
				total = acc.value,
				tag = `client={acc.value}`,
				matched = matched,
				errOk = okErr == false and string.find(tostring(errMsg), "ouro_client_err", 1, true) ~= nil,
				isLocal = Players.LocalPlayer ~= nil,
				noVm = script:FindFirstChild("OuroVM") == nil,
				noCode = script:GetAttribute("Code") == nil,
			})
		]]
		local clientScript = _K.LoadScript(clientSource, "Client", playerGui)
		sert.defer(function()
			if clientScript then
				clientScript:Destroy()
			end
		end)
		sert.eq(clientScript ~= nil, true)

		local received = sert.waitFor(function()
			return clientResult
		end, 10, nil, "ClientBase Ouro result")
		sert.eq(received.total, 25)
		sert.eq(received.tag, "client=25")
		sert.eq(received.matched, "25")
		sert.eq(received.errOk, true)
		sert.eq(received.isLocal, true)
		sert.eq(received.noVm, true)
		sert.eq(received.noCode, true)
	end)
end)

return {}
