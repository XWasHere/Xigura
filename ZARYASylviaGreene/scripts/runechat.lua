-- zarya runechat v1
-- xwashere
--
-- cool figura runechat loosely based off of the original MECONTROLLER runechat script.
-- not finished. needs support for custom fonts and multiple messages, but i cant slop
-- all that together in two hours.
--
-- stackoverflow make me a runchat

-- >>>>> config <<<<<

-- the group that the runechat text is centered at
local CONF_RUNECHAT_ANCHOR = models.model.RunechatAnchor

-- the default text component used when processing formatting codes
local function CONF_RUNECHAT_DEFAULT_TEXT()
    return { text = "", color = "#288210" }
end

-- the size of the text compared to how it normally would be :pregnant_man:
local CONF_RUNECHAT_TEXT_SCALE = 0.3

-- number of characters in each line
local CONF_RUNECHAT_LINE_WIDTH = 50

-- change this until newlines move it the right distance from the center
local CONF_RUNECHAT_LINE_HEIGHT = 3

-- how many ticks to display a complete message
local CONF_RUNECHAT_HOLD_DURATION = 100

-- >>>>> constants <<<<<

-- runechat_channel - enum(int)
-- each channel corresponds to a zarya channel.
-- the debug channel is inherited from the mecontroller runechat script and is used for errors, if that happens somehow.
local RUNECHAT_CHANNEL_DEBUG   = 0
local RUNECHAT_CHANNEL_LOCAL   = 1
local RUNECHAT_CHANNEL_WHISPER = 2
local RUNECHAT_CHANNEL_EMOTE   = 3
local RUNECHAT_CHANNEL_RADIO   = 4
local RUNECHAT_CHANNEL_OOC     = 5
local RUNECHAT_CHANNEL_LOOC    = 6

-- map of runechat channel ids to channel info
-- each channel structure is as follows:
--   prefix - array[string]
-- 	   each prefix is checked when a message is sent to determine if it is part of that channel
--
--   typer - bool
--	   should this channel use the typer or should it appear instantly
--   babble? - function(): sound
--     play the typer sound
--
-- 	 raw_transform? - function(prefix, string): string
-- 	   transformation applied to the raw message before it is processed by the parser
-- 	 transform? - function(prefix, warray[component]): array[component]
--     transformation applied to the components emitted by the parser after they have been processed by parse_transform
local RUNECHAT_CHANNELS = (function() -- i dont want these to pollute the global namespace because they only exist to get used here....
	                                  -- they have to be evaluated before the thing returns because functions are actually variable declarations... ashdkjfaaksjdhfakjsdf
									  -- it would look bad and ruin the order i have for everything, which i dont like
	-- speak
	function babble_local()
		return sounds:playSound("sounds.type", player:getPos(), 0.1, math.random() * 0.1 + 0.95)
	end

	-- speak but quiet
	function babble_whisper()
		local sound = babble_local()
		sound:setVolume(sound:getVolume() * 0.4)
		return sound
	end

	-- obfuscate whisper chat
	function transform_whisper(prefix, lines)
		-- lets not crash our avatar okay?
		if #lines == 0 then return lines end

		-- darken colors
		for i = 1, #lines do
			local line = lines[i]
			for j = 1, #line do
				if line[j].color ~= nil then
					line[j].color = "#" .. vectors.rgbToHex(vectors.hexToRGB(line[j].color):add(0.25, 0.25, 0.25))
				else
					line[j].color = "#909090"
				end

				if line[j].italic == nil then
					line[j].italic = true
				end
			end
		end

		-- (indicate whispering like in homestuck because im a big dumb loser)
		table.insert(lines[1],      1,                  { text = "(", italic = true, color = "#808080" }) 
		table.insert(lines[#lines], #lines[#lines] + 1, { text = ")", italic = true, color = "#808080" })

		return lines
	end

	return {
		[RUNECHAT_CHANNEL_DEBUG] = {
			prefix = {},
			typer = false
		},
		[RUNECHAT_CHANNEL_LOCAL] = {
			prefix = { ">" },
			typer = true,
			babble = babble_local,
			raw_transform = function(prefix, text) return "<charspeak>" .. text .. "</charspeak>" end
		},
		[RUNECHAT_CHANNEL_WHISPER] = {
			prefix = { "#" },
			typer = true,
			babble = babble_whisper,
			transform = transform_whisper,
			raw_transform = function(prefix, text) return "<charspeak>" .. text .. "</charspeak>" end
		},
		[RUNECHAT_CHANNEL_EMOTE] = {
			prefix = { "@", "*" },
			typer = false,
			transform = function(prefix, lines)
				for i = 1, #lines do
					for j = 1, #lines[i] do
						lines[i][j].color = "#b0b0b0"
					end

					table.insert(lines[i], 1, { text = "* ", color = "#0065ff" }) -- TODO: i want this to be bold too
				end

				return lines
			end
		},
		[RUNECHAT_CHANNEL_RADIO] = {
			prefix = { ";", ":" },
			typer = true,
			babble = babble_whisper,
			transform = transform_whisper,
			raw_transform = function(prefix, text)
				-- erm. fix radio.
				if prefix == ':' then
					text = text:sub(2, #text)
				end

				return "<charspeak>" .. text .. "</charspeak>"
			end
		},
		[RUNECHAT_CHANNEL_OOC] = {
			prefix = { "[" },
			typer = false,
			raw_transform = function(prefix, it)
				return "<ooc>OOC: " .. it .. "</ooc>"
			end
		},
		[RUNECHAT_CHANNEL_LOOC] = {
			prefix = { "(" },
			typer = false,
			raw_transform = function(prefix, it)
				return "<ooc>LOOC: " .. it .. "</ooc>"
			end
		}
	}
end)()

local RUNECHAT_FORMATTING_TAGS = {
	cr = function(comp)
		comp.color = "#FF0000"
		return comp
	end,
	cg = function(comp)
		comp.color = "#00FF00"
		return comp
	end,
	cb = function(comp)
		comp.color = "#0000FF"
		return comp
	end,

	b = function(comp)
		comp.bold = true
		return comp
	end,
	i = function(comp)
		comp.italic = true
		return comp
	end,
	["!b"] = function(comp)
		comp.bold = false
		return comp
	end,
	["!i"] = function(comp)
		comp.bold = false
		return comp
	end,

	charspeak = function(comp)
		comp.color = "#288210"
		return comp
	end,
	ooc = function(comp)
		comp.color = "#34E8EB"
		return comp
	end
}

-- the billboarded root part
local RUNECHAT_ROOT = CONF_RUNECHAT_ANCHOR:newPart("Runechat Root")
    :setParentType("BILLBOARD")

-- >>>>> globals <<<<<

-- the list of active messages
-- message structure:
--   raw - string
--     the raw message
--   channel - int
--     the current channel, key into the RUNECHAT_CHANNELS map
--   prefix = string
--     the prefix that was used for this message
--
--   typer - int
--     how many characters have been typed
--   hold - int
--     how many ticks to hold it for
--   
--   task - texttask
--     the text task used to render this message
--   height - float
--     the vertical distance from the runechat root
--     used to determine where to position higher up messages
--
--   parser - parser state
--     the state of the parser
local runechat_messages = {}

-- >>>>> helpers <<<<<

local function deep_copy(value)
	if type(value) == "table" then
		local copy = {}
		for key, item in pairs(value) do
			copy[deep_copy(key)] = deep_copy(item)
		end
		return copy
	else
		return value
	end
end

-- sets up the parser state data structure
-- text - string
--
-- returns a parser state data structure. just look at the thing :sobs:
local function parse_init(text)
	return {
		-- should the parser insert newlines at the end of a line
		break_lines = true,

		-- the text currently being parsed
		text = text,
		-- the current position of the next character
		pos = 1,
		
		-- the current word (for splitting lines)
		current_word = {},
		-- the width of the current word
		current_word_width = 0,

		-- completed lines
		lines = {},
		-- components in the current line
		current_line = {},
		-- the width of the current line
		current_line_width = 0,

		-- the formatting tag stack
		tag_stack = {}
	}
end

-- parse a formatting token
-- text - string
-- at   - int
--
-- returns one of two objects
--   type = 0 | LITERAL
--     value - string
--   type = 1 | TAG
--     value   - string | the name of the opening or closing tag
--     pos     - int    | the new position of the reading cursor thing
--     closing - bool   | is this a closing tag? (does it have a /)
local function parse_token(text, at)
	local pos = at

	if text:sub(pos, pos) == "<" then
		if pos + 1 <= #text and text:sub(pos + 1, pos + 1) == "<" then
			return { type = 0, value = "<" }
		end

		local closing = false
		if pos + 1 <= #text and text:sub(pos + 1, pos + 1) == "/" then
			closing = true
			pos = pos + 1
		end

		pos = pos + 1
		local token = ""
		while pos <= #text and text:sub(pos, pos) ~= ">" do
			token = token .. text:sub(pos, pos)
			pos = pos + 1
		end

		return { type = 1, value = token, pos = pos + 1, closing = closing }
	else
		return { type = 0, value = text:sub(at, at) }
	end
end

local function parse_finalize(state)
	-- add last space if needed
	if state.current_word_width ~= 0 and #state.current_line ~= 0 then
		table.insert(state.current_line, { text = " " })
		state.current_line_width = state.current_line_width + 1
	end

    -- add last word
	for i = 1, #state.current_word do
		table.insert(state.current_line, state.current_word[i])
	end
	state.current_word = {}
	state.current_line_width = state.current_line_width + state.current_word_width
	state.current_word_width = 0

    -- add last line
    if state.current_line_width ~= 0 then
        table.insert(state.lines, state.current_line)
		state.current_line = {}
		state.current_line_width = 0
    end

	return true
end

-- parse a raw message with the runechat custom formatting. custom formatting isn't done yet but that
-- will happen here when it is.
-- state - the parser state
--
-- returns a boolean indicating if the parser is done
local function parse_next(state)
	if state.pos > #state.text then
		return parse_finalize(state)
	end

	-- retry with new line if we run out of space
	if state.break_lines and state.current_line_width >= CONF_RUNECHAT_LINE_WIDTH and state.current_word_width ~= 0 then
		table.insert(state.current_line, { text = "\n" })
		table.insert(state.lines, state.current_line)
		state.current_line = {}
		state.current_line_width = 0

		state.pos = state.pos - 1

		goto parse_end
	end

	-- add word if we reach an actual space
	if state.text:sub(state.pos, state.pos) == ' ' then
		if state.current_line_width ~= 0 then
			table.insert(state.current_line, { text = " " })
			state.current_line_width = state.current_line_width + 1
		end

		for i = 1, #state.current_word do
			table.insert(state.current_line, state.current_word[i])
		end

		state.current_word = {}
		state.current_line_width = state.current_line_width + state.current_word_width
		state.current_word_width = 0

		goto parse_end
	end

	-- create another scope to avoid goto errors
	if true then
		local next = parse_token(state.text, state.pos)
		if next.type == 0 then
			local comp = { text = next.value, color = nil, bold = nil, italic = nil }
			for i = 1, #state.tag_stack do
				comp = RUNECHAT_FORMATTING_TAGS[state.tag_stack[i]](comp)
			end

			table.insert(state.current_word, comp)
			state.current_word_width = state.current_word_width + 1
		else
			if not next.closing then
				if RUNECHAT_FORMATTING_TAGS[next.value] ~= nil then
					table.insert(state.tag_stack, next.value)
				end
			elseif state.tag_stack[#state.tag_stack] == next.value then
				table.remove(state.tag_stack, #state.tag_stack)
			end

			state.pos = next.pos - 1
		end
	end

	::parse_end::
	state.pos = state.pos + 1
	return false
end

-- returns a list of lines of character components from the parser state
-- state - parser state
local function parse_get(state)
	local result = deep_copy(state.lines)
	if state.current_line_width ~= 0 then
		table.insert(result, deep_copy(state.current_line))
	end

	if #result == 0 then result = {{}} end

	if state.current_word_width ~= 0 then
		if state.current_line_width ~= 0 then
			table.insert(result[#result], { text = " " })
		end

		for i = 1, #state.current_word do
			table.insert(result[#result], deep_copy(state.current_word[i]))
		end
	end

	if #result[1] == 0 then result[1] = {{ text = "" }} end

	return result
end

-- >>>>> netcode <<<<<

-- tells other clients to render a runechat message
-- channel - runechat_channel
-- prefix  - string
-- message - string
function pings.runechat_speak(channel, prefix, message)
	if RUNECHAT_CHANNELS[channel].raw_transform ~= nil then
		message = RUNECHAT_CHANNELS[channel].raw_transform(prefix, message)
	end

	local typer
	if RUNECHAT_CHANNELS[channel].typer then
		typer = 0
	else
		typer = #message - 1
	end

	table.insert(runechat_messages, 1, {
		raw     = message,
		channel = channel,
		prefix  = prefix,
		typer   = typer,
		hold    = CONF_RUNECHAT_HOLD_DURATION,
		task    = RUNECHAT_ROOT:newText("Runechat Text" .. math.random())
					:setAlignment("CENTER")
					:setWrap(true)
					:setScale(CONF_RUNECHAT_TEXT_SCALE)
					:setLight(15),
		parser  = parse_init(message)
	})
end

-- >>>>> event handlers <<<<<

-- determine message channels and relay them to other clients
function events.chat_send_message(message)
	if message:sub(1,1) == "/" then return message end

	local subtle = false
	if message:sub(1,1) == "-" then
		subtle = true
		message = message:sub(2)
	end

	local prefix = ""
	local channel = RUNECHAT_CHANNEL_LOCAL
	for id, data in pairs(RUNECHAT_CHANNELS) do
		for i = 1, #data.prefix do
			if #message > #data.prefix[i] and message:sub(1, #data.prefix[i]) == data.prefix[i] then
				prefix = data.prefix[i]
				channel = id
				goto out
			end
		end
	end
	::out::

    -- erm
    pings.runechat_speak(channel, prefix, message:sub(#prefix + 1))

	-- dont broadcast message if subtle
	if subtle then return nil end

	-- theres no such thing as wasting host resources
	local parser = parse_init(message)
	parser.break_lines = false
	while not parse_next(parser) do	end
	local result = parse_get(parser)
	local buffer = ""
	for i = 1, #result do
		for j = 1, #result[i] do
			buffer = buffer .. result[i][j].text
		end
	end
	print(buffer)

    return buffer
end

-- a tick has passed
function events.tick()
	local voffset = 0

	local index = 1
	while index <= #runechat_messages do
		local message = runechat_messages[index]
		local channel = RUNECHAT_CHANNELS[message.channel]

		if not message.finished then
			if channel.typer then
				message.finished = parse_next(message.parser)
			else
				local steps = 0
				while steps < 500 do
					steps = steps + 1
					if parse_next(message.parser) then break end
				end
				message.finished = true
			end

			local result = parse_get(message.parser)
			if channel.transform ~= nil then
				result = channel.transform(message.prefix, result)
			end

			message.height = CONF_RUNECHAT_LINE_HEIGHT * (#result)
			message.task:setText(toJson(result))

			if channel.babble ~= nil then
				channel.babble()
			end
		else
			if message.hold > 0 then
				message.hold = message.hold - 1

			else
				table.remove(runechat_messages, index)
				message.task:remove()

				goto loopend
			end
		end

		message.task:setPos(0, voffset + message.height - CONF_RUNECHAT_LINE_HEIGHT, 0)
		voffset = voffset + message.height

		index = index + 1

		::loopend::
	end
end

