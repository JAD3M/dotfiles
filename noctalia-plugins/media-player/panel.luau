-- Media player panel: track info, progress, transport, shuffle/repeat and volume
-- of the shell's active MPRIS player. update() runs once per second while open
-- (panel.setWantsSecondTicks); a panel only gets ticks when it asks for them.

local format = require("./lib/format.luau")
local control = require("./lib/control.luau")
local art = require("./lib/art.luau")

local ART_SIZE = 132
local INFO_WIDTH = 388 -- 580 panel - 2*20 padding - 132 art - 20 gap (S27)
local POLL_MS = 1000
local SEEK_STEP_MS = 1000

local isOpen = false
local player = nil -- latest noctalia.mediaPlayer() snapshot, nil without player
local trackKey = "" -- identity of the track whose volume/shuffle/loop were read
local volume: number? = nil -- 0-100, nil until read
local shuffle: boolean? = nil -- nil = unsupported or not read yet
local loop: string? = nil -- "None" | "Playlist" | "Track", nil = unsupported
local seekValue: number? = nil -- slider position (ms) while dragging or just seeked
local seekHoldTicks = 0 -- updates to keep showing seekValue after a seek
local dragging = false
local renderedSeek = 0 -- value last given to the seek slider (ms)
local pendingStatus: string? = nil -- status expected after the user's play/pause click
local pendingTicks = 0 -- updates to keep showing pendingStatus if the player is slow
-- Shuffle/loop: Spotify updates the MPRIS property a moment after the command
-- returns, so an immediate re-read gives the old value. A click shows the new
-- value at once (optimistic); modeGen drops reads started before the click, and
-- polling resumes after MODE_HOLD_TICKS to converge to the real state (S21).
local MODE_HOLD_TICKS = 2
local MODE_POLL_TICKS = 2
local modeGen = 0
local modeHold = 0
local modePoll = 0

local render

local function keyOf(p): string
	-- Title only identifies the track when there is no trackId; browsers change
	-- the title of the same track and that must not reset volume/shuffle/loop.
	local id = p.trackId
	if id == nil or id == "" then
		id = "title:" .. (p.title or "")
	end
	return (p.busName or "") .. "|" .. id
end

-- Same player and track as when the read was started? Drops stale async answers.
local function isCurrent(key: string): boolean
	return isOpen and player ~= nil and keyOf(player) == key
end

local function readVolume()
	if player == nil then return end
	local key = keyOf(player)
	control.readVolume(player, function(v)
		if isCurrent(key) then
			volume = v
			render()
		end
	end)
end

local function readShuffle()
	if player == nil then return end
	local key = keyOf(player)
	local gen = modeGen
	control.readShuffle(player, function(v)
		if isCurrent(key) and gen == modeGen then
			shuffle = v
			render()
		end
	end)
end

local function readLoop()
	if player == nil then return end
	local key = keyOf(player)
	local gen = modeGen
	control.readLoop(player, function(v)
		if isCurrent(key) and gen == modeGen then
			loop = v
			render()
		end
	end)
end

local function readAll()
	volume, shuffle, loop = nil, nil, nil
	readVolume()
	readShuffle()
	readLoop()
end

-- Takes a fresh snapshot; re-reads volume/shuffle/loop only when the track changes.
local function sync()
	player = noctalia.mediaPlayer()
	if player == nil then
		trackKey = ""
		volume, shuffle, loop = nil, nil, nil
		seekValue, dragging = nil, false
		pendingStatus = nil
		return
	end
	if pendingStatus ~= nil and player.status == pendingStatus then
		pendingStatus = nil
	end
	local key = keyOf(player)
	if key ~= trackKey then
		trackKey = key
		seekValue, dragging = nil, false
		readAll()
	end
end

local function iconButton(props)
	props.variant = props.variant or "ghost"
	props.width = props.width or 36
	props.height = props.height or 36
	return ui.button(props)
end

local function artNode(path: string?)
	if path ~= nil then
		return ui.image({
			key = "art",
			path = path,
			width = ART_SIZE,
			height = ART_SIZE,
			radius = ART_SIZE / 2,
			fit = "cover",
			border = "primary",
			borderWidth = 2,
		})
	end
	return ui.box({
		key = "art-empty",
		width = ART_SIZE,
		height = ART_SIZE,
		radius = ART_SIZE / 2,
		fill = "surface_container",
	})
end

local function onPrevious() control.previous() end
local function onNext() control.next() end
-- Shows the expected status right away; the next snapshot confirms or corrects it.
local function onToggle()
	if player ~= nil then
		local playing = (pendingStatus or player.status) == "Playing"
		pendingStatus = playing and "Paused" or "Playing"
		pendingTicks = 2
	end
	control.toggle()
	render()
end

local function onShuffle()
	if player == nil or shuffle == nil then return end
	shuffle = not shuffle
	modeGen += 1
	modeHold, modePoll = MODE_HOLD_TICKS, 0
	render()
	control.toggleShuffle(player, nil)
end

local function onLoop()
	if player == nil or loop == nil then return end
	local mode = control.nextLoop(loop)
	loop = mode
	modeGen += 1
	modeHold, modePoll = MODE_HOLD_TICKS, 0
	render()
	control.setLoop(player, mode, nil)
end

local function onSeekChange(value)
	local v = tonumber(value)
	if v == nil then return end
	-- The slider also fires onChange right after render() sets its value, with
	-- no drag and no onDragEnd; treating that as a drag froze the time. The
	-- value rendered is already snapped to the step, so that echo equals
	-- renderedSeek, while any real move (even one step) differs by a full step.
	-- Half a step of tolerance covers the off-grid track end (lengthMs is not
	-- a whole number of steps), where the slider may snap the echo.
	if not dragging and math.abs(v - renderedSeek) <= SEEK_STEP_MS / 2 then return end
	dragging = true
	seekValue = v
	render()
end

local function onSeekEnd()
	dragging = false
	if player ~= nil and seekValue ~= nil then
		control.seek(player, seekValue)
		seekHoldTicks = 2 -- keep the target visible until the player reports it
	end
	render()
end

local function onVolumeChange(value)
	local v = tonumber(value)
	if v == nil then return end
	volume = math.clamp(math.floor(v + 0.5), 0, 100)
	control.setVolume(volume)
	render()
end

local function onVolumeEnd()
	readVolume()
end

render = function()
	local has = player ~= nil
	local playing = has and (pendingStatus or player.status) == "Playing"
	local lengthMs = has and player.lengthMs or 0
	local positionMs = has and player.positionMs or 0
	local shownMs = seekValue or positionMs

	local artPath = nil
	if has then
		artPath = art.resolve(player.artUrl, function()
			if isOpen then render() end
		end)
	end

	local children = {}

	-- Header: title and player name, only with a player (S6).
	if has then
		table.insert(children, ui.row({ key = "head", align = "center", justify = "space_between" }, {
			ui.label({ text = noctalia.tr("panel.title"), fontWeight = "bold" }),
			ui.row({ fill = "surface_container", radius = 999, paddingH = 10, paddingV = 4 }, {
				ui.label({ text = player.identity or "", fontSize = 12, color = "on_surface_variant" }),
			}),
		}))
	end

	-- Main block: art on the left, info and controls left-aligned on the right (S27).
	local side = {}
	if has then
		table.insert(side, ui.column({ key = "info", align = "start", gap = 2 }, {
			ui.label({
				text = player.title or "",
				fontSize = 18,
				fontWeight = "bold",
				color = "primary",
				maxWidth = INFO_WIDTH,
				maxLines = 1,
			}),
			ui.label({
				text = format.joinArtists(player.artists),
				fontSize = 14,
				color = "on_surface",
				maxWidth = INFO_WIDTH,
				maxLines = 1,
			}),
			ui.label({
				text = player.album or "",
				fontSize = 12,
				color = "on_surface_variant",
				maxWidth = INFO_WIDTH,
				maxLines = 1,
			}),
		}))
	end

	-- Controls: repeat, previous, play/pause, next, shuffle (S5, S12-S14).
	local loopIcon = loop == "Track" and "repeat-once" or "repeat"
	table.insert(side, ui.row({ key = "controls", align = "center", justify = "start", gap = 10 }, {
		iconButton({
			key = "loop",
			glyph = loopIcon,
			enabled = has and loop ~= nil,
			selected = loop == "Playlist" or loop == "Track",
			onClick = onLoop,
		}),
		iconButton({ key = "prev", glyph = "player-skip-back", enabled = has, onClick = onPrevious }),
		iconButton({
			key = "play",
			glyph = playing and "player-pause" or "player-play",
			variant = "primary",
			width = 48,
			height = 48,
			enabled = has,
			onClick = onToggle,
		}),
		iconButton({ key = "next", glyph = "player-skip-forward", enabled = has, onClick = onNext }),
		iconButton({
			key = "shuffle",
			glyph = "arrows-shuffle",
			enabled = has and shuffle ~= nil,
			selected = shuffle == true,
			onClick = onShuffle,
		}),
	}))
	table.insert(children, ui.row({ key = "main", align = "center", gap = 20 }, {
		artNode(artPath),
		ui.column({ key = "side", align = "start", gap = 14, flexGrow = 1 }, side),
	}))

	-- Progress: times only with a player (S2, S3).
	local progress = {}
	if has then
		table.insert(progress, ui.label({ key = "pos", text = format.formatTime(shownMs), fontSize = 12, color = "on_surface_variant", width = 40 }))
	end
	-- Snapped to the slider step so its echo equals this value (see onSeekChange).
	local maxMs = lengthMs > 0 and lengthMs or 1
	renderedSeek = math.min(math.floor(shownMs / SEEK_STEP_MS + 0.5) * SEEK_STEP_MS, maxMs)
	table.insert(progress, ui.slider({
		key = "seek",
		min = 0,
		max = maxMs,
		step = SEEK_STEP_MS,
		value = renderedSeek,
		controlSize = "sm",
		enabled = has and lengthMs > 0,
		flexGrow = 1,
		onChange = onSeekChange,
		onDragEnd = onSeekEnd,
	}))
	if has then
		table.insert(progress, ui.label({ key = "len", text = format.formatTime(lengthMs), fontSize = 12, color = "on_surface_variant", width = 40 }))
	end
	table.insert(children, ui.row({ key = "progress", align = "center", gap = 12 }, progress))

	table.insert(children, ui.separator({ key = "sep", color = "surface_container" }))

	-- Volume (S4): speaker icon with the "Volumen" text as its tooltip, no visible label.
	local volRow = {
		ui.row({ key = "vol-icon", tooltip = has and noctalia.tr("panel.volume") or nil }, {
			ui.glyph({ name = "volume", size = 20, color = "on_surface_variant" }),
		}),
	}
	table.insert(volRow, ui.slider({
		key = "volume",
		min = 0,
		max = 100,
		step = 1,
		value = volume or 0,
		controlSize = "sm",
		enabled = has and volume ~= nil,
		flexGrow = 1,
		onChange = onVolumeChange,
		onDragEnd = onVolumeEnd,
	}))
	if has and volume ~= nil then
		table.insert(volRow, ui.label({ key = "vol-pct", text = tostring(volume) .. "%", fontSize = 12, color = "on_surface_variant", width = 40 }))
	end
	table.insert(children, ui.row({ key = "volume-row", align = "center", gap = 12 }, volRow))

	panel.render(ui.column({ gap = 16, padding = 20, fill = "surface" }, children))
end

function onOpen(context)
	isOpen = true
	trackKey = ""
	seekValue, dragging, seekHoldTicks = nil, false, 0
	pendingStatus, pendingTicks = nil, 0
	modeHold, modePoll = 0, 0
	noctalia.setUpdateInterval(POLL_MS)
	panel.setWantsSecondTicks(true)
	sync()
	render()
end

function update()
	if not isOpen then return end
	sync()
	-- Converge shuffle/loop to the player's real state, which also picks up
	-- changes made in the player's own UI (S21).
	if modeHold > 0 then
		modeHold -= 1
		if modeHold == 0 then
			readShuffle()
			readLoop()
		end
	else
		modePoll += 1
		if modePoll >= MODE_POLL_TICKS then
			modePoll = 0
			readShuffle()
			readLoop()
		end
	end
	-- Release the seek target once the player has reported the new position.
	if not dragging and seekValue ~= nil then
		seekHoldTicks -= 1
		if seekHoldTicks <= 0 then
			seekValue = nil
		end
	end
	if pendingStatus ~= nil then
		pendingTicks -= 1
		if pendingTicks <= 0 then
			pendingStatus = nil
		end
	end
	render()
end

function onClose()
	isOpen = false
	panel.setWantsSecondTicks(false)
end
