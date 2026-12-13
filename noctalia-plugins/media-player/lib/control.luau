-- The only place that runs player control commands.
-- Transport (previous/next/toggle) and volume-set go through `noctalia msg media`,
-- which targets the shell's active player. Reads, shuffle, loop and seek go through
-- `playerctl -p <bus id>`; the bus id comes from mediaPlayer().busName.

local control = {}

local BUS_PREFIX = "org.mpris.MediaPlayer2."

local function trim(s: string?): string
	return ((s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- "org.mpris.MediaPlayer2.firefox.instance_1_54695" -> "firefox.instance_1_54695".
function control.busId(player): string?
	if player == nil or player.busName == nil then
		return nil
	end
	local name = player.busName
	if name:sub(1, #BUS_PREFIX) == BUS_PREFIX then
		return name:sub(#BUS_PREFIX + 1)
	end
	return name
end

local function media(...)
	noctalia.runAsync({ "noctalia", "msg", "media", ... })
end

-- cb(ok, stdout): ok is false when the player does not support the command.
local function playerctl(player, args, cb)
	local id = control.busId(player)
	if id == nil then
		if cb then cb(false, "") end
		return
	end
	local argv = { "playerctl", "-p", id }
	for _, a in ipairs(args) do
		table.insert(argv, a)
	end
	if cb == nil then
		noctalia.runAsync(argv)
		return
	end
	noctalia.runAsync(argv, function(result)
		cb(result.exitCode == 0 and not result.timedOut, trim(result.stdout))
	end)
end

function control.previous()
	media("previous")
end

function control.next()
	media("next")
end

function control.toggle()
	media("toggle")
end

-- percent: 0-100, volume of the active player (not the system).
function control.setVolume(percent: number)
	local p = math.clamp(math.floor(percent + 0.5), 0, 100)
	media("volume-set", tostring(p))
end

-- cb(percent 0-100 or nil).
function control.readVolume(player, cb)
	playerctl(player, { "volume" }, function(ok, out)
		local v = ok and tonumber(out) or nil
		cb(v and math.floor(v * 100 + 0.5) or nil)
	end)
end

-- cb(true | false, or nil when unsupported).
function control.readShuffle(player, cb)
	playerctl(player, { "shuffle" }, function(ok, out)
		if not ok then
			cb(nil)
		else
			cb(out == "On")
		end
	end)
end

-- cb(ok).
function control.toggleShuffle(player, cb)
	playerctl(player, { "shuffle", "Toggle" }, function(ok)
		if cb then cb(ok) end
	end)
end

-- cb("None" | "Playlist" | "Track", or nil when unsupported).
function control.readLoop(player, cb)
	playerctl(player, { "loop" }, function(ok, out)
		if ok and (out == "None" or out == "Playlist" or out == "Track") then
			cb(out)
		else
			cb(nil)
		end
	end)
end

-- Cycle None -> Playlist -> Track -> None.
function control.nextLoop(mode: string?): string
	if mode == "None" then
		return "Playlist"
	elseif mode == "Playlist" then
		return "Track"
	end
	return "None"
end

-- mode: "None" | "Playlist" | "Track"; cb(ok).
function control.setLoop(player, mode: string, cb)
	playerctl(player, { "loop", mode }, function(ok)
		if cb then cb(ok) end
	end)
end

-- Jump to an absolute position in milliseconds.
function control.seek(player, ms: number)
	playerctl(player, { "position", string.format("%.3f", math.max(0, ms) / 1000) })
end

return control
