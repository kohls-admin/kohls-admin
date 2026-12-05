--[[
	Delivers admin messages (hints, messages, notifications, private messages, votes, text to speech and announcements)
	to the admin UI of each recipient, as text the server filtered for broadcast.
	https://create.roblox.com/docs/chat/guidelines

	TextService filters all user-authored text for broadcast. Multi-user text surfaces enforce a shared 60-second
	per-sender cooldown before calling TextService:FilterStringAsync (matching Roblox's temporary text limits guidance),
	while one-way developer-set text (Studio, solo servers, or a sole restricted admin/creator with no other text-capable
	players) and identical cached moderation reasons avoid unnecessary lockouts.
	Nothing goes through TextChannels: with platform-integrated chat, scripts can't send or read chat text.
	https://create.roblox.com/docs/chat/platform-integrated-chat
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")

local Auth = require(script.Parent:WaitForChild("Auth"))
local Data = require(script.Parent.Data:WaitForChild("Defaults"))
local Hook = require(script.Parent:WaitForChild("Hook"))
local Registry = require(script.Parent:WaitForChild("Registry"))
local Util = require(script.Parent:WaitForChild("Util"))
local Remote = Util.Remote

local COOLDOWN = 60
local FREE_TEXT_TYPES = {
	string = true,
	strings = true,
	rawString = true,
	rawStrings = true,
	chatString = true,
	stringGreedy = true,
}

--- @class Chat
local Chat = {
	COOLDOWN = COOLDOWN,
}

local cooldowns: { [string]: number } = {}
local reasonCache: { [number]: { raw: string, filtered: string, expiresAt: number } } = {}

local freeTextCommandsCache: { any }? = nil

local function getFreeTextCommands(): { any }
	if freeTextCommandsCache then
		return freeTextCommandsCache
	end
	local list = {}
	for _, command in Registry.commandsList do
		-- `time` parses HH:MM:SS numbers and never displays user text
		if command.name == "time" or type(command.args) ~= "table" then
			continue
		end
		for _, arg in command.args do
			local argType = arg and arg.type
			if type(argType) == "string" then
				local typeDef = Registry.types[argType]
				if (typeDef and typeDef.freeText) or FREE_TEXT_TYPES[argType] then
					table.insert(list, command)
					break
				end
			end
		end
	end
	freeTextCommandsCache = list
	return list
end

local _ = Hook.commandRegistered:Connect(function()
	freeTextCommandsCache = nil
end)

if RunService:IsServer() then
	local _ = Players.PlayerRemoving:Connect(function(player)
		reasonCache[player.UserId] = nil
	end)
end

--- Reserves a rate-limit slot before filtering; returns `(errorMessage, nil)` on cooldown or `(nil, token)` on success
function Chat.reserveCooldown(userId: number, key: string?, seconds: number?): (string?, number?)
	local id = `{key or "text"}:{userId}`
	local duration = seconds or COOLDOWN
	local now = os.clock()
	local last = cooldowns[id]
	if last and now - last < duration then
		return `Wait {math.ceil(duration - (now - last))}s before using this again.`, nil
	end
	cooldowns[id] = now
	task.delay(duration, function()
		if cooldowns[id] == now then
			cooldowns[id] = nil
		end
	end)
	return nil, now
end

--- Refunds a reserved cooldown token when filtering fails before any text is displayed
function Chat.refundCooldown(userId: number, token: number?, key: string?)
	if not token then
		return
	end
	local id = `{key or "text"}:{userId}`
	if cooldowns[id] == token then
		cooldowns[id] = nil
	end
end

--- Rate limits user-editable text shown to other users, returns a message while cooling down
function Chat.cooldown(userId: number, key: string?, seconds: number?): string?
	local err = Chat.reserveCooldown(userId, key, seconds)
	return err
end

--- Lists the prefixes that can start a chat command alias: single characters that aren't letters, digits or spaces
function Chat.commandPrefixes(prefixes: { string }?): { string }
	local list, candidates: { string } = {}, prefixes or {}
	for _, prefix in candidates do
		if
			type(prefix) == "string"
			and utf8.len(prefix) == 1
			and not string.find(prefix, "[%w%s]")
			and not table.find(list, prefix)
		then
			table.insert(list, prefix)
		end
	end
	return list
end

local function canUserChat(userId: number): boolean
	if RunService:IsStudio() and Auth.hasRestrictedRole(userId) then
		return true
	end
	local ok, canChat = pcall(TextChatService.CanUserChatAsync, TextChatService, userId)
	return ok and canChat == true
end

Chat.canUserChat = canUserChat

local function canUsersChat(fromUserId: number, toUserId: number): boolean
	if fromUserId == toUserId or (RunService:IsStudio() and Auth.hasRestrictedRole(fromUserId)) then
		return true
	end
	local ok, canChat = pcall(TextChatService.CanUsersChatAsync, TextChatService, fromUserId, toUserId)
	return ok and canChat == true
end

Chat.canUsersChat = canUsersChat

local function roleCanSendFreeText(roleId: string): boolean
	local resolved = Auth.resolveRoleId(roleId, true)
	local roles = Data.roles or Data.defaultRoles
	local role = resolved and roles and roles[resolved]
	if not role then
		return false
	end
	if role.permissions and (role.permissions.admin or role.permissions.settings) then
		return true
	end
	if #Registry.commandsList == 0 then
		return role.permissions ~= nil
			and (role.permissions.targetOthers == true or role.permissions.serverlogs == true)
	end
	for _, command in getFreeTextCommands() do
		if Auth.roleCanUseCommand(resolved :: string, command) then
			return true
		end
	end
	return false
end

--- Returns true when `userId` can run any free-text command or edit settings
function Chat.canSendFreeText(userId: number): boolean
	if userId == Data.creatorId or Auth.hasPermission(userId, "admin") or Auth.hasPermission(userId, "settings") then
		return true
	end
	if #Registry.commandsList == 0 then
		return Auth.hasRestrictedRole(userId)
			or Auth.hasPermission(userId, "targetOthers")
			or Auth.hasPermission(userId, "serverlogs")
	end
	for _, command in getFreeTextCommands() do
		if Auth.hasCommand(userId, command) then
			return true
		end
	end
	return false
end

--- Returns true when server-local text from `userId` cannot form a two-way conversation (Studio, solo server, or sole restricted admin/creator)
function Chat.isOneWayInServer(userId: number): boolean
	if RunService:IsStudio() then
		return true
	end
	local hasOther = false
	for _, player in Players:GetPlayers() do
		if player.UserId ~= userId then
			hasOther = true
			break
		end
	end
	if not hasOther then
		return true
	end
	if not Auth.hasRestrictedRole(userId) then
		return false
	end
	for _, player in Players:GetPlayers() do
		if player.UserId ~= userId and Chat.canSendFreeText(player.UserId) then
			return false
		end
	end
	return true
end

--- Returns true when cross-server text from `userId` is strictly one-way (Studio, or sole Creator with no other text-capable roles configured)
function Chat.isOneWayCrossServer(userId: number): boolean
	if RunService:IsStudio() then
		return true
	end
	if userId ~= Data.creatorId then
		return false
	end
	if not Data.SEPARATE_DATASTORE and Data.canSave == nil then
		return false
	end
	if roleCanSendFreeText("everyone") then
		return false
	end
	if Data.settings.vip and roleCanSendFreeText("vip") then
		return false
	end
	if type(Data.settings.freeAdmin) == "table" then
		for _, roleId in Data.settings.freeAdmin :: { string } do
			if roleCanSendFreeText(roleId) then
				return false
			end
		end
	end
	if type(Data.friendRoles) == "table" then
		for _, roleId in Data.friendRoles :: { string } do
			if roleCanSendFreeText(roleId) then
				return false
			end
		end
	end
	for _, source in { Data.async.asset, Data.async.gamepass, Data.async.subscription } do
		for _, roleIds in source do
			if type(roleIds) == "table" then
				for _, roleId in roleIds do
					if roleCanSendFreeText(roleId) then
						return false
					end
				end
			end
		end
	end
	for _, rules in Data.async.group do
		if type(rules) == "table" then
			for _, rule in if type(rules.roles) == "table" then { rules } else rules do
				if type(rule) == "table" and type(rule.roles) == "table" then
					for _, roleId in rule.roles do
						if roleCanSendFreeText(roleId) then
							return false
						end
					end
				end
			end
		end
	end
	local creatorKey = tostring(userId)
	for key, member in Data.members do
		if key ~= creatorKey and type(member) == "table" and type(member.roles) == "table" then
			for _, roleId in member.roles do
				if roleCanSendFreeText(roleId) then
					return false
				end
			end
		end
	end
	for _, player in Players:GetPlayers() do
		if player.UserId ~= userId and Chat.canSendFreeText(player.UserId) then
			return false
		end
	end
	return true
end

--- Filters one or more strings for broadcast in a single TextService:FilterStringAsync call
function Chat.filterBatch(userId: number, texts: { string }): (boolean, { string } | string)
	if #texts == 0 then
		return true, {}
	end
	if #texts == 1 then
		local ok, filterResult = Util.String.filterResult(texts[1], userId, Enum.TextFilterContext.PublicChat)
		if not ok then
			return false, "Message could not be filtered"
		end
		local okBroadcast, filtered =
			pcall((filterResult :: TextFilterResult).GetNonChatStringForBroadcastAsync, filterResult)
		if not okBroadcast or type(filtered) ~= "string" then
			return false, "Message could not be filtered"
		end
		return true, { filtered }
	end

	local sanitized = table.create(#texts)
	for i, item in texts do
		sanitized[i] = string.gsub(item, "[\r\n]+", " ")
	end
	local ok, filterResult =
		Util.String.filterResult(table.concat(sanitized, "\n"), userId, Enum.TextFilterContext.PublicChat)
	if not ok then
		return false, "Message could not be filtered"
	end
	local okBroadcast, filtered =
		pcall((filterResult :: TextFilterResult).GetNonChatStringForBroadcastAsync, filterResult)
	if not okBroadcast or type(filtered) ~= "string" then
		return false, "Message could not be filtered"
	end

	local parts = string.split(filtered, "\n")
	if #parts == #texts then
		return true, parts
	end

	-- fail closed without extra FilterStringAsync calls if the filter altered line boundaries
	local fallback = table.create(#texts)
	for i, item in sanitized do
		fallback[i] = string.rep("#", math.max(1, utf8.len(item) or #item))
	end
	return true, fallback
end

--- Gates user text shown to everyone behind the shared 60s cooldown when multi-user conversation is possible
function Chat.limitBroadcast(userId: number, _roleError: string?, crossServer: boolean?): (string?, number?)
	local isOneWay = if crossServer == false then Chat.isOneWayInServer(userId) else Chat.isOneWayCrossServer(userId)
	if isOneWay then
		return nil, nil
	end
	return Chat.reserveCooldown(userId)
end

--- Reserves the shared broadcast cooldown (if needed), filters texts in one batch, and refunds cooldown on failure
function Chat.filterBroadcast(
	userId: number,
	texts: { string },
	crossServer: boolean?
): (boolean, { string } | string, number?)
	local err, token = Chat.limitBroadcast(userId, nil, crossServer)
	if err then
		return false, err, nil
	end
	local ok, result = Chat.filterBatch(userId, texts)
	if not ok then
		Chat.refundCooldown(userId, token)
		return false, result, nil
	end
	return true, result, token
end

-- rich text tags that may be restored in filtered text
local SIMPLE_TAGS = { b = true, i = true, u = true, s = true, sc = true, uc = true }
local FONT_SIZE_MIN, FONT_SIZE_MAX = 8, 40

local function validFontAttribute(name: string, value: string, compact: boolean?): string?
	if name == "color" then
		if string.find(value, "^#%x%x%x%x%x%x$") or string.find(value, "^#%x%x%x$") then
			return value
		end
		local r, g, b = string.match(value, "^rgb%(%s*(%d+)%s*,%s*(%d+)%s*,%s*(%d+)%s*%)$")
		if r and tonumber(r) <= 255 and tonumber(g) <= 255 and tonumber(b) <= 255 then
			return `rgb({r},{g},{b})`
		end
	elseif name == "transparency" then
		local n = tonumber(value)
		if n and n >= 0 and n <= 1 then
			return tostring(n)
		end
	elseif name == "size" then
		local n = tonumber(value)
		if n then
			-- dropped in the chat window, where it would stretch the line
			return if compact then "" else tostring(math.clamp(math.floor(n), FONT_SIZE_MIN, FONT_SIZE_MAX))
		end
	end
	return nil
end

-- returns the restored tag, its name and whether it opens (true), closes (false) or stands alone (nil)
local function restoreTag(inner: string, compact: boolean?): (string?, string?, boolean?)
	inner = string.gsub(string.gsub(inner, "&quot;", '"'), "&apos;", "'")
	local closing, name = string.match(inner, "^%s*(/?)%s*(%a+)%s*$")
	name = name and string.lower(name)
	if name and SIMPLE_TAGS[name] then
		return `<{closing}{name}>`, name, closing == ""
	elseif name == "font" and closing == "/" then
		return "</font>", name, false
	elseif name == "font" and closing == "" then
		return nil, "escaped_font", true
	elseif (name == "br" and closing == "") or string.match(inner, "^%s*[bB][rR]%s*/%s*$") then
		return if compact then " " else "<br />", nil, nil
	end

	local attributes = string.match(inner, "^%s*[fF][oO][nN][tT]%s+(.-)%s*$")
	if not attributes or attributes == "" then
		return nil
	end
	local parts, seen = {}, {}
	local pos, len = 1, #attributes
	while pos <= len do
		local wsStart, wsEnd = string.find(attributes, "^%s+", pos)
		if wsStart then
			pos = (wsEnd :: number) + 1
			if pos > len then
				break
			end
		elseif pos > 1 then
			return nil, "escaped_font", true
		end

		local key, value, nextPos = string.match(attributes, '^([%a]+)%s*=%s*"([^"]*)"()', pos)
		if not key then
			key, value, nextPos = string.match(attributes, "^([%a]+)%s*=%s*'([^']*)'()", pos)
		end
		if not key then
			key, value, nextPos = string.match(attributes, "^([%a]+)%s*=%s*([^\"'%s]+)()", pos)
		end
		if not key or not nextPos then
			return nil, "escaped_font", true
		end
		key = string.lower(key)
		if seen[key] then
			return nil, "escaped_font", true
		end
		seen[key] = true
		local valid = validFontAttribute(key, value :: string, compact)
		if not valid then
			return nil, "escaped_font", true
		end
		if valid ~= "" then
			table.insert(parts, `{key}="{valid}"`)
		end
		pos = nextPos :: number
	end
	if #parts == 0 then
		table.insert(parts, 'transparency="0"') -- every attribute was dropped, keep the pair balanced
	end
	return `<font {table.concat(parts, " ")}>`, "font", true
end

--[=[
	Restores a safe subset of rich text in text that TextChatService filtered and escaped: b, i, u, s, sc, uc, br,
	and font with color, transparency and a clamped size. Anything else stays escaped and shows literally.
	`compact` is for the chat window and bubbles: font size is dropped and line breaks become spaces.
	Unbalanced tags would break rich text parsing, so the text is returned unchanged when they don't pair up.
]=]
function Chat.restoreRichText(text: string, compact: boolean?): string
	local stack, balanced = {}, true
	local restored = string.gsub(text, "(&lt;(.-)&gt;)", function(...: string): string
		local escaped, inner = ...
		-- a stray "<" earlier pairs with this ">", only the last "<" can open a tag
		local before, after = string.match(inner, "^(.*)&lt;(.*)$")
		local prefix = if before then "&lt;" .. before else ""
		inner = after or inner

		local tag, name, opens = restoreTag(inner, compact)
		if not tag then
			if name == "escaped_font" then
				table.insert(stack, "escaped_font")
			end
			return escaped
		elseif opens == true then
			table.insert(stack, name)
		elseif opens == false then
			if name == "font" and stack[#stack] == "escaped_font" then
				table.remove(stack)
				return prefix .. "&lt;/font&gt;"
			end
			if stack[#stack] ~= name then
				balanced = false
			end
			table.remove(stack)
		end
		return prefix .. tag
	end)
	if not balanced or #stack > 0 then
		return text
	end
	return restored
end

if RunService:IsServer() then
	-- create the lazy remote now, clients connect to it on start
	local _ = Remote.ChatSystem

	--[=[
		Sends a message of `kind` to everyone in the server, or only to `targets`, through Remote.ChatSystem to the
		admin UI. Returns the message id and, after a nil error, the players it reached; or nil and an error message.

		Multi-user messages reserve the shared 60s cooldown before calling TextService:FilterStringAsync (refunding on
		service error), while one-way developer-set messages still filter without the 60s lockout.

		Global and pre-filtered messages were already rate limited and filtered, so here they are delivered directly.
	]=]
	function Chat.send(
		context: any,
		kind: string,
		text: string,
		targets: { Player }?,
		data: any?
	): (string?, string?, { Player }?)
		local recipients = targets or Players:GetPlayers()
		local from, escaped
		if context.global or context.preFiltered then
			from = context.from
			escaped = Util.String.escapeRichText(text)
		else
			local sender = context.fromPlayer or (context.from and Players:GetPlayerByUserId(context.from))
			if not (sender and sender.Parent) then
				return nil, "Message commands must be run by a player in this server."
			end
			from = sender.UserId

			local reachesOther = false
			for _, player in recipients do
				if player ~= sender then
					reachesOther = true
					break
				end
			end

			local token: number? = nil
			if reachesOther and not Chat.isOneWayInServer(from) then
				local err
				err, token = Chat.reserveCooldown(from)
				if err then
					return nil, err
				end
			end

			local okFilter, filteredList = Chat.filterBatch(from, { text })
			if not okFilter then
				Chat.refundCooldown(from, token)
				return nil, "Message could not be filtered"
			end
			local filtered = (filteredList :: { string })[1]

			escaped = Util.String.escapeRichText(filtered)
			for _, arg in context.args or {} do
				if
					arg.rawType
					and arg.rawType.freeText
					and (arg.rawArg == text or Util.String.stripQuotes(arg.rawArg) == text)
				then
					arg.parsedArgs = { filtered }
					arg.filtered = true
					if reachesOther then
						arg.redactLog = false
					end
				end
			end
		end

		local id = HttpService:GenerateGUID(false)
		for _, player in recipients do
			Remote.ChatSystem:Fire(player, kind, escaped, from, data, id)
		end
		return id, nil, recipients
	end

	--[=[
		Filters and rate limits a free-text reason (ban, kick, shutdown) that other users see.
		Reuses a cached filtered reason for identical repeated reasons within the cooldown window (0 extra
		FilterStringAsync calls), reserves cooldown before filtering when multi-user conversation is possible,
		and returns the filtered reason or nil (notifying the player while cooling down).
	]=]
	function Chat.limitReason(userId: number, reason: string?, crossServer: boolean?): string?
		if type(reason) ~= "string" or reason == "" then
			return nil
		end
		local now = os.clock()
		local cached = reasonCache[userId]
		if cached and now < cached.expiresAt and cached.raw == reason then
			return cached.filtered
		end

		local isOneWay = if crossServer then Chat.isOneWayCrossServer(userId) else Chat.isOneWayInServer(userId)
		local token: number? = nil
		if not isOneWay then
			local err
			err, token = Chat.reserveCooldown(userId)
			if err then
				local player = Players:GetPlayerByUserId(userId)
				if player then
					Remote.Notify:Fire(player, { Text = `<b>Reason removed:</b> {err}` })
				end
				return nil
			end
		end

		local ok, filteredList = Chat.filterBatch(userId, { reason })
		if not ok then
			Chat.refundCooldown(userId, token)
			return nil
		end
		local filtered = (filteredList :: { string })[1]
		reasonCache[userId] = {
			raw = reason,
			filtered = filtered,
			expiresAt = os.clock() + COOLDOWN,
		}
		return filtered
	end
else
	local handlers = {}
	local received = {}
	local waiting: { [string]: { thread } } = {}

	--- Registers the client handler for a message kind, called with the filtered text, sender UserId, data and id
	function Chat.onMessage(kind: string, callback: (text: string, from: number, data: any, id: string) -> ())
		handlers[kind] = callback
	end

	local pinned: string? = nil
	local shownPins: { [string]: true } = {}

	--[=[
		Tracks the pinned announcement ({ text, from, duration, id }) shown on this client. It arrives through
		settings and "announce" messages, so returns true only when it changed and should show. Each pin gets
		a new id and shows once, so pinning the same text again still shows while a late settings sync of a
		cleared or replaced pin doesn't. Pins saved without an id show when they differ from the last one.
		Anything else clears it.
	]=]
	function Chat.pinAnnouncement(announcement: any): boolean
		if type(announcement) ~= "table" or type(announcement[1]) ~= "string" then
			pinned = nil
			return false
		end
		local id = announcement[4]
		if type(id) == "string" then
			if shownPins[id] then
				return false
			end
			shownPins[id] = true
			pinned = id
			return true
		end
		local key = `{announcement[2]}\0{announcement[1]}`
		if key == pinned then
			return false
		end
		pinned = key
		return true
	end

	--- Waits for the filtered text of a message by id, or nil when it doesn't arrive in time
	function Chat.waitForMessage(id: string, timeout: number?): string?
		if received[id] then
			return received[id]
		end
		local thread = coroutine.running()
		local threads = waiting[id] or {}
		waiting[id] = threads
		table.insert(threads, thread)
		local timedOut = false
		local timer = task.delay(timeout or 10, function()
			timedOut = true
			local index = table.find(threads, thread)
			if index then
				table.remove(threads, index)
				if #threads == 0 and waiting[id] == threads then
					waiting[id] = nil
				end
				task.spawn(thread, nil)
			end
		end)
		local text = coroutine.yield()
		if not timedOut then
			task.cancel(timer)
		end
		return text
	end

	local function dispatch(kind: string, text: string, from: number, data: any, id: string)
		if received[id] then
			return
		end
		received[id] = text
		task.delay(30, function()
			received[id] = nil
		end)
		local threads = waiting[id]
		if threads then
			waiting[id] = nil
			for _, thread in threads do
				task.spawn(thread, text)
			end
		end

		local handler = handlers[kind]
		if handler then
			task.spawn(handler, text, from, data, id)
		end
	end

	local _ = Remote.ChatSystem:Connect(function(kind: string, text: string, from: number, data: any, id: string)
		dispatch(kind, Chat.restoreRichText(text), from, data, id)
	end)
end

return Chat
