local ReplicatedStorage = game:GetService("ReplicatedStorage")

local code = script:GetAttribute("Code")
script:SetAttribute("Code", nil)

if type(code) == "string" then
	local vmFolder = ReplicatedStorage:WaitForChild("_KOuroVM", 10)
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
