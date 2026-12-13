--!nonstrict
-- Spanish <-> English translator launcher provider.
--
-- Usage from the launcher: `/tr <text>`. The direction is detected automatically.
-- Press Enter on a result to copy it to the clipboard.
-- Translation uses Google Translate's public `translate_a/single` endpoint or DeepL's `v2/translate` endpoint.

-- provider|source|target|text -> { text, detected }
local cache = {}
local pending = {}

-- Latest onQuery input. `generation` lets a superseded request drop its results.
local currentQuery = ""
local generation = 0

-- Google returns [[[ "segment", "orig", ... ], ...], ...]; the translation is the
-- concatenation of segment[1] across the first array.
local function parseGoogle(body)
  local decoded = noctalia.json.decode(body)
  if type(decoded) ~= "table" or type(decoded[1]) ~= "table" then
    return nil
  end
  local parts = {}
  for _, segment in decoded[1] do
    if type(segment) ~= "table" or type(segment[1]) ~= "string" then
      continue
    end
    table.insert(parts, segment[1])
  end
  if #parts == 0 then
    return nil
  end

  -- auto detected source language
  local source = nil
  if type(decoded[3]) == "string" then
    source = decoded[3]:lower()
  end

  return table.concat(parts), source
end

-- Maps a failed response to a user-facing message. `extra` holds provider-specific codes.
local function httpError(res, extra)
  if not res.ok or res.status == 0 then
    return "Connection error - is the network up?"
  end
  if extra and extra[res.status] then
    return extra[res.status]
  end
  if res.status == 429 then
    return "Rate limit exceeded: Please slow down"
  elseif res.status >= 500 then
    return "Internal Server Error / Service Unavailable: Try again later"
  end
  return "Translation error"
end

local function fetchGoogle(text, from, target, onDone)
  local url = `https://translate.googleapis.com/translate_a/single?client=dict-chrome-ex&sl={from}&tl={target}&dt=t&q={noctalia.string.urlEncode(text)}`
  noctalia.http({ url = url }, function(res)
    if not res.ok or res.status >= 400 then
      onDone(nil, httpError(res))
      return
    end
    local translated, source = parseGoogle(res.body)
    if translated then
      onDone(translated, nil, source)
    else
      onDone(nil, "Translation error")
    end
  end)
end

local DEEPL_ERRORS = {
  [403] = "Authorization failed: Invalid DeepL API key",
  [456] = "Quota exceeded: DeepL limit reached",
}

local function fetchDeepL(text, from, target, onDone)
  -- Trim: a pasted key often carries trailing whitespace, which would break both the
  -- free-tier suffix test below and the Authorization header.
  local configured = noctalia.getConfig("deepl_api_key")
  local apiKey = if type(configured) == "string" then noctalia.string.trim(configured) else ""
  if apiKey == "" then
    onDone(nil, "DeepL API Key is not present")
    return
  end

  -- Free-tier keys end in ":fx" and are only valid against the free endpoint.
  local url = if apiKey:match(":fx$")
    then "https://api-free.deepl.com/v2/translate"
    else "https://api.deepl.com/v2/translate"

  local headers = {
    `Authorization: DeepL-Auth-Key {apiKey}`,
    "Content-Type: application/json",
  }

  local body = noctalia.json.encode({
    text = { text },
    target_lang = target:upper(),
    source_lang = if from == "auto" then nil else from:upper(),
  })

  noctalia.http({ method = "POST", url = url, headers = headers, body = body }, function(res)
    if not res.ok or res.status >= 400 then
      onDone(nil, httpError(res, DEEPL_ERRORS))
      return
    end

    local decoded = noctalia.json.decode(res.body)
    if
      type(decoded) == "table"
      and type(decoded.translations) == "table"
      and type(decoded.translations[1]) == "table"
    then
      local source = decoded.translations[1].detected_source_language
      if type(source) == "string" then
        source = source:lower()
      end
      onDone(decoded.translations[1].text, nil, source)
    else
      onDone(nil, "Translation error")
    end
  end)
end

local function hintRow(title, subtitle, glyph)
  return { id = title, title = title, subtitle = subtitle, glyph = glyph }
end

local function resultRow(text, from, target)
  return {
    id = text,
    title = text,
    subtitle = `Translation ({from} → {target}) - press Enter to copy`,
    glyph = "language",
    presentation = "detail",
  }
end

local function translate(provider, text, from, target, onDone)
  local key = `{provider}|{from}|{target}|{text}`
  local cached = cache[key]
  if cached then
    onDone(cached.text, nil, cached.detected)
    return
  end

  -- Coalesce duplicate in-flight requests; only the latest listener is notified.
  if pending[key] then
    pending[key] = onDone
    return
  end
  pending[key] = onDone

  local fetchProvider = if provider == "deepl" then fetchDeepL else fetchGoogle
  fetchProvider(text, from, target, function(translated, err, detected)
    local listener = pending[key]
    pending[key] = nil
    if translated then
      cache[key] = { text = translated, detected = detected }
    end
    listener(translated, err, detected)
  end)
end

function onQuery(query)
  currentQuery = query
  generation += 1
  local requestGeneration = generation

  local text = noctalia.string.trim(query)
  if text == "" then
    launcher.setResults(query, { hintRow("Translate Spanish ↔ English", "Type any text - e.g. hola mundo", "language") })
    return
  end

  local provider = noctalia.getConfig("provider") or "google"
  launcher.setResults(query, { hintRow("Translating…", text, "loader") })

  local function publish(rows)
    if requestGeneration == generation then
      launcher.setResults(currentQuery, rows)
    end
  end

  local function fail(err)
    publish({ hintRow(err or "Translation error", text, "alert-triangle") })
  end

  local function request(from, target, onSuccess)
    if requestGeneration ~= generation then
      return
    end
    translate(provider, text, from, target, function(translated, err, detected)
      if translated then
        onSuccess(translated, detected)
      else
        fail(err)
      end
    end)
  end

  request("auto", "en", function(toEnglish, detected)
    if detected == "es" then
      publish({ resultRow(toEnglish, "es", "en") })
    elseif detected == "en" then
      request("en", "es", function(toSpanish)
        publish({ resultRow(toSpanish, "en", "es") })
      end)
    else
      -- Ambiguous detection (short or misspelled text): offer both directions.
      request("es", "en", function(forcedEnglish)
        request("en", "es", function(forcedSpanish)
          publish({ resultRow(forcedEnglish, "es", "en"), resultRow(forcedSpanish, "en", "es") })
        end)
      end)
    end
  end)
end

function onActivate(id)
  if id ~= "" then
    noctalia.copyToClipboard(id, "text/plain")
    noctalia.notify("Translator", "Copied to clipboard")
  end
end
