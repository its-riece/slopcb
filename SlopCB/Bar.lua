-- One cast bar: a status bar with the spell's icon at the right end, inside a
-- border, and its texts (Texts.lua). It follows one unit's casts through that
-- unit's spellcast events.
--
-- Cast information can be secret, so nothing here compares or tests it: the
-- fill runs from the cast's duration object, the icon goes straight to
-- SetTexture, the texts to SetFormattedText and duration text bindings, and
-- "can't be interrupted" to SetVertexColorFromBoolean. The only cast values compared
-- are castBarID and isTradeskill, which are never secret
-- (UnitDocumentation.lua). Anything else is checked with issecretvalue first.
--
-- Nothing moves: states show through colour, text and fades.

local _, ns = ...
local LSM = LibStub("LibSharedMedia-3.0")

-- Grid2's vertical glow (zlib licence, Media/Grid2-LICENSE.txt).
local SPARK = "Interface\\AddOns\\SlopCB\\Media\\glowv"

local NO_LAYOUT_SCRIPTS = "DisableUntrustedLayoutScriptsTemplate"

local UNIT_EVENTS = {
  "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP", "UNIT_SPELLCAST_FAILED",
  "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_DELAYED",
  "UNIT_SPELLCAST_CHANNEL_START", "UNIT_SPELLCAST_CHANNEL_UPDATE", "UNIT_SPELLCAST_CHANNEL_STOP",
  "UNIT_SPELLCAST_INTERRUPTIBLE", "UNIT_SPELLCAST_NOT_INTERRUPTIBLE",
}

-- Leaving, with Blizzard's timing (CastingBarFrameTemplates.xml): a finished
-- cast holds 0.2s and an interrupted one 1s, then either fades over 0.3s.
local FINISH_HOLD, INTERRUPT_HOLD, FADE = 0.2, 1, 0.3

-- A cast whose end event never comes, or comes with another cast's
-- castBarID, would otherwise stay up for good. Blizzard's bar ends a cast
-- from OnUpdate once its time is up (CastingBarFrame.lua OnUpdate); here the
-- duration object says when that is (HasExpired). The answer is secret for
-- anyone but you, so it only drives FromBoolean setters (Tick): the fill
-- takes the finished colour at once, and the bar goes invisible LEAVE later,
-- when a finish would have faded out, from a copy of the duration on a clock
-- running LEAVE behind.
local LEAVE = FINISH_HOLD + FADE
local laggedClock = C_DurationUtil.CreateManualClock()

-- Whether a value that can be secret is there. A secret one always is, and
-- comparing it isn't allowed.
local function Present(value)
  return issecretvalue(value) or value ~= nil
end

-- A name that can be secret, there and not empty.
local function HasText(value)
  return issecretvalue(value) or (value ~= nil and value ~= "")
end

-- notInterruptible can be nil, and SetVertexColorFromBoolean takes a boolean.
local function Flag(value)
  if issecretvalue(value) then
    return value
  end
  return value == true
end

-- The bar ------------------------------------------------------------------------
-- state: "cast" or "channel" while one runs, "finished" or "interrupted"
-- while it leaves, nil while hidden or showing the test cast.

local Bar = {}

-- entry is the bar's KINDS entry: tradeSkills (shows profession casts),
-- inPixels (borderSize and the anchor's X/Y count screen pixels),
-- testNeedsUnit (the test cast shows only while the unit exists),
-- fadesWithFrame (the bar takes its frame's opacity), strata (the frame
-- strata the bar draws in; its parent's without one).
function ns.CreateBar(unit, settings, entry)
  -- Parented to UIParent and only anchored to the unit's frame, so it never
  -- inherits that frame's alpha or visibility. A fadesWithFrame bar sits in
  -- a holder on UIParent that copies the frame's opacity (FollowAlpha), which
  -- leaves the bar's own alpha to its fade-out. A bar can be anchored after
  -- SlopAuras' aura containers (ns.AuraSpan), and the game refuses that anchor
  -- to a frame, or a frame anchored to one, that runs untrusted layout
  -- scripts: every frame here opts out.
  local holder = entry.fadesWithFrame and CreateFrame("Frame", nil, UIParent)
  local bar = Mixin(CreateFrame("Frame", nil, holder or UIParent, NO_LAYOUT_SCRIPTS), Bar)
  bar.settings, bar.tradeSkills, bar.inPixels = settings, entry.tradeSkills, entry.inPixels
  bar.testNeedsUnit = entry.testNeedsUnit
  bar.holder = holder
  if entry.strata then
    bar:SetFrameStrata(entry.strata)
  end
  bar:Hide()

  bar.border = bar:CreateTexture(nil, "BACKGROUND", nil, -7)
  -- The icon's own border, while the icon and the bar differ in height.
  bar.iconBorder = bar:CreateTexture(nil, "BACKGROUND", nil, -7)
  bar.icon = bar:CreateTexture(nil, "ARTWORK")
  -- Crops the border drawn into spell icons.
  bar.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

  local status = CreateFrame("StatusBar", nil, bar, NO_LAYOUT_SCRIPTS)
  status.background = status:CreateTexture(nil, "BACKGROUND")
  status.background:SetAllPoints()
  bar.status = status

  -- The spark is centred on the fill's edge, so near empty and full it would
  -- stick out of the bar by half its width: a clipping frame keeps it in.
  local clip = CreateFrame("Frame", nil, status, NO_LAYOUT_SCRIPTS)
  clip:SetAllPoints()
  clip:SetClipsChildren(true)
  bar.spark = clip:CreateTexture(nil, "OVERLAY")
  bar.spark:SetTexture(SPARK)
  bar.spark:SetBlendMode("ADD")
  bar.spark:SetWidth(4)

  -- Texts draw above the spark (Texts.lua).
  bar.textLayer = CreateFrame("Frame", nil, status, NO_LAYOUT_SCRIPTS)
  bar.textLayer:SetAllPoints()
  bar.textLayer:SetFrameLevel(clip:GetFrameLevel() + 1)
  bar.texts, bar.textCount = {}, 0

  local fadeOut = bar:CreateAnimationGroup()
  fadeOut:SetToFinalAlpha(true)
  fadeOut.alpha = fadeOut:CreateAnimation("Alpha")
  fadeOut.alpha:SetFromAlpha(1)
  fadeOut.alpha:SetToAlpha(0)
  fadeOut.alpha:SetDuration(FADE)
  fadeOut:SetScript("OnFinished", function() bar:Clear() end)
  bar.fadeOut = fadeOut

  bar:SetScript("OnEvent", bar.OnEvent)
  bar:SetUnit(unit)
  return bar
end

-- Follows unit's spellcast events, or none without a unit. A nameplate bar
-- gets a new unit each time its plate shows someone.
function Bar:SetUnit(unit)
  if unit == self.unit then return end
  self.unit = unit
  self:UnregisterAllEvents()
  if unit then
    for _, event in ipairs(UNIT_EVENTS) do
      self:RegisterUnitEvent(event, unit)
    end
  end
end

-- Applies the settings to the bar's size, parts and style. Width comes from
-- Place.
function Bar:Layout()
  local settings = self.settings
  self:SetHeight(settings.height)
  self.icon:SetShown(settings.showIcon)
  self.border:SetColorTexture(unpack(settings.borderColor))
  self.iconBorder:SetColorTexture(unpack(settings.borderColor))

  local status = self.status
  local texture = LSM:Fetch("statusbar", settings.texture)
  status:SetStatusBarTexture(texture)
  status.background:SetTexture(texture)
  status.background:SetVertexColor(unpack(settings.background))

  -- Anchored to the fill's right edge, so it follows the fill without
  -- reading the bar's value. A fill texture exists only once
  -- SetStatusBarTexture has run.
  local fill = status:GetStatusBarTexture()
  self.spark:ClearAllPoints()
  self.spark:SetPoint("TOP", fill, "TOPRIGHT")
  self.spark:SetPoint("BOTTOM", fill, "BOTTOMRIGHT")

  ns.LayoutTexts(self)
  self:Fit()

  self.colors = {
    cast = CreateColor(unpack(settings.castColor)),
    channel = CreateColor(unpack(settings.channelColor)),
    uninterruptible = CreateColor(unpack(settings.uninterruptibleColor)),
    finished = CreateColor(unpack(settings.finishedColor)),
  }

  -- At most UI scales a UI unit isn't a whole number of pixels, so edges and
  -- text blur. The engine rounds each region's rect to whole pixels instead.
  -- Per region, so it runs after the fill and font strings exist. Protected.
  if not InCombatLockdown() then
    PixelUtil.SetRoundLayoutToNearestPixelRecursively(self, true)
  end
end

-- UI units per screen pixel at the bar's scale: 768 over the screen's height,
-- over the bar's effective scale (PixelUtil.lua). At most UI scales a UI unit
-- isn't a whole number of pixels, so a 1-unit gap rounds to 1 or 2 pixels
-- depending on where the bar sits.
function Bar:Pixel()
  return PixelUtil.GetPixelToUIUnitFactor() / self:GetEffectiveScale()
end

-- Places what's measured in screen pixels: the icon's spacing and offsets,
-- the texts' offsets, and the border on inPixels bars. Again whenever the
-- bar's scale changes (Plates.lua), which leaves the texts' bindings running.
function Bar:Fit()
  local settings = self.settings
  local height = settings.height

  -- The icon is a square at the bar's left or right end (iconSide), lined up
  -- with the bar's top, middle or bottom (iconPosition), then moved by iconX
  -- and iconY. Inside, it takes its room from the bar's width; outside, the
  -- status bar keeps the whole width and the icon sits past its edge, spacing
  -- away. iconSize 0 matches the bar's height.
  local status, icon = self.status, self.icon
  local showIcon = settings.showIcon
  local iconSize = settings.iconSize > 0 and settings.iconSize or height
  local inside = settings.iconPlacement == "INSIDE"
  local side = settings.iconSide
  local vertical = settings.iconPosition == "CENTER" and "" or settings.iconPosition
  local pixel = self:Pixel()
  local gap = settings.spacing * pixel
  local iconX, iconY = settings.iconX * pixel, settings.iconY * pixel
  local border = settings.borderSize * (self.inPixels and pixel or 1)
  -- One border behind the bar and its icon while they make a rectangle (the
  -- icon inside, the bar's height, not moved), so it shows in the spacing
  -- between them. Otherwise each gets its own, and the spacing runs between
  -- the two borders.
  local split = showIcon and (not inside or iconSize ~= height or iconX ~= 0 or iconY ~= 0)
  if split then
    gap = gap + 2 * border
  end
  icon:ClearAllPoints()
  icon:SetSize(iconSize, iconSize)
  status:ClearAllPoints()
  if inside then
    icon:SetPoint(vertical .. side, self, vertical .. side, iconX, iconY)
    local room = showIcon and iconSize + gap or 0
    status:SetPoint("TOPLEFT", side == "LEFT" and room or 0, 0)
    status:SetPoint("BOTTOMRIGHT", side == "RIGHT" and -room or 0, 0)
  else
    local facing = side == "LEFT" and "RIGHT" or "LEFT"
    icon:SetPoint(vertical .. facing, self, vertical .. side, (side == "LEFT" and -gap or gap) + iconX, iconY)
    status:SetAllPoints()
  end

  local framed = split and status or self
  self.border:ClearAllPoints()
  self.border:SetPoint("TOPLEFT", framed, "TOPLEFT", -border, border)
  self.border:SetPoint("BOTTOMRIGHT", framed, "BOTTOMRIGHT", border, -border)
  self.iconBorder:ClearAllPoints()
  self.iconBorder:SetPoint("TOPLEFT", icon, -border, border)
  self.iconBorder:SetPoint("BOTTOMRIGHT", icon, border, -border)
  self.iconBorder:SetShown(split)

  ns.PlaceTexts(self, pixel)
end

-- "TOP", "BOTTOM" or "" for a point.
local function Vertical(point)
  return point:match("TOP") or point:match("BOTTOM") or ""
end

-- "LEFT", "RIGHT" or "" for a point.
local function Horizontal(point)
  return point:match("LEFT") or point:match("RIGHT") or ""
end

-- On the unit's frame or the screen. Width 0 on a frame spans it: the bar's
-- left and right edges attach to the frame's at the anchor's height, so the
-- bar follows the frame's width without reading it. host is what the bar
-- sits on, nil when no frame addon shows the unit (a party member, a plate
-- SlopCB doesn't draw on) or the bar has no unit, which keeps the bar hidden.
-- On inPixels bars X/Y are screen pixels, so this runs again whenever the
-- bar's scale changes (Plates.lua).
function Bar:Place()
  local settings = self.settings
  local anchor = settings.anchor
  local pixel = self.inPixels and self:Pixel() or 1
  local x, y = anchor.x * pixel, anchor.y * pixel
  local onFrame = anchor.to == "frame"
  local relativeTo = UIParent
  if onFrame then
    relativeTo = self.unit and ns.FrameFor(self.unit)
  end
  self.host = relativeTo
  self:ClearAllPoints()
  if not relativeTo then
    return
  end
  -- Following a SlopAuras group, the bar attaches to a line as wide as the
  -- frame at the height where the group's next row would start, so the frame
  -- point's top or bottom no longer counts.
  local relativePoint = anchor.relativePoint
  local span = onFrame and ns.AuraSpan(self, relativeTo)
  if span then
    relativeTo, relativePoint = span, "TOP" .. Horizontal(relativePoint)
  end
  if onFrame and settings.width == 0 then
    local side, relativeSide = Vertical(anchor.point), Vertical(relativePoint)
    self:SetPoint(side .. "LEFT", relativeTo, relativeSide .. "LEFT", x, y)
    self:SetPoint(side .. "RIGHT", relativeTo, relativeSide .. "RIGHT", x, y)
  else
    self:SetPoint(anchor.point, relativeTo, relativePoint, x, y)
    self:SetWidth(settings.width)
  end
end

-- Gives the holder of a fadesWithFrame bar its frame's own opacity. Frame
-- addons fade a member who is out of range from UnitInRange, a secret, so the
-- frame's alpha can be one: GetAlpha then returns a secret and SetAlpha
-- accepts it (SimpleFrameAPIDocumentation.lua), so it's passed on without
-- being compared. No event says a frame's opacity changed: this runs before
-- the bar shows and every frame while it does (SlopCB.lua).
function Bar:FollowAlpha()
  local holder, host = self.holder, self.host
  if holder and host then
    holder:SetAlpha(host:GetAlpha())
  end
end

-- The fill colour while the cast runs: the cast's own colour, or grey when it
-- can't be interrupted, which can be secret.
function Bar:Colour()
  local colors = self.colors
  local own = self.channel and colors.channel or colors.cast
  self.status:GetStatusBarTexture():SetVertexColorFromBoolean(self.notInterruptible,
    colors.uninterruptible, own)
  -- The same colour as a value, for Tick to keep until the time is up.
  self.runColor = C_CurveUtil.EvaluateColorFromBoolean(self.notInterruptible, colors.uninterruptible, own)
end

-- Casts fill up and channels drain, as Blizzard's bars do. The duration
-- object drives both the fill and the time text.
function Bar:SetTimer()
  local duration, direction
  if self.channel then
    duration, direction = UnitChannelDuration(self.unit), Enum.StatusBarTimerDirection.RemainingTime
  else
    duration, direction = UnitCastingDuration(self.unit), Enum.StatusBarTimerDirection.ElapsedTime
  end
  self.status:SetTimerDuration(duration, Enum.StatusBarInterpolation.Immediate, direction)
  self.duration = duration
  self.lagged = duration:Copy()
  self.lagged:SetClock(laggedClock)
  ns.TimeTexts(self)
end

-- Every frame while a cast runs (see LEAVE). The lagged clock is set here,
-- since the order bars update in isn't fixed.
local function Tick(bar)
  laggedClock:SetTime(GetTime() - LEAVE)
  local expired = bar.duration:HasExpired()
  bar.status:GetStatusBarTexture():SetVertexColorFromBoolean(expired, bar.colors.finished, bar.runColor)
  bar.spark:SetAlphaFromBoolean(expired, 0, 1)
  ns.ExpireTimeTexts(bar, expired)
  bar:SetAlphaFromBoolean(bar.lagged:HasExpired(), 0, 1)
end

-- Shows the unit's current cast or channel, or clears the bar when there's
-- neither, the bar is off or it has no frame. isTradeskill is nil without a
-- cast, so it tells whether there is one.
function Bar:Start()
  if not self.settings.enabled or not self.host then
    self:Clear()
    return
  end
  local unit = self.unit
  local channel = false
  local _, name, texture, _, _, isTradeskill, _, notInterruptible, _, castBarID = UnitCastingInfo(unit)
  if isTradeskill == nil then
    channel = true
    _, name, texture, _, _, isTradeskill, notInterruptible, _, _, _, castBarID = UnitChannelInfo(unit)
  end
  if isTradeskill == nil or (isTradeskill and not self.tradeSkills) then
    self:Clear()
    return
  end
  self.state = channel and "channel" or "cast"
  self.channel = channel
  self.castBarID = castBarID
  self.notInterruptible = Flag(notInterruptible)

  -- The cast's target: its name, class and whether it's you are secret
  -- answers, read once at the start as Blizzard's bar does
  -- (CastingBarFrame.lua UpdateTargetNameText, UpdateHighlightWhenCastTarget).
  -- Whether to show it isn't secret. The class colour comes from
  -- C_ClassColor.GetClassColor, which takes a secret class; no API gives the
  -- target's reaction.
  self.spellName = name
  self.targetShown = UnitShouldDisplaySpellTargetName(unit)
  self.targetName, self.isYou, self.targetColor = "", false, nil
  if self.targetShown then
    local targetName = UnitSpellTargetName(unit)
    if HasText(targetName) then
      self.targetName = targetName
    end
    self.isYou = PlayerIsSpellTarget(unit)
    local class = UnitSpellTargetClass(unit)
    if Present(class) then
      self.targetColor = C_ClassColor.GetClassColor(class)
    end
  end

  self.fadeOut:Stop()
  self:SetAlpha(1)
  self:SetTimer()
  self:Colour()
  self.icon:SetTexture(texture)
  ns.CastTexts(self)
  self.spark:Show()
  self:FollowAlpha()
  self:Show()
  self:SetScript("OnUpdate", Tick)
end

-- Ends the time texts and the spark, holds for hold seconds, then fades. A
-- bar Tick had made invisible shows again for its leave.
function Bar:Leave(hold)
  self:SetScript("OnUpdate", nil)
  self:SetAlpha(1)
  ns.EndTexts(self)
  self.spark:Hide()
  self.fadeOut.alpha:SetStartDelay(hold)
  self.fadeOut:Stop()
  self.fadeOut:Play()
end

-- A cast ends full, a channel where it drained to, as Blizzard's do. Either
-- turns finishedColor.
function Bar:Finish()
  if not self.channel then
    self.status:SetMinMaxValues(0, 1)
    self.status:SetValue(1)
  end
  self.state = "finished"
  self.status:GetStatusBarTexture():SetVertexColor(unpack(self.settings.finishedColor))
  self:Leave(FINISH_HOLD)
end

-- The bar fills red and its [spellName] texts show "Interrupted (<name>)", the
-- name in its class colour, or "Interrupted" or "Failed" without one. by is
-- the interrupter's
-- GUID, which can be secret: UnitNameFromGUID and UnitClassFromGUID accept a
-- secret GUID, SetFormattedText and SetTextColor a secret name and colour.
-- The font string takes the class colour and the rest of the message is
-- wrapped in colour escapes of the text's font colour, so only the name takes
-- it.
function Bar:Interrupt(failed, by)
  self.state = "interrupted"
  self.status:SetMinMaxValues(0, 1)
  self.status:SetValue(1)
  self.status:GetStatusBarTexture():SetVertexColor(unpack(self.settings.interruptedColor))

  local name, color
  if not failed and Present(by) then
    name = UnitNameFromGUID(by)
    local _, class = UnitClassFromGUID(by)
    color = Present(class) and C_ClassColor.GetClassColor(class)
  end
  ns.InterruptTexts(self, function(fontString, fontColor)
    if HasText(name) then
      local font = CreateColor(unpack(fontColor)):GenerateHexColor()
      fontString:SetFormattedText("|c" .. font .. "Interrupted (|r%s|c" .. font .. ")|r", name)
      if color then
        fontString:SetTextColor(color:GetRGB())
      else
        fontString:SetTextColor(unpack(fontColor))
      end
    else
      fontString:SetTextColor(unpack(fontColor))
      fontString:SetText(failed and "Failed" or "Interrupted")
    end
  end)

  self:Leave(INTERRUPT_HOLD)
end

-- The panel's test interrupt: the test cast is interrupted by you, through
-- the same path as a real interrupt.
function Bar:TestInterrupt()
  if self.state == nil and self:IsShown() then
    self:Interrupt(false, UnitGUID("player"))
  end
end

-- Hides the bar, or shows the test cast while test bars are on. A change of
-- target or focus runs Start, so their test bars come and go with the unit.
function Bar:Clear()
  self.state = nil
  self:SetScript("OnUpdate", nil)
  self.fadeOut:Stop()
  ns.EndTexts(self)
  self:SetAlpha(1)
  if ns.IsTesting() and self.settings.enabled and self.host
      and (not self.testNeedsUnit or UnitExists(self.unit)) then
    self:ShowTest()
  else
    self:Hide()
  end
end

-- The panel's test bar: a cast 60% done, in the cast colour, with the
-- question mark icon.
function Bar:ShowTest()
  self.channel, self.notInterruptible = false, false
  self.status:SetMinMaxValues(0, 1)
  self.status:SetValue(0.6)
  self:Colour()
  self.icon:SetTexture(134400)
  ns.TestTexts(self)
  self.spark:Show()
  self:FollowAlpha()
  self:Show()
end

function Bar:IsRunning()
  return self.state == "cast" or self.state == "channel"
end

-- The start of a cast, as a sound. On the Master channel only the game's
-- master volume scales it: PlaySoundFile takes no volume of its own.
function ns.PlayCastSound()
  PlaySoundFile("Interface/AddOns/SlopCB/Media/MSBT-Cooldown.ogg", "Master")
end

-- When each kind's sound last played, by its settings table: party and
-- nameplate bars share one wait. A skipped cast doesn't restart the wait.
local lastSound = {}

local function CastStarted(settings)
  local now = GetTime()
  local last = lastSound[settings]
  if settings.castSound and (not last or now - last >= settings.castSoundWait) then
    lastSound[settings] = now
    ns.PlayCastSound()
  end
end

-- Every spellcast event's payload starts unit, castGUID, spellID. An end
-- event belongs to the bar's cast when its castBarID matches.
function Bar:OnEvent(event, _, _, _, ...)
  if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_CHANNEL_START" then
    self:Start()
    -- Here and not in Start, which also runs for a cast already under way (a
    -- new focus, a settings change). Start leaves the bar without a running
    -- cast when it's off, has no frame or skips a profession cast.
    if self:IsRunning() then
      CastStarted(self.settings)
    end
  elseif event == "UNIT_SPELLCAST_STOP" then
    local castBarID = ...
    if self.state == "cast" and castBarID == self.castBarID then
      self:Finish()
    end
  elseif event == "UNIT_SPELLCAST_CHANNEL_STOP" then
    -- A channel's interrupt arrives only here, with the interrupter's GUID
    -- (Blizzard tests it against nil, CastingBarFrame.lua OnEvent).
    local interruptedBy, castBarID = ...
    if self.state == "channel" and castBarID == self.castBarID then
      if Present(interruptedBy) then
        self:Interrupt(false, interruptedBy)
      else
        self:Finish()
      end
    end
  elseif event == "UNIT_SPELLCAST_INTERRUPTED" then
    local interruptedBy, castBarID = ...
    if self:IsRunning() and castBarID == self.castBarID then
      self:Interrupt(false, interruptedBy)
    end
  elseif event == "UNIT_SPELLCAST_FAILED" then
    local castBarID = ...
    if self.state == "cast" and castBarID == self.castBarID then
      self:Interrupt(true)
    end
  elseif event == "UNIT_SPELLCAST_DELAYED" or event == "UNIT_SPELLCAST_CHANNEL_UPDATE" then
    if self:IsRunning() then
      self:SetTimer()
    end
  elseif event == "UNIT_SPELLCAST_INTERRUPTIBLE" or event == "UNIT_SPELLCAST_NOT_INTERRUPTIBLE" then
    if self:IsRunning() then
      self.notInterruptible = event == "UNIT_SPELLCAST_NOT_INTERRUPTIBLE"
      self:Colour()
    end
  end
end
