-- Album art: ui.image only loads local files, so remote artUrl values are
-- downloaded once into the plugin data directory and reused from there.

local art = {}

local ready: { [string]: string } = {} -- url -> local path
local pending: { [string]: boolean } = {}
local failedAt: { [string]: number } = {} -- url -> nowMs() of the last failed download
local RETRY_MS = 30000

-- Stable file name for a URL (djb2 hash), so the same cover is not downloaded twice.
local function fileName(url: string): string
	local h = 5381
	for i = 1, #url do
		h = (h * 33 + string.byte(url, i)) % 4294967296
	end
	return string.format("art-%08x", h)
end

-- Returns a local path for artUrl now, or nil. When the file still has to be
-- downloaded, starts the download and calls onReady(path) once it lands.
function art.resolve(url: string?, onReady: ((string) -> ())?): string?
	if url == nil or url == "" then
		return nil
	end
	if url:sub(1, 7) == "file://" then
		return url:sub(8)
	end
	if ready[url] then
		return ready[url]
	end
	local dir = noctalia.pluginDataDir()
	if dir == nil then
		return nil
	end
	local path = dir .. "/" .. fileName(url)
	if noctalia.fileExists(path) then
		ready[url] = path
		return path
	end
	local failed = failedAt[url]
	if failed ~= nil and noctalia.nowMs() - failed < RETRY_MS then
		return nil
	end
	if not pending[url] then
		pending[url] = true
		noctalia.download(url, path, function(ok)
			pending[url] = nil
			if ok then
				failedAt[url] = nil
				ready[url] = path
				if onReady then onReady(path) end
			else
				failedAt[url] = noctalia.nowMs()
			end
		end)
	end
	return nil
end

return art
