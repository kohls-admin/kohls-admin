local ServerStorage = game:GetService("ServerStorage")

local code = script:GetAttribute("Code")
local source = script:GetAttribute("Source")
script:SetAttribute("Code", nil)
script:SetAttribute("Source", nil)

if type(source) == "string" and loadstring and pcall(loadstring, "local a = 0") then
	local fn, err = loadstring(source)
	if not fn then
		error(err, 0)
	end
	fn()
elseif type(code) == "string" then
	local vmFolder = ServerStorage:WaitForChild("_KOuroVM", 10)
	if vmFolder then
		local vmModule = vmFolder:WaitForChild("VM", 10) :: ModuleScript?
		if vmModule then
			local vm = require(vmModule)
			local fn, err = vm.loadBytecode(code, {
				name = script:GetFullName(),
				env = getfenv(),
			})
			if not fn then
				error(err, 0)
			end
			fn()
		end
	end
end
