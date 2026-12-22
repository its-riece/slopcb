-- Share: settings as text, for import and export.
--
-- A string is "SlopCB:<format>:<addon version>:<kind>:<payload>". The only
-- kind is "config": every setting, imported in place of the current ones. The
-- addon version is the copy that exported it, so an older copy can name the
-- version to update to. In format 1 the payload is the JSON itself; from 2 on
-- it is the JSON compressed (zlib) and Base64-encoded, a fraction of the
-- length, because pasting a long string into the game's edit box lags. Both
-- import. The JSON is the saved table (SlopCBDB). Parsing uses
-- C_EncodingUtil, so nothing pasted runs as code.
--
-- Import is strict: any unknown key or bad value rejects the whole string and
-- names the problem. Nothing is changed until a string has passed.

local addonName, ns = ...

local Share = {}
ns.Share = Share

local VERSION = 2
local ADDON_VERSION = C_AddOns.GetAddOnMetadata(addonName, "Version")

-- Validation ------------------------------------------------------------------
-- Each check takes the JSON value and its path ("bars.player.height") and
-- returns the value to save, or raises a problem with Fail.

local function Fail(path, message)
  error({ problem = path .. ": " .. message }, 0)
end

local function IsList(value)
  if type(value) ~= "table" then
    return false
  end
  local count = 0
  for _ in pairs(value) do
    count = count + 1
  end
  return count == #value
end

-- A JSON object. An empty one may come back as an empty list.
local function IsObject(value)
  return type(value) == "table" and not (IsList(value) and next(value))
end

local function Number(min, max)
  return function(value, path)
    if type(value) ~= "number" or value ~= value then
      Fail(path, "should be a number")
    end
    if value < min or value > max then
      Fail(path, ("should be between %s and %s"):format(min, max))
    end
    return value
  end
end

local function Boolean(value, path)
  if type(value) ~= "boolean" then
    Fail(path, "should be true or false")
  end
  return value
end

local function Set(...)
  local set = {}
  for _, value in ipairs({ ... }) do
    set[value] = true
  end
  return set
end

-- `values`: a set of the allowed strings.
local function OneOf(values)
  return function(value, path)
    if type(value) ~= "string" or not values[value] then
      Fail(path, ("%q isn't one of the allowed values"):format(tostring(value)))
    end
    return value
  end
end

local function Text(what)
  return function(value, path)
    if type(value) ~= "string" then
      Fail(path, "should be " .. what)
    end
    return value
  end
end

-- The panel saves an opacity on every colour, so a 4th value is allowed
-- everywhere.
local function Color(value, path)
  if not IsList(value) or (#value ~= 3 and #value ~= 4) then
    Fail(path, "should be a color: [red, green, blue] or [red, green, blue, opacity], each 0 to 1")
  end
  local check = Number(0, 1)
  local color = {}
  for i, part in ipairs(value) do
    color[i] = check(part, ("%s[%d]"):format(path, i))
  end
  return color
end

-- A LibSharedMedia name. The importer may not have it: LSM:Fetch then falls
-- back to its default.
local function MediaName(value, path)
  if type(value) ~= "string" or value == "" then
    Fail(path, "should be a SharedMedia name")
  end
  return value
end

local POINTS = Set("TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT")

-- Checks every key of `value` against the spec tables; returns the saved form.
local function ValidateTable(value, path, ...)
  if not IsObject(value) then
    Fail(path, "should be a table of settings")
  end
  local specs = { ... }
  local result = {}
  for key, item in pairs(value) do
    local check
    for _, spec in ipairs(specs) do
      check = check or spec[key]
    end
    if not check then
      Fail(path, ("has a key SlopCB doesn't know: %q"):format(tostring(key)))
    end
    result[key] = check(item, path .. "." .. key)
  end
  return result
end

-- Every key of `required` must be there.
local function Require(result, path, required)
  for _, key in ipairs(required) do
    if result[key] == nil then
      Fail(path, "needs " .. key)
    end
  end
  return result
end

-- An anchor `{ to, point, relativePoint, x, y }` plus `extra` keys; `to` from
-- `targets`, offsets within the panel's slider ranges.
local function Anchor(targets, xLimit, yLimit, extra)
  local spec = {
    to = OneOf(targets),
    point = OneOf(POINTS),
    relativePoint = OneOf(POINTS),
    x = Number(-xLimit, xLimit),
    y = Number(-yLimit, yLimit),
  }
  for key, check in pairs(extra or {}) do
    spec[key] = check
  end
  return function(value, path)
    return Require(ValidateTable(value, path, spec), path, { "to", "point", "relativePoint", "x", "y" })
  end
end

-- Font keys: a text holds them or takes them from its bar, a bar from All bars.
local TEXT_STYLE = {
  font = MediaName,
  fontSize = Number(6, 32),
  fontOutline = OneOf(Set("NONE", "OUTLINE", "THICKOUTLINE")),
  fontColor = Color,
  fontShadow = Boolean,
}

local TEXT_ONLY = {
  codes = Text("a line of codes"),
  anchor = Anchor(Set("bar", "icon", "all"), 400, 200),
  justify = OneOf(Set("LEFT", "CENTER", "RIGHT")),
  width = Number(0, 600),
  gap = Number(0, 200),
  classColor = Boolean,
}

local function Texts(value, path)
  if not IsList(value) then
    Fail(path, "should be a list of texts")
  end
  local texts = {}
  for i, text in ipairs(value) do
    local textPath = ("%s[%d]"):format(path, i)
    texts[i] = Require(ValidateTable(text, textPath, TEXT_ONLY, TEXT_STYLE), textPath,
      { "codes", "anchor", "justify", "width", "gap" })
  end
  return texts
end

-- All bars' keys, which any bar can also hold.
local BAR_STYLE = {
  texture = MediaName,
  background = Color,
  borderColor = Color,
  borderSize = Number(0, 10),
  spacing = Number(0, 10),
  castColor = Color,
  channelColor = Color,
  uninterruptibleColor = Color,
  finishedColor = Color,
  interruptedColor = Color,
  youColor = Color,
  showIcon = Boolean,
  height = Number(4, 60),
  iconSize = Number(0, 80),
  iconSide = OneOf(Set("LEFT", "RIGHT")),
  iconPlacement = OneOf(Set("INSIDE", "OUTSIDE")),
  iconPosition = OneOf(Set("TOP", "CENTER", "BOTTOM")),
  iconX = Number(-200, 200),
  iconY = Number(-200, 200),
  texts = Texts,
}

-- A SlopAuras group's name; not checked against SlopAuras, which may not be
-- loaded, and a name no group has leaves the bar on its frame.
local function GroupName(value, path)
  if type(value) ~= "string" or value == "" then
    Fail(path, "should be a SlopAuras group's name")
  end
  return value
end

local BAR_ONLY = {
  enabled = Boolean,
  width = Number(0, 800),
  anchor = Anchor(Set("frame", "screen"), 2000, 2000, { group = GroupName }),
  plates = OneOf(Set("enemy", "friendly", "both")),
  castSound = Boolean,
  castSoundWait = Number(0, 10),
}

-- Returns { shared = { ... }, bars = { [kind] = { ... } } }, every kind
-- present. A bar or shared table left out is empty: all defaults.
local function ValidateConfig(value)
  if not IsObject(value) then
    Fail("config", "should be a table with shared and bars")
  end
  for key in pairs(value) do
    if key ~= "shared" and key ~= "bars" then
      Fail("config", ("has a key SlopCB doesn't know: %q"):format(tostring(key)))
    end
  end
  local config = { shared = {}, bars = {} }
  if value.shared ~= nil then
    config.shared = ValidateTable(value.shared, "shared", BAR_STYLE, TEXT_STYLE)
  end
  local bars = value.bars or {}
  if not IsObject(bars) then
    Fail("bars", "should be a table of bars by kind")
  end
  local kinds = {}
  for _, entry in ipairs(ns.KINDS) do
    kinds[entry.kind] = entry
  end
  for kind, bar in pairs(bars) do
    local entry = kinds[kind]
    if not entry then
      Fail("bars", ("has a bar SlopCB doesn't know: %q"):format(tostring(kind)))
    end
    local path = "bars." .. kind
    local result = ValidateTable(bar, path, BAR_ONLY, BAR_STYLE, TEXT_STYLE)
    -- Party and nameplate bars sit on their frames only.
    if entry.frameOnly and result.anchor and result.anchor.to ~= "frame" then
      Fail(path .. ".anchor.to", "should be \"frame\" for this bar")
    end
    config.bars[kind] = result
  end
  for kind in pairs(kinds) do
    config.bars[kind] = config.bars[kind] or {}
  end
  return config
end

-- Export ------------------------------------------------------------------------
-- The saved form copied, so nothing saved changes.

-- The saved keys the spec tables know (pairs reads raw keys, not the
-- metatable's fallbacks). A key import wouldn't take stays out, so every
-- export imports.
local function Copy(saved, ...)
  local result = {}
  for key, value in pairs(saved) do
    for _, spec in ipairs({ ... }) do
      if spec[key] then
        result[key] = type(value) == "table" and CopyTable(value) or value
        break
      end
    end
  end
  -- A copied texts list: each text keeps only the keys import takes.
  if result.texts then
    result.texts = {}
    for i, text in ipairs(rawget(saved, "texts")) do
      local copy = Copy(text, TEXT_ONLY, TEXT_STYLE)
      copy.anchor = text.anchor and Copy(text.anchor, { to = true, point = true, relativePoint = true, x = true, y = true })
      result.texts[i] = copy
    end
  end
  return result
end

-- Bars with nothing changed are left out.
function Share.Export()
  local bars = {}
  for _, entry in ipairs(ns.KINDS) do
    local bar = Copy(ns.settings[entry.kind], BAR_ONLY, BAR_STYLE, TEXT_STYLE)
    if next(bar) then
      bars[entry.kind] = bar
    end
  end
  local config = { shared = Copy(ns.shared, BAR_STYLE, TEXT_STYLE), bars = bars }
  -- The zlib wrapper's checksum lets import tell a cut-off paste from a whole one.
  local json = C_EncodingUtil.SerializeJSON(config)
  local packed = C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString(json, Enum.CompressionMethod.Zlib))
  return ("SlopCB:%d:%s:config:%s"):format(VERSION, ADDON_VERSION, packed)
end

-- Import ------------------------------------------------------------------------

local function Unpack(payload)
  return C_EncodingUtil.DecompressString(C_EncodingUtil.DecodeBase64((payload:gsub("%s", ""))),
    Enum.CompressionMethod.Zlib)
end

-- Returns a string's format, addon version (nil when it's not a plain
-- version, since it's shown to the player), kind and payload. Kind and
-- payload are nil for a format this copy doesn't know.
local function Parse(text)
  local format, rest = text:match("^SlopCB:(%d+):(.*)$")
  format = tonumber(format)
  if not format then
    return nil
  end
  local version = rest:match("^([%w%.%-]+):")
  rest = rest:match("^[^:]*:(.*)$") or ""
  if format > VERSION then
    return format, version
  end
  local kind, json = rest:match("^(%a+):(.*)$")
  return format, version, kind, json
end

-- Whether dotted version `a` is later than `b`.
local function IsLater(a, b)
  local parts = {}
  for number in b:gmatch("%d+") do
    parts[#parts + 1] = tonumber(number)
  end
  local i = 0
  for number in a:gmatch("%d+") do
    i = i + 1
    local mine = parts[i] or 0
    if tonumber(number) ~= mine then
      return tonumber(number) > mine
    end
  end
  return false
end

-- `message`, plus a suggestion to update when the string is from a later
-- SlopCB than this one.
local function WithVersion(message, version)
  if not (version and IsLater(version, ADDON_VERSION)) then
    return message
  end
  local hint = "%s. This import is from SlopCB %s and you have %s. Updating may fix it."
  return hint:format(message, version, ADDON_VERSION)
end

-- Returns the saved form of a config string (ValidateConfig), or nil and a
-- message.
function Share.Import(text)
  text = strtrim(text or "")
  if text == "" then
    return nil, "Nothing pasted"
  end
  local format, version, kind, json = Parse(text)
  if format and format > VERSION then
    if version then
      local newer = "This import is from SlopCB %s and you have %s. Update SlopCB to import it."
      return nil, newer:format(version, ADDON_VERSION)
    end
    return nil, "This import is from a newer version of SlopCB. Update SlopCB to import it."
  end
  if not kind then
    return nil, "This isn't a SlopCB import. It should start with \"SlopCB:\"."
  end
  if kind ~= "config" then
    return nil, WithVersion(("Unknown kind of import: %q"):format(kind), version)
  end
  if format >= 2 then
    local unpacked, unpackedJSON = pcall(Unpack, json)
    if not unpacked or not unpackedJSON then
      return nil, "This import is cut off or changed. Copy it again in full."
    end
    json = unpackedJSON
  end
  local parsed, value = pcall(C_EncodingUtil.DeserializeJSON, json)
  if not parsed or value == nil then
    return nil, "The part after the prefix isn't valid JSON"
  end
  local ok, result = pcall(ValidateConfig, value)
  if not ok then
    if type(result) == "table" and result.problem then
      return nil, "Not imported. " .. WithVersion(result.problem, version)
    end
    error(result, 0)
  end
  return result
end
