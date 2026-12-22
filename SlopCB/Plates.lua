-- Nameplate bars: one per plate frame, made the first time the plate shows
-- and handed each unit the plate shows after that (plate frames are reused).
-- Blizzard's own plate cast bar is off on plates SlopCB draws on.

local _, ns = ...

local plateBars = {} -- [plate frame] = its bar
local MAX_PLATES = 40

-- Whether the Nameplates settings want a bar for unit: enemies, friends or
-- both. A friend is a unit UnitIsFriend names and you can't attack: a duel
-- opponent or a mind-controlled player stays a friend to UnitIsFriend, and a
-- neutral creature isn't one. Neither answer is secret (UnitDocumentation.lua).
local function Wanted(unit)
  local plates = ns.settings.nameplate.plates
  local friend = UnitIsFriend("player", unit) and not UnitCanAttack("player", unit)
  return plates == "both" or friend == (plates == "friendly")
end

-- The provider for nameplate units (ns.FrameFor): the frame a nameplate addon
-- draws the unit in, plate.unitFrame (oUF's, so SlopFrames' plates, ouf.lua
-- SpawnNamePlates), so the bar can sit flush under its bars and border; else
-- the plate itself, not Blizzard's UnitFrame inside it, which nameplate
-- addons hide. nil for plates SlopCB doesn't draw on and for forbidden plates
-- (friendly ones in instances). With test bars on, every plate gets one, so
-- the look can be tuned wherever plates are up.
function ns.PlateFrame(unit)
  if unit:find("^nameplate%d") and (ns.IsTesting() or Wanted(unit)) then
    local plate = C_NamePlate.GetNamePlateForUnit(unit)
    return plate and plate.unitFrame or plate
  end
end

-- Blizzard's plate cast bar ---------------------------------------------------
-- Off on plates SlopCB draws on: its events stop and it hides.
-- CompactUnitFrame_SetUnit hands it the plate's unit on every add, and
-- CastingBarMixin:SetUnit registers its events again (CastingBarFrame.lua), so
-- a hook on each plate's bar repeats this. Calling the mixin's own methods
-- would taint its fields, so a plate SlopCB stops drawing on gets Blizzard's
-- bar back at its next SetUnit, when the plate next shows someone.

local function BlizzardBar(plate)
  local container = plate.UnitFrame and plate.UnitFrame.CastBarsContainer
  return container and container.castBar
end

local function Silence(castBar, unit)
  if unit and ns.settings.nameplate.enabled and Wanted(unit) then
    castBar:UnregisterAllEvents()
    castBar:Hide()
  end
end

-- After a settings change: plates SlopCB now draws on lose Blizzard's bar.
function ns.SilenceBlizzardPlates()
  for plate, bar in pairs(plateBars) do
    local castBar = BlizzardBar(plate)
    if castBar and bar.unit then
      Silence(castBar, bar.unit)
    end
  end
end

-- Following the plate ---------------------------------------------------------
-- A bar is parented to a holder beside its plate, on the plate's own parent,
-- and only anchored to the plate: as plate descendants, frames cost every
-- frame while hidden too (the game fades and scales plates by distance, and
-- that reaches every descendant). Plates draw in the WORLD strata, under the
-- whole UI, and a frame on UIParent can't take it, so the holder shares the
-- plate's parent: frames under it (WorldFrame) draw under the whole UI. The
-- WORLD strata itself can't be taken (SetFrameStrata ignores it); the holder
-- is MEDIUM, as a nameplate addon's frames on the plate are, so frame levels
-- order it among them. It copies the plate's alpha and scale exactly, every frame
-- they change while the bar shows: the game fades plates and grows the
-- target's over several frames, and a rounded copy jumps beside them. A
-- scale change also fires the plate's OnSizeChanged, which follows in the
-- same frame; the OnUpdate alone would draw the bar a frame behind. The
-- bar's own alpha is left to its fade-out. A new scale fits and places the
-- bar again (Bar:Fit, Bar:Place), so what's sized in screen pixels stays that
-- size and the bar stays flush under its plate.
--
-- The game keeps plates one frame level apart, and a bar's parts climb a few
-- levels above its holder, so a holder at the plate's own level would draw
-- into the plates above. Each plate level gets a band of PLATE_BAND levels
-- instead, and the holder sits BAR_LEVEL into its plate's band: above a
-- frame a nameplate addon levels by the same rule (SlopFrames puts its plate
-- frame at the band's start), below every higher plate's band. The game
-- doesn't keep the target's plate above the rest, so the target's bar takes
-- TARGET_BAND, a band above every plate's. Frame levels stop at 10000, so
-- plate levels past MAX_BANDS share the last band under the target's.
-- GetFrameLevel can return a secret (SimpleFrameAPIDocumentation.lua); then
-- the level stays.
local PLATE_BAND = 60
local MAX_BANDS = 164
local TARGET_BAND = 165
local BAR_LEVEL = 12

local function Follow(plate, bar)
  local holder = bar:GetParent()
  local level = plate:GetFrameLevel()
  local isTarget = plate == C_NamePlate.GetNamePlateForUnit("target")
  if not issecretvalue(level) and (bar.followLevel ~= level or bar.followTarget ~= isTarget) then
    bar.followLevel, bar.followTarget = level, isTarget
    local band = isTarget and TARGET_BAND or math.min(level, MAX_BANDS)
    holder:SetFrameLevel(band * PLATE_BAND + BAR_LEVEL)
  end
  -- The holder and the plate share a parent, so the plate's own alpha and
  -- scale are what the holder needs.
  local alpha, scale = plate:GetAlpha(), plate:GetScale()
  if issecretvalue(alpha) or issecretvalue(scale) then
    return
  end
  if bar.followAlpha ~= alpha then
    bar.followAlpha = alpha
    holder:SetAlpha(alpha)
  end
  -- SetScale refuses 0.
  if scale > 0 and bar.followScale ~= scale then
    bar.followScale = scale
    holder:SetScale(scale)
    bar:Fit()
    bar:Place()
  end
end

CreateFrame("Frame"):SetScript("OnUpdate", function()
  for plate, bar in pairs(plateBars) do
    if bar:IsShown() then
      Follow(plate, bar)
    end
  end
end)

-- Plates showing and going -----------------------------------------------------

local function OnAdded(unit)
  local plate = C_NamePlate.GetNamePlateForUnit(unit)
  if not plate then
    return
  end
  local bar = plateBars[plate]
  local castBar = BlizzardBar(plate)
  if not bar then
    bar = ns.NewBar("nameplate")
    local holder = CreateFrame("Frame", nil, plate:GetParent())
    bar:SetParent(holder)
    bar:Layout()
    plateBars[plate] = bar
    plate:HookScript("OnSizeChanged", function()
      if bar:IsShown() then
        Follow(plate, bar)
      end
    end)
    if castBar then
      hooksecurefunc(castBar, "SetUnit", Silence)
    end
  end
  bar:SetUnit(unit)
  bar:Place()
  bar:Start()
  if castBar then
    Silence(castBar, unit)
  end
  -- A nameplate addon makes plate.unitFrame on the plate's first add, from
  -- its own handler of this event, which can run after this one (addons load
  -- in name order). The bar is placed again once it has.
  if not plate.unitFrame then
    C_Timer.After(0, function()
      if bar.unit == unit and plate.unitFrame then
        bar:Place()
      end
    end)
  end
end

local function OnRemoved(unit)
  for _, bar in pairs(plateBars) do
    if bar.unit == unit then
      bar:SetUnit(nil)
      bar:Place()
      bar:Start()
    end
  end
end

local function AddAll()
  for i = 1, MAX_PLATES do
    local plateUnit = "nameplate" .. i
    if UnitExists(plateUnit) then
      OnAdded(plateUnit)
    end
  end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
events:RegisterEvent("UNIT_FACTION")
events:RegisterEvent("UNIT_FLAGS")
events:SetScript("OnEvent", function(_, event, unit)
  -- Before PLAYER_LOGIN there are no settings.
  if not ns.settings then
    return
  end
  if event == "NAME_PLATE_UNIT_ADDED" then
    OnAdded(unit)
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    OnRemoved(unit)
  elseif event == "UNIT_FACTION" or event == "UNIT_FLAGS" then
    -- A duel or a mind control makes a unit attackable while its plate is
    -- up, with no new add. A change to the player's flags can change every
    -- plate.
    if unit == "player" then
      AddAll()
    elseif unit:find("^nameplate%d") then
      OnAdded(unit)
    end
  else
    -- Plates already up after a /reload get no NAME_PLATE_UNIT_ADDED.
    AddAll()
  end
end)
