--!nonstrict
-- Bar widget: album art + "Title — Artist", horizontal or vertical (rotated -90°),
-- with marquee for text that does not fit. Hidden without an active player.
--
-- The bar widget has no frame tick: update() runs every second, and every 16 ms
-- only while a marquee scrolls (noctalia.setUpdateInterval).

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
local FRAME_INTERVAL = 50 -- marquee tick: 50 ms costs ~7 CPU points less than 16 ms (L21)
local FULL_REFRESH_MS = 250 -- animation ticks re-read player, config and art this often
local DEFAULT_MAX_LENGTH = 140 -- whole widget; what the bar section shows without clipping (measured)
local VOLUME_STEP = 5 -- percent per wheel notch
local VOLUME_CACHE_MS = 1500 -- reuse the last volume we set while a scroll burst runs
local SQUARE_FALLBACK = 0.25 -- rounded-square radius / art size when the bar has no explicit capsule radius

local hovered = false
local interval = IDLE_INTERVAL
local marqueeKey = nil -- text the current marquee cycle belongs to
local marqueeStart = 0
local refresh
local lastVertical = nil -- last orientation read inside update(); callbacks cannot read it
local model = nil -- what the last refresh() decided to draw; animation ticks redraw it
local lastFull = 0
local capsuleRadius = nil -- explicit bar capsule radius, resolved once (false = automatic)
local volumeGuess = nil
local volumeGuessAt = 0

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

-- Radius for the non-circular cover. The built-in media widget follows the resolved
-- bar capsule radius; the plugin API only exposes the effective config, so read
-- bar.<first bar>.capsule_radius. Unset ("automatic" pill radius) falls back to a
-- fraction of the art size. The radius is limited to half the art size.
local function coverRadius(artSize)
	if capsuleRadius == nil then
		capsuleRadius = false
		local bar = noctalia.getSetting("bar.order[0]")
		if type(bar) == "string" then
			local r = noctalia.getSetting("bar." .. bar .. ".capsule_radius")
			if type(r) == "number" then
				capsuleRadius = r
			end
		end
	end
	local r = capsuleRadius or artSize * SQUARE_FALLBACK
	return math.clamp(r, 0, artSize / 2)
end

local function setInterval(ms)
	if ms ~= interval then
		interval = ms
		noctalia.setUpdateInterval(ms)
	end
end

-- Horizontal scroll offset (px) at the current moment of the marquee cycle:
-- pause, scroll to the end, pause, scroll back.
local function marqueeOffset(overflow, speed, now)
	local travel = overflow / speed * 1000
	local t = (now - marqueeStart) % (2 * PAUSE_MS + 2 * travel)
	if t < PAUSE_MS then
		return 0
	elseif t < PAUSE_MS + travel then
		return (t - PAUSE_MS) / travel * overflow
	elseif t < 2 * PAUSE_MS + travel then
		return overflow
	end
	return overflow * (1 - (t - 2 * PAUSE_MS - travel) / travel)
end

-- The shell passes the hover state as the string "true" / "false" (verified in the log).
local function onHover(state)
	hovered = state == "true" or state == true
	refresh(true) -- event callback: reuse the orientation read in update()
end

-- Builds the widget tree from the model computed by refresh(). Only the marquee
-- offset depends on the time, so the animation ticks call this
-- alone and skip the player/config/art lookups.
local function build(m, now)
	local children = {}
	local textNode = nil

	if m.text ~= nil then
		local label
		if m.scrolling then
			-- The label keeps its natural (unshrunk) width: a plain `width = textW` label
			-- is flex-shrunk to the clipping row and ellipsized ("Linki…"), so it goes in a
			-- row whose minWidth pins the full text width. The clipping row (rotated when
			-- vertical) is what the viewer sees, so the same translateX slides the text
			-- "down" when vertical.
			label = ui.row({
				width = m.textW,
				minWidth = m.textW,
				translateX = -marqueeOffset(m.overflow, m.speed, now),
			}, {
				ui.label({ text = m.text, fontSize = m.fontSize, maxLines = 1 }),
			})
		else
			label = ui.label({ text = m.text, maxWidth = m.slot, fontSize = m.fontSize, maxLines = 1 })
		end

		if m.vertical then
			textNode = ui.column({ height = m.slot, align = "center", justify = "center" }, {
				ui.row({ width = m.slot, height = m.lineH, clip = true, align = "center", rotation = -90 }, { label }),
			})
		else
			textNode = ui.row({ width = m.slot, clip = true, align = "center" }, { label })
		end
	end

	local artSlot = nil
	if m.artPath ~= nil then
		artSlot = ui.image({
			path = m.artPath,
			width = m.artSize,
			height = m.artSize,
			radius = m.artRadius,
			fit = "cover",
		})
	elseif m.showArt or m.text == nil then
		-- No cover yet, or art and text both hidden: a music glyph keeps the widget from being empty (S16).
		artSlot = ui.glyph({ name = "music", size = m.artSize - 4 })
	end

	if m.vertical then
		-- Art below the text: the rotated text starts at the bottom.
		if textNode then table.insert(children, textNode) end
		if artSlot then
			table.insert(children, ui.row({ align = "center", justify = "center" }, { artSlot }))
		end
		return ui.column({ gap = GAP, onHover = onHover }, children)
	end
	if artSlot then table.insert(children, artSlot) end
	if textNode then table.insert(children, textNode) end
	return ui.row({ gap = GAP, align = "center", onHover = onHover }, children)
end

-- fromCallback: called from an async callback (art download). Outside update(),
-- barWidget.isVertical() answers false, so the orientation seen last is reused.
refresh = function(fromCallback)
	model = nil
	local player = noctalia.mediaPlayer()
	local noMedia = player == nil or player.status == "Stopped"
	local idle = player == nil or player.status ~= "Playing"
	local idleHide = (noMedia and cfgBool("hide_when_no_media", true)) or (idle and cfgBool("hide_when_idle", false))
	if idleHide then
		barWidget.setVisible(false)
		setInterval(IDLE_INTERVAL)
		return
	end
	barWidget.setVisible(true)
	if player == nil then
		-- Visible without a player (hide_when_no_media off): a music glyph only.
		local artSize = metrics()
		barWidget.render(ui.glyph({ name = "music", size = artSize - 4 }))
		setInterval(IDLE_INTERVAL)
		return
	end

	local vertical
	if fromCallback and lastVertical ~= nil then
		vertical = lastVertical
	else
		vertical = barWidget.isVertical()
		lastVertical = vertical
	end

	local artSize, fontSize, charW, lineH = metrics()
	local showArt = cfgBool("show_art", true)
	local showText = cfgBool("show_text", true)
	local text = showText and format.trackLabel(player, cfgString("text_content", "title_artist")) or ""
	showText = text ~= ""

	local m = {
		vertical = vertical,
		showArt = showArt,
		artSize = artSize,
		fontSize = fontSize,
		lineH = lineH,
		scrolling = false,
	}

	if showText then
		-- max_length / min_length are the whole widget (like the built-in media widget):
		-- the text slot gets what is left after the art and the gap.
		local reserved = showArt and (artSize + GAP) or 0
		local textW = (utf8.len(text) or #text) * charW
		local maxSlot = math.max(1, cfgNumber("max_length", DEFAULT_MAX_LENGTH) - reserved)
		local minSlot = math.min(maxSlot, cfgNumber("min_length", 80) - reserved)
		local slot = math.max(math.min(textW, maxSlot), minSlot)
		local overflow = math.max(0, textW - slot)
		local mode = cfgString("title_scroll", "always")
		local canScroll = overflow > 0 and player.status == "Playing" and (mode == "always" or (mode == "on_hover" and hovered))

		m.text = text
		m.textW = textW
		m.slot = slot
		if canScroll then
			m.scrolling = true
			m.overflow = overflow
			m.speed = math.max(1, cfgNumber("marquee_speed", 30))
			if marqueeKey ~= text then
				marqueeKey = text
				marqueeStart = noctalia.nowMs()
			end
		else
			marqueeKey = nil
		end
	else
		marqueeKey = nil
	end

	if showArt then
		local path = art.resolve(player.artUrl, function()
			refresh(true)
		end)
		if path ~= nil then
			m.artPath = path
			m.artRadius = cfgBool("circular_album_art", true) and artSize / 2 or coverRadius(artSize)
		end
	end

	model = m
	lastFull = noctalia.nowMs()
	barWidget.render(build(m, lastFull))
	setInterval(m.scrolling and FRAME_INTERVAL or IDLE_INTERVAL)
end

function update()
	-- Animation ticks redraw from the cached model; a full refresh (player, config,
	-- art) runs at most every FULL_REFRESH_MS, so track changes are still picked up.
	local now = noctalia.nowMs()
	if model ~= nil and interval == FRAME_INTERVAL and now - lastFull < FULL_REFRESH_MS then
		barWidget.render(build(model, now))
		return
	end
	-- The panel cannot read widget settings; publish the ring mode for it (S28).
	noctalia.state.set("visualizer", cfgString("visualizer", "off"))
	refresh()
end

function onConfigChanged()
	refresh(true) -- event callback: reuse the orientation read in update()
end

function onClick()
	noctalia.togglePanel(PANEL_ID)
end

-- Wheel: volume of the active player, 5% per notch (up = louder).
function onScroll(axis, steps)
	if axis ~= "vertical" or steps == 0 then
		return
	end
	local player = noctalia.mediaPlayer()
	if player == nil then
		return
	end
	local function apply(current)
		if current == nil then
			return
		end
		local target = math.clamp(current - steps * VOLUME_STEP, 0, 100)
		volumeGuess = target
		volumeGuessAt = noctalia.nowMs()
		control.setVolume(target)
	end
	-- A burst of notches arrives faster than playerctl answers: chain on our own last value.
	if volumeGuess ~= nil and noctalia.nowMs() - volumeGuessAt < VOLUME_CACHE_MS then
		apply(volumeGuess)
	else
		control.readVolume(player, apply)
	end
end

function onRightClick()
	control.toggle()
end

noctalia.setUpdateInterval(IDLE_INTERVAL)
