-- safe utilily commands for all players

local function hasVIPGroupRole(_K: any, roleIds: { string }?): boolean
	if type(roleIds) ~= "table" then
		return false
	end
	for _, roleId in roleIds do
		local role = _K.Data.roles and _K.Data.roles[roleId]
		if role and type(role.groups) == "table" and table.find(role.groups, "vip") then
			return true
		end
	end
	return false
end

local function hasEmoteAccess(_K: any, userId: number, player: Player?): boolean
	if player and (player:GetAttribute("_KDonationLevel") or 0) >= 1 then
		return true
	end
	if
		_K.Auth.getRank(userId) >= 1
		or _K.Auth.hasRole(userId, "vip")
		or _K.Auth.hasPermission(userId, "targetOthers")
	then
		return true
	end
	local member = _K.Data.members and _K.Data.members[tostring(userId)]
	return (member ~= nil and hasVIPGroupRole(_K, member.roles))
		or (_K.Data.settings ~= nil and hasVIPGroupRole(_K, _K.Data.settings.freeAdmin))
end

local function createEmotePreviewViewport(UI: any, previewCamera: Camera, worldModel: WorldModel, state: any)
	return UI.new "ViewportFrame" {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 1, 0),
		Ambient = Color3.fromRGB(127, 127, 127),
		LightColor = Color3.fromRGB(200, 200, 200),
		LightDirection = Vector3.new(0, -1, 1),
		CurrentCamera = previewCamera,

		previewCamera,
		worldModel,
		MouseWheelBackward = function()
			state.cameraZ = math.clamp(state.cameraZ + 1, 3, 15)
			state.updateCamera()
		end,
		MouseWheelForward = function()
			state.cameraZ = math.clamp(state.cameraZ - 1, 3, 15)
			state.updateCamera()
		end,
		TouchPinch = function(_touchPositions, scale, _velocity, pinchState)
			if pinchState == Enum.UserInputState.Change then
				state.cameraZ = math.clamp(scale * 15, 3, 15)
				state.updateCamera()
			end
		end,
		InputBegan = function(input)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				state.dragStart = input.Position
				state.startAngleX = state.cameraAngleX
				state.startAngleY = state.cameraAngleY
			end
		end,
		InputChanged = function(input, gameProcessed)
			if gameProcessed or not state.dragStart then
				return
			end
			if
				input.UserInputType == Enum.UserInputType.MouseMovement
				or input.UserInputType == Enum.UserInputType.Touch
			then
				local delta = state.dragStart - input.Position
				state.cameraAngleX = (state.startAngleX + delta.Y) % 360
				state.cameraAngleY = (state.startAngleY + delta.X) % 360
				state.updateCamera()
			end
		end,
		InputEnded = function(input)
			if
				input.UserInputType == Enum.UserInputType.MouseButton1
				or input.UserInputType == Enum.UserInputType.Touch
			then
				state.dragStart = nil
			end
		end,
	}
end

local function formatEmoteArg(_K: any, name: string): string
	local splitKey = _K.Data.settings and _K.Data.settings.splitKey
	if type(splitKey) == "string" and splitKey ~= "" and string.find(name, splitKey, 1, true) then
		return `"{name}"`
	end
	return name
end

local function createEmoteUnlockButton(_K: any, UI: any, env: any, state: any)
	return UI.new "TextButton" {
		Name = "Unlock",
		AnchorPoint = Vector2.new(0.5, 1),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundColor3 = function()
			if state.previewAccessible() then
				return if env.emoteId() == state.previewIdSignal()
					then Color3.fromRGB(200, 0, 0)
					else Color3.fromRGB(0, 175, 70)
			end
			return Color3.fromRGB(51, 95, 255)
		end,
		FontFace = Font.new("rbxassetid://12187365364", Enum.FontWeight.Bold, Enum.FontStyle.Normal),
		Position = UDim2.new(0.5, 0, 1, -38),
		Text = function()
			if state.previewAccessible() then
				return if env.emoteId() == state.previewIdSignal() then "STOP" else "PLAY"
			end
			return "UNLOCK"
		end,
		TextColor3 = Color3.new(1, 1, 1),
		TextSize = 28,

		UI.corner(12),
		UI.padding { x = 34, y = 12 },

		Activated = function()
			local previewId = state.previewId
			if not previewId then
				return
			end
			local item = _K.Data.emoteItemFromId and _K.Data.emoteItemFromId[previewId]
			if state.previewAccessible:peek() then
				if env.emoteId:peek() == previewId then
					_K.UI.Sound.Hover01:Play()
					if env.playEmote then
						env.playEmote()
					end
				elseif item and item.name then
					_K.UI.Sound.Hover03:Play()
					_K.Process.runCommands(
						_K,
						_K.LocalPlayer.UserId,
						`{_K.getCommandPrefix()}emote me {formatEmoteArg(_K, item.name)}`
					)
				end
				return
			end
			if item and item.canSell == false then
				if _K.Data.settings.vip and _K.PromptPurchaseVIP then
					env.preview.Visible = false
					_K.PromptPurchaseVIP()
				end
				return
			end
			_K.PromptBulkPurchase(previewId)
		end,
	}
end

local function createEmotePreviewFrame(
	_K: any,
	UI: any,
	env: any,
	previewCamera: Camera,
	worldModel: WorldModel,
	state: any
)
	return UI.new "Frame" {
		Name = "Preview",
		Parent = UI.LayerTopInset,
		BackgroundColor3 = Color3.new(1, 1, 1),
		Size = UDim2.new(0, 300, 0, 360),
		Position = UDim2.new(0.5, -150, 0.5, -180),
		Visible = false,
		ZIndex = 9e8,

		UI.corner(12),
		UI.gradient {
			color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(18, 18, 21)),
				ColorSequenceKeypoint.new(1 / 3, Color3.fromRGB(36, 36, 42)),
				ColorSequenceKeypoint.new(2 / 3, Color3.fromRGB(36, 36, 42)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(18, 18, 21)),
			}),
			rotation = 90,
		},

		createEmotePreviewViewport(UI, previewCamera, worldModel, state),

		UI.new "ImageButton" {
			Name = "Close",
			AnchorPoint = Vector2.new(1, 0),
			BackgroundTransparency = 1,
			Image = "rbxasset://textures/ui/ScreenshotHud/Close.png",
			Position = UDim2.new(1, -4, 0, 4),
			Size = UDim2.fromOffset(32, 32),
			Activated = function()
				env.preview.Visible = false
			end,
		},

		UI.new "TextLabel" {
			Name = "Title",
			BackgroundTransparency = 1,
			FontFace = Font.new("rbxassetid://12187365364", Enum.FontWeight.Bold, Enum.FontStyle.Normal),
			Position = UDim2.fromOffset(0, 16),
			Size = UDim2.new(1, 0, 0, 28),
			Text = "Loading",
			TextColor3 = Color3.new(1, 1, 1),
			TextSize = 28,

			UI.new "TextLabel" {
				Name = "Category",
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				FontFace = Font.new("rbxassetid://12187365364"),
				Position = UDim2.fromScale(0, 1),
				Size = UDim2.fromScale(1, 0),
				Text = "Emote",
				TextColor3 = Color3.new(1, 1, 1),
				TextSize = 16,
			},
		},

		createEmoteUnlockButton(_K, UI, env, state),

		UI.new "TextLabel" {
			Name = "Tip",
			AnchorPoint = Vector2.new(0, 1),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			FontFace = Font.new("rbxassetid://12187365364", Enum.FontWeight.Light, Enum.FontStyle.Normal),
			Position = UDim2.new(0, 0, 1, -16),
			RichText = true,
			Size = UDim2.fromScale(1, 0),
			Text = "Use in <b>every</b> Roblox game",
			TextColor3 = Color3.new(1, 1, 1),
			TextSize = 16,
		},
	}
end

local function setupEmotePreviewModel(_K: any, env: any, worldModel: WorldModel, state: any)
	local pendingId: any = nil
	local hasPending = false
	local animTrack: AnimationTrack? = nil

	local function stopTrack()
		if animTrack then
			animTrack:Stop()
			animTrack:Destroy()
			animTrack = nil
		end
	end

	if env.preview then
		local _ = env.preview:GetPropertyChangedSignal("Visible"):Connect(function()
			if not env.preview.Visible then
				stopTrack()
			end
		end)
	end

	local function syncPreviewHeader(id: any)
		state.previewId = id
		if state.syncPreviewAction then
			state.syncPreviewAction(id)
		end
		if id then
			state.cameraAngleX = 0
			state.cameraAngleY = 180
			state.cameraZ = 9
			state.updateCamera()
			local item = _K.Data.emoteItemFromId and _K.Data.emoteItemFromId[id]
			if item and env.preview then
				env.preview.Title.Text = item.name
			end
		end
	end

	function env.updatePreview(id)
		pendingId = id
		hasPending = true
		syncPreviewHeader(id)
		if id and env.preview then
			env.preview.Visible = true
		elseif not id then
			stopTrack()
		end
	end

	task.spawn(function()
		local ok, model = _K.Util.Retry(function()
			return _K.Service.Players:CreateHumanoidModelFromUserId(math.max(1, _K.LocalPlayer.UserId))
		end)
		if not ok then
			model = _K.Flux.new "Model" {
				_K.Flux.new "Humanoid" {
					_K.Flux.new "Animator" {},
				},
			}
		end
		model:PivotTo(CFrame.new(0, 3, 0))

		task.spawn(function()
			local animate = model:WaitForChild("Animate", 5)
			if typeof(animate) == "Instance" and animate:IsA("LocalScript") then
				animate:Destroy()
			end
			model.Parent = worldModel
		end)

		local humanoid = model:WaitForChild("Humanoid", 5)
		local animator = if humanoid then humanoid:WaitForChild("Animator", 5) else nil
		if not animator then
			return
		end

		local anim: Animation = Instance.new("Animation")

		local function applyPreview(id)
			stopTrack()
			syncPreviewHeader(id)
			if id then
				local item = _K.Data.emoteItemFromId and _K.Data.emoteItemFromId[id]
				if item and item.animationId and item.animationId ~= 0 then
					if not env.preview or env.preview.Visible then
						anim.AnimationId = "rbxassetid://" .. item.animationId
						local track: AnimationTrack = animator:LoadAnimation(anim)
						track.Looped = true
						track:Play()
						animTrack = track
					end
				end
			end
		end

		function env.updatePreview(id)
			if id and env.preview then
				env.preview.Visible = true
			end
			applyPreview(id)
		end

		if hasPending then
			applyPreview(pendingId)
		end
	end)
end

local function connectEmoteBulkPurchase(_K: any, env: any, emoteId: any, ownsEmote: any, state: any)
	if not _K.Service.Marketplace.PromptBulkPurchaseFinished then
		return
	end
	local _ = _K.Service.Marketplace.PromptBulkPurchaseFinished:Connect(function(player, status, results)
		if
			player ~= _K.LocalPlayer
			or status ~= Enum.MarketplaceBulkPurchasePromptStatus.Completed
			or type(results) ~= "table"
			or type(results.Items) ~= "table"
		then
			return
		end
		local updated = false
		for _, resultItem in results.Items do
			if type(resultItem) ~= "table" then
				continue
			end
			local itemStatus = resultItem.Status or resultItem.status
			if
				itemStatus ~= nil
				and itemStatus ~= Enum.MarketplaceItemPurchaseStatus.Success
				and itemStatus ~= Enum.MarketplaceItemPurchaseStatus.AlreadyOwned
			then
				continue
			end
			local itemId = tonumber(resultItem.Id or resultItem.id)
			local emoteItem = itemId and _K.Data.emoteItemFromId and _K.Data.emoteItemFromId[itemId]
			if type(emoteItem) == "table" then
				emoteItem.owned = true
				updated = true
				if emoteId:peek() == itemId then
					ownsEmote(true)
				end
				if state.previewId == itemId then
					if state.syncPreviewAction then
						state.syncPreviewAction(itemId)
					end
					if rawget(env, "preview") then
						env.preview.Visible = false
					end
				end
			end
		end
		local emotesEnv = _K.Registry.commands.emotes and _K.Registry.commands.emotes.env
		local emotesScroller = emotesEnv and rawget(emotesEnv, "scroller")
		if updated and emotesScroller then
			emotesScroller:render(true)
		end
		if updated and _K.client and _K.client.onEmotesUpdated then
			_K.client.onEmotesUpdated()
		end
	end)
end

local function createEmoteControlWindow(_K: any, UI: any, env: any, emoteId: any, ownsEmote: any)
	local looped = UI.new "Switch" {
		[UI.Hook] = {
			Value = function(loop: boolean)
				if env.playing then
					env.playing.Looped = loop
					if not env.playing.IsPlaying then
						env.playing:Play(0.1, 99, env.speed.Value:peek() * 2)
					end
				end
			end,
		},
	}
	local lastSpeedSyncAt = 0
	local pendingSpeedSync = false
	local speed = UI.new "Slider" {
		[UI.Hook] = {
			Value = function(alpha: number)
				if env._suppressSpeedHook then
					return
				end
				if env.playing then
					env.playing:AdjustSpeed(alpha * 2)
					local syncSwitch = rawget(env, "sync")
					if syncSwitch and syncSwitch.Value:peek() and emoteId:peek() then
						local now = os.clock()
						if now - lastSpeedSyncAt >= 0.25 then
							lastSpeedSyncAt = now
							pendingSpeedSync = false
							_K.Remote.EmoteSync:Fire(true, emoteId:peek(), math.clamp(alpha * 2, 0.1, 2))
						elseif not pendingSpeedSync then
							pendingSpeedSync = true
							task.delay(0.25, function()
								pendingSpeedSync = false
								local sw = rawget(env, "sync")
								local curId = emoteId:peek()
								if env.playing and sw and sw.Value:peek() and type(curId) == "number" then
									lastSpeedSyncAt = os.clock()
									_K.Remote.EmoteSync:Fire(
										true,
										curId,
										math.clamp(env.speed.Value:peek() * 2, 0.1, 2)
									)
								end
							end)
						end
					end
				end
			end,
		},
	}
	local syncSwitch = UI.new "Switch" {
		Value = false,
		[UI.Hook] = {
			Value = function(syncing: boolean)
				local currentId = emoteId:peek()
				if syncing and env.playing and type(currentId) == "number" then
					local playSpeed = math.clamp(env.speed.Value:peek() * 2, 0.1, 2)
					_K.Remote.EmoteSync:Fire(true, currentId, playSpeed)
				else
					_K.Remote.EmoteSync:Fire(false)
				end
			end,
		},
	}
	env.looped = looped
	env.speed = speed
	env.sync = syncSwitch

	local window = UI.new "Window" {
		Parent = UI.LayerTopInset,
		Title = "Emote",
		AutomaticSize = Enum.AutomaticSize.Y,
		Resizable = false,
		Size = UDim2.new(0, 256, 0, 0),
		Position = UDim2.new(1, -256 - 6, 0.5, -16),
		UI.new "List" {
			UI.new "ListItem" { Text = "Looped", looped },
			UI.new "ListItem" { Text = "Speed", speed },
			UI.new "ListItem" {
				Text = "Sync",
				Tooltip = "Share your beat so others can dance in sync with you.",
				Visible = function()
					local vipOn = _K.client
						and _K.client.settings
						and _K.client.settings.vip
						and _K.client.settings.vip()
					local disc = _K.client and _K.client.settings and _K.client.settings.cosmeticDiscovery
					return vipOn and (not disc or disc() ~= false) and emoteId() ~= nil
				end,
				syncSwitch,
			},
		},
	}

	local buttonSize = function()
		local h = UI.Theme.FontSize() + UI.Theme.Padding().Offset * 2
		return UDim2.fromOffset(h, h)
	end
	local buttonVisible = function()
		return emoteId() ~= nil
	end

	UI.new "Button" {
		LayoutOrder = 3,
		Parent = window._instance.Frame.TitleBar,
		Label = "🔓",
		Size = buttonSize,
		Visible = function()
			return buttonVisible() and not ownsEmote()
		end,
		Activated = function()
			if env.updatePreview and env.preview then
				env.updatePreview(emoteId:peek())
				env.preview.Visible = true
			end
		end,
	}

	UI.new "Button" {
		LayoutOrder = 3,
		Parent = window._instance.Frame.TitleBar,
		Label = "⭐",
		Size = buttonSize,
		Visible = buttonVisible,
		Activated = function()
			local _ = pcall(function()
				_K.Service.AvatarEditor:PromptSetFavorite(emoteId:peek(), 1, true)
			end)
		end,
	}

	env.window = window
end

local function createPlayEmote(_K: any, env: any, emoteId: any, ownsEmote: any)
	return function(animation: number, loop: boolean?, speed: number?, syncStartTime: number?)
		if env.playing then
			local prev = env.playing
			env.playing = nil
			prev:Stop()
			prev:Destroy()
			emoteId:set(nil)
			ownsEmote(false)
			if type(animation) ~= "number" then
				local syncSwitch = rawget(env, "sync")
				if syncSwitch and syncSwitch.Value:peek() then
					syncSwitch.Value(false)
				end
				_K.Remote.EmoteSync:Fire(false)
			end
		end

		if type(animation) ~= "number" then
			local window = rawget(env, "window")
			if window then
				window._instance.Visible = false
			end
			return
		end

		local player = _K.LocalPlayer
		local character = player.Character or player.CharacterAdded:Wait()
		local humanoid = character:WaitForChild("Humanoid", 5)
		local animator = if humanoid then humanoid:WaitForChild("Animator", 5) else nil
		if not animator then
			return
		end
		local anim: Animation = _K.Flux.new "Animation" { AnimationId = `rbxassetid://{animation}` }

		local playing = animator:LoadAnimation(anim)
		playing.Priority = Enum.AnimationPriority.Action
		anim.Parent = playing

		if loop ~= nil then
			playing.Looped = loop
			env.looped.Value(playing.Looped)
		else
			task.spawn(function()
				local start = os.clock()
				repeat
					task.wait()
				until playing.Looped == true or os.clock() - start > 1
				env.looped.Value(true)
			end)
		end

		-- Suppress slider hook during programmatic speed updates to avoid redundant speed/sync churn.
		local playSpeed = math.clamp(speed or 1, 0, 2)
		env._suppressSpeedHook = true
		env.speed.Value(playSpeed / 2)
		if _K.UI and _K.UI.flush then
			_K.UI.flush()
		end
		env._suppressSpeedHook = false

		playing.Stopped:Once(function()
			if env.playing == playing then
				env.playing = nil
				emoteId:set(nil)
				ownsEmote(false)
				local sw = rawget(env, "sync")
				if sw and sw.Value:peek() then
					sw.Value(false)
				end
				_K.Remote.EmoteSync:Fire(false)
				local window = rawget(env, "window")
				if window then
					window._instance.Visible = false
				end
			end
			pcall(playing.Destroy, playing)
		end)

		local id = _K.Data.animationToEmoteId[animation]
		local emoteItem = id and _K.Data.emoteItemFromId[id]
		env.window.Title(if emoteItem then emoteItem.name else "Emote")
		emoteId:set(id)
		ownsEmote(false)
		if id then
			task.spawn(function()
				local ok, result = _K.Util.Retry(function()
					return _K.Service.Marketplace:PlayerOwnsAssetAsync(_K.LocalPlayer, id)
				end)
				if ok then
					ownsEmote(result)
				end
			end)
		end

		playing:Play(0.1, 99, playSpeed)
		env.playing = playing
		env.window._instance.Visible = true

		if type(syncStartTime) == "number" then
			task.spawn(function()
				local started = os.clock()
				while playing.Length <= 0 and os.clock() - started < 1 do
					task.wait()
				end
				if env.playing == playing and playing.Length > 0 then
					local elapsed = math.max(0, workspace:GetServerTimeNow() - syncStartTime)
					playing.TimePosition = (elapsed * math.max(playSpeed, 0.01)) % playing.Length
				end
			end)
		end

		local syncSwitch = rawget(env, "sync")
		if syncSwitch and syncSwitch.Value:peek() and type(id) == "number" then
			_K.Remote.EmoteSync:Fire(true, id, math.clamp(playSpeed, 0.1, 2))
		end

		return playing
	end
end

local function createEmotesPlayButton(_K: any, UI: any, EMOTE: any, item: any)
	return UI.new "ImageButton" {
		BackgroundTransparency = 1,
		BackgroundColor3 = UI.Theme.PrimaryText,
		Size = UDim2.new(1, 0, 1, 0),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,

		ImageTransparency = 0.25,
		ImageColor3 = function()
			return if item.lineData and EMOTE.emoteId() == item.lineData.emoteId
				then Color3.new(1, 0, 0)
				else Color3.new(1, 1, 1)
		end,
		Image = function()
			return if item.lineData and EMOTE.emoteId() == item.lineData.emoteId
				then UI.Theme.Image.Stop()
				else UI.Theme.Image.Play()
		end,

		function(button)
			local _ = button.Activated:Connect(function()
				if not item.lineData then
					return
				end
				if not item.lineData.owned and not hasEmoteAccess(_K, _K.LocalPlayer.UserId, _K.LocalPlayer) then
					if EMOTE.updatePreview then
						EMOTE.updatePreview(item.lineData.emoteId)
					end
					if EMOTE.preview then
						EMOTE.preview.Visible = true
					end
					return
				end
				EMOTE.playEmoteItem(item.lineData)
			end)
			local hovering = UI.Interact.hover(button)
			UI.edit(button)({
				ImageTransparency = UI.pick(hovering, 0, 0.25),
				__CLEAN = { hovering },
			})
		end,
	}
end

local function createEmotesItem(_K: any, UI: any, EMOTE: any, self: any, initialLineData: any)
	local item = {
		lineData = initialLineData,
	}
	item._instance = UI.new "Frame" {
		BackgroundTransparency = 1,
		Size = self.ItemSize,

		UI.padding {
			y = UI.Theme.PaddingHalf,
		},

		UI.list {
			direction = "x",
			gap = UI.Theme.Padding,
			verticalAlign = "center",
		},

		createEmotesPlayButton(_K, UI, EMOTE, item),

		UI.new "TextLabel" {
			AutoLocalize = false,
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
			Size = UDim2.new(0, 0, 1, 0),
			RichText = true,
			FontFace = UI.Theme.FontMono,
			TextSize = UI.Theme.FontSize,
			TextColor3 = UI.Theme.PrimaryText,
			TextStrokeColor3 = UI.Theme.Primary,
			TextStrokeTransparency = UI.Theme.TextStrokeTransparency,
			TextTruncate = Enum.TextTruncate.SplitWord,
			TextXAlignment = Enum.TextXAlignment.Left,

			UI.flex("fill"),
		},

		UI.new "Spacer" {},

		UI.new "Button" {
			Name = "Unlock",
			Label = "🔓",
			Padding = UI.Theme.PaddingHalf,
			Size = UDim2.new(1, 0, 1, 0),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Activated = function()
				if EMOTE.updatePreview then
					EMOTE.updatePreview(item.lineData.emoteId)
				end
				if EMOTE.preview then
					EMOTE.preview.Visible = true
				end
			end,
		},

		UI.new "Button" {
			Label = "⭐",
			Padding = UI.Theme.PaddingHalf,
			Size = UDim2.new(1, 0, 1, 0),
			SizeConstraint = Enum.SizeConstraint.RelativeYY,
			Activated = function()
				local _ = pcall(function()
					_K.Service.AvatarEditor:PromptSetFavorite(item.lineData.emoteId, 1, true)
				end)
			end,
		},
	}

	return item
end

local function renderEmotesItem(_K: any, self: any, lineItem: any, lineData: any)
	lineItem.lineData = lineData
	local instance = lineItem._instance
	instance.TextLabel.Text = lineData.name
	if lineData.owned == nil then
		lineData.owned = false
		task.spawn(function()
			local ok, result = _K.Util.Retry(function()
				return _K.Service.Marketplace:PlayerOwnsAssetAsync(_K.LocalPlayer, lineData.emoteId)
			end)
			if ok then
				lineData.owned = result
				self:render(true)
			end
		end)
	end
	instance.Unlock.Visible = not lineData.owned
end

return {
	{
		name = "version",
		description = "Displays the version of Kohl's Admin in this game.",
		optionalPrefix = true,
		runClient = function(context)
			context._K.Notify({ From = "_K", Text = `<sc>version</sc>:\t<b>{context._K.VERSION}</b>` })
		end,
	},
	{
		name = "prefix",
		aliases = { "hotkeys" },
		description = "Displays the prefix and hotkeys.",
		optionalPrefix = true,
		runClient = function(context)
			local commandBarKey = context._K.client.hotkeys.commandBar
			local commandBarMods = commandBarKey.mods:peek()
			local commandBarKeyRaw = context._K.UI.UserInputService:GetStringForKeyCode(commandBarKey.key:peek())
			local commandBarKeyText =
				`{commandBarMods.Shift and "Shift+" or ""}{commandBarMods.Alt and "Alt+" or ""}{commandBarKey.key:peek().Name}`

			local dashboardKey = context._K.client.hotkeys.dashboard
			local dashboardMods = dashboardKey.mods:peek()
			local dashboardKeyRaw = context._K.UI.UserInputService:GetStringForKeyCode(dashboardKey.key:peek())
			local dashboardKeyText =
				`{dashboardMods.Shift and "Shift+" or ""}{dashboardMods.Alt and "Alt+" or ""}{dashboardKey.key:peek().Name}`

			local prefix = context._K.UI.raw(context._K.client.settings.prefix)[1]
			local prefixKeyText = string.byte(prefix)
			for i, keyCode in Enum.KeyCode:GetEnumItems() do
				if keyCode.Value == prefixKeyText then
					prefixKeyText = keyCode.Name
					break
				end
			end

			context._K.Notify({
				From = "_K",
				Text = table.concat({
					`<font family="{context._K.UI.Theme.FontMono:peek().Family}"><b>Prefix</b>     <font color="#0f0">{prefixKeyText} {prefix}</font>`,
					`<b>Commands</b>   <font color="#0f0">{commandBarKeyText} {commandBarKeyRaw}</font>`,
					`<b>Dashboard</b>  <font color="#0f0">{dashboardKeyText} {dashboardKeyRaw}</font></font>`,
				}, "\n"),
			})
		end,
	},
	{
		name = "cmdbar2",
		aliases = { "cmdbarfloating", "cmdbarwindow" },
		description = "Shows a floating command bar window.",
		optionalPrefix = true,
		envClient = function(_K)
			local UI = _K.UI
			local function buildWindow()
				local input = UI.new "Input" {
					ClearTextButton = true,
					Fill = true,
					FontFace = UI.Theme.FontMono,
					FontSize = UI.Theme.FontSize,
					Placeholder = ";command",
					Value = "",
				}

				input._input:GetPropertyChangedSignal("Text"):Connect(function()
					_K.client.updateCommandInput(input)
				end)

				local function executeCommand()
					local trimmed = _K.Util.String.trimEnd(input._input.Text)
					task.spawn(_K.Process.runCommands, _K, _K.LocalPlayer.UserId, trimmed)
				end

				local _ = input._input.FocusLost:Connect(function(enterPressed)
					if enterPressed then
						executeCommand()
					end
				end)

				return UI.new "Window" {
					Parent = UI.LayerTopInset,
					Icon = "rbxassetid://71961243872230",
					Name = "Cmdbar2",
					Title = "Command Bar",
					AutomaticSize = Enum.AutomaticSize.Y,
					Position = UDim2.new(0.5, -210, 0.5, -56),
					Size = UDim2.fromOffset(420, 0),

					UI.list {
						gap = UI.Theme.Padding,
					},

					input,
					UI.new "Button" {
						Label = "Run Command",
						Activated = executeCommand,
					},
				}
			end

			return setmetatable({}, {
				__index = function(self, key)
					if key ~= "window" then
						return nil
					end
					local window = buildWindow()
					rawset(self, "window", window)
					return window
				end,
			})
		end,

		runClient = function(context)
			context.env.window._instance.Visible = not context.env.window._instance.Visible
		end,
	},
	{
		name = "about",
		aliases = { "credit", "credits", "info" },
		description = "Shows the about tab in a separate window.",
		optionalPrefix = true,
		envClient = function(_K)
			return _K.Registry.dashboardWindowEnv("About")(_K)
		end,

		runClient = function(context)
			context._K.client.dashboard.About._instance.Parent = context.env.window._content
			context._K.client.dashboard.About._instance.Visible = true
			context.env.window._instance.Visible = true
		end,
	},
	{
		name = "commands",
		aliases = { "cmds" },
		description = "Shows the commands in a separate window.",
		optionalPrefix = true,
		envClient = function(_K)
			return _K.Registry.dashboardWindowEnv("Commands")(_K)
		end,

		runClient = function(context)
			context._K.UI.edit(context.env.window)({
				Visible = true,
				context._K.client.dashboard.Commands,
			})
			context._K.client.dashboard.Commands._instance.Visible = true
		end,
	},
	{
		name = "commandbar",
		aliases = { "cmdbar" },
		description = "Shows the command bar.",
		optionalPrefix = true,
		runClient = function(context)
			if context._K.Data.settings.commandBarRank == false then
				return "Command bar has been disabled."
			end
			if context._K.Data.settings.commandBarRank > context.fromRank then
				local role = context._K.Auth.getRoleFromRank(context._K.Data.settings.commandBarRank)
				return `Command bar has been restricted to {role.name}+.`
			end
			task.defer(context._K.client.CommandBar.show)
			return
		end,
	},
	{
		name = "dashboard",
		description = "Shows the admin dashboard.",
		optionalPrefix = true,
		runClient = function(context)
			if context._K.Data.settings.dashboardRank == false then
				return `Dashboard has been disabled.`
			end
			if context._K.Data.settings.dashboardRank > context.fromRank then
				local role = context._K.Auth.getRoleFromRank(context._K.Data.settings.dashboardRank)
				return `Dashboard has been restricted to {role.name}+.`
			end
			if not context._K.client.dashboardReady or not context._K.client.dashboard.Window._instance.Visible then
				context._K.client.hotkeys.dashboard.callback()
			end
			return
		end,
	},
	{
		name = "donate",
		aliases = { "market", "shop", "store", "support" },
		description = "Shows the market tab in a separate window.",
		optionalPrefix = true,
		envClient = function(_K)
			return _K.Registry.dashboardWindowEnv("Market")(_K)
		end,

		runClient = function(context)
			context._K.client.dashboard.Market._instance.Parent = context.env.window._content
			context._K.client.dashboard.Market._instance.Visible = true
			context.env.window._instance.Visible = true
		end,
	},
	{
		name = "log",
		aliases = {
			"logs",
			"debuglogs",
			"errorlogs",
			"chatlogs",
			"commandlogs",
			"joinlogs",
			"damagelogs",
			"killlogs",
			"purchaselogs",
			"clogs",
			"cmdlogs",
			"dmglogs",
			"buylogs",
		},
		description = "Shows the logs in a separate window.",
		optionalPrefix = true,
		envClient = function(_K)
			local env = {
				aliasMap = {
					clogs = "chatlogs",
					cmdlogs = "commandlogs",
					dmglogs = "damagelogs",
					buylogs = "purchaselogs",
				},
				typeMap = {
					DEBUG = { "DEBUG", "INFO", "WARN", "ERROR" },
					ERROR = { "WARN", "ERROR" },
					CHAT = { "CHAT" },
					COMMAND = { "COMMAND" },
					JOIN = { "JOIN", "LEAVE" },
					KILL = { "KILL", "DEATH", "DAMAGE" },
					DAMAGE = { "KILL", "DEATH", "DAMAGE" },
					PURCHASE = { "PURCHASE" },
				},
				originalFilter = nil,
			}

			return setmetatable(env, {
				__index = function(self, key)
					if key ~= "window" or not (_K.UI and _K.client and _K.client.dashboard) then
						return nil
					end
					local window = _K.UI.new "Window" {
						Parent = _K.UI.LayerTopInset,
						Icon = "rbxassetid://71961243872230",
						Title = "Logs",
					}
					_K.UI.edit(window)({
						_Visible = function()
							if not window._instance.Visible then
								_K.UI.edit(_K.client.dashboard.Tabs)({
									_K.client.dashboard.Logs,
								})
								if self.originalFilter then
									for logType, value in self.originalFilter do
										_K.client.dashboard.Logs.logTypeFilter[logType](value)
									end
									self.originalFilter = nil
								end
							end
						end,
					})
					rawset(self, "window", window)
					return window
				end,
			})
		end,

		runClient = function(context)
			context._K.UI.edit(context.env.window)({
				Visible = true,
				context._K.client.dashboard.Logs,
			})
			context._K.client.dashboard.Logs._instance.Visible = true

			if not context.env.originalFilter then
				context.env.originalFilter = {}
				for logType, state in context._K.client.dashboard.Logs.logTypeFilter do
					context.env.originalFilter[logType] = state:peek()
				end
			end

			if context.alias == "log" or context.alias == "logs" then
				for _, state in context._K.client.dashboard.Logs.logTypeFilter do
					state(true)
				end
			else
				for _, state in context._K.client.dashboard.Logs.logTypeFilter do
					state(false)
				end
				local alias = string.lower(context.alias :: string)
				local match = context.env.aliasMap[alias] or alias
				match = string.upper(string.match(match, "(%w+)logs?$") :: string)
				for _, logType in context.env.typeMap[match] do
					context._K.client.dashboard.Logs.logTypeFilter[logType](true)
				end
				if match == "CHAT" and context._K.client.platformIntegratedChat and not context.env.picNotified then
					context.env.picNotified = true
					context._K.Notify({
						From = "_K",
						Text = "Chat logs are unavailable when Platform-Integrated Chat is enabled. Use Roblox's read-only chat moderation permission instead.",
					})
				end
			end
		end,
	},
	{
		name = "settings",
		aliases = { "set" },
		description = "Shows the settings in a separate window.",
		optionalPrefix = true,
		envClient = function(_K)
			return _K.Registry.dashboardWindowEnv("Settings")(_K)
		end,

		runClient = function(context)
			context._K.UI.edit(context.env.window)({
				Visible = true,
				context._K.client.dashboard.Settings,
			})
			context._K.client.dashboard.Settings._instance.Visible = true
		end,
	},
	{
		name = "emote",
		aliases = { "animation", "anim", "stopemote", "stopanim" },
		description = "Plays an animation on one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to play the animation on.",
			},
			{
				type = "emote",
				name = "Animation",
				description = "The emote or animation id to play.",
				optional = true,
			},
			{
				type = "boolean",
				name = "Looping",
				description = "If the animation should loop.",
				optional = true,
			},
			{
				type = "number",
				name = "Speed",
				description = "The speed of the animation.",
				optional = true,
			},
		},
		envClient = function(_K)
			local UI = _K.UI
			local env: { [string]: any } = {
				playing = nil,
			}

			local emoteId = UI.signal(nil)
			local ownsEmote = UI.signal(false)
			env.emoteId = emoteId
			env.hasEmoteAccess = function(): boolean
				return hasEmoteAccess(_K, _K.LocalPlayer.UserId, _K.LocalPlayer)
			end
			env.playEmoteItem = function(emoteItem: any)
				if not emoteItem then
					return
				end
				if emoteId:peek() == emoteItem.emoteId then
					_K.UI.Sound.Hover01:Play()
					if env.playEmote then
						env.playEmote()
					end
				elseif emoteItem.name then
					_K.UI.Sound.Hover03:Play()
					_K.Process.runCommands(
						_K,
						_K.LocalPlayer.UserId,
						`{_K.getCommandPrefix()}emote me {formatEmoteArg(_K, emoteItem.name)}`
					)
				end
			end

			local built = false
			local earlyPendingId: any = nil
			local hasEarlyPending = false
			local waitingForClient = false
			local function ensureBuilt()
				if built or not _K.client then
					return
				end
				built = true

				local worldModel = Instance.new("WorldModel")
				local previewCamera = UI.new "Camera" {}
				local state: any = {
					cameraAngleX = 0,
					cameraAngleY = 180,
					cameraZ = 9,
					dragStart = nil,
					startAngleX = 0,
					startAngleY = 0,
					previewId = nil,
					previewIdSignal = UI.signal(nil),
					previewAccessible = UI.signal(false),
				}
				function state.syncPreviewAction(id: any)
					state.previewIdSignal(id)
					if not id then
						state.previewAccessible(false)
						return
					end
					local item = _K.Data.emoteItemFromId and _K.Data.emoteItemFromId[id]
					local owned = type(item) == "table" and item.owned == true
					state.previewAccessible(owned)
				end

				local cameraStartCFrame = CFrame.new(0, 3, 0)
					* CFrame.fromOrientation(math.rad(state.cameraAngleX), math.rad(state.cameraAngleY), 0)
					* CFrame.new(0, 0, state.cameraZ)

				local resetCameraTween =
					_K.Service.Tween:Create(previewCamera, TweenInfo.new(1, Enum.EasingStyle.Cubic), {
						CFrame = cameraStartCFrame,
					})

				local resetCamera = _K.Util.Function.debounce(4, function()
					resetCameraTween:Play()
				end)

				function state.updateCamera()
					previewCamera.CFrame = CFrame.new(0, 3, 0)
						* CFrame.fromOrientation(math.rad(state.cameraAngleX), math.rad(state.cameraAngleY), 0)
						* CFrame.new(0, 0, state.cameraZ)
					if not (previewCamera.CFrame):FuzzyEq(cameraStartCFrame) then
						resetCamera()
					end
				end

				state.updateCamera()

				local preview = createEmotePreviewFrame(_K, UI, env, previewCamera, worldModel, state)
				rawset(env, "preview", preview)
				setupEmotePreviewModel(_K, env, worldModel, state)
				if hasEarlyPending then
					hasEarlyPending = false
					env.updatePreview(earlyPendingId)
				end
				connectEmoteBulkPurchase(_K, env, emoteId, ownsEmote, state)
				createEmoteControlWindow(_K, UI, env, emoteId, ownsEmote)
			end

			setmetatable(env, {
				__index = function(self, key)
					if
						key ~= "window"
						and key ~= "preview"
						and key ~= "looped"
						and key ~= "speed"
						and key ~= "updatePreview"
					then
						return nil
					end
					if not _K.client and key == "updatePreview" then
						return function(id)
							earlyPendingId = id
							hasEarlyPending = true
							if not waitingForClient then
								waitingForClient = true
								task.defer(function()
									while not _K.client do
										task.wait()
									end
									ensureBuilt()
								end)
							end
						end
					end
					ensureBuilt()
					return rawget(self, key)
				end,
			})

			local playEmote = createPlayEmote(_K, env, emoteId, ownsEmote)
			env.playEmote = playEmote
			local _ = _K.Remote.Emote:Connect(playEmote)

			local localPlayer = _K.LocalPlayer or _K.Service.Players.LocalPlayer
			if localPlayer then
				local _ = localPlayer.CharacterAdded:Connect(function()
					if env.playing then
						local prev = env.playing
						env.playing = nil
						pcall(prev.Stop, prev)
						pcall(prev.Destroy, prev)
					end
					emoteId:set(nil)
					ownsEmote(false)
					local sw = rawget(env :: any, "sync")
					if sw and sw.Value:peek() then
						sw.Value(false)
					end
					_K.Remote.EmoteSync:Fire(false)
					local window = rawget(env :: any, "window")
					if window then
						window._instance.Visible = false
					end
				end)
			end

			local function joinSyncedEmote(targetPlayer: Player)
				if not targetPlayer or not targetPlayer.Parent then
					return
				end
				if targetPlayer:GetAttribute("_KEmoteSync") ~= true then
					return
				end
				local targetEmoteId = targetPlayer:GetAttribute("_KEmoteId")
				if type(targetEmoteId) ~= "number" then
					return
				end
				local animId = _K.Data.emoteToAnimationId and _K.Data.emoteToAnimationId[targetEmoteId]

				task.spawn(function()
					local allowed = hasEmoteAccess(_K, _K.LocalPlayer.UserId, _K.LocalPlayer)
					if not allowed then
						local ok, owned = _K.Util.Retry(function()
							return _K.Service.Marketplace:PlayerOwnsAssetAsync(_K.LocalPlayer, targetEmoteId)
						end, 2)
						allowed = ok and owned == true
					end
					if
						not targetPlayer.Parent
						or targetPlayer:GetAttribute("_KEmoteSync") ~= true
						or targetPlayer:GetAttribute("_KEmoteId") ~= targetEmoteId
					then
						return
					end
					local targetStart = targetPlayer:GetAttribute("_KEmoteStart")
					local targetSpeed = targetPlayer:GetAttribute("_KEmoteSpeed")
					local playSpeed = if type(targetSpeed) == "number" then math.clamp(targetSpeed, 0.1, 2) else 1
					if allowed and type(animId) == "number" and animId > 0 then
						playEmote(animId, true, playSpeed, if type(targetStart) == "number" then targetStart else nil)
					else
						ensureBuilt()
						if env.updatePreview and env.preview then
							env.updatePreview(targetEmoteId)
							env.preview.Visible = true
						end
					end
				end)
			end
			env.joinSyncedEmote = joinSyncedEmote
			if _K.client then
				_K.client.joinSyncedEmote = joinSyncedEmote
			else
				task.defer(function()
					while not _K.client do
						task.wait()
					end
					_K.client.joinSyncedEmote = joinSyncedEmote
				end)
			end

			return env
		end,
		env = function(_K)
			local emoteOwnedCache: { [Player]: { [number]: boolean } } = {}
			local emoteNegativeCache: { [Player]: { [number]: number } } = {}
			local emoteCheckInFlight: { [Player]: { [number]: boolean } } = {}
			local emoteSyncCooldown: { [Player]: number } = {}
			local emoteSyncSeq: { [Player]: number } = {}
			local EMOTE_SYNC_COOLDOWN = 0.2
			local EMOTE_NEGATIVE_TTL = 10

			local function clearSync(player: Player)
				emoteSyncSeq[player] = (emoteSyncSeq[player] or 0) + 1
				player:SetAttribute("_KEmoteSync", nil)
				player:SetAttribute("_KEmoteId", nil)
				player:SetAttribute("_KEmoteStart", nil)
				player:SetAttribute("_KEmoteSpeed", nil)
			end

			local function canSyncEmote(player: Player, emoteAssetId: number): boolean
				if hasEmoteAccess(_K, player.UserId, player) then
					return true
				end
				if player:GetAttribute("_KDonationLevel") == nil and _K.VIP and _K.VIP.setDonationLevel then
					_K.VIP.setDonationLevel(player)
					if not player.Parent then
						return false
					end
					if hasEmoteAccess(_K, player.UserId, player) then
						return true
					end
				end
				local playerCache = emoteOwnedCache[player]
				if playerCache and playerCache[emoteAssetId] == true then
					return true
				end
				local now = os.clock()
				local negCache = emoteNegativeCache[player]
				if negCache and negCache[emoteAssetId] and negCache[emoteAssetId] > now then
					return false
				end
				local inFlight = emoteCheckInFlight[player]
				if inFlight and inFlight[emoteAssetId] then
					return false
				end
				if not inFlight then
					inFlight = {}
					emoteCheckInFlight[player] = inFlight
				end
				inFlight[emoteAssetId] = true
				local ok, owned = _K.Util.Retry(function()
					return _K.Service.Marketplace:PlayerOwnsAssetAsync(player, emoteAssetId)
				end, 2)
				if emoteCheckInFlight[player] then
					emoteCheckInFlight[player][emoteAssetId] = nil
				end
				if not player.Parent then
					return false
				end
				if ok and owned == true then
					if not playerCache then
						playerCache = {}
						emoteOwnedCache[player] = playerCache
					end
					playerCache[emoteAssetId] = true
					if emoteNegativeCache[player] then
						emoteNegativeCache[player][emoteAssetId] = nil
					end
					return true
				end
				if not negCache then
					negCache = {}
					emoteNegativeCache[player] = negCache
				end
				negCache[emoteAssetId] = os.clock() + EMOTE_NEGATIVE_TTL
				return false
			end

			local _ = _K.Remote.EmoteSync:Connect(function(player: Player, syncing: any, emoteAssetId: any, speed: any)
				local seq = (emoteSyncSeq[player] or 0) + 1
				emoteSyncSeq[player] = seq
				if syncing ~= true then
					clearSync(player)
					return
				end
				local now = os.clock()
				local last = emoteSyncCooldown[player]
				if last and now - last < EMOTE_SYNC_COOLDOWN then
					return
				end
				emoteSyncCooldown[player] = now
				if _K.Data.settings.vip == false or _K.Data.settings.cosmeticDiscovery == false then
					clearSync(player)
					return
				end
				if
					type(emoteAssetId) ~= "number"
					or emoteAssetId ~= math.floor(emoteAssetId)
					or emoteAssetId <= 0
					or not (_K.Data.emoteItemFromId and _K.Data.emoteItemFromId[emoteAssetId])
				then
					return
				end
				if not canSyncEmote(player, emoteAssetId) then
					if emoteSyncSeq[player] == seq and player.Parent then
						clearSync(player)
					end
					return
				end
				if emoteSyncSeq[player] ~= seq or not player.Parent then
					return
				end
				if _K.Data.settings.vip == false or _K.Data.settings.cosmeticDiscovery == false then
					clearSync(player)
					return
				end
				local clampedSpeed = if type(speed) == "number" and speed == speed then math.clamp(speed, 0.1, 2) else 1
				local serverNow = workspace:GetServerTimeNow()
				local wasSynced = player:GetAttribute("_KEmoteSync") == true
				local prevId = player:GetAttribute("_KEmoteId")
				local prevStart = player:GetAttribute("_KEmoteStart")
				local prevSpeed = player:GetAttribute("_KEmoteSpeed")
				local nextStart = serverNow
				if wasSynced and prevId == emoteAssetId and type(prevStart) == "number" then
					local oldSpeed = if type(prevSpeed) == "number" and prevSpeed > 0 then prevSpeed else 1
					local phase = math.max(0, serverNow - prevStart) * oldSpeed
					nextStart = serverNow - (phase / clampedSpeed)
				end
				player:SetAttribute("_KEmoteId", emoteAssetId)
				player:SetAttribute("_KEmoteStart", nextStart)
				player:SetAttribute("_KEmoteSpeed", clampedSpeed)
				player:SetAttribute("_KEmoteSync", true)
			end)

			local function watchRespawn(player: Player)
				local _ = player.CharacterAdded:Connect(function()
					clearSync(player)
				end)
			end
			for _, player in _K.Service.Players:GetPlayers() do
				watchRespawn(player)
			end
			local _ = _K.Service.Players.PlayerAdded:Connect(watchRespawn)
			local _ = _K.Service.Players.PlayerRemoving:Connect(function(player: Player)
				emoteOwnedCache[player] = nil
				emoteNegativeCache[player] = nil
				emoteCheckInFlight[player] = nil
				emoteSyncCooldown[player] = nil
				emoteSyncSeq[player] = nil
			end)

			return {
				remote = _K.Remote.Emote,
				clearSync = clearSync,
			}
		end,
		run = function(context, players, animation: number, loop: boolean?, speed: number?)
			local _K, fromPlayer = context._K, context.fromPlayer
			if type(animation) == "number" and not hasEmoteAccess(_K, context.from, fromPlayer) then
				if not fromPlayer or not fromPlayer.Parent then
					return
				end
				local hasAccess = false
				if fromPlayer:GetAttribute("_KDonationLevel") == nil and _K.VIP and _K.VIP.setDonationLevel then
					_K.VIP.setDonationLevel(fromPlayer)
					if not fromPlayer.Parent then
						return
					end
					hasAccess = hasEmoteAccess(_K, context.from, fromPlayer)
				end
				if not hasAccess then
					local emoteId = _K.Data.animationToEmoteId[animation] or animation
					local ok, owned = _K.Util.Retry(function()
						return _K.Service.Marketplace:PlayerOwnsAssetAsync(fromPlayer, emoteId)
					end, 3)
					if not ok or not fromPlayer.Parent then
						return
					end
					if not owned then
						if _K.VIP.allowedBulkPurchaseIds[emoteId] then
							local items = {
								{ Type = Enum.MarketplaceProductType.AvatarAsset, Id = tostring(emoteId) },
							}
							local _ = pcall(
								_K.Service.Marketplace.PromptBulkPurchase,
								_K.Service.Marketplace,
								fromPlayer,
								items,
								{}
							)
						elseif _K.Data.settings.vip then
							_K.Remote.VIPNotification:Fire(fromPlayer, true)
						end
						return
					end
				end
			end
			for _, player in players do
				if type(animation) ~= "number" and context.env.clearSync then
					context.env.clearSync(player)
				end
				context.env.remote:Fire(player, animation, loop, speed)
			end
		end,
	},
	{
		name = "emotes",
		description = "Shows the emotes list.",
		optionalPrefix = true,
		envClient = function(_K)
			local UI = _K.UI

			local function buildEmotesUI()
				local EMOTE = _K.Registry.commands.emote.env
				local scroller = UI.new "ScrollerFast" {
					List = _K.Data.emotes,
					Enabled = true,
					Visible = true,
					CreateItem = function(self, initialLineData)
						return createEmotesItem(_K, UI, EMOTE, self, initialLineData)
					end,
					RenderItem = function(self, lineItem, lineData)
						renderEmotesItem(_K, self, lineItem, lineData)
					end,
				}

				UI.edit(scroller._instance)({
					UI.padding(UI.Theme.PaddingStroke),
				})
				UI.edit(scroller._scroller.UIPadding)({
					PaddingTop = UDim.new(),
					PaddingBottom = UDim.new(),
				})

				local dancersFrame = UI.new "Frame" {
					Name = "DancingInServer",
					LayoutOrder = -1,
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					Size = UDim2.new(1, 0, 0, 0),
					Visible = false,
					UI.padding(UI.Theme.PaddingHalf),
					UI.list { gap = 4 },
				}

				local function refreshDancers()
					for _, child in dancersFrame:GetChildren() do
						if not child:IsA("UIListLayout") and not child:IsA("UIPadding") then
							child:Destroy()
						end
					end
					local vipOn = _K.client
						and _K.client.settings
						and _K.client.settings.vip
						and _K.client.settings.vip:peek()
					local disc = _K.client and _K.client.settings and _K.client.settings.cosmeticDiscovery
					if not vipOn or (disc and disc:peek() == false) then
						dancersFrame.Visible = false
						return
					end
					local dancers = _K.VIP.collectSyncedDancers(_K.Service.Players:GetPlayers(), _K.LocalPlayer)
					for idx, entry in dancers do
						local plr = entry.player
						local eid = entry.emoteId
						local eItem = _K.Data.emoteItemFromId and _K.Data.emoteItemFromId[eid]
						local emoteName = if eItem then eItem.name else `Emote #{eid}`
						UI.new "Button" {
							Parent = dancersFrame,
							LayoutOrder = idx,
							Size = UDim2.new(1, 0, 0, 24),
							Label = `<b>Join {_K.Util.String.escapeRichText(plr.DisplayName)}</b> — {_K.Util.String.escapeRichText(
								emoteName
							)}`,
							LabelProperties = { RichText = true, TextSize = UI.Theme.FontSizeSmall },
							Activated = function()
								if EMOTE.joinSyncedEmote then
									EMOTE.joinSyncedEmote(plr)
								end
							end,
						}
					end
					dancersFrame.Visible = #dancers > 0
				end

				local dancersRefreshQueued = false
				local function scheduleRefreshDancers()
					if dancersRefreshQueued then
						return
					end
					dancersRefreshQueued = true
					task.defer(function()
						dancersRefreshQueued = false
						refreshDancers()
					end)
				end

				local function watchDancer(plr: Player)
					local _ = plr:GetAttributeChangedSignal("_KEmoteSync"):Connect(scheduleRefreshDancers)
					local _ = plr:GetAttributeChangedSignal("_KEmoteId"):Connect(scheduleRefreshDancers)
				end
				for _, plr in _K.Service.Players:GetPlayers() do
					watchDancer(plr)
				end
				local _ = _K.Service.Players.PlayerAdded:Connect(function(plr)
					watchDancer(plr)
					scheduleRefreshDancers()
				end)
				local _ = _K.Service.Players.PlayerRemoving:Connect(scheduleRefreshDancers)

				local _ = UI.effect(function()
					local settings = _K.client and _K.client.settings
					if settings then
						if settings.vip then
							settings.vip()
						end
						if settings.cosmeticDiscovery then
							settings.cosmeticDiscovery()
						end
					end
					if _K.Flux and _K.Flux.untrack then
						_K.Flux.untrack(refreshDancers)
					else
						scheduleRefreshDancers()
					end
				end):get()

				local window = UI.new "Window" {
					Parent = UI.LayerTopInset,
					Name = "Emotes",
					Title = "Emotes",
					Exitable = true,
					Position = UDim2.new(0.5, -128, 0.5, -128),
					Size = UDim2.new(0, 256, 0, 256),

					UI.list { gap = 0 },
					dancersFrame,
					UI.edit(scroller._instance)({ UI.flex("fill") }),
				}
				return scroller, window
			end

			return setmetatable({}, {
				__index = function(self, key)
					if
						(key ~= "scroller" and key ~= "window")
						or not (_K.Registry.commands.emote and _K.Registry.commands.emote.env)
					then
						return nil
					end
					local scroller, window = buildEmotesUI()
					rawset(self, "scroller", scroller)
					rawset(self, "window", window)
					return rawget(self, key)
				end,
			})
		end,
		runClient = function(context, player)
			context.env.window._instance.Visible = true
		end,
	},

	{
		name = "age",
		aliases = { "accountage" },
		description = "Displays the account age of a player.",
		args = {
			{
				type = "player",
				name = "Player",
				description = "The player whose account age to display.",
				lowerRank = true,
			},
		},

		runClient = function(context, player: Player)
			context._K.Notify({
				From = player.UserId,
				Text = `<b>Account Age:</b> {context._K.Util.Time.readable(player.AccountAge * 86400)}`,
			})
		end,
	},
	{
		name = "serverage",
		aliases = { "uptime" },
		description = "Displays the age of the server.",
		runClient = function(context, volume)
			context._K.Notify({
				From = "_K",
				Text = `<b>Server Age:</b> {context._K.Util.Time.readable(
					workspace:GetServerTimeNow()
						- (context._K.script:GetAttribute("ServerStartTime") or workspace:GetServerTimeNow())
				)}`,
			})
		end,
	},
	{
		name = "gameid",
		aliases = {},
		description = "Displays the current GameId.",
		runClient = function(context, volume)
			context._K.Notify({ From = "GameId", Text = tostring(game.GameId), Selectable = true })
		end,
	},
	{
		name = "jobid",
		aliases = {},
		description = "Displays the current JobId.",
		runClient = function(context, volume)
			context._K.Notify({ From = "JobId", Text = tostring(game.JobId), Selectable = true })
		end,
	},
	{
		name = "placeid",
		aliases = {},
		description = "Displays the current PlaceId.",
		runClient = function(context, volume)
			context._K.Notify({ From = "PlaceId", Text = tostring(game.PlaceId), Selectable = true })
		end,
	},

	{
		name = "showfps",
		aliases = { "getfps", "checkfps", "playerfps" },
		description = "Displays the frames per second of a player.",
		args = {
			{
				type = "player",
				name = "Player",
				description = "The player whose frames per second to display.",
				lowerRank = true,
			},
		},
		env = function(_K)
			local pending: { [Player]: { waiters: { thread }, timer: thread?, result: number? } } = {}
			local function resolve(player: Player, fps: number)
				local entry = pending[player]
				if not entry then
					return
				end
				entry.result = fps
				pending[player] = nil
				if entry.timer and coroutine.status(entry.timer) == "suspended" then
					task.cancel(entry.timer)
				end
				for _, waiter in entry.waiters do
					if coroutine.status(waiter) == "suspended" then
						task.spawn(waiter, fps)
					end
				end
			end

			local _ = _K.Remote.ShowFPS:Connect(function(player: Player, rawFps: any)
				if not pending[player] then
					return
				end
				local fps = if type(rawFps) == "number" and rawFps == rawFps then math.clamp(rawFps, 0, 999) else 0
				resolve(player, fps)
			end)

			local _ = _K.Service.Players.PlayerRemoving:Connect(function(player: Player)
				resolve(player, 0)
			end)

			local function getFPS(player: Player, timeout: number?): number
				if not player or not player.Parent then
					return 0
				end
				local entry = pending[player]
				if entry then
					table.insert(entry.waiters, coroutine.running())
					return coroutine.yield()
				end
				entry = {
					waiters = { coroutine.running() },
					timer = nil,
					result = nil,
				}
				pending[player] = entry
				entry.timer = task.delay(timeout or 3, function()
					if pending[player] == entry then
						resolve(player, 0)
					end
				end)
				_K.Remote.ShowFPS:Fire(player)
				if entry.result ~= nil then
					return entry.result
				end
				return coroutine.yield()
			end

			return { remote = _K.Remote.ShowFPS, getFPS = getFPS }
		end,
		envClient = function(_K)
			local env = {
				fps = 60,
			}
			local _ = _K.Remote.ShowFPS:Connect(function()
				_K.Remote.ShowFPS:Fire(env.fps)
			end)
			local frames, last = 0, os.clock()
			local _ = _K.Service.Run.Heartbeat:Connect(function()
				frames += 1
				local now = os.clock()
				local dt = now - last
				if dt >= 1 then
					env.fps = frames / dt
					frames, last = 0, now
				end
			end)
			return env
		end,
		run = function(context, player: Player)
			local fps = context.env.getFPS(player)
			context._K.Remote.Notify:Fire(context.fromPlayer, {
				Text = `<b>FPS:</b> {math.round(fps)}`,
				From = player.UserId,
			})
		end,
	},
	{
		name = "ping",
		aliases = { "getping", "checkping", "latency" },
		description = "Displays the ping of a player.",
		args = {
			{
				type = "player",
				name = "Player",
				description = "The player to ping.",
				lowerRank = true,
			},
		},

		run = function(context, player: Player)
			context._K.Remote.Notify:Fire(
				context.fromPlayer,
				{ Text = `<b>Ping:</b> {math.round(player:GetNetworkPing() * 1000)} ms`, From = player.UserId }
			)
		end,
	},
	{
		name = "wait",
		aliases = { "delay" },
		description = "Delays command execution for a period of time.",
		args = {
			{
				type = "number",
				name = "Seconds",
				description = "How long to wait in seconds.",
			},
		},

		run = function(context, delay: number)
			task.wait(delay)
		end,
	},
	{
		name = "rejoin",
		aliases = { "rj" },
		description = "Rejoins the server.",

		run = function(context)
			if not context.fromPlayer then
				return
			end
			local options = Instance.new("TeleportOptions")
			options.ServerInstanceId = game.JobId
			context._K.Util.SafeTeleport(game.PlaceId, { context.fromPlayer }, options)
		end,
	},

	{
		name = "viewas",
		aliases = { "unviewas" },
		description = "Views the admin system as one or more role(s).",
		args = {
			{
				type = "roles",
				name = "Roles(s)",
				description = "The roles(s) to test.",
				optional = true,
				allowEveryone = true,
				useRealRank = true,
			},
		},

		envClient = function(_K)
			local env
			env = {
				active = false,
				originalCreatorId = nil,
				originalMember = nil,
				originalDonationLevel = nil,
				spoofedDonationLevel = nil,
				donationLevelConn = nil,
				getRealAuth = function(userId: number): (boolean, number)
					local creatorId = env.originalCreatorId or _K.Data.creatorId
					if userId == creatorId then
						return true, math.huge
					end
					local rank = 0
					local member = if env.active then env.originalMember else _K.Data.members[tostring(userId)]
					if member and member.roles then
						for _, roleId in member.roles do
							local resolved = _K.Auth.resolveRoleId(roleId, true)
							local data = resolved and _K.Data.roles[resolved]
							if data and data._rank > rank then
								rank = data._rank
							end
						end
					end
					if _K.Data.settings.freeAdmin then
						for _, roleId in _K.Data.settings.freeAdmin do
							local resolved = _K.Auth.resolveRoleId(roleId, true)
							local data = resolved and _K.Data.roles[resolved]
							if data and data._rank > rank then
								rank = data._rank
							end
						end
					end
					return false, rank
				end,
			}
			return env
		end,
		runClient = function(context, roles)
			local env = context.env
			local key = tostring(context.from)
			local player = context.fromPlayer or context._K.LocalPlayer
			if context.undo then
				if not env.active then
					return
				end
				if env.donationLevelConn then
					env.donationLevelConn:Disconnect()
					env.donationLevelConn = nil
				end
				env.active = false
				context._K.Data.members[key] = env.originalMember
				if env.originalCreatorId then
					context._K.creatorId = env.originalCreatorId
					context._K.Data.creatorId = context._K.creatorId
				end
				if player then
					player:SetAttribute("_KDonationLevel", env.originalDonationLevel)
				end
				env.originalMember = nil
				env.originalCreatorId = nil
				env.originalDonationLevel = nil
				env.spoofedDonationLevel = nil
				context._K.Notify({
					From = "_K",
					Text = `View returned to original permissions.`,
				})
			else
				if not env.active then
					env.active = true
					env.originalMember = context._K.Data.members[key]
					if context.from == context._K.creatorId then
						env.originalCreatorId = context._K.creatorId
						context._K.creatorId = 0
						context._K.Data.creatorId = 0
					end
					env.originalDonationLevel = if player then player:GetAttribute("_KDonationLevel") else nil
					if player then
						local ignoringDonationChange = false
						env.donationLevelConn = player:GetAttributeChangedSignal("_KDonationLevel"):Connect(function()
							if not env.active or ignoringDonationChange then
								return
							end
							local current = player:GetAttribute("_KDonationLevel")
							if current ~= env.spoofedDonationLevel then
								env.originalDonationLevel = current
								if env.spoofedDonationLevel ~= nil then
									ignoringDonationChange = true
									player:SetAttribute("_KDonationLevel", env.spoofedDonationLevel)
									ignoringDonationChange = false
								end
							end
						end)
					end
				end

				local filteredRoles = {}
				local seen = {}
				if roles then
					for _, role in roles do
						if role ~= "everyone" and not seen[role] then
							seen[role] = true
							table.insert(filteredRoles, role)
						end
					end
				end

				context._K.Data.members[key] = {
					name = if context.fromPlayer then context.fromPlayer.Name else tostring(context.from),
					roles = filteredRoles,
					persist = {},
				}

				local spoofedLevel = if table.find(filteredRoles, "vip") then 4 else 0
				env.spoofedDonationLevel = spoofedLevel
				if player then
					player:SetAttribute("_KDonationLevel", spoofedLevel)
				end

				local roleStrings = {}
				for _, role in filteredRoles do
					local roleData = context._K.Data.roles[role]
					if roleData then
						table.insert(roleStrings, `<font color="{roleData.color}">{roleData.name}</font>`)
					end
				end
				local everyoneRole = context._K.Data.roles.everyone
				table.insert(roleStrings, `<font color="{everyoneRole.color}">{everyoneRole.name}</font>`)
				local roleString = table.concat(roleStrings, ", ")

				context._K.Notify({
					From = "_K",
					Text = `Viewing the system as <sc>{roleString}</sc>`
						.. `\n\nUse <b>{context._K.getCommandPrefix(context.from)}unviewas</b> to return to normal.`,
				})
			end
			context._K.client.members(context._K.Data.members, true)
			if context._K.client.updateInterfaceAuthImmediate then
				context._K.client.updateInterfaceAuthImmediate()
			else
				context._K.client.updateInterfaceAuth()
			end
		end,
	},

	-- {
	-- 	name = "alias",
	-- 	aliases = {},
	-- 	description = "Creates a command alias out of a command and given arguments.",
	-- 	args = {
	-- 		{
	-- 			type = "string",
	-- 			name = "Alias name",
	-- 			description = "The name of the command alias.",
	-- 		},
	-- 		{
	-- 			type = "string",
	-- 			name = "Command string",
	-- 			description = "The command string to alias.",
	-- 		},
	-- 	},

	-- 	runClient = function(context, alias: string, command: string)
	-- 		context._K.Registry.registerCommandAlias(context._K, alias, command)
	-- 	end,
	-- },
}
