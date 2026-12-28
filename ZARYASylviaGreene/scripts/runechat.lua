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
local RUNECHAT_CHANNEL_RADIO   = 3
local RUNECHAT_CHANNEL_OOC     = 4
local RUNECHAT_CHANNEL_LOOC    = 5

-- the billboarded root part
local RUNECHAT_ROOT = CONF_RUNECHAT_ANCHOR:newPart("Runechat Root")
    :setParentType("BILLBOARD")

-- the text task that renders the runechat text. will be replaced with a texture based bitmap font thing soone
local RUNECHAT_TEXT_TASK = RUNECHAT_ROOT:newText("Runechat Text")
    :setAlignment("CENTER")
    :setWrap(true)
    :setScale(CONF_RUNECHAT_TEXT_SCALE)
    :setLight(15)

-- >>>>> globals <<<<<

-- the current message
local runechat_message = ""

-- how many characters into the current message is the typer
local runechat_typer = 0

-- how many ticks before the message disappears
local runechat_remaining = 0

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
-- returns an array of text components
function parse_text(text, stop)
    local lines      = {}
    local current    = CONF_RUNECHAT_DEFAULT_TEXT()
    local word       = ""
    local line_chars = 0
    local pos        = 1

    while pos <= stop do
        -- retry with new line if we run out of space
        if line_chars >= CONF_RUNECHAT_LINE_WIDTH then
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
-- message - string
function pings.runechat_speak(channel, message)
    runechat_message   = message
    runechat_typer     = 0
    runechat_remaining = CONF_RUNECHAT_HOLD_DURATION

    runechat_remaining = CONF_RUNECHAT_HOLD_DURATION
end

-- >>>>> event handlers <<<<<

-- determine message channels and relay them to other clients
function events.chat_send_message(message)
    -- erm
    pings.runechat_speak(RUNECHAT_CHANNEL_LOCAL, message)

    return message
end

-- a tick has passed
function events.tick()
    if runechat_message ~= "" then
        if runechat_typer < #runechat_message then
            runechat_typer = runechat_typer + 1

            local parse_result = parse_text(runechat_message, runechat_typer)

            RUNECHAT_TEXT_TASK
                :setPos(0, CONF_RUNECHAT_LINE_HEIGHT * (parse_result.lines - 1), 0)
                :setText(toJson(parse_result.data))

            sounds:playSound("sounds.type", player:getPos(), 0.1, math.random() * 0.3 + 0.8)
        else
            if runechat_remaining > 0 then
                runechat_remaining = runechat_remaining - 1
            elseif runechat_remaining == 0 then
                runechat_message   = ""
                runechat_typer     = 0
                runechat_remaining = 0

                RUNECHAT_TEXT_TASK:setText("")
            end
        end
    end
end

