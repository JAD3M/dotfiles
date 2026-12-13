-- Pure text helpers shared by the panel and the bar widget.

local format = {}

-- 67000 -> "1:07"; nil or negative -> "0:00".
function format.formatTime(ms: number?): string
	local total = math.max(0, math.floor((ms or 0) / 1000))
	return string.format("%d:%02d", total // 60, total % 60)
end

-- { "A", "B" } -> "A, B"; nil or empty -> "".
function format.joinArtists(artists: { string }?): string
	if artists == nil then
		return ""
	end
	return table.concat(artists, ", ")
end

-- Bar text for a mediaPlayer() snapshot.
-- content: "title_artist" ("Título — Artista"), "title" or "artist".
function format.trackLabel(player, content: string): string
	if player == nil then
		return ""
	end
	local title = player.title or ""
	local artist = format.joinArtists(player.artists)
	if content == "title" then
		return title
	elseif content == "artist" then
		return artist
	end
	if title ~= "" and artist ~= "" then
		return title .. " — " .. artist
	end
	return title ~= "" and title or artist
end

return format
