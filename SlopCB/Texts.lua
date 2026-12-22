-- A bar's texts. Each text is a code line such as "[spellName]" or
-- "[remaining] / [total]", placed on the status bar, the icon or both.
--
-- Two kinds of line, because of secret values:
-- - Time lines hold only time codes. A duration text binding writes them
--   every frame from the cast's duration object (SetTextFormat, one "{}" per
--   code).
-- - Other lines go through one SetFormattedText(format, ...), which accepts
--   secret values, so Lua never joins or compares the spell name or target.
-- SetTextFormat doesn't take a secret format string (AllowedWhenUntainted,
-- DurationTextBindingObjectAPIDocumentation.lua), so one line can't hold both:
-- in a line with other codes a time code prints as "[remaining?]".

local _, ns = ...
local LSM = LibStub("LibSharedMedia-3.0")

-- Whole seconds from a minute up, tenths below it.
local timeFormatter = C_StringUtil.CreateSecondsFormatter()
timeFormatter:SetDefaultAbbreviation(Enum.SecondsFormatterAbbreviation.OneLetter)
timeFormatter:SetMinInterval(Enum.SecondsFormatterInterval.Seconds)
timeFormatter:SetMillisecondsThreshold(60)

local TIME_CODES = {
  remaining = Enum.DurationTextBindingProperty.RemainingDuration,
  elapsed = Enum.DurationTextBindingProperty.ElapsedDuration,
  total = Enum.DurationTextBindingProperty.TotalDuration,
}

-- Values read at the cast's start (Bar:Start); both can be secret.
local CODES = {
  spellName = function(bar) return bar.spellName end,
  target = function(bar) return bar.targetName end,
}

-- What the test cast shows for each code. Its target is you.
local TEST_VALUES = { spellName = "Test cast", remaining = "1.5", elapsed = "1.0", total = "2.5" }

-- The order the panel lists them in.
ns.CODE_NAMES = { "spellName", "target", "remaining", "elapsed", "total" }

-- Stands for "You" in a line's twin format until Layout knows the colour.
local YOU_MARK = "\001"
-- Starts a font colour escape in a line's class format until Layout knows
-- the text's font colour.
local FONT_MARK = "\002"

local function Escape(literal)
  return (literal:gsub("%%", "%%%%"))
end

-- A line's compiled form, cached by line:
-- - time: format with "{}" per code, properties in order, test (the line
--   with test values).
-- - otherwise: format and codes (one "%s" each); with [target], youFormat and
--   youCodes, the same line with "You" in its place (hasTarget), and
--   classFormat, the line with everything but the target in font colour
--   escapes; hasName for [spellName], whose texts show the interrupt message.
-- An unknown code, or a time code in a line with other codes, prints as
-- "[code?]" (mixed is set for the latter).
local compiled = {}

local function Compile(line)
  if compiled[line] then
    return compiled[line]
  end
  local plain, timed = false, false
  for code in line:gmatch("%[(.-)%]") do
    plain = plain or CODES[code] ~= nil
    timed = timed or TIME_CODES[code] ~= nil
  end
  local result = { time = timed and not plain, mixed = timed and plain }
  local format, you, test, codes, youCodes, properties, from = {}, {}, {}, {}, {}, {}, 1
  local class = {}
  local function Literal(text)
    if result.time then
      format[#format + 1], test[#test + 1] = text, text
    else
      format[#format + 1], you[#you + 1] = Escape(text), Escape(text)
      if text ~= "" then
        class[#class + 1] = FONT_MARK .. Escape(text) .. "|r"
      end
    end
  end
  for start, code, after in line:gmatch("()%[(.-)%]()") do
    Literal(line:sub(from, start - 1))
    if result.time and TIME_CODES[code] then
      format[#format + 1], test[#test + 1] = "{}", TEST_VALUES[code]
      properties[#properties + 1] = TIME_CODES[code]
    elseif not result.time and CODES[code] then
      format[#format + 1] = "%s"
      codes[#codes + 1] = code
      if code == "target" then
        you[#you + 1] = YOU_MARK
        class[#class + 1] = "%s"
        result.hasTarget = true
      else
        you[#you + 1] = "%s"
        class[#class + 1] = FONT_MARK .. "%s|r"
        youCodes[#youCodes + 1] = code
      end
      result.hasName = result.hasName or code == "spellName"
    else
      Literal("[" .. code .. "?]")
    end
    from = after
  end
  Literal(line:sub(from))
  result.format = table.concat(format)
  if result.time then
    result.properties, result.test = properties, table.concat(test)
  else
    result.codes, result.youFormat, result.youCodes = codes, table.concat(you), youCodes
    result.classFormat = table.concat(class)
  end
  compiled[line] = result
  return result
end

-- Whether a code line mixes time codes with others (the panel warns).
function ns.MixedLine(line)
  return Compile(line).mixed
end

-- Layout ---------------------------------------------------------------------------

-- A saved text read through its bar: its own keys, then the bar's (font keys
-- fall back text -> bar -> All bars). A text in an inherited list belongs to
-- no single bar, so this is a view, not a metatable on the saved table.
function ns.TextView(text, settings)
  return setmetatable({}, {
    __index = function(_, key)
      local value = text[key]
      if value == nil then
        return settings[key]
      end
      return value
    end,
  })
end

-- "TOP", "BOTTOM" or "" for a point; "LEFT", "RIGHT" or "" for the other axis.
local function Vertical(point)
  return point:match("TOP") or point:match("BOTTOM") or ""
end

local function Horizontal(point)
  return point:match("LEFT") or point:match("RIGHT") or ""
end

local function Style(fontString, text)
  fontString:SetFont(LSM:Fetch("font", text.font), text.fontSize,
    text.fontOutline ~= "NONE" and text.fontOutline or "")
  fontString:SetTextColor(unpack(text.fontColor))
  fontString:SetShadowColor(0, 0, 0, 1)
  fontString:SetShadowOffset(text.fontShadow and 1 or 0, text.fontShadow and -1 or 0)
  fontString:SetJustifyH(text.justify)
  fontString:SetWordWrap(false)
end

-- At its point, moved by X and Y in screen pixels. Width 0 inside its region
-- (the point's left or right side matches the region's) stretches it to the
-- region's far edge, gap screen pixels short, without reading any width; the
-- game ends a line that doesn't fit in "...". A text outside the region, or
-- with a width, has one point.
local function Place(fontString, region, text, pixel)
  local anchor = text.anchor
  local point, relativePoint = anchor.point, anchor.relativePoint
  local x, y = anchor.x * pixel, anchor.y * pixel
  local side = Horizontal(point)
  fontString:ClearAllPoints()
  fontString:SetWidth(0)
  if text.width > 0 or side ~= Horizontal(relativePoint) then
    fontString:SetPoint(point, region, relativePoint, x, y)
    fontString:SetWidth(text.width)
    return
  end
  local top, relativeTop, gap = Vertical(point), Vertical(relativePoint), text.gap * pixel
  if side == "LEFT" then
    fontString:SetPoint(point, region, relativePoint, x, y)
    fontString:SetPoint(top .. "RIGHT", region, relativeTop .. "RIGHT", -gap, y)
  elseif side == "RIGHT" then
    fontString:SetPoint(point, region, relativePoint, x, y)
    fontString:SetPoint(top .. "LEFT", region, relativeTop .. "LEFT", gap, y)
  else
    fontString:SetPoint(top .. "LEFT", region, relativeTop .. "LEFT", gap + x, y)
    fontString:SetPoint(top .. "RIGHT", region, relativeTop .. "RIGHT", -gap + x, y)
  end
end

-- Builds the bar's font strings from its texts. Each text has a twin in the
-- same spot, used by lines with [target]: the twin says "You" in youColor,
-- and which of the two shows comes from PlayerIsSpellTarget (CastTexts).
-- Font strings and bindings are kept and reused when texts are removed.
-- Bar:Fit places them.
function ns.LayoutTexts(bar)
  local settings = bar.settings
  local you = "|c" .. CreateColor(unpack(settings.youColor)):GenerateHexColor() .. "You|r"
  local texts = settings.texts
  for i, saved in ipairs(texts) do
    local text = bar.texts[i]
    if not text then
      text = {
        fontString = bar.textLayer:CreateFontString(nil, "OVERLAY"),
        twin = bar.textLayer:CreateFontString(nil, "OVERLAY"),
      }
      bar.texts[i] = text
    end
    local view = ns.TextView(saved, settings)
    local line = Compile(view.codes)
    text.line, text.fontColor, text.classColor = line, view.fontColor, saved.classColor
    Style(text.fontString, view)
    Style(text.twin, view)
    text.twin:SetShown(line.hasTarget == true)
    if line.hasTarget then
      text.youFormat = line.youFormat:gsub(YOU_MARK, you)
      local font = "|c" .. CreateColor(unpack(view.fontColor)):GenerateHexColor()
      text.classFormat = line.classFormat:gsub(FONT_MARK, font)
    end
    if line.time then
      local components = {}
      for j, property in ipairs(line.properties) do
        components[j] = { property = property, formatter = timeFormatter }
      end
      text.binding = text.binding or C_DurationUtil.CreateDurationTextBinding()
      text.binding:SetEnabled(false)
      text.binding:SetFontString(text.fontString)
      text.binding:SetTextFormat(line.format, components)
    elseif text.binding then
      text.binding:SetEnabled(false)
    end
    text.fontString:Show()
  end
  for i = #texts + 1, #bar.texts do
    local text = bar.texts[i]
    text.fontString:Hide()
    text.twin:Hide()
    if text.binding then
      text.binding:SetEnabled(false)
    end
  end
  bar.textCount = #texts
end

-- Places the bar's texts and their twins; pixel is UI units per screen pixel
-- at the bar's scale.
function ns.PlaceTexts(bar, pixel)
  local settings = bar.settings
  local regions = { bar = bar.status, icon = bar.icon, all = bar }
  for i = 1, bar.textCount do
    local text, view = bar.texts[i], ns.TextView(settings.texts[i], settings)
    local region = regions[view.anchor.to] or bar.status
    Place(text.fontString, region, view, pixel)
    Place(text.twin, region, view, pixel)
  end
end

-- States ---------------------------------------------------------------------------

local values = {}

local function Fill(fontString, format, codes, Value)
  for i, code in ipairs(codes) do
    values[i] = Value(code)
  end
  fontString:SetFormattedText(format, unpack(values, 1, #codes))
end

-- Shows the texts for a running cast, from the values Bar:Start read. While
-- the target shows, the line and its "You" twin take opposite alphas from
-- PlayerIsSpellTarget, a secret answer. A [target] text with classColor
-- colours only the target with its class colour (targetColor, from a secret
-- class): SetTextColor, which accepts it, colours the whole font string, and
-- everything else in the line sits in font colour escapes, which win for
-- their span (classFormat). The font colour's alpha stays. The twin keeps
-- the font colour.
local function CastText(text, Value, targetShown, isYou, targetColor)
  local line, fontString, twin = text.line, text.fontString, text.twin
  fontString:Show()
  fontString:SetTextColor(unpack(text.fontColor))
  if line.time then
    fontString:SetAlpha(1)
    return
  end
  if line.hasTarget and text.classColor and targetColor then
    Fill(fontString, text.classFormat, line.codes, Value)
    local r, g, b = targetColor:GetRGB()
    fontString:SetTextColor(r, g, b, text.fontColor[4] or 1)
  else
    Fill(fontString, line.format, line.codes, Value)
  end
  if not line.hasTarget then
    fontString:SetAlpha(1)
    return
  end
  twin:Show()
  Fill(twin, text.youFormat, line.youCodes, Value)
  if targetShown then
    fontString:SetAlphaFromBoolean(isYou, 0, 1)
    twin:SetAlphaFromBoolean(isYou, 1, 0)
  else
    fontString:SetAlpha(1)
    twin:SetAlpha(0)
  end
end

function ns.CastTexts(bar)
  local function Value(code)
    return CODES[code](bar)
  end
  for i = 1, bar.textCount do
    local text = bar.texts[i]
    CastText(text, Value, bar.targetShown, bar.isYou, bar.targetColor)
    if text.line.time then
      text.binding:SetDuration(bar.duration)
      text.binding:SetEnabled(true)
    end
  end
end

-- A new duration after a delay or channel update.
function ns.TimeTexts(bar)
  for i = 1, bar.textCount do
    local text = bar.texts[i]
    if text.line.time then
      text.binding:SetDuration(bar.duration)
    end
  end
end

-- The test cast: fixed values, and its target is you.
function ns.TestTexts(bar)
  local function Value(code)
    return TEST_VALUES[code] or ""
  end
  for i = 1, bar.textCount do
    local text = bar.texts[i]
    if text.binding then
      text.binding:SetEnabled(false)
    end
    CastText(text, Value, true, true)
    if text.line.time then
      text.fontString:SetText(text.line.test)
    end
  end
end

-- Time texts stop and empty once the cast ends; the rest stay as they were.
function ns.EndTexts(bar)
  for i = 1, bar.textCount do
    local text = bar.texts[i]
    if text.line.time then
      text.binding:SetEnabled(false)
      text.fontString:SetText("")
    end
  end
end

-- Time texts go invisible once the cast's time is up, before its end event
-- (Bar.lua Tick); expired can be secret. The binding can't be told to stop
-- from a secret, so it runs on behind alpha 0 until the next cast.
function ns.ExpireTimeTexts(bar, expired)
  for i = 1, bar.textCount do
    local text = bar.texts[i]
    if text.line.time then
      text.fontString:SetAlphaFromBoolean(expired, 0, 1)
    end
  end
end

-- After an interrupt, texts with [spellName] show the message instead
-- (Message fills a font string, given the text's font colour) and every
-- other text hides.
function ns.InterruptTexts(bar, Message)
  ns.EndTexts(bar)
  for i = 1, bar.textCount do
    local text = bar.texts[i]
    text.twin:Hide()
    if text.line.hasName then
      text.fontString:SetAlpha(1)
      Message(text.fontString, text.fontColor)
    else
      text.fontString:Hide()
    end
  end
end
