--!nonstrict
-- Bar widget: album art + "Title — Artist", horizontal or vertical (rotated -90°),
-- with marquee for text that does not fit. Hidden without an active player.
--
-- The bar widget has no frame tick: update() runs every second, and every ~50 ms
-- only while a marquee is scrolling (noctalia.setUpdateInterval).

local format = require("./lib/format.luau")
local control = require("./lib/control.luau")
local art = require("./lib/art.luau")

local PANEL_ID = "local/media-player:panel"

local DEFAULT_ART_SIZE = 20 -- logical px; circular (radius = half)
local GAP = 6
-- There is no text measuring API: the shell font is monospace (Cascadia Code: 8 px
-- advance measured on screen at the default size), so the text size is
-- estimated as characters x char width. With the bar's own font size (font_size = 0)
-- the estimate is DEFAULT_CHAR_W x DEFAULT_LINE_H; with an explicit font_size both
-- scale with it (CHAR_W_RATIO / LINE_H_RATIO derive from the same default look at ~13 px).
-- The line height is the height of the rotated text row.
local DEFAULT_CHAR_W = 8
local DEFAULT_LINE_H = 20
local CHAR_W_RATIO = 0.6
local LINE_H_RATIO = 1.5
local PAUSE_MS = 1500 -- marquee pause at both ends
local IDLE_INTERVAL = 1000
local SCROLL_INTERVAL = 50

local hovered = false
local interval = IDLE_INTERVAL
local marqueeKey = nil -- text the current marquee cycle belongs to
local marqueeStart = 0
local refresh

local function cfgBool(key, default)
	local v = noctalia.getConfig(key)
	if v == nil then
		return default
	end
	return v == true
end

local function cfgNumber(key, default)
	local v = noctalia.getConfig(key)
	if type(v) == "number" then
		return v
	end
	return default
end

local function cfgString(key, default)
	local v = noctalia.getConfig(key)
	if type(v) == "string" and v ~= "" then
		return v
	end
	return default
end

-- Cover size in px, text size (nil = bar default) and the text metrics for it.
local function metrics()
	local artSize = math.floor(cfgNumber("art_size", DEFAULT_ART_SIZE))
	local fontSize = math.floor(cfgNumber("font_size", 0))
	if fontSize <= 0 then
		return artSize, nil, DEFAULT_CHAR_W, DEFAULT_LINE_H
	end
	return artSize, fontSize, fontSize * CHAR_W_RATIO, math.max(artSize, math.ceil(fontSize * LINE_H_RATIO))
end

local function setInterval(ms)
	if ms ~= interval then
		interval = ms
		noctalia.setUpdateInterval(ms)
	end
end

-- Horizontal scroll offset (px) at the current moment of the marquee cycle:
-- pause, scroll to the end, pause, scroll back.
local function marqueeOffset(overflow, speed)
	local travel = overflow / speed * 1000
	local t = (noctalia.nowMs() - marqueeStart) % (2 * PAUSE_MS + 2 * travel)
	if t < PAUSE_MS then
		return 0
	elseif t < PAUSE_MS + travel then
		return (t - PAUSE_MS) / travel * overflow
	elseif t < 2 * PAUSE_MS + travel then
		return overflow
	end
	return overflow * (1 - (t - 2 * PAUSE_MS - travel) / travel)
end

local function artNode(player, artSize)
	local path = art.resolve(player.artUrl, function()
		refresh()
	end)
	if path ~= nil then
		return ui.image({
			path = path,
			width = artSize,
			height = artSize,
			radius = artSize / 2,
			fit = "cover",
		})
	end
	return ui.glyph({ name = "music", size = artSize - 4 })
end

local function onHover(state)
	hovered = state == "true"
	refresh()
end

refresh = function()
	local player = noctalia.mediaPlayer()
	if player == nil or player.status == "Stopped" or (player.status == "Paused" and cfgBool("hide_when_paused", false)) then
		barWidget.setVisible(false)
		setInterval(IDLE_INTERVAL)
		return
	end
	barWidget.setVisible(true)

	local vertical = barWidget.isVertical()
	local artSize, fontSize, charW, lineH = metrics()
	local showArt = cfgBool("show_art", true)
	local showText = cfgBool("show_text", true)
	local text = showText and format.trackLabel(player, cfgString("text_content", "title_artist")) or ""
	showText = text ~= ""

	local children = {}
	local scrolling = false
	local textNode = nil

	if showText then
		local limit = vertical and cfgNumber("vertical_length", 150) or cfgNumber("max_width", 220)
		local textW = (utf8.len(text) or #text) * charW
		local slot = math.min(textW, limit)
		local overflow = textW - slot
		local mode = cfgString("marquee", "always")
		local canScroll = overflow > 0 and player.status == "Playing" and (mode == "always" or (mode == "on_hover" and hovered))

		local label
		if canScroll then
			scrolling = true
			if marqueeKey ~= text then
				marqueeKey = text
				marqueeStart = noctalia.nowMs()
			end
			-- The label keeps its natural (unshrunk) width: a plain `width = textW` label
			-- is flex-shrunk to the clipping row and ellipsized ("Linki…"), so it goes in a
			-- row whose minWidth pins the full text width. The clipping row (rotated when
			-- vertical) is what the viewer sees, so the same translateX slides the text
			-- "down" when vertical.
			label = ui.row({
				width = textW,
				minWidth = textW,
				translateX = -marqueeOffset(overflow, math.max(1, cfgNumber("marquee_speed", 30))),
			}, {
				ui.label({ text = text, fontSize = fontSize, maxLines = 1 }),
			})
		else
			marqueeKey = nil
			label = ui.label({ text = text, maxWidth = slot, fontSize = fontSize, maxLines = 1 })
		end

		if vertical then
			textNode = ui.column({ height = slot, align = "center", justify = "center" }, {
				ui.row({ width = slot, height = lineH, clip = true, align = "center", rotation = -90 }, { label }),
			})
		else
			textNode = ui.row({ width = slot, clip = true, align = "center" }, { label })
		end
	else
		marqueeKey = nil
	end

	local artSlot = nil
	if showArt then
		artSlot = artNode(player, artSize)
	elseif not showText then
		-- Art and text both hidden: a music glyph keeps the widget from being empty (S16).
		artSlot = ui.glyph({ name = "music", size = artSize - 4 })
	end

	if vertical then
		-- Art below the text: the rotated text starts at the bottom.
		if textNode then table.insert(children, textNode) end
		if artSlot then
			table.insert(children, ui.row({ align = "center", justify = "center" }, { artSlot }))
		end
		barWidget.render(ui.column({ gap = GAP, onHover = onHover }, children))
	else
		if artSlot then table.insert(children, artSlot) end
		if textNode then table.insert(children, textNode) end
		barWidget.render(ui.row({ gap = GAP, align = "center", onHover = onHover }, children))
	end

	setInterval(scrolling and SCROLL_INTERVAL or IDLE_INTERVAL)
end

function update()
	refresh()
end

function onConfigChanged()
	refresh()
end

function onClick()
	noctalia.togglePanel(PANEL_ID)
end

function onRightClick()
	control.toggle()
end

noctalia.setUpdateInterval(IDLE_INTERVAL)
