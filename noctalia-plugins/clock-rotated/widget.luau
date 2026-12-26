--!nonstrict
-- Bar clock with configurable orientation, date position and hour format.

-- Text metrics relative to the font size (monospace bar font).
local CHAR_W_RATIO = 0.62
local LINE_H_RATIO = 1.4

noctalia.setUpdateInterval(1000)

local function cfg(key, default)
	local v = noctalia.getConfig(key)
	if v == nil or v == "" then
		return default
	end
	return v
end

-- Returns the time and the AM/PM suffix (nil when unused). The suffix comes from
-- the hour because %p is empty in locales such as es_MX.
local function timeParts()
	local mode = cfg("hour_format", "12h_ampm")
	if mode == "24h" then
		return noctalia.formatTime("%H:%M"), nil
	end
	local suffix = nil
	if mode == "12h_ampm" then
		suffix = (tonumber(noctalia.formatTime("%H")) or 0) < 12 and "AM" or "PM"
	end
	return noctalia.formatTime("%I:%M"), suffix
end

-- Text lines from top to bottom. `narrow`: horizontal text on a vertical bar, where
-- only a few characters fit, so AM/PM and each date part get their own line.
local function buildLines(narrow)
	local position = cfg("date_position", "below")
	local time, suffix = timeParts()
	local timeLines, dateLines = { time }, {}

	if suffix ~= nil then
		if narrow then
			table.insert(timeLines, suffix)
		else
			timeLines[1] = time .. " " .. suffix
		end
	end

	if position == "hidden" then
		return timeLines
	end

	if narrow then
		dateLines = string.split(noctalia.formatTime(cfg("date_format_stacked", "%a|%d/%m|%Y")), "|")
	else
		dateLines = { noctalia.formatTime(cfg("date_format", "%a %d/%m/%Y")) }
		if position == "beside" then
			return { timeLines[1] .. "  " .. dateLines[1] }
		end
	end

	local first, second = timeLines, dateLines
	if position == "above" then
		first, second = dateLines, timeLines
	end
	local lines = table.clone(first)
	for _, line in second do
		table.insert(lines, line)
	end
	return lines
end

function update()
	local onVerticalBar = barWidget.isVertical()
	local rotated = onVerticalBar and cfg("orientation", "vertical") == "vertical"
	local fontSize = cfg("font_size", 14)
	local lines = buildLines(onVerticalBar and not rotated)

	local labels, longest = {}, 0
	for _, line in lines do
		longest = math.max(longest, utf8.len(line) or #line)
		table.insert(labels, ui.label({
			text = line,
			fontSize = fontSize,
			color = cfg("text_color", "secondary"),
			maxLines = 1,
		}))
	end

	if not rotated then
		barWidget.render(ui.column({ align = "center", justify = "center" }, labels))
		return
	end

	-- Rotation does not change the layout box, so the outer column reserves the length.
	local length = math.ceil(longest * fontSize * CHAR_W_RATIO)
	barWidget.render(ui.column({ height = length, align = "center", justify = "center" }, {
		ui.column({
			width = length,
			height = math.ceil(#labels * fontSize * LINE_H_RATIO),
			align = "center",
			justify = "center",
			rotation = cfg("flip", false) and 90 or -90,
		}, labels),
	}))
end
