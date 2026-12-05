-- "non-abusive" commands for game staff members

local VOICE_IDS = {
	"British male",
	"British female",
	"US male",
	"US female",
	"US male #2",
	"US female #2",
	"Australian male",
	"Australian female",
	"Retro #1",
	"Retro #2",
}

local VOTE_DURATION = 30
local VOTE_YES_NO = { "YES", "NO" }
local POLL_MAX_OPTIONS = 8
local POLL_MAX_LENGTH = 200 -- TextChatService message limit
local RESULTS_DURATION = 20

--- Cleans up a poll's question and options, the options are nil for a yes/no vote
local function preparePoll(_K, question: string, given: { string }?): (string?, { string }?, string?)
	question = _K.Util.String.trim(question or "")
	if question == "" then
		return nil, nil, "A poll needs a question."
	end
	if (utf8.len(question) or #question) > POLL_MAX_LENGTH then
		return nil, nil, `The question can be at most {POLL_MAX_LENGTH} characters.`
	end

	if not given or #given == 0 then
		return question, nil, nil
	end

	local options, seen = {}, {}
	for _, option in given do
		option = _K.Util.String.trim(option)
		if option == "" then
			continue
		end
		if (utf8.len(option) or #option) > POLL_MAX_LENGTH then
			return nil, nil, `Each option can be at most {POLL_MAX_LENGTH} characters.`
		end
		local key = string.lower(option)
		if seen[key] then
			return nil, nil, "Poll options must be different from each other."
		end
		seen[key] = true
		table.insert(options, option)
	end

	if #options < 2 then
		return nil, nil, "A poll needs at least 2 options."
	elseif #options > POLL_MAX_OPTIONS then
		return nil, nil, `A poll can have at most {POLL_MAX_OPTIONS} options.`
	end

	return question, options, nil
end

--[=[
	Runs a vote for `players`, shared by the yes/no `vote` and the multiple choice `poll`.

	The server validates the options and tallies the votes, accepting one option number per asked player until the
	vote closes. Clients only display the options and report which one was picked.
]=]
local function startVote(context, players: { Player }, text: string, given: { string }?): string?
	if context.global then
		return
	end
	local _K = context._K

	local question, options, prepErr = preparePoll(_K, text, given)
	if prepErr then
		return prepErr
	end
	local rawQuestion = question :: string
	local count = if options then #options else #VOTE_YES_NO

	-- deduplicate target players so duplicate entries don't open two dialogs or inflate missing counts
	local uniquePlayers, seenPlayers = {}, {}
	for _, player in players do
		if not seenPlayers[player] then
			seenPlayers[player] = true
			table.insert(uniquePlayers, player)
		end
	end
	if #uniquePlayers == 0 then
		return "No players to poll."
	end

	local sender = context.fromPlayer or (context.from and _K.Service.Players:GetPlayerByUserId(context.from))
	if not (sender and sender.Parent) then
		return "Message commands must be run by a player in this server."
	end

	local reachesOther = false
	for _, player in uniquePlayers do
		if player ~= sender then
			reachesOther = true
			break
		end
	end

	-- batch the question and all custom options into one FilterStringAsync call
	local batch = table.create(1 + (if options then #options else 0))
	batch[1] = rawQuestion
	if options then
		for index, option in options do
			batch[index + 1] = option
		end
	end

	local okFilter, filteredBatch, token
	if reachesOther then
		okFilter, filteredBatch, token = _K.Chat.filterBroadcast(sender.UserId, batch, false)
	else
		okFilter, filteredBatch = _K.Chat.filterBatch(sender.UserId, batch)
	end
	if not okFilter then
		return filteredBatch
	end
	local filteredList = filteredBatch :: { string }
	local filteredQuestion = filteredList[1]

	local id, err, delivered = _K.Chat.send(
		{ preFiltered = true, from = sender.UserId, fromPlayer = sender },
		"vote",
		filteredQuestion,
		uniquePlayers
	)
	if not id then
		_K.Chat.refundCooldown(sender.UserId, token)
		return err
	elseif err and context.fromPlayer and context.fromPlayer.Parent then
		_K.Remote.Notify:Fire(context.fromPlayer, { Text = err })
	end
	uniquePlayers = delivered or uniquePlayers

	local labels = table.create(count)
	local filteredOptions
	if options then
		filteredOptions = table.create(count)
		for index = 1, count do
			local filteredOpt = filteredList[index + 1] or "…"
			filteredOptions[index] = filteredOpt
			labels[index] = _K.Chat.restoreRichText(_K.Util.String.escapeRichText(filteredOpt))
		end
	else
		table.move(VOTE_YES_NO, 1, count, 1, labels)
	end

	question = _K.Chat.restoreRichText(_K.Util.String.escapeRichText(filteredQuestion))

	local questionArg = context.args and context.args[2]
	if questionArg and questionArg.rawType and questionArg.rawType.freeText then
		questionArg.parsedArgs = { filteredQuestion }
		questionArg.filtered = true
		if reachesOther then
			questionArg.redactLog = false
		end
	end
	local optionsArg = context.args and context.args[3]
	if optionsArg and filteredOptions then
		optionsArg.parsedArgs = filteredOptions
		optionsArg.filtered = true
		if reachesOther then
			optionsArg.redactLog = false
		end
	end

	local tally = table.create(count, 0)
	local voted = {} -- players whose vote was counted
	local closed = false
	local pending = #uniquePlayers
	local finished = pending == 0
	local waiter = coroutine.running()
	local function finish()
		if finished then
			return
		end
		finished = true
		if coroutine.status(waiter) == "suspended" then
			task.spawn(waiter)
		end
	end

	local remote = context.env.remote
	for _, player in uniquePlayers do
		task.spawn(function()
			local ok, choice = pcall(
				remote.Invoke,
				remote,
				player,
				id,
				context.fromPlayer or context.from,
				count,
				if options then labels else VOTE_YES_NO
			)
			-- the client's answer is untrusted, only a whole option number (or legacy boolean for 2 options) counts
			if ok and not closed and not voted[player] then
				if type(choice) == "boolean" and count == 2 then
					choice = if choice then 1 else 2
				end
				if type(choice) == "number" and choice % 1 == 0 and choice >= 1 and choice <= count then
					voted[player] = true
					tally[choice] += 1
				end
			end
			pending -= 1
			if pending <= 0 then
				finish()
			end
		end)
	end

	local noun = if options then "poll" else "vote"
	local intro = `Created {noun}: <b>{question}</b>`
	if options then
		intro ..= `\n<font transparency="0.5">{table.concat(labels, ", ")}</font>`
	end
	if context.fromPlayer and context.fromPlayer.Parent then
		_K.Remote.Notify:Fire(context.fromPlayer, {
			Text = `{intro}\n\n<font transparency="0.5"><i>The {noun} will end in {VOTE_DURATION} seconds or when every player has submitted their vote!</i></font>`,
		})
	end

	-- wait for timeout or all votes to be submitted, later votes are ignored
	task.delay(VOTE_DURATION, finish)
	if not finished then
		coroutine.yield()
	end
	closed = true

	local total = 0
	for _, votes in tally do
		total += votes
	end

	local isYesNo = not options
		or (#labels == 2 and string.upper(labels[1]) == "YES" and string.upper(labels[2]) == "NO")
	if context.fromPlayer and context.fromPlayer.Parent then
		context.env.results:Fire(context.fromPlayer, question, labels, tally, #uniquePlayers - total, isYesNo)
	end
	return
end

local function voteEnv(_K)
	-- the results remote is created here so clients can connect to it at start
	return { remote = _K.Remote.Vote, results = _K.Remote.VoteResults }
end

--- Shows votes on a player's client, a vote returns the option they picked
local function connectVote(_K)
	local UI = _K.UI

	local function onVoteInvoke(id: string, from: Player | number, count: number?, fixedLabels: { string }?)
		local numOptions = if count == nil then #VOTE_YES_NO else count
		if count == nil then
			fixedLabels = VOTE_YES_NO
		elseif type(numOptions) ~= "number" or numOptions < 2 then
			return nil
		end
		-- the question arrives filtered through TextChatService
		local text = _K.Chat.waitForMessage(id)
		if not text then
			return nil
		end

		local labels = fixedLabels
		if not labels then
			labels = table.create(numOptions)
			for index = 1, numOptions do
				labels[index] = `Option {index}`
			end
		end

		local fromUserId = if typeof(from) == "Instance" and from:IsA("Player")
			then from.UserId
			elseif type(from) == "number" then from
			else nil

		local choiceSignal = _K.Util.Signal.new()
		local dialog = _K.Notify({
			Text = text,
			ActionText = "<b>CAST YOUR VOTE</b>",
			Action = true,
			Options = labels,
			-- yes and no are colored like the results
			OptionColors = if fixedLabels == VOTE_YES_NO
					or (
						fixedLabels
						and #fixedLabels == 2
						and string.upper(fixedLabels[1]) == "YES"
						and string.upper(fixedLabels[2]) == "NO"
					)
				then { UI.Theme.Valid, UI.Theme.Invalid }
				else nil,
			ExitButton = false,
			Duration = VOTE_DURATION,

			UserFrame = if fromUserId then { fromUserId } else nil,

			[UI.Hook] = {
				Action = function(choice)
					choiceSignal:Fire(choice)
				end,
			},
			-- the vote timed out without a choice
			Close = function()
				choiceSignal:Fire(nil)
			end,
		})
		if dialog and dialog._instance then
			dialog._instance.Destroying:Once(function()
				choiceSignal:Fire(nil)
			end)
		end
		return choiceSignal:Wait()
	end
	_K.Remote.Vote.OnInvoke = onVoteInvoke

	-- the server tallies the votes, this only draws them
	local _ = _K.Remote.VoteResults:Connect(
		function(question: string, labels: { string }, tally: { number }, missing: number, yesNo: boolean)
			if type(labels) ~= "table" or type(tally) ~= "table" then
				return
			end

			local total, highest = 0, 0
			for _, votes in tally do
				total += votes
				highest = math.max(highest, votes)
			end

			local list = UI.new "Frame" {
				Name = "Results",
				LayoutOrder = 3,
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				Size = UDim2.fromScale(1, 0),

				UI.list {
					gap = UI.Theme.Padding,
				},
			}

			local function addText(text: string, order: number)
				UI.new "TextLabel" {
					Parent = list,
					AutoLocalize = false,
					LayoutOrder = order,
					AutomaticSize = Enum.AutomaticSize.XY,
					BackgroundTransparency = 1,
					FontFace = UI.Theme.Font,
					RichText = true,
					Text = text,
					TextColor3 = UI.Theme.PrimaryText,
					TextSize = UI.Theme.FontSize,
					TextStrokeColor3 = UI.Theme.Primary,
					TextStrokeTransparency = UI.Theme.TextStrokeTransparency,
					TextWrapped = true,
					TextXAlignment = Enum.TextXAlignment.Left,
				}
			end

			for index, label in labels do
				local votes = tally[index] or 0
				local fraction = if total > 0 then votes / total else 0
				local color = UI.Theme.Secondary
				if yesNo then
					color = if index == 1 then UI.Theme.Valid else UI.Theme.Invalid
				elseif votes == highest and votes > 0 then
					color = UI.Theme.Valid
				end

				local fill = UI.new "Frame" {
					BackgroundColor3 = color,
					Size = UDim2.fromScale(0, 1),

					UI.corner(UI.Theme.CornerRadius),
				}
				UI.new "Frame" {
					Parent = list,
					Name = `Result{index}`,
					LayoutOrder = index,
					AutomaticSize = Enum.AutomaticSize.Y,
					BackgroundTransparency = 1,
					Size = UDim2.fromScale(1, 0),

					UI.list {
						gap = UDim.new(0, 2),
					},
					UI.new "TextLabel" {
						AutoLocalize = false,
						AutomaticSize = Enum.AutomaticSize.XY,
						BackgroundTransparency = 1,
						FontFace = UI.Theme.Font,
						RichText = true,
						Text = `<b>{label}</b>  {math.round(fraction * 100)}% <font transparency="0.5">({votes})</font>`,
						TextColor3 = UI.Theme.PrimaryText,
						TextSize = UI.Theme.FontSize,
						TextStrokeColor3 = UI.Theme.Primary,
						TextStrokeTransparency = UI.Theme.TextStrokeTransparency,
						TextWrapped = true,
						TextXAlignment = Enum.TextXAlignment.Left,
					},
					UI.new "Frame" {
						BackgroundColor3 = UI.Theme.Secondary,
						BackgroundTransparency = UI.Theme.TransparencyHeavy,
						Size = UDim2.new(1, 0, 0, 8),

						UI.corner(UI.Theme.CornerRadius),
						fill,
					},
				}
				-- the delay lets the notification slide in first
				_K.Service.Tween
					:Create(
						fill,
						TweenInfo.new(0.6, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out, 0, false, 0.3),
						{ Size = UDim2.fromScale(fraction, 1) }
					)
					:Play()
			end

			if type(missing) == "number" and missing > 0 then
				addText(`<font transparency="0.5">{missing} did not vote</font>`, #labels + 1)
			end

			_K.Notify({
				Text = `<font transparency="0.5">The results are in!</font>\n\n<b>{question}</b>`,
				Duration = RESULTS_DURATION,

				list,
			})
		end
	)
end

local POLL_ARGS = {
	{
		type = "players",
		name = "Player(s)",
		description = "The player(s) to poll.",
	},
	{
		type = "chatString",
		name = "Question",
		description = "The question to poll, in quotes when it has spaces and options follow.",
	},
	{
		type = "rawStrings",
		name = "Options",
		description = `Up to {POLL_MAX_OPTIONS} options separated by commas or spaces (in quotes when they have spaces).`,
		optional = true,
	},
}

return {
	{
		name = "clean",
		aliases = { "clear", "clr" },
		description = "Cleans up miscellaneous admin objects like cloned characters, looped commands, and scripts.",
		args = {},

		run = function(context)
			local cleanupCommands = table.clone(context._K.cleanupCommands)
			table.clear(context._K.cleanupCommands)
			for _, object in cleanupCommands do
				local objectType = typeof(object)
				if objectType == "Instance" then
					object:Destroy()
				elseif objectType == "function" then
					local ok, err = pcall(object)
					if not ok then
						warn(`Kohl's Admin cleanup error: {err}`)
					end
				end
			end
			local discoCommand = context._K.Registry.commands.disco
			if discoCommand then
				task.spawn(discoCommand.env.cleanup)
			end
			context._K.Remote.StartCountdown:FireAll()
		end,
	},
	{
		name = "hint",
		aliases = { "h" },
		description = "Sends a hint to everyone in the server.",
		args = {
			{
				type = "chatString",
				name = "Message",
				description = "The message to send.",
			},
		},
		envClient = function(_K)
			local existing
			local function showHint(message: string)
				if existing then
					existing:Destroy()
				end
				local hint = _K.UI.new "TextLabel" {
					Name = "Hint",
					Parent = _K.UI.LayerTop,
					AutoLocalize = false,
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.new(1, 0, 0, 0),
					BackgroundColor3 = _K.UI.Theme.Primary,
					BackgroundTransparency = _K.UI.Theme.Transparency,
					FontFace = _K.UI.Theme.Font,
					TextSize = _K.UI.Theme.FontSize,
					TextColor3 = _K.UI.Theme.PrimaryText,
					TextStrokeColor3 = _K.UI.Theme.Primary,
					TextStrokeTransparency = _K.UI.Theme.TextStrokeTransparency,
					Text = message,
					RichText = true,

					_K.UI.padding {
						y = _K.UI.Theme.Padding,
					},
				}
				existing = hint
				task.delay(4 + 0.0625 * #message, game.Destroy, hint)
			end
			local function onHint(text: string, from: number)
				-- global hints come from players in other servers
				showHint(`<b>{_K.Util.getUserInfo(from).Username}:</b> {text}`)
			end
			_K.Chat.onMessage("hint", onHint)
			_K.Chat.onMessage("privatehint", onHint)
		end,
		run = function(context, message: string)
			return select(2, context._K.Chat.send(context, "hint", message))
		end,
	},
	{
		name = "privatehint",
		aliases = { "phint", "ph" },
		description = "Sends a private hint to one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to hint.",
			},
			{
				type = "chatString",
				name = "Message",
				description = "The message to send.",
			},
		},
		run = function(context, players: { Player }, message: string)
			return select(2, context._K.Chat.send(context, "privatehint", message, players))
		end,
	},
	{
		name = "message",
		aliases = { "m", "msg" },
		description = "Sends a message to everyone in the server.",
		args = {
			{
				type = "chatString",
				name = "Message",
				description = "The message to send.",
			},
		},

		envClient = function(_K)
			_K.Chat.onMessage("message", function(text: string, from: number)
				_K.Announce({ From = from, Text = text })
			end)
		end,
		run = function(context, message)
			return select(2, context._K.Chat.send(context, "message", message))
		end,
	},
	{
		name = "fullmessage",
		aliases = { "fm", "fmsg" },
		description = "Sends a full screen message to everyone in the server.",
		args = {
			{
				type = "chatString",
				name = "Message",
				description = "The message to send.",
			},
		},
		envClient = function(_K)
			local existing
			_K.Chat.onMessage("fullmessage", function(message: string, from: number)
				if existing then
					existing:Destroy()
				end
				local msg = _K.UI.new "TextLabel" {
					Name = "Message",
					Parent = _K.UI.LayerTop,
					AutoLocalize = false,
					AutomaticSize = Enum.AutomaticSize.Y,
					Size = UDim2.new(1, 0, 1, 0),
					BackgroundColor3 = _K.UI.Theme.Primary,
					BackgroundTransparency = _K.UI.Theme.Transparency,
					FontFace = _K.UI.Theme.Font,
					TextSize = _K.UI.Theme.FontSizeDouble,
					TextColor3 = _K.UI.Theme.PrimaryText,
					TextStrokeColor3 = _K.UI.Theme.Primary,
					TextStrokeTransparency = _K.UI.Theme.TextStrokeTransparency,
					Text = message,
					TextWrapped = true,
					RichText = true,

					_K.UI.padding {
						x = _K.UI.Theme.PaddingDouble,
					},
				}
				local userFrame = _K.client.UserFrame(from)
				userFrame.Icon.Image = `rbxthumb://type=AvatarHeadShot&id={from}&w=150&h=150`
				_K.UI.edit(userFrame)({
					Parent = msg,
					AnchorPoint = Vector2.new(0.5, 0),
					Position = UDim2.new(0.5, 0, 0.05, 0),
					_K.UI.new "UIScale" {
						Scale = 2,
					},
				})
				local displaySize = _K.UI.property(userFrame.From.From, "AbsoluteSize")
				_K.UI.edit(userFrame.From.Badge)({
					__CLEAN = { displaySize },
					Position = function()
						return UDim2.fromOffset(displaySize().X / 2 + 4, 0)
					end,
				})
				existing = msg
				task.delay(4 + 0.0625 * #message, game.Destroy, msg)
			end)
		end,
		run = function(context, message)
			return select(2, context._K.Chat.send(context, "fullmessage", message))
		end,
	},
	{
		name = "notify",
		aliases = { "n" },
		description = "Sends a notification to one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to notify.",
			},
			{
				type = "chatString",
				name = "Message",
				description = "The message to send.",
			},
		},
		envClient = function(_K)
			_K.Chat.onMessage("notify", function(text: string, from: number)
				_K.Notify({ From = from, Text = text })
			end)
		end,
		run = function(context, players, message)
			return select(2, context._K.Chat.send(context, "notify", message, players))
		end,
	},
	{
		name = "privatemessage",
		aliases = { "pm", "pmsg" },
		description = "Sends a message to one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to message.",
			},
			{
				type = "chatString",
				name = "Message",
				description = "The message to send.",
			},
		},

		envClient = function(_K)
			_K.Chat.onMessage("privatemessage", function(text: string, from: number)
				_K.Announce({ From = from, Text = text })
			end)
		end,
		run = function(context, players, message)
			return select(2, context._K.Chat.send(context, "privatemessage", message, players))
		end,
	},
	{
		name = "countdown",
		aliases = { "cd" },
		description = "Starts a countdown.",
		args = {
			{
				type = "integer",
				name = "Duration",
				description = "The duration of the countdown, in seconds.",
				optional = true,
			},
		},
		envClient = function(_K)
			local countdown, progress
			local _ = _K.Remote.StartCountdown:Connect(function(start, duration)
				if countdown then
					countdown:Disconnect()
				end
				if progress then
					progress:Destroy()
				end
				if not start then
					return
				end

				local time = _K.UI.new "TextLabel" {
					Name = "Time",
					AutoLocalize = false,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Size = UDim2.new(1, 0, 1, 0),
					BackgroundTransparency = 1,
					Position = UDim2.new(0.5, 0, 0.5, 0),
					FontFace = _K.UI.Theme.Font,
					TextScaled = true,
					TextColor3 = _K.UI.Theme.SecondaryText,
					TextStrokeColor3 = _K.UI.Theme.PrimaryText,
					TextStrokeTransparency = 0.5,
					Text = duration,
					ZIndex = 2,
				}

				progress = _K.UI.new "CircleProgress" {
					Parent = _K.UI.LayerTopInset,
					Image = "rbxassetid://123508079198656",
					AnchorPoint = Vector2.new(0.5, 0),
					Position = UDim2.new(0.5, 0),
					Size = UDim2.new(0.125, 0, 0.125, 0),
					SizeConstraint = Enum.SizeConstraint.RelativeYY,
					ZIndex = -1,

					_K.UI.sizeConstraint {
						max = Vector2.new(128, 128),
					},

					time,
					_K.UI.new "Frame" {
						AnchorPoint = Vector2.new(0.5, 0.5),
						BackgroundColor3 = _K.UI.Theme.Primary,
						BackgroundTransparency = _K.UI.Theme.Transparency,
						Position = UDim2.new(0.5, 0, 0.5, 0),
						Size = function()
							local padding = _K.UI.Theme.Padding().Offset * 2
							return UDim2.new(1, padding, 1, padding)
						end,
						ZIndex = 0,

						_K.UI.corner(UDim.new(1, 0)),

						_K.UI.new "Stroke" {},
					},
				}

				_K.UI.Sound.Hover03:Play()

				countdown = _K.Service.Run.Heartbeat:Connect(function()
					local delta = workspace:GetServerTimeNow() - start
					if delta > duration then
						countdown:Disconnect()
						progress:Destroy()
						_K.UI.Sound.Notification_High:Play()
						return
					end
					progress.Alpha(1 - math.clamp(delta / duration, 0, 1))
					local newText = tostring(math.clamp(math.floor(duration - delta) + 1, 0, duration :: number))
					if newText ~= time.Text then
						_K.UI.Sound.Hover03:Play()
					end
					time.Text = newText
				end)
			end)
		end,
		env = function(_K)
			return { remote = _K.Remote.StartCountdown }
		end,

		run = function(context, duration)
			if duration then
				context.env.remote:FireAll(workspace:GetServerTimeNow(), math.clamp(duration, 1, 3600))
			else
				context.env.remote:FireAll()
			end
		end,
	},
	{
		name = "title",
		aliases = { "tag", "untag", "untitle" },
		description = "Changes the title of one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) whose title to change.",
			},
			{
				type = "rawString",
				name = "Title",
				description = "The title text to use.",
				optional = true,
			},
			{
				type = "color",
				name = "Color",
				description = "The title color to use.",
				optional = true,
			},
			{
				type = "color",
				name = "SecondaryColor",
				description = "The secondary title color to use.",
				optional = true,
			},
			{
				type = "Enum.Font",
				name = "Font",
				description = "The title font to use.",
				optional = true,
			},
		},

		run = function(context, players, title: string?, color: Color3?, secondaryColor: Color3?, font: Enum.Font?)
			if title and not context.undo then
				if context._K.VIP.titleDefinition[string.lower(title)] then
					if context.args[2] then
						context.args[2].redactLog = false
					end
				elseif not context.global then
					if #players > 0 then
						local okFilter, filteredList = context._K.Chat.filterBroadcast(context.from, { title }, false)
						if not okFilter then
							return filteredList
						end
						title = (filteredList :: { string })[1]
						if context.args[2] then
							context.args[2].parsedArgs = { title }
							context.args[2].filtered = true
							context.args[2].redactLog = false
						end
					end
				elseif context.args[2] then
					context.args[2].redactLog = false
				end
			end
			for _, player in players do
				if context.undo then
					task.spawn(context._K.VIP.Title, player)
				else
					task.spawn(context._K.VIP.Title, player, title, color, secondaryColor, font)
				end
			end
			return
		end,
	},
	{
		name = "vote",
		aliases = { "makevote", "startvote" },
		description = "Starts a yes/no vote for one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to poll.",
			},
			{
				type = "chatString",
				name = "Question",
				description = "The question to poll.",
			},
		},
		env = voteEnv,
		envClient = connectVote,

		run = function(context, players, message)
			return startVote(context, players, message, nil)
		end,
	},
	{
		name = "poll",
		aliases = { "makepoll", "startpoll" },
		description = `Starts a multiple choice poll with up to {POLL_MAX_OPTIONS} options for one or more player(s). Without options it is a yes/no vote.`,
		args = POLL_ARGS,
		env = voteEnv,

		run = function(context, players, question, options, ...)
			local given: { string }?
			if type(options) == "table" then
				local list = options :: { string }
				given = list
				-- if comma-separated rawStrings came in as a single space-separated string, split tokens outside quotes
				if #list == 1 then
					local first = list[1]
					local rawArg = if context.args and context.args[3] then context.args[3].rawArg else nil
					local trimmedRaw = if rawArg then context._K.Util.String.trim(rawArg) else ""
					local questionRaw = if context.args and context.args[2] then context.args[2].rawArg else ""
					local trimmedQuestion = context._K.Util.String.trim(questionRaw)
					local questionQuoted = string.find(trimmedQuestion, '^["`].*["`]$') ~= nil
					if
						rawArg
						and trimmedQuestion ~= ""
						and not questionQuoted
						and not string.find(trimmedRaw, '["`]')
					then
						-- unquoted question with unquoted comma-free words: join into the yes/no question
						question = `{question} {if trimmedRaw ~= "" then trimmedRaw else first}`
						given = nil
						if context.args then
							context.args[3] = nil
						end
					else
						local split = context._K.Util.String.splitOutsideQuotes(
							if trimmedRaw ~= "" then trimmedRaw else first,
							" "
						)
						if split and #split > 1 then
							local tokens = {}
							for _, part in split do
								local stripped = context._K.Util.String.stripQuotes(context._K.Util.String.trim(part))
								if stripped ~= "" then
									table.insert(tokens, stripped)
								end
							end
							given = tokens
						end
					end
				end
			elseif options ~= nil then
				given = { options, ... }
			end
			return startVote(context, players, question, given)
		end,
	},
	{
		name = "link",
		aliases = { "connect", "track" },
		description = "Links one or more player(s) to your character.",
		credit = {
			"Kohl @Scripth",
			"Rie @Rietria",
		},
		args = {
			{
				type = "players",
				name = "Players",
				description = "The player(s) to link.",
				ignoreSelf = true,
			},
			{
				type = "boolean",
				name = "Persistent",
				description = "If the link persists through respawn.",
				optional = true,
			},
		},
		envClient = function(_K)
			local localPlayer = _K.Service.Players.LocalPlayer
			local active, persist, watchCleanup, cleanup, link = {}, {}, {}, {}, nil

			local function relink(player: Player?)
				if not player or not active[player] then
					return
				end
				link(player)
			end

			local function characterAddedHandler(character: Model)
				task.defer(relink, _K.Service.Players:GetPlayerFromCharacter(character))
			end

			local function watchForStreamIn(player: Player)
				_K.Flux.dispose(watchCleanup[player])
				local conns = {}
				watchCleanup[player] = conns

				local function tryRelink(inst: Instance)
					if inst.Name == "HumanoidRootPart" or inst:IsA("Attachment") then
						task.defer(relink, player)
					end
				end

				if player.Character then
					table.insert(conns, player.Character.DescendantAdded:Connect(tryRelink))
				else
					table.insert(conns, player.CharacterAdded:Once(characterAddedHandler))
				end
				if localPlayer then
					if localPlayer.Character then
						table.insert(conns, localPlayer.Character.DescendantAdded:Connect(tryRelink))
					else
						table.insert(
							conns,
							localPlayer.CharacterAdded:Once(function()
								task.defer(relink, player)
							end)
						)
					end
				end
			end

			link = function(player: Player, persistent: boolean?)
				if not player then
					return
				end
				if persistent ~= nil then
					active[player] = true
				elseif not active[player] then
					return
				end
				if persistent and not persist[player] then
					persist[player] = player.CharacterAdded:Connect(characterAddedHandler)
				elseif persistent == false and persist[player] then
					persist[player]:Disconnect()
					persist[player] = nil
				end

				local character = player.Character
				local playerRoot = character and character:FindFirstChild("HumanoidRootPart")
				local localRoot = localPlayer
					and localPlayer.Character
					and localPlayer.Character:FindFirstChild("HumanoidRootPart")
				local playerAttachment = playerRoot and playerRoot:FindFirstChildOfClass("Attachment")
				local localAttachment = localRoot and localRoot:FindFirstChildOfClass("Attachment")
				if not (character and playerAttachment and localAttachment) then
					watchForStreamIn(player)
					return
				end

				_K.Flux.dispose(watchCleanup[player])
				watchCleanup[player] = character.ChildAdded:Connect(function(child)
					if child.Name == "HumanoidRootPart" then
						task.defer(relink, player)
					end
				end)

				_K.Flux.dispose(cleanup[player])
				cleanup[player] = nil

				local existing = playerRoot:FindFirstChild("_KLink")
				if existing then
					existing:Destroy()
				end

				local billboard = Instance.new("BillboardGui")
				billboard.Name = "_KLink"
				billboard.LightInfluence = 0
				billboard.AlwaysOnTop = true
				billboard.Size = (player.DisplayName == player.Name) and UDim2.fromOffset(250, 35)
					or UDim2.fromOffset(250, 50)
				billboard.SizeOffset = Vector2.new(0, 0.5)
				billboard.StudsOffsetWorldSpace = Vector3.new(0, 5, 0)

				local beam = Instance.new("Beam")
				beam.Color = ColorSequence.new(player.TeamColor.Color)
				beam.Brightness = 2
				beam.FaceCamera = true
				beam.Segments = 1
				beam.Transparency = NumberSequence.new(0)
				beam.Width0 = 0.2
				beam.Width1 = 0.2
				beam.Attachment0 = playerAttachment
				beam.Attachment1 = localAttachment
				beam.Parent = billboard

				local label = Instance.new("TextLabel")
				label.TextColor3 = player.TeamColor.Color
				label.BackgroundTransparency = 1
				label.Font = Enum.Font.RobotoMono
				label.RichText = true
				label.TextScaled = true
				label.Size = UDim2.fromScale(1, 1)
				label.Text = (player.DisplayName == player.Name) and `@{player.Name}`
					or `{player.DisplayName}\n@{player.Name}`
				label.Parent = billboard
				billboard.Parent = playerRoot

				local playerCleanup
				local function cleanLink()
					if cleanup[player] == playerCleanup then
						cleanup[player] = nil
					end
					_K.Flux.dispose(playerCleanup)
				end
				playerCleanup = {
					billboard,
					player:GetPropertyChangedSignal("TeamColor"):Connect(function()
						beam.Color = ColorSequence.new(player.TeamColor.Color)
						label.TextColor3 = player.TeamColor.Color
					end),
					billboard.Destroying:Once(cleanLink),
				}
				if localPlayer then
					table.insert(playerCleanup, localPlayer.CharacterRemoving:Connect(cleanLink))
				end
				cleanup[player] = playerCleanup

				task.spawn(function()
					local originalLabel = label.Text
					while billboard and billboard.Parent do
						local ok, distance = pcall(function()
							return (localAttachment.WorldPosition - playerAttachment.WorldPosition).Magnitude
						end)
						if not ok then
							break
						end
						label.Text = `{originalLabel}\n[{math.round(distance)}]`
						task.wait(0.1)
					end
				end)
			end

			local _ = localPlayer.CharacterAdded:Connect(function()
				for player in persist do
					task.defer(relink, player)
				end
			end)

			local _ = _K.Service.Players.PlayerRemoving:Connect(function(player)
				active[player] = nil
				if persist[player] then
					persist[player]:Disconnect()
					persist[player] = nil
				end
				_K.Flux.dispose(watchCleanup[player])
				watchCleanup[player] = nil
				_K.Flux.dispose(cleanup[player])
				cleanup[player] = nil
			end)

			return {
				active = active,
				cleanup = cleanup,
				persist = persist,
				watchCleanup = watchCleanup,
				link = link,
			}
		end,

		runClient = function(context, players, persistent)
			persistent = if persistent == nil then true else persistent
			for _, player in players do
				context.env.active[player] = true
				context.env.link(player, persistent)
			end
		end,
	},
	{
		name = "unlink",
		aliases = { "unconnect", "untrack" },
		description = "Removes a link from one or more player(s).",
		args = {
			{
				type = "players",
				name = "Players",
				description = "The player(s) to unlink.",
				ignoreSelf = true,
			},
		},

		runClient = function(context, players)
			local linkEnv = context._K.Registry.commands.link.env
			for _, player in players do
				if linkEnv.active then
					linkEnv.active[player] = nil
				end
				local connection = linkEnv.persist[player]
				if connection then
					connection:Disconnect()
					linkEnv.persist[player] = nil
				end
				if linkEnv.watchCleanup then
					context._K.Flux.dispose(linkEnv.watchCleanup[player])
					linkEnv.watchCleanup[player] = nil
				end
				if linkEnv.cleanup then
					context._K.Flux.dispose(linkEnv.cleanup[player])
					linkEnv.cleanup[player] = nil
				end
				local playerRoot = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
				local link = playerRoot and playerRoot:FindFirstChild("_KLink")
				if link then
					link:Destroy()
				end
			end
		end,
	},
	{
		name = "watch",
		aliases = { "camera", "follow" },
		description = "Watches a player with your camera.",
		args = {
			{
				type = "player",
				name = "Player",
				description = "The player to watch.",
			},
		},

		runClient = function(context, player)
			if player.Character and player.Character:FindFirstChildOfClass("Humanoid") then
				workspace.CurrentCamera.CameraSubject = player.Character:FindFirstChildOfClass("Humanoid")
			end
		end,
	},
	{
		name = "spectate",
		aliases = { "spy", "view" },
		description = "Spectate a player's camera view.",
		args = {
			{
				type = "player",
				name = "Player",
				description = "The player to spectate.",
				ignoreSelf = true,
			},
		},

		envClient = function(_K)
			local env = {
				currentSubject = nil,
				spectateConnection = nil,
				subjectFocus = nil,
				subjectDistance = nil,
				watched = nil,
			}

			local _ = _K.Remote.Spectate:Connect(function(cframe: CFrame, distance: number)
				if env.currentSubject then
					env.subjectFocus = cframe
					env.subjectDistance = distance
				end
			end)

			local _ = _K.Remote.SpectateSubject:Connect(function(enabled: boolean)
				env.watched = enabled
			end)

			local _ = _K.Service.Players.PlayerRemoving:Connect(function(player: Player)
				if player == env.currentSubject then
					_K.Registry.commands.unspectate.env.unspectate()
				end
			end)

			local HEAD_OFFSET = Vector3.new(0, 1.5, 0)
			local R15_HEAD_OFFSET = Vector3.new(0, 1.5, 0)
			local R15_HEAD_OFFSET_NO_SCALING = Vector3.new(0, 2, 0)
			local HUMANOID_ROOT_PART_SIZE = Vector3.new(2, 2, 1)

			local function getSubjectCFrame(humanoid: Humanoid)
				if humanoid and humanoid:IsA("Humanoid") then
					local humanoidIsDead = humanoid:GetState() == Enum.HumanoidStateType.Dead

					local cameraOffset = humanoid.CameraOffset
					local followPart = humanoid.RootPart

					if humanoidIsDead then
						if humanoid.Parent and humanoid.Parent:IsA("Model") then
							followPart = humanoid.Parent:FindFirstChild("Head") or followPart
						end
					end

					if followPart and followPart:IsA("BasePart") then
						local heightOffset
						if humanoid.RigType == Enum.HumanoidRigType.R15 then
							if humanoid.AutomaticScalingEnabled then
								heightOffset = R15_HEAD_OFFSET

								local rootPart = humanoid.RootPart
								if followPart == rootPart then
									local rootPartSizeOffset = (rootPart.Size.Y - HUMANOID_ROOT_PART_SIZE.Y) / 2
									heightOffset = heightOffset + Vector3.new(0, rootPartSizeOffset, 0)
								end
							else
								heightOffset = R15_HEAD_OFFSET_NO_SCALING
							end
						else
							heightOffset = HEAD_OFFSET
						end

						if humanoidIsDead then
							heightOffset = Vector3.zero
						end

						return followPart.CFrame * CFrame.new(heightOffset + cameraOffset)
					end
				end

				return
			end

			local _ = _K.Service.Run.PreRender:Connect(function(step)
				if env.watched then
					_K.Remote.SpectateSubject:Fire(
						workspace.CurrentCamera.CFrame.Rotation + workspace.CurrentCamera.Focus.Position,
						(workspace.CurrentCamera.Focus.Position - workspace.CurrentCamera.CFrame.Position).Magnitude
					)
				end
				if env.currentSubject and env.subjectFocus then
					local subjectCFrame = getSubjectCFrame(workspace.CurrentCamera.CameraSubject)
					local cframe = if subjectCFrame
						then env.subjectFocus.Rotation + subjectCFrame.Position
						else env.subjectFocus
					workspace.CurrentCamera.CFrame = cframe * CFrame.new(0, 0, env.subjectDistance)
				end
			end)

			return env
		end,
		env = function(_K)
			local spectators = {}
			local spectateRemote = _K.Remote.Spectate
			local _ = _K.Remote.SpectateSubject:Connect(function(player: Player, cframe: CFrame, distance: number)
				if not spectators[player] or typeof(cframe) ~= "CFrame" or typeof(distance) ~= "number" then
					return
				end
				-- forwarded to the spectators' cameras, drop NaN and infinite values
				if distance ~= distance or math.abs(distance) == math.huge then
					return
				end
				for _, n in { cframe:GetComponents() } do
					if n ~= n or math.abs(n) == math.huge then
						return
					end
				end
				for _, player in spectators[player] do
					spectateRemote:Fire(player, cframe, distance)
				end
			end)

			local function spectateCleanup(context)
				local spectatorCache = spectators
				for subject, spectators in spectatorCache do
					local found = table.find(spectators, context.fromPlayer)
					if found then
						table.remove(spectators, found)
						if #spectators == 0 then
							spectatorCache[subject] = nil
							context._K.Remote.SpectateSubject:Fire(subject)
						end
					end
				end
			end

			local _ = _K.Hook.roleRemoved:Connect(function(userId: number, role: string)
				local player = _K.Service.Players:GetPlayerByUserId(userId)
				if player and not _K.Auth.hasCommand(userId, _K.Registry.commands.spectate) then
					spectateCleanup({ _K = _K, fromPlayer = player })
				end
			end)

			local _ = _K.Service.Players.PlayerRemoving:Connect(function(player: Player)
				spectateCleanup({ _K = _K, fromPlayer = player })
				if spectators[player] then
					table.clear(spectators[player])
				end
				spectators[player] = nil
			end)

			return {
				spectators = spectators,
				spectateCleanup = spectateCleanup,
			}
		end,

		runClient = function(context, player)
			context.env.currentSubject = player
			if not workspace.CurrentCamera:GetAttribute("kCameraType") then
				workspace.CurrentCamera:SetAttribute("kCameraType", workspace.CurrentCamera.CameraType)
				workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable
			end
			local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				workspace.CurrentCamera.CameraSubject = humanoid
			end
			if context.env.spectateConnection then
				context.env.spectateConnection:Disconnect()
			end
			context.env.spectateConnection = player.CharacterAdded:Connect(function(character)
				local characterHumanoid = character:FindFirstChildOfClass("Humanoid")
					or character:WaitForChild("Humanoid", 5)
				if characterHumanoid and context.env.currentSubject == player and character == player.Character then
					workspace.CurrentCamera.CameraSubject = characterHumanoid
				end
			end)
		end,
		run = function(context, player)
			if not context.fromPlayer then
				return
			end
			context.env.spectateCleanup(context)
			if not context.env.spectators[player] then
				context.env.spectators[player] = {}
			end
			context._K.Remote.SpectateSubject:Fire(player, true)
			table.insert(context.env.spectators[player], context.fromPlayer)
		end,
	},
	{
		name = "unspectate",
		aliases = { "unspy", "unwatch", "uncamera", "unfollow", "unview" },
		description = "Stop spectating.",
		args = {},

		envClient = function(_K)
			return {
				unspectate = function()
					if workspace.CurrentCamera:GetAttribute("kCameraType") then
						workspace.CurrentCamera.CameraType =
							workspace.CurrentCamera:GetAttribute("kCameraType") :: Enum.CameraType
						workspace.CurrentCamera:SetAttribute("kCameraType", nil)
					end
					local character = _K.LocalPlayer.Character
					if character then
						workspace.CurrentCamera.CameraSubject = character:FindFirstChildOfClass("Humanoid")
					end
					local env = _K.Registry.commands.spectate.env
					if env.spectateConnection then
						env.spectateConnection:Disconnect()
						env.spectateConnection = nil
					end
					env.currentSubject = nil
					env.targetCFrame = nil
				end,
			}
		end,

		runClient = function(context)
			context.env.unspectate()
		end,
		run = function(context)
			context._K.Registry.commands.spectate.env.spectateCleanup(context)
		end,
	},
	{
		name = "fly",
		description = "Enables flight for one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to give flight.",
			},
			{
				type = "number",
				name = "Speed",
				description = "The maximum flight speed, defaults to 128.",
				optional = true,
			},
			{
				type = "boolean",
				name = "Constant",
				description = "If true, flight speed is always set to maximum.",
				optional = true,
			},
		},
		env = function(_K)
			local _ = _K.Hook.roleRemoved:Connect(function(userId: number, role: string)
				local player = _K.Service.Players:GetPlayerByUserId(userId)
				if player and not _K.Auth.hasCommand(userId, _K.Registry.commands.fly) then
					player:SetAttribute("_KFly", nil)
					player:SetAttribute("_KFlyConstant", nil)
					player:SetAttribute("_KNoClip", nil)
				end
			end)
		end,
		run = function(context, players, speed, constant)
			for _, player in players do
				player:SetAttribute("_KFly", speed or 128)
				player:SetAttribute("_KFlyConstant", constant and true or nil)
				player:SetAttribute("_KNoClip", nil)
			end
		end,
	},
	{
		name = "unfly",
		description = "Disables flight for one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to remove flight from.",
			},
		},

		run = function(context, players)
			for _, player in players do
				player:SetAttribute("_KFly", nil)
				player:SetAttribute("_KFlyConstant", nil)
				player:SetAttribute("_KNoClip", nil)
			end
		end,
	},
	{
		name = "noclip",
		description = "Enables noclip for one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to noclip.",
			},
			{
				type = "boolean",
				name = "Flight",
				description = "If flight should be enabled, defaults to enabled.",
				optional = true,
			},
			{
				type = "number",
				name = "Speed",
				description = "The maximum flight speed, defaults to 128.",
				optional = true,
			},
		},
		run = function(context, players, flying: boolean?, speed: number?)
			for _, player in players do
				if not player:GetAttribute("_KDevCameraOcclusionMode") then
					player:SetAttribute("_KDevCameraOcclusionMode", player.DevCameraOcclusionMode)
					player.DevCameraOcclusionMode = Enum.DevCameraOcclusionMode.Invisicam
				end
				player:SetAttribute("_KFly", if flying == false then nil else speed or 128)
				player:SetAttribute("_KNoClip", true)
			end
		end,
	},
	{
		name = "clip",
		aliases = { "unnoclip" },
		description = "Disables noclip for one or more player(s).",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to remove noclip from.",
			},
		},

		run = function(context, players)
			for _, player in players do
				local initialCameraMode = player:GetAttribute("_KDevCameraOcclusionMode")
				if initialCameraMode then
					player.DevCameraOcclusionMode = initialCameraMode
					player:SetAttribute("_KDevCameraOcclusionMode", nil)
				end
				player:SetAttribute("_KFly", nil)
				player:SetAttribute("_KNoClip", nil)
			end
		end,
	},
	{
		name = "notrip",
		aliases = { "unnotrip" },
		description = "Prevents one or more player(s) from tripping.",
		args = {
			{
				type = "players",
				name = "Player(s)",
				description = "The player(s) to prevent from tripping.",
			},
		},
		envClient = function(_K)
			local connection
			local _ = _K.Remote.Notrip:Connect(function(enable)
				local player = _K.Service.Players.LocalPlayer
				local humanoid: Humanoid? = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
				if humanoid then
					humanoid:SetStateEnabled(Enum.HumanoidStateType.FallingDown, not enable)
					humanoid:SetStateEnabled(Enum.HumanoidStateType.Ragdoll, not enable)
					humanoid:SetStateEnabled(Enum.HumanoidStateType.GettingUp, true)
					if connection then
						connection:Disconnect()
						connection = nil
					end
					if not enable then
						return
					end
					connection = humanoid.StateChanged:Connect(
						function(old: Enum.HumanoidStateType, state: Enum.HumanoidStateType)
							if
								state == Enum.HumanoidStateType.FallingDown
								or state == Enum.HumanoidStateType.Ragdoll
							then
								humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
							end
						end
					)
				end
			end)
		end,
		env = function(_K)
			return { remote = _K.Remote.Notrip }
		end,
		run = function(context, players: { Player })
			for _, player in players do
				context.env.remote:Fire(player, not context.undo)
			end
		end,
	},
	{
		name = "xray",
		aliases = { "wallhack", "walls", "unxray", "unwallhack", "unwalls" },
		description = "Show players through walls.",
		args = {
			{
				type = "color",
				name = "FillColor",
				description = "The fill color of the xray.",
				optional = true,
			},
			{
				type = "color",
				name = "OutlineColor",
				description = "The outline color of the xray.",
				optional = true,
			},
		},
		envClient = function(_K)
			local xray = _K.Flux.signal(false)
			local xrayModel = _K.Flux.new "Model" {
				Name = "_K_XRay",
			}
			local highlight = _K.Flux.new "Highlight" {
				Parent = xrayModel,
				Name = "_Kxray",
				Enabled = xray,
				FillColor = Color3.new(),
			}

			local characterCleanup = {}
			local function cleanup(character)
				_K.Flux.dispose(characterCleanup[character])
				characterCleanup[character] = nil
			end

			local function xrayCharacter(character: Model)
				local oldParent = character.Parent
				if not characterCleanup[character] then
					characterCleanup[character] = {}
				end
				if xray:peek() then
					character.Parent = xrayModel
				end
				local xrayEff = _K.Flux.effect(_K.Flux.on(xray, function(value)
					character.Parent = if value then xrayModel else oldParent
				end, true))
				xrayEff:get()
				table.insert(characterCleanup[character], xrayEff)
				table.insert(
					characterCleanup[character],
					character:GetPropertyChangedSignal("Parent"):Connect(function()
						if character.Parent ~= xrayModel then
							oldParent = character.Parent
						end
					end)
				)
			end

			local playerCleanup = {}

			local function xrayPlayer(player: Player)
				if player == _K.LocalPlayer then
					return
				end
				local connections = {}
				playerCleanup[player] = connections
				table.insert(connections, player.CharacterAdded:Connect(xrayCharacter))
				table.insert(connections, player.CharacterRemoving:Connect(cleanup))
				if player.Character then
					xrayCharacter(player.Character)
				end
			end

			_K.Util.SafePlayerAdded(xrayPlayer)
			local _ = _K.Service.Players.PlayerRemoving:Connect(function(player)
				if playerCleanup[player] then
					_K.Flux.dispose(playerCleanup[player])
					playerCleanup[player] = nil
				end
			end)

			return {
				xray = xray,
				xrayModel = xrayModel,
				highlight = highlight,
			}
		end,

		runClient = function(context, fillColor: Color3?, outlineColor: Color3?)
			context.env.xray(if context.undo then false else true)
			-- move characters back out of xrayModel before it leaves workspace
			context._K.Flux.flush()
			context.env.xrayModel.Parent = if context.undo then nil else workspace
			context.env.highlight.FillColor = fillColor or Color3.new(0, 1, 1)
			context.env.highlight.OutlineColor = outlineColor or Color3.new(1, 1, 1)
		end,
	},
	{
		name = "whois",
		aliases = { "userinfo" },
		description = "Displays detailed information about a player.",
		credit = {
			"Realistic @iiRealistic_Dev",
			"Kohl @Scripth",
		},
		group = "moderation",
		args = {
			{
				type = "player",
				name = "Player",
				description = "The player to get information about.",
				shouldRequest = true,
			},
		},
		run = function(context, player: Player)
			local showfpsCommand = context._K.Registry.commands.showfps
			local rawFps = if showfpsCommand
					and showfpsCommand.env
					and showfpsCommand.env.getFPS
				then showfpsCommand.env.getFPS(player)
				else 0
			local fps = math.clamp(math.round(rawFps), 0, 999)
			local ping = math.min(9999, math.ceil(player:GetNetworkPing() * 1000))
			local teamColor = player.Team and "#" .. player.Team.TeamColor.Color:ToHex() or "#16a085"
			local okLocale, locale = pcall(
				context._K.Service.LocalizationService.GetCountryRegionForPlayerAsync,
				context._K.Service.LocalizationService,
				player
			)
			if not okLocale or type(locale) ~= "string" then
				locale = ""
			end
			-- the server leaves these unset when a client sends a value it doesn't accept
			local platform = player:GetAttribute("_KPlatform")
			local sessionStart = player:GetAttribute("_KSessionStart")
			local platformEmoji = {
				Console = "🎮",
				Mobile = "📱",
				PC = "🖥️",
				VR = "🥽",
			}

			local escapeRichText = context._K.Util.String.escapeRichText

			-- stylua: ignore
			local info = {
				`<b>Account Age:</b> {context._K.Util.Time.readable(player.AccountAge * 86400) or "?"}`,
				`<b>FPS:</b> {fps}   <b>Ping:</b> {ping} ms   <b>Locale:</b> {context._K.Util.String.toFlag(locale)} {locale}`,
				`<b>Muted:</b> {if context._K.Data.muted[player.UserId] then "✅" else "❌"}\t<b>Verified:</b> {if player:IsVerified() then "✅" else "❌"}`,
				`<b>Platform:</b> {if platform then `{platformEmoji[platform]} {platform}` else "?"}`,
				`<b>Session:</b> {if sessionStart then context._K.Util.Time.readable(workspace:GetServerTimeNow() - sessionStart) else "?"}`,
				`<b>Team:</b> <font color="{teamColor}">{escapeRichText(player.Team and player.Team.Name or "None")}</font>`,
				`<b>UserId:</b> {player.UserId}`,
			}

			if (player:GetAttribute("_KIdleTime") or 0) > 0 then
				table.insert(info, `<b>Idle Time:</b> {player:GetAttribute("_KIdleTime")}`)
			end

			if player.FollowUserId > 0 then
				local followInfo = context._K.Util.getUserInfo(player.FollowUserId)
				local displayName = if followInfo.DisplayName ~= followInfo.Username
					then " " .. escapeRichText(followInfo.DisplayName)
					else ""
				table.insert(info, `<b>Joined:</b>{displayName} @{escapeRichText(followInfo.Username)}`)
			end

			local joinedBy = {}
			for _, v in context._K.Service.Players:GetPlayers() do
				if v.FollowUserId == player.UserId then
					local displayName = if v.DisplayName ~= v.Name then escapeRichText(v.DisplayName) .. " " else ""
					table.insert(joinedBy, `{displayName}@{escapeRichText(v.Name)}`)
				end
			end
			if #joinedBy > 0 then
				table.insert(info, `<b>Joined them:</b> {table.concat(joinedBy, ", ")}`)
			end

			table.sort(info)

			context._K.Remote.Notify:Fire(context.fromPlayer, {
				Text = table.concat(info, "\n"),
				From = player.UserId,
			})
		end,
	},
	{
		name = "grouprank",
		aliases = { "grouprole" },
		description = "Gets a player's rank and role in a group.",
		args = {
			{
				type = "player",
				name = "Player",
				description = "The player to check.",
			},
			{
				type = "integer",
				name = "GroupId",
				description = "The group to check against.",
			},
		},

		runClient = function(context, player: Player, groupId: number)
			local info = context._K.Service.Group:GetRolesInGroupAsync(player.UserId, groupId)
			-- show the highest held role, the list isn't ordered by Rank
			local role
			for _, held in if info and info.Roles then info.Roles else {} do
				if not role or held.Rank > role.Rank then
					role = held
				end
			end
			context._K.Notify({
				From = player.UserId,
				Text = `<b>Group Rank:</b> [{if role then role.Rank else 0}] {if role then role.Name else "Guest"}`,
			})
		end,
	},
	{
		name = "playercount",
		aliases = { "plrcount", "countplayers", "countplrs" },
		description = "Counts the number of players in-game.",
		runClient = function(context)
			context._K.Notify({
				Text = `<b>Player Count:</b> {#context._K.Service.Players:GetPlayers()}`,
			})
		end,
	},

	{
		name = "tts",
		aliases = { "speak" },
		description = "Plays text to speech audio.",
		args = {
			{
				type = "voiceId",
				name = "Voice",
				description = "The voice to speak in.",
				optional = true,
			},
			{
				type = "chatString",
				name = "Text",
				description = "The text to speak.",
			},
		},

		envClient = function(_K)
			_K.Registry.registerType("voiceId", _K.Registry.makeEnumType("voiceId", VOICE_IDS))

			-- speech is built locally from the text filtered through TextChatService
			_K.Chat.onMessage("tts", function(text: string, _from: number, voiceId: number?)
				local stripped =
					_K.Util.String.trim(_K.Util.String.unescapeRichText((string.gsub(text, "<[^>]*>", ""))))
				if stripped == "" then
					return
				end

				local audioTextToSpeech: AudioTextToSpeech = Instance.new("AudioTextToSpeech")
				-- speak the words, not the restored rich text tags
				audioTextToSpeech.Text = stripped
				audioTextToSpeech.VoiceId = tostring(tonumber(voiceId) or 1)
				audioTextToSpeech.Parent = workspace

				local deviceOutput = Instance.new("AudioDeviceOutput")
				deviceOutput.Parent = workspace

				local wire = Instance.new("Wire")
				wire.Parent = workspace

				wire.SourceInstance = audioTextToSpeech
				wire.TargetInstance = deviceOutput

				local cleaned = false
				local function cleanup()
					if cleaned then
						return
					end
					cleaned = true
					pcall(audioTextToSpeech.Unload, audioTextToSpeech)
					audioTextToSpeech:Destroy()
					deviceOutput:Destroy()
					wire:Destroy()
				end

				local ok, status = pcall(audioTextToSpeech.LoadAsync, audioTextToSpeech)
				if ok and status == Enum.AssetFetchStatus.Success then
					audioTextToSpeech.Ended:Once(cleanup)
					task.delay(30, cleanup)
					local okPlay = pcall(audioTextToSpeech.Play, audioTextToSpeech)
					if not okPlay then
						cleanup()
					end
				else
					cleanup()
				end
			end)
		end,
		env = function(_K)
			_K.Registry.registerType("voiceId", _K.Registry.makeEnumType("voiceId", VOICE_IDS))
		end,
		run = function(context, voice: string?, text: string)
			local voiceId = table.find(VOICE_IDS, voice or "British male")
			return select(2, context._K.Chat.send(context, "tts", text, nil, voiceId))
		end,
	},
	{
		name = "play",
		aliases = { "music", "sound", "audio" },
		description = "Plays a sound.",
		args = {
			{
				type = "integer",
				name = "AssetId",
				description = "The asset identifier of the sound.",
			},
		},

		env = function(_K)
			return { playing = nil, audioCache = {} }
		end,
		run = function(context, assetId)
			if assetId <= 0 then
				return "Invalid audio asset."
			end
			local isAudio = context.env.audioCache[assetId]
			if isAudio == nil then
				local marketplace = context._K.Service.Marketplace
				local ok, info = pcall(marketplace.GetProductInfoAsync, marketplace, assetId)
				if ok and type(info) == "table" and info.AssetTypeId ~= nil then
					isAudio = info.AssetTypeId == Enum.AssetType.Audio.Value
					context.env.audioCache[assetId] = isAudio
				end
			end
			if not isAudio then
				return "Invalid audio asset."
			end

			if context.env.playing then
				context.env.playing:Stop()
				context.env.playing:Destroy()
			end

			local sound = Instance.new("Sound")
			context.env.playing = sound
			sound.Name = "_KPlaySound"
			sound.SoundId = "rbxassetid://" .. assetId
			sound.Looped = true
			sound.Parent = workspace
			sound:Play()
			return
		end,
	},
	{
		name = "pause",
		aliases = {},
		description = "Pauses the current sound.",
		args = {},

		run = function(context)
			local playingSound = context._K.Registry.commands.play.env.playing
			if playingSound then
				playingSound:Pause()
			end
		end,
	},
	{
		name = "resume",
		aliases = {},
		description = "Resumes the current sound.",
		args = {},

		run = function(context)
			local playingSound = context._K.Registry.commands.play.env.playing
			if playingSound then
				playingSound:Resume()
			end
		end,
	},
	{
		name = "stop",
		aliases = { "stopmusic" },
		description = "Stops the currently playing sound.",
		args = {},

		run = function(context)
			local playingSound = context._K.Registry.commands.play.env.playing
			if playingSound then
				playingSound:Stop()
				playingSound:Destroy()
			end
		end,
	},
	{
		name = "pitch",
		aliases = {},
		description = "Changes the pitch of the currently playing sound.",
		args = {
			{
				type = "number",
				name = "Value",
				description = "The pitch value.",
			},
		},

		run = function(context, pitch)
			local playingSound = context._K.Registry.commands.play.env.playing
			if playingSound then
				playingSound.Pitch = pitch
			end
		end,
	},
	{
		name = "volume",
		aliases = {},
		description = "Changes the volume of the currently playing sound.",
		args = {
			{
				type = "number",
				name = "Value",
				description = "The volume value.",
			},
		},

		run = function(context, volume)
			local playingSound = context._K.Registry.commands.play.env.playing
			if playingSound then
				playingSound.Volume = volume
			end
		end,
	},
}
