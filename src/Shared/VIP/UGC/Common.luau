--!strict
local Players = game:GetService("Players")
local okGuiService, GuiService = pcall(game.GetService, game, "GuiService")

local TINT_TOLERANCE = 3 / 255

export type JointState = {
	joint: Instance?,
	jointIsWeld: boolean?,
	origin: CFrame?,
}

local Common = {
	TINT_TOLERANCE = TINT_TOLERANCE,
}

function Common.assetNumber(raw: any): number?
	if type(raw) ~= "string" then
		return nil
	end
	return tonumber(string.match(raw, "(%d+)%s*$"))
end

function Common.sameTint(a: Color3, b: Color3, tolerance: number?): boolean
	local tol = tolerance or TINT_TOLERANCE
	return math.abs(a.R - b.R) + math.abs(a.G - b.G) + math.abs(a.B - b.B) < tol
end

function Common.readHandleInfo(acc: Instance): (string?, number?, number?, number?, Color3?, number?)
	local handle = acc:FindFirstChild("Handle")
	if not handle then
		return nil, nil, nil, nil, nil, nil
	end
	local meshId: string?, texture: number? = nil, nil
	if handle:IsA("MeshPart") then
		meshId = handle.MeshId
		if not meshId or meshId == "" then
			local okContent, meshContent = pcall(function()
				return (handle :: any).MeshContent
			end)
			if okContent and meshContent and type(meshContent.Uri) == "string" and meshContent.Uri ~= "" then
				meshId = meshContent.Uri
			end
		end
		texture = Common.assetNumber(handle.TextureID)
	else
		local special = handle:FindFirstChildOfClass("SpecialMesh")
		if special then
			meshId = special.MeshId
			texture = Common.assetNumber(special.TextureId)
		end
	end
	local colorMap: number?, roughness: number?, tint: Color3?, emissive: number? = nil, nil, nil, nil
	local appearance = handle:FindFirstChildOfClass("SurfaceAppearance")
	if appearance then
		local colorMapContent = appearance.ColorMapContent
		if colorMapContent then
			colorMap = Common.assetNumber(colorMapContent.Uri)
		end
		local roughContent = appearance.RoughnessMapContent
		roughness = if roughContent then Common.assetNumber(roughContent.Uri) or 0 else 0
		local okColor, color = pcall(function()
			return (appearance :: any).Color
		end)
		if okColor and typeof(color) == "Color3" then
			tint = color
		end
		local okEm, em = pcall(function()
			return (appearance :: any).EmissiveStrength
		end)
		if okEm and type(em) == "number" then
			emissive = em
		end
	end
	return meshId, texture, colorMap, roughness, tint, emissive
end

function Common.attachAccessory(character: Model, acc: Accessory)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		local ok = pcall(humanoid.AddAccessory, humanoid, acc)
		if ok and acc.Parent == character then
			return
		end
	end
	acc.Parent = character
end

function Common.makeHatBuilder(buildFn: () -> Accessory?): () -> Accessory?
	local hat: Accessory? = nil
	local building = false
	local waiters: { thread } = {}

	return function(): Accessory?
		if hat then
			return hat
		end
		if building then
			table.insert(waiters, coroutine.running())
			return coroutine.yield()
		end
		building = true

		local ok, builtHat = pcall(buildFn)
		if ok and builtHat then
			hat = builtHat
		else
			if not ok then
				warn(builtHat)
			end
			builtHat = nil
		end

		building = false
		local pending = table.clone(waiters)
		table.clear(waiters)
		for _, thread in pending do
			if coroutine.status(thread) == "suspended" then
				task.spawn(thread, builtHat)
			end
		end

		return builtHat
	end
end

function Common.resolveAccessoryJoint(state: JointState, handle: BasePart): boolean
	local cached = state.joint
	if cached and cached.Parent == handle then
		return true
	end
	local weld = handle:FindFirstChild("AccessoryWeld")
	local joint: Instance? = if weld and weld:IsA("Weld") then weld else nil
	if joint == nil then
		local rigid = handle:FindFirstChildWhichIsA("RigidConstraint")
		if rigid then
			if rigid.Attachment0 and rigid.Attachment0.Parent == handle then
				joint = rigid.Attachment0
			elseif rigid.Attachment1 and rigid.Attachment1.Parent == handle then
				joint = rigid.Attachment1
			end
		end
	end
	if joint == nil then
		state.joint = nil
		state.origin = nil
		return false
	end
	local isWeld = joint:IsA("Weld")
	state.joint = joint
	state.jointIsWeld = isWeld
	state.origin = if isWeld then (joint :: Weld).C1 else (joint :: Attachment).CFrame
	return true
end

function Common.placeAccessory(state: JointState, handle: BasePart, offset: CFrame)
	if not Common.resolveAccessoryJoint(state, handle) then
		return
	end
	local origin = state.origin :: CFrame
	if state.jointIsWeld then
		(state.joint :: Weld).C1 = origin * offset
	else
		(state.joint :: Attachment).CFrame = origin * offset:Inverse()
	end
end

function Common.restoreAccessoryJoint(state: JointState)
	if state.joint and state.origin then
		if state.jointIsWeld then
			(state.joint :: Weld).C1 = state.origin
		else
			(state.joint :: Attachment).CFrame = state.origin
		end
	end
end

function Common.isBulkItemPurchased(item: any): boolean
	if type(item) ~= "table" then
		return false
	end
	local itemStatus = item.Status or item.status
	if itemStatus == nil then
		return true
	end
	return itemStatus == Enum.MarketplaceItemPurchaseStatus.Success
		or itemStatus == Enum.MarketplaceItemPurchaseStatus.AlreadyOwned
end

function Common.isFxReduced(localPlayer: Player?): boolean
	if okGuiService and GuiService and (GuiService :: any).ReducedMotionEnabled == true then
		return true
	end
	local player = if localPlayer ~= nil then localPlayer else Players.LocalPlayer
	if player and (player:GetAttribute("_KA_NoFX") or player:GetAttribute("KAH_NoFx")) then
		return true
	end
	return false
end

return Common
