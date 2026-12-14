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

-- Visualizer ring (S28): 56 thin bars around the cover. There is no overlay
-- container, so the bars sit in a row above the cover and translateX/Y (paint
-- only, no relayout) move each one onto the circle.
local RING_BARS = 56
local RING_SIZE = 176
local RING_RADIUS = 80
local BAR_W = 3
local BAR_H = 14
local RING_SPIN_DEG_S = 12
local visMode = "off" -- "off" | "decorative" | "audio"
local visTime = 0 -- seconds of animation while playing
local visLevels = {} -- smoothed bar heights, 0-1
local audioLevels = {} -- latest cava frame, 0-1
local frameTicking = false
local RING_FRAME_MS = 33 -- redraw the ring at ~30 fps: each redraw rebuilds the panel tree
local sinceRedraw = 0
local cavaConf = "" -- set while a cava stream runs (audio mode)
local cavaGen = 0
for k = 1, RING_BARS do
	visLevels[k] = 0
	audioLevels[k] = 0
end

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

-- offsetY is a paint-only shift, used to center the cover inside the ring.
local function artNode(path: string?, bordered: boolean, offsetY: number)
	if path ~= nil then
		return ui.image({
			key = "art",
			path = path,
			width = ART_SIZE,
			height = ART_SIZE,
			radius = ART_SIZE / 2,
			fit = "cover",
			border = bordered and "primary" or nil,
			borderWidth = bordered and 2 or 0,
			translateY = offsetY,
		})
	end
	return ui.box({
		key = "art-empty",
		width = ART_SIZE,
		height = ART_SIZE,
		radius = ART_SIZE / 2,
		fill = "surface_container",
		translateY = offsetY,
	})
end

-- Target height (0-1) of bar k: a function of time in decorative mode, the
-- cava band in audio mode (audio falls back to decorative without cava).
local function barTarget(k: number): number
	if visMode == "audio" and cavaConf ~= "" then
		return audioLevels[k]
	end
	local t = visTime
	return 0.35 + 0.65 * math.abs(math.sin(t * 2.1 + k * 0.45) * math.cos(t * 1.3 + k * 0.17)) * (0.6 + 0.4 * math.sin(t * 0.7 + k))
end

local function ringNode(artPath: string?)
	-- Layout: the bar row (BAR_H tall) on top of the cover, both centered in a
	-- RING_SIZE square. Ring center in that square is RING_SIZE / 2.
	local center = RING_SIZE / 2
	local top = (RING_SIZE - BAR_H - ART_SIZE) / 2
	local rowLeft = (RING_SIZE - RING_BARS * BAR_W) / 2
	local barCy = top + BAR_H / 2
	local spin = visTime * RING_SPIN_DEG_S
	local bars = {}
	for k = 1, RING_BARS do
		local deg = (k - 1) * 360 / RING_BARS + spin
		local rad = math.rad(deg)
		local slotCx = rowLeft + (k - 1) * BAR_W + BAR_W / 2
		bars[k] = ui.box({
			key = "bar" .. k,
			width = BAR_W,
			height = BAR_H,
			radius = 1.5,
			fill = (k % 3 == 0) and "secondary" or "primary",
			rotation = deg,
			translateX = center + RING_RADIUS * math.sin(rad) - slotCx,
			translateY = center - RING_RADIUS * math.cos(rad) - barCy,
			scaleY = 0.4 + visLevels[k] * 1.6,
		})
	end
	local coverTop = top + BAR_H
	return ui.column({ key = "ring", width = RING_SIZE, height = RING_SIZE, align = "center", justify = "center", gap = 0 }, {
		ui.row({ key = "bars", gap = 0 }, bars),
		artNode(artPath, false, center - ART_SIZE / 2 - coverTop),
	})
end

-- runStream gives no handle to stop it, so cava is killed by its unique config
-- path. cavaGen drops the lines and the late start of a stream that belongs to
-- an earlier open of the panel.
local function stopCava()
	cavaGen += 1
	if cavaConf ~= "" then
		noctalia.runAsync({ "pkill", "-f", "cava -p " .. cavaConf })
		cavaConf = ""
	end
end

-- cava prints one line per frame: 56 values 0-1000 separated by ';'.
local function onCavaLine(line: string)
	local k = 1
	for v in string.gmatch(line, "%d+") do
		if k > RING_BARS then break end
		audioLevels[k] = math.clamp(tonumber(v) / 1000, 0, 1)
		k += 1
	end
end

local function startCava()
	cavaGen += 1
	local gen = cavaGen
	local conf = noctalia.pluginDataDir() .. "/cava.conf"
	local q = "'" .. conf .. "'"
	-- Check, cleanup of an earlier cava and config first; '[c]ava' keeps pkill -f
	-- from matching (and killing) this sh, whose own command line holds the pattern.
	local prepare = "command -v cava >/dev/null || exit 1; pkill -f '[c]ava -p " .. conf .. "'; "
		.. "printf '%s\\n' '[general]' 'bars = 56' 'framerate = 60' '[output]' 'method = raw' "
		.. "'raw_target = /dev/stdout' 'data_format = ascii' 'ascii_max_range = 1000' "
		.. "'bar_delimiter = 59' 'frame_delimiter = 10' > " .. q
	noctalia.runAsync({ "sh", "-c", prepare }, function(result)
		if gen ~= cavaGen or not isOpen or visMode ~= "audio" or result.exitCode ~= 0 then return end
		cavaConf = conf
		noctalia.runStream("cava -p " .. conf, function(line)
			if gen == cavaGen then onCavaLine(line) end
		end)
	end)
end

-- Frame ticks only while the ring is on and the player is playing (S28).
local function syncFrameTick(playing: boolean)
	local want = isOpen and visMode ~= "off" and playing
	if want ~= frameTicking then
		frameTicking = want
		panel.setNeedsFrameTick(want)
	end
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
	-- Like the seek slider, this one fires onChange right after render() sets
	-- its value; that echo equals the known volume and is not a user move.
	if v == nil then return end
	local target = math.clamp(math.floor(v + 0.5), 0, 100)
	if target == volume then return end
	volume = target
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
	syncFrameTick(playing)
	if not playing then
		for k = 1, RING_BARS do visLevels[k] = 0 end
	end
	table.insert(children, ui.row({ key = "main", align = "center", gap = 20 }, {
		visMode ~= "off" and ringNode(artPath) or artNode(artPath, true, 0),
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
	-- Until the volume is read, a disabled placeholder with its own key stands
	-- in: the real slider must never be given a made-up 0. Reopening the panel
	-- quickly took it 50 -> 0 -> 50, and the late echo of that 0 arrived after
	-- the read and set the player to 0.
	if has and volume ~= nil then
		table.insert(volRow, ui.slider({
			key = "volume",
			min = 0,
			max = 100,
			step = 1,
			value = volume,
			controlSize = "sm",
			flexGrow = 1,
			onChange = onVolumeChange,
			onDragEnd = onVolumeEnd,
		}))
	else
		table.insert(volRow, ui.slider({
			key = "volume-pending",
			min = 0,
			max = 100,
			value = 0,
			controlSize = "sm",
			enabled = false,
			flexGrow = 1,
		}))
	end
	if has and volume ~= nil then
		table.insert(volRow, ui.label({ key = "vol-pct", text = tostring(volume) .. "%", fontSize = 12, color = "on_surface_variant", width = 40 }))
	end
	table.insert(children, ui.row({ key = "volume-row", align = "center", gap = 12 }, volRow))

	-- No fill: the shell's translucent panel background shows through, like the
	-- built-in and claudecode panels (L28).
	panel.render(ui.column({ gap = 16, padding = 20 }, children))
end

function onOpen(context)
	isOpen = true
	trackKey = ""
	seekValue, dragging, seekHoldTicks = nil, false, 0
	pendingStatus, pendingTicks = nil, 0
	modeHold, modePoll = 0, 0
	-- Set in the widget's settings dialog; the widget publishes it (S28).
	visMode = noctalia.state.get("visualizer") or "off"
	if visMode == "audio" then startCava() end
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

function onFrameTick(deltaMs)
	if not frameTicking then return end
	sinceRedraw += tonumber(deltaMs) or 16
	if sinceRedraw < RING_FRAME_MS then return end
	visTime += sinceRedraw / 1000
	sinceRedraw = 0
	for k = 1, RING_BARS do
		visLevels[k] += (barTarget(k) - visLevels[k]) * 0.4
	end
	render()
end

function onClose()
	isOpen = false
	panel.setWantsSecondTicks(false)
	syncFrameTick(false)
	stopCava()
end
