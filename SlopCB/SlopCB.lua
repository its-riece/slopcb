-- SlopCB: cast bars for you, your target, your focus, your party and
-- nameplates, placed under the frames other addons draw for those units. This
-- file holds the saved settings, finds each unit's frame, creates the bars
-- and applies changes. Bar.lua draws a bar and follows its unit's casts,
-- Texts.lua its texts. Plates.lua puts bars on nameplates. Share.lua turns the
-- settings into import strings and back. Options.lua is the settings panel.

local _, ns = ...
local LSM = LibStub("LibSharedMedia-3.0")

-- The addon's own fonts and bar texture, listed for every addon that reads
-- LibSharedMedia. Register keeps the first file given a name, so a copy
-- another addon registered first stays in use. The mask names the locales
-- the fonts have glyphs for.
local MEDIA = "Interface\\AddOns\\SlopCB\\Media\\"
local FONT_LOCALES = LSM.LOCALE_BIT_western + LSM.LOCALE_BIT_ruRU
LSM:Register("font", "Fira Sans Condensed Medium", MEDIA .. "FiraSansCondensed-Medium.ttf", FONT_LOCALES)
LSM:Register("font", "Fira Sans Condensed Regular", MEDIA .. "FiraSansCondensed-Regular.ttf", FONT_LOCALES)
LSM:Register("font", "Fira Sans Regular", MEDIA .. "FiraSans-Regular.ttf", FONT_LOCALES)
LSM:Register("statusbar", "Clean", MEDIA .. "Statusbar_Clean.blp")

-- A bar's default texts (Texts.lua): the spell name on the left, stopping 30
-- short of the right edge, and the time left on the right. Offsets and gaps
-- are in screen pixels. anchor.to is "bar" (the status bar), "icon" or "all"
-- (both).
local DEFAULT_TEXTS = {
  {
    codes = "[spellName]", justify = "LEFT", width = 0, gap = 30,
    anchor = { to = "bar", point = "LEFT", relativePoint = "LEFT", x = 4, y = 0 },
  },
  {
    codes = "[remaining]", justify = "RIGHT", width = 0, gap = 4,
    anchor = { to = "bar", point = "RIGHT", relativePoint = "RIGHT", x = -4, y = 0 },
  },
}

-- Nameplates add the cast's target, centred under the bar and its icon.
local PLATE_TEXTS = CopyTable(DEFAULT_TEXTS)
tinsert(PLATE_TEXTS, {
  codes = "[target]", justify = "CENTER", width = 0, gap = 0,
  anchor = { to = "all", point = "TOP", relativePoint = "BOTTOM", x = 0, y = -3 },
})

-- What Add text adds.
ns.NEW_TEXT = {
  codes = "[spellName]", justify = "CENTER", width = 0, gap = 4,
  anchor = { to = "bar", point = "CENTER", relativePoint = "CENTER", x = 0, y = 0 },
}

-- Style shared by every bar (the "All bars" page). Any bar can override any
-- of these.
local DEFAULTS = {
  texture = "Solid", -- LibSharedMedia statusbar name
  background = { 0.1, 0.1, 0.1, 0.8 },
  -- Behind the bar and its icon: reaches borderSize past their edges and
  -- shows in the spacing between them.
  borderColor = { 0, 0, 0, 0.8 },
  borderSize = 1,
  spacing = 1,
  -- Fill colours. Cast, channel, can't-interrupt and finished are Blizzard's
  -- classic cast bar colours (and ClassicCastbars' defaults).
  castColor = { 1, 0.7, 0 },
  channelColor = { 0, 1, 0 },
  uninterruptibleColor = { 0.7, 0.7, 0.7 },
  finishedColor = { 0, 1, 0 },
  interruptedColor = { 0.7, 0, 0 },
  font = LSM:GetDefault("font"), -- LibSharedMedia font name
  fontSize = 11,
  fontOutline = "NONE", -- or "OUTLINE", "THICKOUTLINE"
  fontColor = { 1, 1, 1 },
  fontShadow = true,
  -- [target] reads "You" in this colour when the cast is on you
  -- (QuestDifficultyColors.difficult, Constants.lua).
  youColor = { 1, 0.82, 0 },
  texts = DEFAULT_TEXTS,
  showIcon = true,
  height = 18,
  -- The icon's size; 0 matches the bar's height. It sits at the bar's
  -- iconSide end ("LEFT" or "RIGHT"), "INSIDE" the bar's width or "OUTSIDE"
  -- past its edge (iconPlacement), lined up with the bar's "TOP", "CENTER" or
  -- "BOTTOM" (iconPosition), then moved by iconX and iconY in screen pixels.
  iconSize = 0,
  iconSide = "RIGHT",
  iconPlacement = "INSIDE",
  iconPosition = "CENTER",
  iconX = 0,
  iconY = 0,
}

-- Under the unit's frame: the bar's top edge 4 below the frame's bottom edge.
local FRAME_ANCHOR = { to = "frame", point = "TOP", relativePoint = "BOTTOM", x = 0, y = -4 }
ns.FRAME_ANCHOR = FRAME_ANCHOR

-- Settings only a bar has: whether it shows, where it sits and its sound.
-- anchor.to is "frame" (the unit's frame) or "screen".
local BAR_DEFAULTS = {
  enabled = true,
  -- 0 spans the unit's frame and follows its width (on a frame only).
  width = 0,
  anchor = FRAME_ANCHOR,
  -- Nameplates only: which plates get a bar ("enemy", "friendly" or "both").
  plates = "enemy",
  -- A sound when a cast or channel starts, at most once per castSoundWait
  -- seconds.
  castSound = false,
  castSoundWait = 3,
}

-- On a nameplate: along the plate's bottom edge, where Blizzard's own plate
-- cast bar sits.
local PLATE_ANCHOR = { to = "frame", point = "BOTTOM", relativePoint = "BOTTOM", x = 0, y = 0 }

-- Each kind of bar, in panel order, with its units: one bar per unit, all
-- sharing the kind's settings. Blizzard's player bar shows profession casts;
-- its target and focus bars don't (showTradeSkills in
-- PlayerCastingBarMixin:OnLoad and TargetFrame.lua). Your own party frame
-- gets no bar: your casts show on the player bar. Party bars and nameplate
-- bars sit on their frames only (frameOnly): on the screen they would share
-- one spot. Nameplate bars are made per plate as plates appear (plates), so
-- the kind lists no units. They take their plate's scale, which changes with
-- targeting and distance, so their border and anchor offsets count screen
-- pixels (inPixels), as SlopFrames' plate borders do: in UI units they would
-- land on fractions of a pixel that round differently at each scale, and a
-- bar couldn't sit flush under the plate's border. Target and focus test bars
-- show only while the unit exists (testNeedsUnit): their frames exist while
-- hidden, and a bar on the screen has no frame at all. Party test bars sit on
-- frame addons' test cells, whose party units don't exist. Party frames fade
-- a member who is out of range, and the member's bar fades with the frame
-- (fadesWithFrame). defaults replaces BAR_DEFAULTS' values for a kind. The
-- player's bar draws in the HIGH strata (strata), as PlayerCastingBarFrame
-- does (CastingBarFrame.xml): panels such as the profession window are
-- MEDIUM and raise themselves when clicked, which would cover a MEDIUM bar
-- during the crafts made from them.
local KINDS = {
  { kind = "player", units = { "player" }, name = "Player", tradeSkills = true, strata = "HIGH" },
  { kind = "target", units = { "target" }, name = "Target", testNeedsUnit = true },
  { kind = "focus", units = { "focus" }, name = "Focus", testNeedsUnit = true },
  {
    kind = "party", units = { "party1", "party2", "party3", "party4" }, name = "Party", frameOnly = true,
    fadesWithFrame = true,
  },
  {
    kind = "nameplate", units = {}, name = "Nameplates", frameOnly = true, plates = true, inPixels = true,
    defaults = { anchor = PLATE_ANCHOR, texts = PLATE_TEXTS },
  },
}
ns.KINDS = KINDS

local KIND = {}
for _, entry in ipairs(KINDS) do
  KIND[entry.kind] = entry
end

-- Saved settings -------------------------------------------------------------
-- SlopCBDB = { shared = { ... }, bars = { [kind] = { ... } } }, shared by every
-- character. Each table holds only what was changed. Lookups go bar -> the
-- kind's defaults -> BAR_DEFAULTS -> shared -> DEFAULTS, so clearing a bar's
-- key falls back to the All bars value. BAR_DEFAULTS and DEFAULTS share no
-- keys. Tables (colours) are replaced whole, never edited in place: an
-- in-place edit would write into the table they were inherited from.
--
-- A texts list is the exception. All bars' list is the default for every bar
-- but nameplates (which have their own, with the target); a page uses the
-- list it inherits until one of its texts changes, then owns a copy
-- (ns.OwnTexts) that's edited in place.

local function LoadSettings()
  SlopCBDB = SlopCBDB or {}
  local db = SlopCBDB
  db.shared = db.shared or {}
  db.bars = db.bars or {}
  ns.shared = setmetatable(db.shared, { __index = DEFAULTS })
  setmetatable(BAR_DEFAULTS, { __index = ns.shared })
  ns.settings = {}
  for _, entry in ipairs(KINDS) do
    local defaults = entry.defaults and setmetatable(entry.defaults, { __index = BAR_DEFAULTS }) or BAR_DEFAULTS
    db.bars[entry.kind] = db.bars[entry.kind] or {}
    ns.settings[entry.kind] = setmetatable(db.bars[entry.kind], { __index = defaults })
  end
end

-- The texts list kind's page edits (All bars without a kind), copied from
-- the list it inherits on first use.
function ns.OwnTexts(kind)
  local settings = kind and ns.settings[kind] or ns.shared
  if not rawget(settings, "texts") then
    settings.texts = CopyTable(settings.texts)
  end
  return settings.texts
end

-- Replaces every setting with an import's (Share.Import's saved form). The
-- saved tables are refilled in place, so their metatables stay.
function ns.ReplaceSettings(config)
  local function Fill(saved, values)
    wipe(saved)
    for key, value in pairs(values) do
      saved[key] = value
    end
  end
  Fill(ns.shared, config.shared)
  for _, entry in ipairs(KINDS) do
    Fill(ns.settings[entry.kind], config.bars[entry.kind])
  end
  ns.Apply()
end

-- Finding frames -------------------------------------------------------------
-- One provider per frame addon, each asked for a unit token's frame, in order:
-- the first frame found wins. SlopFrames' frames are oUF's spawn names, and
-- both its frames and Blizzard's exist while hidden. SlopFrames turns
-- Blizzard's off, so with it loaded the Blizzard globals are never reached.
-- SlopFrames' party cells come before Grid2's frames, Blizzard's party frames
-- after them.

local SLOPFRAMES = { player = "oUF_SlopFramesPlayer", target = "oUF_SlopFramesTarget", focus = "oUF_SlopFramesFocus" }
local BLIZZARD = { player = "PlayerFrame", target = "TargetFrame", focus = "FocusFrame" }
local PARTY = { party1 = 1, party2 = 2, party3 = 3, party4 = 4 }

-- Grid2's test mode (Grid2.testMaxPlayers set) fills a header up to that many
-- buttons, giving the extra ones the unit "player" (SetupTestMode,
-- GridGroupHeaders.lua). After you come party1-4, so party N takes the
-- header's button N + 1 while that one is a filler. Shown isn't checked: the
-- header sets a button's unit before showing it.
local function Grid2TestFrame(index)
  local players = Grid2.testMaxPlayers and Grid2:GetUnitFrames("player")
  for frame in pairs(players or {}) do
    local button = frame:GetParent()[index + 1]
    if button and button.unit == "player" then
      return button
    end
  end
end

-- SlopFrames' Party layout: a group header per raid group, its cells' unit
-- attribute naming their unit (Groups.lua). Its Raid and Large raid layouts
-- show raid tokens, so a raid gets no party bars, as with other frames.
local SLOPFRAMES_PARTY = "oUF_SlopFramesParty"
local RAID_GROUPS = 8

local function SlopFramesCell(unit)
  for group = 1, RAID_GROUPS do
    local header = _G[SLOPFRAMES_PARTY .. group]
    if not header then return end
    for _, cell in ipairs(header) do
      if cell:GetAttribute("unit") == unit and cell:IsVisible() then
        return cell
      end
    end
  end
end

-- In SlopFrames' test mode the first header's empty slots show you, placed
-- before the real members, so your own cell (with showPlayer) comes after
-- them. The Nth party unit without a cell takes the Nth of those slots.
local function SlopFramesTestCell(index)
  local first = _G[SLOPFRAMES_PARTY .. 1]
  if not first then return end
  local missing = 0
  for i = 1, index do
    if i == index or not SlopFramesCell("party" .. i) then
      missing = missing + 1
    end
  end
  local slots = {}
  for _, cell in ipairs(first) do
    if cell:GetAttribute("unit") == "player" and cell:IsVisible() then
      slots[#slots + 1] = cell
    end
  end
  if first:GetAttribute("showPlayer") then
    slots[#slots] = nil
  end
  return slots[missing]
end

local function SlopFramesPartyFrame(unit)
  local index = PARTY[unit]
  if index then
    return SlopFramesCell(unit) or SlopFramesTestCell(index)
  end
end

-- Grid2 keeps a set of frames per unit token (GridFrame.lua). Asked for party
-- units only, so its own player frame never takes the player bar.
local function Grid2Frame(unit)
  if Grid2 and PARTY[unit] then
    local frames = Grid2:GetUnitFrames(unit)
    return frames and next(frames) or Grid2TestFrame(PARTY[unit])
  end
end

-- The raid-style party frames, sorted, so each one's unit is read. Otherwise
-- PartyFrame's members, MemberFrame1-4 being party1-4 (PartyFrame.lua
-- InitializePartyMemberFrames, PartyMemberFrame.lua Setup). Only frames on
-- the screen count: Grid2 hides Blizzard's by parenting them to a hidden
-- frame (GridBlizFramesHide.lua), so they still count as shown, and in a raid
-- the party members are hidden.
local function BlizzardPartyFrame(unit)
  local index = PARTY[unit]
  if not index then return end
  if CompactPartyFrame and CompactPartyFrame:IsVisible() then
    for _, frame in ipairs(CompactPartyFrame.memberUnitFrames) do
      if frame.unit == unit then
        return frame
      end
    end
  elseif PartyFrame then
    local frame = PartyFrame["MemberFrame" .. index]
    return frame and frame:IsVisible() and frame or nil
  end
end

local PROVIDERS = {
  function(unit) return SLOPFRAMES[unit] and _G[SLOPFRAMES[unit]] end,
  SlopFramesPartyFrame,
  Grid2Frame,
  function(unit) return BLIZZARD[unit] and _G[BLIZZARD[unit]] end,
  BlizzardPartyFrame,
  function(unit) return ns.PlateFrame(unit) end, -- Plates.lua
}

function ns.FrameFor(unit)
  for _, provider in ipairs(PROVIDERS) do
    local frame = provider(unit)
    if frame then
      return frame
    end
  end
end

-- SlopAuras groups -----------------------------------------------------------
-- A bar on its frame can follow one of SlopAuras' groups (anchor.group, the
-- group's name): it sits where the group's next row would start on its unit,
-- so it moves as the rows fill and empty, as Blizzard's target cast bar moves
-- with the target's auras (TargetFrame.lua AdjustPosition).
-- SlopAuras.GetTrailingAnchor gives a 1px frame centred there. Its position
-- comes from aura containers, so it can be secret and is never read, and
-- frames anchored to it must opt out of untrusted layout scripts (every
-- frame in a bar does, CreateBar).
--
-- Only the anchor's height counts: the bar keeps the frame's width or its
-- own. Two guides each take one of the frame's side edges and the anchor's
-- height, as a corner of a rect reaching far down and sideways from it (so it
-- can't turn inside out), and the bar attaches to a span between them.

local REACH = 4096

local function Guide()
  return CreateFrame("Frame", nil, UIParent, "DisableUntrustedLayoutScriptsTemplate")
end

-- The span for bar on frame, or nil while it follows no group or the group
-- has no anchor on its unit (SlopAuras not loaded, no group by that name,
-- not built here).
function ns.AuraSpan(bar, frame)
  local group = bar.settings.anchor.group
  local trail = group and SlopAuras and SlopAuras.GetTrailingAnchor(group, bar.unit)
  if not trail then
    return nil
  end
  local guides = bar.guides
  if not guides then
    guides = { left = Guide(), right = Guide(), span = Guide() }
    guides.span:SetPoint("TOPLEFT", guides.left, "TOPLEFT")
    guides.span:SetPoint("TOPRIGHT", guides.right, "TOPRIGHT")
    guides.span:SetHeight(1)
    bar.guides = guides
  end
  guides.left:ClearAllPoints()
  guides.left:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 0, -REACH)
  guides.left:SetPoint("TOPRIGHT", trail, "CENTER", REACH, 0)
  guides.right:ClearAllPoints()
  guides.right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, -REACH)
  guides.right:SetPoint("TOPLEFT", trail, "CENTER", -REACH, 0)
  return guides.span
end

-- Blizzard's player bar ------------------------------------------------------
-- Off while SlopCB's player bar is on: its events stop and it hides, as oUF's
-- castbar element does (castbar.lua). Turning it back on registers the events
-- CastingBarMixin:SetUnit registers (CastingBarFrame.lua); its SetUnit itself
-- does nothing for an unchanged unit. The pet's bar stays Blizzard's.

local BLIZZARD_BAR_EVENTS = {
  "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED", "UNIT_SPELLCAST_CHANNEL_START",
  "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_CHANNEL_STOP", "UNIT_SPELLCAST_EMPOWER_START",
  "UNIT_SPELLCAST_EMPOWER_UPDATE", "UNIT_SPELLCAST_EMPOWER_STOP", "UNIT_SPELLCAST_INTERRUPTIBLE",
  "UNIT_SPELLCAST_NOT_INTERRUPTIBLE", "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP",
  "UNIT_SPELLCAST_FAILED",
}

local blizzardBarOn = true

local function SetBlizzardPlayerBar(on)
  if on == blizzardBarOn then return end
  blizzardBarOn = on
  local bar = PlayerCastingBarFrame
  if on then
    for _, event in ipairs(BLIZZARD_BAR_EVENTS) do
      bar:RegisterUnitEvent(event, "player")
    end
    bar:RegisterEvent("PLAYER_ENTERING_WORLD")
  else
    bar:UnregisterAllEvents()
    bar:Hide()
  end
end

-- Bars and applying changes ----------------------------------------------------

local bars = {} -- every bar
local barsOf = {} -- [kind] = its bars, in its units' order
local fading = {} -- the bars that take their frame's opacity (fadesWithFrame)
local testing = false

-- Test bars: every bar that's on shows a sample cast while it has no real
-- one (Bar:Clear). Bars are placed again, since nameplate bars go on every
-- plate while testing (ns.PlateFrame).
function ns.IsTesting()
  return testing
end

function ns.SetTesting(on)
  testing = on
  for _, bar in ipairs(bars) do
    bar:Place()
    bar:Start()
  end
  ns.Refresh()
end

-- Where kind's bar is now, as a screen anchor: its centre's offset from the
-- screen's centre. The bar is a child of UIParent, so both are in the same
-- units. Only kinds with one bar can go on the screen.
function ns.ScreenAnchor(kind)
  local x, y = barsOf[kind][1]:GetCenter()
  local centerX, centerY = UIParent:GetCenter()
  -- Secret while the bar follows a SlopAuras group and auras are secret.
  if not x or issecretvalue(x) or issecretvalue(y) then
    x, y = centerX, centerY
  end
  return { to = "screen", point = "CENTER", relativePoint = "CENTER", x = Round(x - centerX), y = Round(y - centerY) }
end

-- Interrupts the test cast on every bar showing one, with you as the
-- interrupter.
function ns.TestInterrupt()
  for _, bar in ipairs(bars) do
    bar:TestInterrupt()
  end
end

-- Makes a bar of kind for unit (nil: none yet) and adds it to the bars that
-- changes and test bars reach.
function ns.NewBar(kind, unit)
  local bar = ns.CreateBar(unit, ns.settings[kind], KIND[kind])
  tinsert(barsOf[kind], bar)
  tinsert(bars, bar)
  if bar.holder then
    tinsert(fading, bar)
  end
  return bar
end

-- No event says a frame's opacity changed, so a bar that takes it copies it
-- every frame while it shows.
CreateFrame("Frame"):SetScript("OnUpdate", function()
  for _, bar in ipairs(fading) do
    if bar:IsShown() then
      bar:FollowAlpha()
    end
  end
end)

-- Applies kind's settings to its bars, or every bar's without a kind. Bars
-- aren't protected, so this works in combat too.
function ns.Apply(kind)
  for _, bar in ipairs(kind and barsOf[kind] or bars) do
    bar:Layout()
    bar:Place()
    bar:Start()
  end
  SetBlizzardPlayerBar(not ns.settings.player.enabled)
  ns.SilenceBlizzardPlates()
end

local function StartAll(kind)
  for _, bar in ipairs(barsOf[kind]) do
    bar:Start()
  end
end

-- Party frames change units when the group changes, and a party token can
-- name someone new, so each bar finds its frame again and re-reads the cast.
local function PlaceParty()
  for _, bar in ipairs(barsOf.party) do
    bar:Place()
    bar:Start()
  end
end

-- SlopFrames' cells get their units in their header's update, which also
-- runs for its test mode. SlopFrames hooks the same update to fill test
-- slots, after this hook (addons load by name), so the bars wait a frame.
local partyQueued = false

local function QueuePlaceParty()
  if partyQueued then return end
  partyQueued = true
  C_Timer.After(0, function()
    partyQueued = false
    PlaceParty()
  end)
end

-- Frame addons hand their party frames new units after GROUP_ROSTER_UPDATE,
-- so their own unit changes are hooked: SlopFrames' party headers,
-- Grid2:SetFrameUnit (GridFrame.lua), CompactUnitFrame_SetUnit for the
-- raid-style party frames (it also runs for nameplates, which are skipped
-- without touching them) and PartyFrame's InitializePartyMemberFrames, which
-- hands out its member frames anew.
local function HookPartyFrames()
  hooksecurefunc("SecureGroupHeader_Update", function(header)
    local name = header:GetName()
    if name and name:find("^" .. SLOPFRAMES_PARTY .. "%d") then
      QueuePlaceParty()
    end
  end)
  if Grid2 and Grid2.SetFrameUnit then
    hooksecurefunc(Grid2, "SetFrameUnit", PlaceParty)
  end
  hooksecurefunc("CompactUnitFrame_SetUnit", function(frame)
    if CompactPartyFrame and tContains(CompactPartyFrame.memberUnitFrames, frame) then
      PlaceParty()
    end
  end)
  if PartyFrame then
    hooksecurefunc(PartyFrame, "InitializePartyMemberFrames", PlaceParty)
  end
end

-- SlopAuras' groups were added, renamed, deleted or rebuilt, or its hosts
-- appeared: bars following a group ask for its anchor again, and the panel's
-- list of groups is redrawn.
local function OnGroupsChanged()
  for _, bar in ipairs(bars) do
    if bar.settings.anchor.group then
      bar:Place()
    end
  end
  ns.Refresh()
end

-- Options.lua replaces this once the panel is registered.
function ns.Refresh() end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("PLAYER_FOCUS_CHANGED")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
-- Spacing is sized in screen pixels.
events:RegisterEvent("UI_SCALE_CHANGED")
events:RegisterEvent("DISPLAY_SIZE_CHANGED")
events:SetScript("OnEvent", function(_, event)
  if event == "PLAYER_LOGIN" then
    -- Saved settings are loaded, and fonts and textures from other addons
    -- are registered with LibSharedMedia.
    LoadSettings()
    for _, entry in ipairs(KINDS) do
      barsOf[entry.kind] = {}
      for _, unit in ipairs(entry.units) do
        ns.NewBar(entry.kind, unit)
      end
    end
    HookPartyFrames()
    if SlopAuras and SlopAuras.RegisterCallback then
      SlopAuras.RegisterCallback(ns, "GroupsChanged", OnGroupsChanged)
    end
    ns.InitOptions()
  elseif event == "PLAYER_ENTERING_WORLD" then
    -- Frame addons spawn their frames at PLAYER_LOGIN, so they exist here.
    ns.Apply()
  elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
    -- Before PLAYER_LOGIN there are no bars to apply.
    if ns.settings then
      ns.Apply()
    end
  elseif event == "PLAYER_TARGET_CHANGED" then
    StartAll("target")
  elseif event == "PLAYER_FOCUS_CHANGED" then
    StartAll("focus")
  elseif event == "GROUP_ROSTER_UPDATE" then
    -- Before PLAYER_LOGIN there are no bars.
    if barsOf.party then
      PlaceParty()
    end
  end
end)
