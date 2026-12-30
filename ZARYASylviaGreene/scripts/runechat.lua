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
local CONF_RUNECHAT_ANCHOR = models.model.root.RunechatAnchor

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
	function transform_whisper(prefix, comps)
		-- lets not crash our avatar okay?
		if #comps == 0 then return comps end

		-- darken colors
		for i = 1, #comps do
			if comps[i].color ~= nil then
				comps[i].color = "#" .. vectors.rgbToHex(vectors.hexToRGB(comps[i].color):add(0.25, 0.25, 0.25))
			else
				comps[i].color = "#909090"
			end

			if comps[i].italic == nil then
				comps[i].italic = true
			end
		end

		-- (indicate whispering like in homestuck because im a big dumb loser)
		local keepbold = comps[1].bold
		table.insert(comps, 1,          { text = "(", italic = true, color = "#808080" }) -- TODO: i wanted to make these bold but i need to make a thing to fix it and stop it from applying to everything else
		table.insert(comps, #comps + 1, { text = ")", italic = true, color = "#808080" }) --       i tried un-bolding the next component so that applies to everything after it but that didnt work for some reason???
		if not keepbold then comps[2].bold = false end -- dont always be bold thank you

		return comps
	end

	return {
		[RUNECHAT_CHANNEL_DEBUG] = {
			prefix = {},
			typer = false
		},
		[RUNECHAT_CHANNEL_LOCAL] = {
			prefix = { ">" },
			typer = true,
			babble = babble_local
		},
		[RUNECHAT_CHANNEL_WHISPER] = {
			prefix = { "#" },
			typer = true,
			babble = babble_whisper,
			transform = transform_whisper
		},
		[RUNECHAT_CHANNEL_EMOTE] = {
			prefix = { "@", "*" },
			typer = false,
			transform = function(prefix, comps)
				for i = 1, #comps do
					comps[i].color = "#b0b0b0"
				end

				table.insert(comps, 1, { text = "* ", color = "#0065ff" }) -- TODO: i want this to be bold too

				return comps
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

				return text
			end
		},
		[RUNECHAT_CHANNEL_OOC] = {
			prefix = { "[" },
			typer = false,
			raw_transform = function(prefix, it)
				return "OOC: " .. it
			end
		},
		[RUNECHAT_CHANNEL_LOOC] = {
			prefix = { "(" },
			typer = false,
			raw_transform = function(prefix, it)
				return "LOOC: " .. it
			end
		}
	}
end)()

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
local runechat_messages = {}

-- >>>>> helpers <<<<<

-- combine text with spaces if both strings contain content
-- a - string
-- b - string
function maybe_join(a, b)
	if a ~= "" and b ~= "" then
		return a .. " " .. b
	elseif a ~= "" then
		return a
	elseif b ~= "" then
		return b
	else
		return ""
	end
end

-- parse a raw message with the runechat custom formatting. custom formatting isn't done yet but that
-- will happen here when it is.
-- text - string
-- stop - int
--
-- returns an array of runechat tags
function parse_text(text, stop)
    local lines      = {}
	local stack      = {}
    local current    = CONF_RUNECHAT_DEFAULT_TEXT()
    local word       = ""
    local line_chars = 0
    local pos        = 1

    while pos <= stop do
        -- retry with new line if we run out of space
        if line_chars >= CONF_RUNECHAT_LINE_WIDTH and current.text ~= "" then
			current.text = current.text .. "\n"

			table.insert(lines, current)
			current = CONF_RUNECHAT_DEFAULT_TEXT()
			line_chars = 0

			pos = pos - 1

			goto loop_end
        end

        -- add word if we reach an actual space
        if text:sub(pos, pos) == ' ' then
			current.text = maybe_join(current.text, word)

            word = ""

            goto drop
        end

        word = word .. text:sub(pos, pos)

        ::drop::

        line_chars = line_chars + 1

        ::loop_end::

        pos = pos + 1
    end

    -- add last word
	current.text = maybe_join(current.text, word)

    -- add last line
    if current.text ~= "" then
        table.insert(lines, current)
    end

    return {
        lines = #lines,
        data  = lines
    }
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
					:setLight(15)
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

    return message
end

-- a tick has passed
function events.tick()
	local voffset = 0

	local index = 1
	while index <= #runechat_messages do
		local message = runechat_messages[index]

		if message.typer < #message.raw then
			message.typer = message.typer + 1

			local parse_result = parse_text(message.raw, message.typer)
			if RUNECHAT_CHANNELS[message.channel].transform ~= nil then
				parse_result.data = RUNECHAT_CHANNELS[message.channel].transform(message.prefix, parse_result.data)
			end

			message.height = CONF_RUNECHAT_LINE_HEIGHT * parse_result.lines
			message.task:setText(toJson(parse_result.data))

			if RUNECHAT_CHANNELS[message.channel].babble ~= nil then
				RUNECHAT_CHANNELS[message.channel].babble()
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

