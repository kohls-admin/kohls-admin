local _K = require(script.Parent.Parent)
local UI = _K.UI

local ADMIN_MODEL_ID = 172732271
local STUDIO_DEBUG = _K.DEBUG and _K.IsStudio

if _K.client.AllowThirdPartySales == nil then
	_K.client.AllowThirdPartySales = not STUDIO_DEBUG
end
if _K.client.lastAttemptedPurchase == nil then
	_K.client.lastAttemptedPurchase = false
end
if not _K.client.ownsKAModel then
	_K.client.ownsKAModel = UI.signal(false)
end

local purchaseLink, purchaseKADialog
local function ensurePurchaseDialog()
	if purchaseKADialog then
		return
	end
	purchaseLink = UI.new "Link" {
		LayoutOrder = 10,
		Text = "create.roblox.com/store/asset/" .. ADMIN_MODEL_ID,
	}

	purchaseKADialog = UI.new "Dialog" {
		Parent = UI.LayerTop,
		Title = "Get Kohl's Admin",
		Text = "Third-party model sales are disabled in this experience.\n<b>Favorite ⭐</b> Kohl's Admin or copy the Creator Store link below to get it for <b>free</b>!",
		Visible = false,
		Draggable = true,
		ExitButton = true,
		BackgroundTransparency = 0,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(340, 0),
		Modal = true,
		ZIndex = 1000,
		Close = function()
			_K.client.lastAttemptedPurchase = false
			purchaseKADialog.Visible(false)
		end,

		purchaseLink,
	}

	_K.client.purchaseKADialog = purchaseKADialog
end

local favoriteConn: RBXScriptConnection?
local function showFallbackDialog()
	ensurePurchaseDialog()
	purchaseKADialog.Visible(true)
	purchaseLink:Select()
	local _ = pcall(function()
		_K.Service.AvatarEditor:PromptSetFavorite(ADMIN_MODEL_ID, 1, true)
		if favoriteConn then
			favoriteConn:Disconnect()
		end
		favoriteConn = _K.Service.AvatarEditor.PromptSetFavoriteCompleted:Once(function()
			favoriteConn = nil
			if purchaseKADialog.Visible:peek() then
				purchaseLink:Select()
			end
		end)
	end)
end

if not _K.client.promptGetKA then
	function _K.client.promptGetKA()
		_K.client.lastAttemptedPurchase = ADMIN_MODEL_ID
		if _K.client.AllowThirdPartySales then
			if purchaseKADialog then
				purchaseKADialog.Visible(false)
			end
			_K.Service.Marketplace:PromptPurchase(_K.LocalPlayer, ADMIN_MODEL_ID)
		else
			showFallbackDialog()
		end
	end

	local con
	con = _K.Service.Log.MessageOut:Connect(function(message, messageType)
		if messageType == Enum.MessageType.MessageWarning and string.find(message, "AllowThirdPartySales") then
			con:Disconnect()
			_K.client.AllowThirdPartySales = false
			if _K.client.lastAttemptedPurchase == ADMIN_MODEL_ID then
				showFallbackDialog()
			end
		end
	end)

	local _ = _K.Service.Marketplace.PromptPurchaseFinished:Connect(function(player, assetId, _purchased)
		if
			player == _K.LocalPlayer
			and assetId == ADMIN_MODEL_ID
			and _K.client.lastAttemptedPurchase == ADMIN_MODEL_ID
		then
			_K.client.lastAttemptedPurchase = false
		end
	end)
end

local ownsModel: boolean? = nil
local ownershipChecked = false
local checkingOwnership = false
local ownershipWaiters: { thread } = {}

local function ensureOwnershipChecked(): boolean
	if ownershipChecked then
		return ownsModel == true
	end
	if _K.client.ownsKAModel and _K.client.ownsKAModel:peek() then
		ownsModel = true
		ownershipChecked = true
		return true
	end
	if checkingOwnership then
		table.insert(ownershipWaiters, coroutine.running())
		coroutine.yield()
		return ownsModel == true
	end
	checkingOwnership = true
	local ok, result = _K.Util.Retry(function()
		return _K.Service.Marketplace:PlayerOwnsAssetAsync(_K.LocalPlayer, ADMIN_MODEL_ID)
	end)
	if ok then
		ownsModel = result == true
		ownershipChecked = true
		if ownsModel and _K.client and _K.client.ownsKAModel then
			_K.client.ownsKAModel(true)
		end
	end
	checkingOwnership = false
	if #ownershipWaiters > 0 then
		local waiters = ownershipWaiters
		ownershipWaiters = {}
		for _, thread in waiters do
			if coroutine.status(thread) == "suspended" then
				task.spawn(thread)
			end
		end
	end
	return ownsModel == true
end
_K.client.ensureKAModelOwnership = ensureOwnershipChecked

task.defer(function()
	-- Defer the background ownership lookup off startup so it doesn't contend with join/init
	task.delay(3, ensureOwnershipChecked)

	local initialLevel = _K.LocalPlayer:GetAttribute("_KDonationLevel")
	if type(initialLevel) == "number" and initialLevel > 3 then
		return
	end

	local function openMarket()
		if _K.client.openMarket then
			_K.client.openMarket()
		end
	end

	local function showCornerPrompt()
		local currentlyOwned = ensureOwnershipChecked() or (_K.client.ownsKAModel and _K.client.ownsKAModel:peek())
		local dialog

		local favoriteButton = UI.new "Frame" {
			BackgroundTransparency = 1,
			Size = UDim2.new(0, 28, 0, 28),
			LayoutOrder = 1,

			UI.new "ImageLabel" {
				BackgroundTransparency = 1,
				Size = UDim2.new(0, 28, 0, 28),
				Image = "rbxasset://textures/ui/InspectMenu/ico_favorite@2x.png",
				ImageColor3 = Color3.new(0, 0, 0),
				ImageTransparency = 0.875,
			},
			UI.new "ImageButton" {
				Name = "FavoriteButton",
				BackgroundTransparency = 1,
				Position = UDim2.new(0, 2, 0, 2),
				Size = UDim2.new(0, 24, 0, 24),
				Image = "rbxasset://textures/ui/InspectMenu/ico_favorite@2x.png",
				ImageColor3 = Color3.new(1, 0.8, 0),
				Activated = function()
					local _ = pcall(function()
						_K.Service.AvatarEditor:PromptSetFavorite(ADMIN_MODEL_ID, 1, true)
					end)
				end,
				UI.new "Tooltip" {
					Text = "Add to Favorites",
				},
			},
		}

		local getButton = if currentlyOwned
			then nil
			else UI.new "Button" {
				LayoutOrder = 2,
				Name = "adminModelButton",
				AutomaticSize = Enum.AutomaticSize.X,
				Icon = "rbxasset://textures/ui/common/robux.png",
				IconProperties = { ImageColor3 = UI.Theme.PrimaryText },
				IconRightAlign = true,
				Label = "<b>Get Kohl's Admin</b>",
				TextXAlignment = Enum.TextXAlignment.Left,
				Size = UDim2.new(0, 0, 0, 28),

				UI.flex("fill"),

				UI.new "TextLabel" {
					Name = "Price",
					LayoutOrder = 8,
					AutoLocalize = false,
					AutomaticSize = Enum.AutomaticSize.XY,
					BackgroundTransparency = 1,
					FontFace = UI.Theme.FontMono,
					TextSize = UI.Theme.FontSize,
					TextColor3 = UI.Theme.PrimaryText,
					TextStrokeColor3 = UI.Theme.Primary,
					TextStrokeTransparency = UI.Theme.TextStrokeTransparency,
					Text = "<b>FREE</b>",
					RichText = true,
				},

				Activated = function()
					_K.client.promptGetKA()
				end,
			}

		local donateButton = UI.new "Button" {
			LayoutOrder = 3,
			Name = "DonateButton",
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = Color3.fromRGB(51, 95, 255),
			BackgroundTransparency = 0.25,
			HoverTransparency = 0,
			Label = if currentlyOwned then "<b>Donate / Perks ✨</b>" else "<b>Perks ✨</b>",
			Size = UDim2.new(0, 0, 0, 28),
			UI.flex(if currentlyOwned then "fill" else "none"),
			Activated = function()
				openMarket()
				if dialog and dialog.Close and type(dialog.Close:peek()) == "function" then
					dialog.Close:peek()(dialog)
				end
			end,
		}

		local actionsRow = UI.new "Frame" {
			Name = "Actions",
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 28),
			LayoutOrder = 10,

			UI.list {
				direction = "x",
				verticalAlign = "center",
				gap = UI.Theme.PaddingWithStroke,
			},

			favoriteButton,
			getButton,
			donateButton,
		}

		local text = if currentlyOwned
			then "<b>❤️ Love Kohl's Admin?</b>\n<font transparency='0.35'>Drop a <b>Favorite ⭐</b> on the model or check out <b>Market</b> perks to support future updates!</font>"
			else "<b>❤️ Enjoying Kohl's Admin?</b>\n<font transparency='0.35'>Get the same powerful tools for your own games for <b>free</b>, or unlock donor perks!</font>"

		dialog = _K.Notify({
			From = "_K",
			Text = text,
			Duration = 30,
			actionsRow,
		})
	end

	local attempt, connection = 0, nil
	connection = _K.Hook.runPreparedCommands:Connect(function(from, _commands, _rawText)
		if
			_K.Data.settings.getKohlsAdminPopup == false
			or (_K.LocalPlayer:GetAttribute("_KDonationLevel") or 0) > 3
		then
			connection:Disconnect()
			return
		end

		if from and from ~= _K.LocalPlayer.UserId then
			return
		end

		attempt += 1
		if attempt >= 3 then
			connection:Disconnect()
			showCornerPrompt()
		end
	end)
end)

return true
