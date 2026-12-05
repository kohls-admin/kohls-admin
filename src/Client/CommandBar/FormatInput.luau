local FormatInput = {}

function FormatInput.create(_K: any)
	local updatingInputs: { [any]: boolean } = {}
	return function(input: any)
		if updatingInputs[input] then
			return
		end
		updatingInputs[input] = true

		local prefix = _K.getCommandPrefix()
		local prefixLen = #prefix
		local text = input._input.Text

		-- prepend prefix
		if string.find(text, prefix, 1, true) ~= 1 then
			input._input.CursorPosition += prefixLen
			text = prefix .. text
			input:SetValue(text)
			input._input.CursorPosition += prefixLen
		end

		-- trim whitespace after prefix
		local trimmed = prefix .. _K.Util.String.trimStart(string.sub(text, prefixLen + 1))
		if trimmed ~= input._input.Text then
			text = trimmed
			input:SetValue(trimmed)
		end

		if text ~= prefix then
			-- remove duplicate starting prefix
			if not string.find(prefix, "^%w") and string.find(text, prefix, prefixLen + 1, true) == prefixLen + 1 then
				text = string.sub(text, prefixLen + 1)
				input:SetValue(text)
			else
				input.DisplayText(_K.Util.String.escapeRichText(text), true)
			end
		else
			input.DisplayText(_K.Util.String.escapeRichText(text), true)
		end

		updatingInputs[input] = nil
	end
end

return FormatInput
