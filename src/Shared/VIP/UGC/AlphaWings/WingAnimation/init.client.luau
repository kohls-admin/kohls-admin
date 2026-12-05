--!strict
-- Copy this script, with its Controller child, into a wing MeshPart to drive procedural wing animation.
local rig = script.Parent
if rig:IsA("BasePart") then
	local controller = require(script:WaitForChild("Controller")).new(rig)
	script.Destroying:Connect(controller.Destroy)
end
