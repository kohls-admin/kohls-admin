-- Client-side TextChatCommands_KA watcher decoupled from Commands/Dashboard UI construction
-- so slash autocomplete and prefix enablement work immediately on Remote.Init.
-- Does not call TextChannel:SendAsync (unsupported under Platform-Integrated Chat).

local ChatCommands = {}

local function shouldEnable(_K, child: TextChatCommand): boolean
	if _K.Data.settings.chatCommands == false then
		return false
	end
	local attrPrefix = child:GetAttribute("PlayerPrefix")
	if type(attrPrefix) == "string" then
		local prefixes = _K.Data.settings.prefix
		return attrPrefix == _K.getCommandPrefix()
			or (type(prefixes) == "table" and table.find(prefixes, attrPrefix) ~= nil)
	end
	return true
end

local function canUseOrPurchase(_K, child: TextChatCommand): boolean
	local cmd = _K.Registry.commands[child.Name]
	if not cmd then
		return false
	end
	return if _K.Auth.hasCommand(_K.LocalPlayer.UserId, cmd) or (_K.VIP and _K.VIP.canPurchaseCommand(cmd))
		then true
		else false
end

-- Server writes attributes/aliases before parenting (and reparents on alias changes), so the client never reparents
-- and never triggers TextChatService re-indexing during Play startup.
function ChatCommands.start(_K)
	local UI = _K.UI
	local textChat = _K.Service.TextChat
	local chatCommandsFolder: Instance?
	local folderConns: { RBXScriptConnection } = {}
	local slashCommands = _K.client and _K.client.slashCommands
	local syncScheduled = false
	local onChangedCallback: (() -> ())? = nil

	local function notifyChanged()
		if onChangedCallback then
			onChangedCallback()
		end
	end

	local function syncCommandState(child: TextChatCommand)
		local enabled = shouldEnable(_K, child)
		if child.Enabled ~= enabled then
			child.Enabled = enabled
		end
		local autoVisible = enabled and string.sub(child.PrimaryAlias, 1, 1) == "/" and canUseOrPurchase(_K, child)
		if child.AutocompleteVisible ~= autoVisible then
			child.AutocompleteVisible = autoVisible
		end
		if slashCommands and enabled then
			if string.sub(child.PrimaryAlias, 1, 1) == "/" then
				slashCommands[string.lower(child.PrimaryAlias)] = true
			end
			if string.sub(child.SecondaryAlias, 1, 1) == "/" then
				slashCommands[string.lower(child.SecondaryAlias)] = true
			end
		end
	end

	local function syncChatCommands()
		syncScheduled = false
		if slashCommands then
			table.clear(slashCommands)
		end
		local folder = chatCommandsFolder or textChat:FindFirstChild("TextChatCommands_KA")
		if not folder then
			return
		end
		for _, child in folder:GetChildren() do
			if child:IsA("TextChatCommand") then
				syncCommandState(child)
			end
		end
	end

	-- batches syncs, the server adds and removes commands one at a time
	local function scheduleSync()
		if not syncScheduled then
			syncScheduled = true
			task.defer(function()
				if syncScheduled then
					syncChatCommands()
				end
			end)
		end
	end

	local function watchChatCommandsFolder(folder: Instance)
		if chatCommandsFolder == folder then
			return
		end
		for _, conn in folderConns do
			conn:Disconnect()
		end
		table.clear(folderConns)
		chatCommandsFolder = folder
		syncChatCommands()
		table.insert(
			folderConns,
			folder.ChildAdded:Connect(function(child)
				if child:IsA("TextChatCommand") then
					syncCommandState(child)
				end
				scheduleSync()
				notifyChanged()
			end)
		)
		table.insert(
			folderConns,
			folder.ChildRemoved:Connect(function()
				scheduleSync()
				notifyChanged()
			end)
		)
		notifyChanged()
	end

	local existingFolder = textChat:FindFirstChild("TextChatCommands_KA")
	if existingFolder then
		watchChatCommandsFolder(existingFolder)
	end
	local _ = textChat.ChildAdded:Connect(function(child)
		if child.Name == "TextChatCommands_KA" then
			watchChatCommandsFolder(child)
		end
	end)

	local function onSettingOrAuthChanged()
		scheduleSync()
	end

	if _K.client.settings.chatCommands then
		UI.effect(UI.on(_K.client.settings.chatCommands, onSettingOrAuthChanged, true)):get()
	end
	if _K.client.settings.prefix then
		UI.effect(UI.on(_K.client.settings.prefix, onSettingOrAuthChanged, true)):get()
	end
	if _K.client.playerPrefix then
		UI.effect(UI.on(_K.client.playerPrefix, onSettingOrAuthChanged, true)):get()
	end
	if _K.client.settings.vip then
		UI.effect(UI.on(_K.client.settings.vip, onSettingOrAuthChanged, true)):get()
	end
	local _ = _K.Hook.authChanged:Connect(onSettingOrAuthChanged)
	local _ = _K.Hook.commandRegistered:Connect(onSettingOrAuthChanged)

	return {
		sync = syncChatCommands,
		setOnChanged = function(cb: (() -> ())?)
			onChangedCallback = cb
		end,
	}
end

return ChatCommands
