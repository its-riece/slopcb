-- The settings panel (/slopcb): an AceConfigDialog window with an "All bars"
-- page for the shared style, a page per bar, a page per text under each of
-- them and a test bars button above them.

local addonName, ns = ...
local AceConfigRegistry = LibStub("AceConfigRegistry-3.0")
local AceConfigDialog = LibStub("AceConfigDialog-3.0")
local LSM = LibStub("LibSharedMedia-3.0")

local OUTLINES = { NONE = "None", OUTLINE = "Outline", THICKOUTLINE = "Thick outline" }

local function Break(order)
  return { type = "description", order = order, name = "", width = "full" }
end

-- LibSharedMedia names of one kind, as dropdown values and their order.
local function Media(kind)
  return {
    values = function()
      local values = {}
      for _, name in ipairs(LSM:List(kind)) do
        values[name] = name
      end
      return values
    end,
    sorting = function() return LSM:List(kind) end,
  }
end

-- Pages ------------------------------------------------------------------------
-- A page is { read, raw, write, hint, apply }: read returns what the page
-- shows (with inherited values), raw the saved table whose own keys get an
-- asterisk, write the table it changes (a texts list is copied on its first
-- change), hint is set where values fall back to another page, and apply
-- redraws its bars.

local function SharedPage()
  return {
    read = function() return ns.shared end,
    raw = function() return ns.shared end,
    write = function() return ns.shared end,
    apply = function() ns.Apply() end,
  }
end

local function BarPageContext(kind)
  return {
    read = function() return ns.settings[kind] end,
    raw = function() return ns.settings[kind] end,
    write = function() return ns.settings[kind] end,
    hint = "Right click to reset to All bars' value",
    apply = function() ns.Apply(kind) end,
  }
end

-- A text of kind's page (All bars without a kind). Its font keys fall back to
-- that page.
local function TextPageContext(kind, index)
  local function Settings()
    return kind and ns.settings[kind] or ns.shared
  end
  return {
    read = function() return ns.TextView(Settings().texts[index], Settings()) end,
    raw = function() return Settings().texts[index] end,
    write = function() return ns.OwnTexts(kind)[index] end,
    hint = kind and "Right click to reset to the bar's value" or "Right click to reset to All bars' value",
    apply = function() ns.Apply(kind) end,
  }
end

-- A control on one of the page's own keys.
local function Plain(option, page, key)
  option.get = option.get or function() return page.read()[key] end
  option.set = option.set or function(_, value)
    page.write()[key] = value
    page.apply()
  end
  return option
end

-- A control on a key that falls back to another page. Where it does, an
-- asterisk marks the page's own values and right-click clears them. The
-- asterisk contrasts with the label: yellow after a checkbox's or colour
-- swatch's white label, white after the yellow label above the others.
local function Inherited(option, page, key)
  local name, desc = option.name, option.desc
  local mark = (option.type == "toggle" or option.type == "color") and "|cffffd100*|r" or "|cffffffff*|r"
  local function Owns()
    return page.hint ~= nil and rawget(page.raw(), key) ~= nil
  end
  option.name = function() return Owns() and name .. mark or name end
  option.desc = function()
    if Owns() then
      return desc and desc .. "\n\n" .. page.hint .. "." or page.hint
    end
    return desc
  end
  if page.hint then
    -- `arg` is the one free-form field AceConfig allows on an option;
    -- OnRightClick looks for `reset` in it.
    option.arg = {
      reset = function()
        if Owns() then
          page.write()[key] = nil
          page.apply()
          ns.Refresh()
        end
      end,
    }
  end
  return Plain(option, page, key)
end

-- Colour tables are replaced whole: editing one in place would write into
-- the table it was inherited from.
local function Color(page, key, order, name, hasAlpha, desc)
  return Inherited({
    type = "color", order = order, width = 1.5, name = name, hasAlpha = hasAlpha, desc = desc,
    get = function() return unpack(page.read()[key]) end,
    set = function(_, r, g, b, a)
      page.write()[key] = { r, g, b, a }
      page.apply()
    end,
  }, page, key)
end

local POINTS = {
  TOPLEFT = "Top left", TOP = "Top", TOPRIGHT = "Top right",
  LEFT = "Left", CENTER = "Center", RIGHT = "Right",
  BOTTOMLEFT = "Bottom left", BOTTOM = "Bottom", BOTTOMRIGHT = "Bottom right",
}
-- Reading order, as on the screen.
local POINT_ORDER = { "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }

-- An anchor table is replaced whole on every change.
local function AnchorField(page, field)
  return function()
    return page.read().anchor[field]
  end, function(_, value)
    local anchor = CopyTable(page.read().anchor)
    anchor[field] = value
    page.write().anchor = anchor
    page.apply()
  end
end

-- Groups -----------------------------------------------------------------------

local function OnFrame(page)
  return page.read().anchor.to == "frame"
end

-- Show bar's tooltip, for bars that replace one of Blizzard's.
local SHOW_DESC = {
  player = "Shows this bar in place of Blizzard's player cast bar",
  nameplate = "Shows this bar in place of Blizzard's nameplate cast bar",
}

-- Show icon and height on every page; a bar page adds whether the bar shows
-- and its width. Width 0 spans the unit's frame, so on the screen the slider
-- starts at 20.
local function BarGroup(page, order, kind)
  local args = {
    showIcon = Inherited({ type = "toggle", order = 2, width = 1.5, name = "Show icon" }, page, "showIcon"),
    break1 = Break(2.9),
    height = Inherited({ type = "range", order = 3, name = "Height", min = 4, max = 60, step = 1 }, page, "height"),
    break2 = Break(4.9),
    iconSize = Inherited({
      type = "range", order = 5, name = "Icon size", min = 0, max = 80, step = 1,
      desc = "Sets the icon's size. At 0 it matches the bar's height.",
    }, page, "iconSize"),
    iconSide = Inherited({
      type = "select", order = 5.1, name = "Icon side",
      values = { LEFT = "Left", RIGHT = "Right" }, sorting = { "LEFT", "RIGHT" },
    }, page, "iconSide"),
    iconPlacement = Inherited({
      type = "select", order = 5.2, name = "Icon placement",
      values = { INSIDE = "Inside", OUTSIDE = "Outside" }, sorting = { "INSIDE", "OUTSIDE" },
      desc = "Puts the icon within the bar's width (Inside) or past its edge (Outside)",
    }, page, "iconPlacement"),
    break3 = Break(5.9),
    iconPosition = Inherited({
      type = "select", order = 6, name = "Icon alignment",
      values = { TOP = "Top", CENTER = "Center", BOTTOM = "Bottom" }, sorting = { "TOP", "CENTER", "BOTTOM" },
      desc = "Lines up the icon with the bar's top, center or bottom",
    }, page, "iconPosition"),
    iconX = Inherited({
      type = "range", order = 6.1, name = "Icon X", min = -200, max = 200, softMin = -60, softMax = 60, step = 1,
      desc = "Moves the icon right (positive) or left (negative), in screen pixels",
    }, page, "iconX"),
    iconY = Inherited({
      type = "range", order = 6.2, name = "Icon Y", min = -200, max = 200, softMin = -60, softMax = 60, step = 1,
      desc = "Moves the icon up (positive) or down (negative), in screen pixels",
    }, page, "iconY"),
    break4 = Break(6.9),
  }
  if kind then
    args.enabled = Plain({ type = "toggle", order = 1, width = 1.5, name = "Show bar", desc = SHOW_DESC[kind] }, page, "enabled")
    args.width = Plain({
      type = "range", order = 4, name = "Width", min = 0, max = 800, softMax = 400, step = 1,
      desc = "Sets this bar's width. At 0 it matches its frame's width.",
      hidden = function() return not OnFrame(page) end,
    }, page, "width")
    args.screenWidth = Plain({
      type = "range", order = 4.1, name = "Width", min = 20, max = 800, softMax = 400, step = 1,
      hidden = function() return OnFrame(page) end,
    }, page, "width")
  end
  return { type = "group", inline = true, order = order, name = "Bar", args = args }
end

-- The SlopAuras Units entry each kind's bars sit on.
local AURA_UNITS = { player = "player", target = "target", focus = "focus", party = "party" }

local GRAY = "|cff808080%s|r"

-- SlopAuras' groups on kind's unit, as dropdown values and their order. Groups
-- not built on this character are gray, and so is a saved name no group has
-- now (renamed or deleted), so the dropdown still shows it.
local function AuraGroups(page, kind)
  local function List()
    local values, sorting = { [""] = "None" }, { "" }
    for _, group in ipairs(SlopAuras.GetGroups()) do
      if group.units[AURA_UNITS[kind]] then
        values[group.name] = group.loaded and group.name or GRAY:format(group.name)
        tinsert(sorting, group.name)
      end
    end
    local saved = page.read().anchor.group
    if saved and not values[saved] then
      values[saved] = GRAY:format(saved)
      tinsert(sorting, saved)
    end
    return values, sorting
  end
  return {
    values = function() return (List()) end,
    sorting = function() return select(2, List()) end,
  }
end

-- Moving to the screen keeps the bar where it is; moving to the frame puts it
-- back under the frame. A kind on frames only (party) has no Anchor to row.
local function AnchorGroup(page, order, entry)
  local kind = entry.kind
  local frameName = entry.name .. " frame"
  local function Field(field, option)
    option.get, option.set = AnchorField(page, field)
    return option
  end
  local group = {
    type = "group", inline = true, order = order, name = "Anchor",
    args = {
      to = {
        type = "select", order = 1, name = "Anchor to",
        values = { frame = frameName, screen = "Screen" }, sorting = { "frame", "screen" },
        get = function() return page.read().anchor.to end,
        set = function(_, value)
          local settings = page.write()
          if value == "screen" then
            settings.anchor = ns.ScreenAnchor(kind)
            if settings.width == 0 then
              settings.width = 200
            end
          else
            settings.anchor = CopyTable(ns.FRAME_ANCHOR)
          end
          page.apply()
        end,
      },
      break1 = Break(1.9),
      point = Field("point", {
        type = "select", order = 2, name = "Bar's point", desc = "The point on this bar that's attached",
        values = POINTS, sorting = POINT_ORDER,
      }),
      relativePoint = Field("relativePoint", {
        type = "select", order = 3, values = POINTS, sorting = POINT_ORDER,
        name = function() return OnFrame(page) and "To the frame's" or "To the screen's" end,
        desc = function()
          return OnFrame(page) and "The point on the frame this bar attaches to"
              or "The point on the screen this bar attaches to"
        end,
      }),
      break2 = Break(3.9),
      x = Field("x", {
        type = "range", order = 4, name = "X", min = -2000, max = 2000, softMin = -600, softMax = 600, step = 1,
        desc = "Moves this bar right (positive) or left (negative), in pixels",
      }),
      y = Field("y", {
        type = "range", order = 5, name = "Y", min = -2000, max = 2000, softMin = -600, softMax = 600, step = 1,
        desc = "Moves this bar up (positive) or down (negative), in pixels",
      }),
      break3 = Break(5.9),
    },
  }
  if AURA_UNITS[kind] then
    local groups = AuraGroups(page, kind)
    local get, set = AnchorField(page, "group")
    group.args.group = {
      type = "select", order = 1.5, name = "SlopAuras group", values = groups.values, sorting = groups.sorting,
      desc = "Moves this bar with this SlopAuras group's rows. Bar's point attaches where the group's next row would start.",
      hidden = function() return not OnFrame(page) or not (SlopAuras and SlopAuras.GetGroups) end,
      get = function() return get() or "" end,
      set = function(info, value) set(info, value ~= "" and value or nil) end,
    }
  end
  if entry.frameOnly then
    group.args.to = nil
    if not group.args.group then
      group.args.break1 = nil
    end
  end
  return group
end

local function LookGroup(page, order)
  local texture = Media("statusbar")
  return {
    type = "group", inline = true, order = order, name = "Texture and border",
    args = {
      texture = Inherited({
        type = "select", order = 1, name = "Texture", values = texture.values, sorting = texture.sorting,
      }, page, "texture"),
      break1 = Break(1.9),
      background = Color(page, "background", 2, "Background", true),
      borderColor = Color(page, "borderColor", 3, "Border", true),
      break2 = Break(3.9),
      borderSize = Inherited({ type = "range", order = 4, name = "Border size", min = 0, max = 10, step = 1 }, page, "borderSize"),
      spacing = Inherited({
        type = "range", order = 5, name = "Spacing", min = 0, max = 10, step = 1,
        desc = "Sets the gap between the bar and its icon, in screen pixels",
      }, page, "spacing"),
      break3 = Break(5.9),
    },
  }
end

local function ColorsGroup(page, order)
  return {
    type = "group", inline = true, order = order, name = "Colors",
    args = {
      castColor = Color(page, "castColor", 1, "Cast"),
      channelColor = Color(page, "channelColor", 2, "Channel"),
      break1 = Break(2.9),
      uninterruptibleColor = Color(page, "uninterruptibleColor", 3, "Can't be interrupted"),
      break2 = Break(3.9),
      finishedColor = Color(page, "finishedColor", 4, "Finished", false,
        "Colors the bar after a cast or channel ends"),
      interruptedColor = Color(page, "interruptedColor", 5, "Interrupted", false,
        "Colors the bar after an interrupt or a failed cast"),
      break3 = Break(5.9),
      youColor = Color(page, "youColor", 6, "Targeting you", false,
        "Colors \"You\" in [target] when the spell is cast on you"),
      break4 = Break(6.9),
    },
  }
end

local function FontGroup(page, order)
  local font = Media("font")
  return {
    type = "group", inline = true, order = order, name = "Font",
    args = {
      font = Inherited({
        type = "select", order = 1, name = "Font", values = font.values, sorting = font.sorting,
      }, page, "font"),
      fontSize = Inherited({ type = "range", order = 2, name = "Size", min = 6, max = 32, step = 1 }, page, "fontSize"),
      fontOutline = Inherited({
        type = "select", order = 3, name = "Outline", values = OUTLINES,
        sorting = { "NONE", "OUTLINE", "THICKOUTLINE" },
      }, page, "fontOutline"),
      break1 = Break(3.9),
      fontColor = Color(page, "fontColor", 4, "Color", true),
      break2 = Break(4.9),
      fontShadow = Inherited({ type = "toggle", order = 5, width = 1.5, name = "Shadow" }, page, "fontShadow"),
      break3 = Break(5.9),
    },
  }
end

-- Nameplates page only: which plates get a bar.
local function PlatesGroup(page, order)
  return {
    type = "group", inline = true, order = order, name = "Nameplates",
    args = {
      plates = Plain({
        type = "select", order = 1, name = "Show on",
        values = { enemy = "Enemies", friendly = "Friends", both = "Enemies and friends" },
        sorting = { "enemy", "friendly", "both" },
        desc = "Picks which nameplates get a bar. Friendly nameplates get none in instances.",
      }, page, "plates"),
      break1 = Break(1.9),
    },
  }
end

-- Bar pages only: the sound when a cast starts.
local function SoundGroup(page, order)
  local function Off()
    return not page.read().castSound
  end
  return {
    type = "group", inline = true, order = order, name = "Sound",
    args = {
      castSound = Plain({
        type = "toggle", order = 1, width = "full", name = "Play a sound when a cast starts",
      }, page, "castSound"),
      break1 = Break(1.9),
      castSoundWait = Plain({
        type = "range", order = 2, name = "Seconds between sounds", min = 0, max = 10, step = 0.5, disabled = Off,
        desc = "Skips this sound if it played less than this many seconds ago. At 0 it plays for every cast.",
      }, page, "castSoundWait"),
      break2 = Break(2.9),
      play = {
        type = "execute", order = 3, name = "Play sound", disabled = Off,
        func = function() ns.PlayCastSound() end,
      },
      break3 = Break(3.9),
    },
  }
end

-- Text pages -------------------------------------------------------------------

local Invalidate

local TARGETS = { bar = "Bar", icon = "Icon", all = "Bar and icon" }
local ALIGNS = { LEFT = "Left", CENTER = "Center", RIGHT = "Right" }

local function CodesHelp()
  local codes = {}
  for i, code in ipairs(ns.CODE_NAMES) do
    codes[i] = "[" .. code .. "]"
  end
  return "Codes: " .. table.concat(codes, " ") .. "\n[remaining], [elapsed] and [total] go in a text of their own."
end

-- Where a page's texts live in the tree: All bars under "shared", a bar
-- under its kind.
local function PagePath(kind)
  return kind or "shared"
end

local function TextPage(kind, index)
  local page = TextPageContext(kind, index)
  local function Field(field, option)
    option.get, option.set = AnchorField(page, field)
    return option
  end
  -- Width 0 stretches a text to its region's far edge only while its point
  -- sits inside the region (Texts.lua Place), which is when Gap applies.
  local function Stretches()
    local text = page.read()
    local point, relativePoint = text.anchor.point, text.anchor.relativePoint
    local function Side(p) return p:match("LEFT") or p:match("RIGHT") or "" end
    return text.width == 0 and Side(point) == Side(relativePoint)
  end
  return {
    type = "group", order = 100 + index,
    name = function()
      local codes = page.read().codes
      return codes ~= "" and codes or "Text " .. index
    end,
    args = {
      text = {
        type = "group", inline = true, order = 1, name = "Text",
        args = {
          codes = Plain({ type = "input", order = 1, width = "full", name = "Codes" }, page, "codes"),
          help = { type = "description", order = 2, width = "full", name = CodesHelp() },
          mixed = {
            type = "description", order = 3, width = "full",
            name = "|cffff9933This text mixes time codes with other codes, so its time codes show as [code?].|r",
            hidden = function() return not ns.MixedLine(page.read().codes) end,
          },
        },
      },
      position = {
        type = "group", inline = true, order = 2, name = "Position",
        args = {
          to = Field("to", {
            type = "select", order = 1, name = "Anchor to", values = TARGETS, sorting = { "bar", "icon", "all" },
          }),
          break1 = Break(1.9),
          point = Field("point", {
            type = "select", order = 2, name = "Text's point", desc = "The point on this text that's attached",
            values = POINTS, sorting = POINT_ORDER,
          }),
          relativePoint = Field("relativePoint", {
            type = "select", order = 3, values = POINTS, sorting = POINT_ORDER,
            name = function() return page.read().anchor.to == "icon" and "To the icon's" or "To the bar's" end,
            desc = function()
              return page.read().anchor.to == "icon" and "The point on the icon this text attaches to"
                  or "The point on the bar this text attaches to"
            end,
          }),
          break2 = Break(3.9),
          x = Field("x", {
            type = "range", order = 4, name = "X", min = -400, max = 400, softMin = -100, softMax = 100, step = 1,
            desc = "Moves this text right (positive) or left (negative), in screen pixels",
          }),
          y = Field("y", {
            type = "range", order = 5, name = "Y", min = -200, max = 200, softMin = -40, softMax = 40, step = 1,
            desc = "Moves this text up (positive) or down (negative), in screen pixels",
          }),
          break3 = Break(5.9),
          justify = Plain({
            type = "select", order = 6, name = "Alignment", values = ALIGNS, sorting = { "LEFT", "CENTER", "RIGHT" },
          }, page, "justify"),
          width = Plain({
            type = "range", order = 7, name = "Width", min = 0, max = 600, softMax = 300, step = 1,
            desc = "Ends this text in \"...\" past this many pixels. At 0 it reaches the far edge of what it's anchored to.",
          }, page, "width"),
          gap = Plain({
            type = "range", order = 8, name = "Gap", min = 0, max = 200, softMax = 80, step = 1,
            desc = "Stops this text this many screen pixels short of the far edge",
            hidden = function() return not Stretches() end,
          }, page, "gap"),
          break4 = Break(8.9),
        },
      },
      font = (function()
        local group = FontGroup(page, 3)
        group.args.classColor = Plain({
          type = "toggle", order = 5.5, width = 1.5, name = "Class color",
          desc = "Colors the target's name in this text by its class",
          disabled = function() return not page.read().codes:find("[target]", 1, true) end,
        }, page, "classColor")
        return group
      end)(),
      delete = {
        type = "execute", order = 10, name = "Delete text", confirm = true, confirmText = "Delete this text?",
        func = function()
          table.remove(ns.OwnTexts(kind), index)
          Invalidate()
          ns.Apply(kind)
          AceConfigDialog:SelectGroup(addonName, PagePath(kind))
        end,
      },
    },
  }
end

-- Add text, and on a bar page Reset texts while it has its own list; then a
-- page per text.
local function AddTextPages(args, kind)
  local settings = kind and ns.settings[kind] or ns.shared
  args.addText = {
    type = "execute", order = 9, name = "Add text",
    func = function()
      local texts = ns.OwnTexts(kind)
      tinsert(texts, CopyTable(ns.NEW_TEXT))
      Invalidate()
      ns.Apply(kind)
      AceConfigDialog:SelectGroup(addonName, PagePath(kind), "t" .. #texts)
    end,
  }
  if kind then
    args.resetTexts = {
      type = "execute", order = 9.1, name = "Reset texts",
      desc = kind == "nameplate" and "Returns this bar's texts to the default texts"
          or "Returns this bar's texts to All bars' texts",
      confirm = true, confirmText = "Reset this bar's texts?",
      hidden = function() return rawget(settings, "texts") == nil end,
      func = function()
        settings.texts = nil
        Invalidate()
        ns.Apply(kind)
      end,
    }
  end
  for index in ipairs(settings.texts) do
    args["t" .. index] = TextPage(kind, index)
  end
end

local function BarPage(entry, order)
  local kind = entry.kind
  local page = BarPageContext(kind)
  local args = {
    bar = BarGroup(page, 1, kind),
    plates = entry.plates and PlatesGroup(page, 1.2) or nil,
    anchor = AnchorGroup(page, 1.5, entry),
    look = LookGroup(page, 2),
    colors = ColorsGroup(page, 3),
    font = FontGroup(page, 4),
    sound = SoundGroup(page, 5),
    break1 = Break(8.9),
    break2 = Break(9.5),
    reset = {
      type = "execute", order = 10, name = "Reset bar",
      desc = "Returns every setting on this page to its default or All bars' value",
      confirm = true, confirmText = "Reset this bar's settings?",
      func = function()
        wipe(ns.settings[kind])
        Invalidate()
        ns.Apply(kind)
      end,
    },
  }
  AddTextPages(args, kind)
  return { type = "group", order = order, name = entry.name, args = args }
end

-- Import / export ------------------------------------------------------------
-- Share.lua turns the settings into text and back. Export opens a box filled
-- with the text to copy. Import opens an empty box to paste into, whose
-- Accept button (AceConfig's multi-line box brings one) checks the text; a
-- valid import then waits for Replace all settings. The state lives outside
-- the options table, which is rebuilt: which box is open, what was pasted,
-- the last message and the import waiting for an answer.

local share = {}

-- Red for a problem (until the box closes), white and large for the question
-- the buttons below it answer.
local function Say(message, isQuestion)
  share.message = (isQuestion and "|cffffffff" or "|cffff4040") .. message .. "|r"
  share.loud = isQuestion
end

local function ShareOptions(args, order)
  local function Open(box)
    return function()
      share.open, share.pasted, share.message, share.pending = box, nil, nil, nil
      ns.Refresh()
    end
  end
  local function Pending()
    return share.pending ~= nil
  end
  args.export = { type = "execute", order = order, name = "Export full config", func = Open("export") }
  args.import = { type = "execute", order = order + 0.1, name = "Import full config", func = Open("import") }
  args.shareBreak1 = Break(order + 0.9)
  -- Single line: the multi-line box always shows an Accept button, which has
  -- nothing to do here.
  args.exportBox = {
    type = "input", order = order + 1, width = "full", name = "Full config as text", arg = { selectAll = true },
    hidden = function() return share.open ~= "export" end,
    get = function() return ns.Share.Export() end,
    set = function() end,
  }
  args.importBox = {
    type = "input", order = order + 1.1, width = "full", multiline = 8,
    name = "Paste a full config here, then click Accept",
    hidden = function() return share.open ~= "import" end,
    get = function() return share.pasted or "" end,
    set = function(_, text)
      local config, problem = ns.Share.Import(text)
      if config then
        share.open, share.pasted, share.pending = nil, nil, config
        Say("Replace all your settings with this import? You cannot undo this.", true)
      else
        share.pasted = text
        Say(problem)
      end
      ns.Refresh()
    end,
  }
  args.shareClose = {
    type = "execute", order = order + 1.8, name = "Close",
    hidden = function() return share.open == nil end,
    func = Open(nil),
  }
  args.shareBreak2 = Break(order + 1.85)
  args.shareMessage = {
    type = "description", order = order + 1.9, width = "full",
    fontSize = function() return share.loud and "large" or "medium" end,
    name = function() return share.message or "" end,
    hidden = function() return share.message == nil end,
  }
  args.replaceAll = {
    type = "execute", order = order + 2, name = "Replace all settings", hidden = function() return not Pending() end,
    func = function()
      local config = share.pending
      share.pending, share.message = nil, nil
      ns.ReplaceSettings(config)
      Invalidate()
    end,
  }
  args.shareCancel = {
    type = "execute", order = order + 2.1, name = "Cancel", hidden = function() return not Pending() end,
    func = Open(nil),
  }
  args.shareBreak3 = Break(order + 2.9)
end

local function Options()
  local shared = SharedPage()
  local sharedArgs = {
    bar = BarGroup(shared, 1),
    look = LookGroup(shared, 2),
    colors = ColorsGroup(shared, 3),
    font = FontGroup(shared, 4),
    break1 = Break(8.9),
  }
  AddTextPages(sharedArgs, nil)
  local args = {
    test = {
      type = "execute", order = 1,
      name = function() return ns.IsTesting() and "Hide test bars" or "Show test bars" end,
      desc = function() return not ns.IsTesting() and "Shows a test cast on each bar" or nil end,
      func = function() ns.SetTesting(not ns.IsTesting()) end,
    },
    testInterrupt = {
      type = "execute", order = 1.1, name = "Test interrupt",
      desc = "Interrupts the test cast on each bar, with you as the interrupter",
      disabled = function() return not ns.IsTesting() end,
      func = function() ns.TestInterrupt() end,
    },
    break1 = Break(1.9),
    shared = { type = "group", order = 10, name = "All bars", args = sharedArgs },
  }
  ShareOptions(args, 2)
  for i, entry in ipairs(ns.KINDS) do
    args[entry.kind] = BarPage(entry, 10 + i)
  end
  return { type = "group", name = "SlopCB", childGroups = "tree", args = args }
end

-- The options table is built once and rebuilt when texts are added, deleted or
-- reset, which changes the tree.
local cached
function Invalidate()
  cached = nil
  ns.Refresh()
end

-- Right-click reset --------------------------------------------------------------
-- AceGUI pools widget frames across addons, so the handler checks the widget
-- belongs to this panel.

local hookedFrames = {}

local function OnRightClick(frame, button)
  local widget = frame.obj
  if button ~= "RightButton" or not widget or widget:GetUserData("appName") ~= addonName then
    return
  end
  local option = widget:GetUserData("option")
  local arg = option and option.arg
  if type(arg) == "table" and arg.reset then
    arg.reset()
  end
end

-- The export box (arg.selectAll) selects its text when clicked into, ready to
-- copy. The click places the cursor after focus arrives, so the selection
-- waits a frame.
local hookedFocus = {}

local function OnEditFocus(editbox)
  local widget = editbox.obj
  if not widget or widget:GetUserData("appName") ~= addonName then
    return
  end
  local option = widget:GetUserData("option")
  local arg = option and option.arg
  if type(arg) == "table" and arg.selectAll then
    C_Timer.After(0, function()
      if editbox:HasFocus() then
        editbox:HighlightText()
      end
    end)
  end
end

local passThrough = {}

local function HookWidgets(container)
  for _, widget in ipairs(container.children or {}) do
    -- A slider jumps to the cursor on any mouse button. Right-clicks pass
    -- through it to the widget frame behind, which is hooked below.
    -- SetPassThroughButtons is protected, so only out of combat.
    local slider = widget.slider
    if slider and not passThrough[slider] and slider.SetPassThroughButtons and not InCombatLockdown() then
      passThrough[slider] = pcall(slider.SetPassThroughButtons, slider, "RightButton")
    end
    for _, frame in pairs({ widget.frame, widget.slider, widget.editbox, widget.button, widget.button_cover }) do
      if not hookedFrames[frame] and frame.HookScript then
        hookedFrames[frame] = true
        frame:HookScript("OnMouseUp", OnRightClick)
      end
    end
    local editbox = widget.editbox
    if editbox and not hookedFocus[editbox] and editbox.HookScript then
      hookedFocus[editbox] = true
      editbox:HookScript("OnEditFocusGained", OnEditFocus)
    end
    HookWidgets(widget)
  end
end

function ns.InitOptions()
  LibStub("AceConfig-3.0"):RegisterOptionsTable(addonName, function()
    cached = cached or Options()
    return cached
  end)
  AceConfigDialog:SetDefaultSize(addonName, 760, 600)
  hooksecurefunc(AceConfigDialog, "FeedGroup", function(_, appName, _, container)
    if appName == addonName then
      HookWidgets(container)
    end
  end)
  function ns.Refresh()
    AceConfigRegistry:NotifyChange(addonName)
  end
  SLASH_SLOPCB1 = "/slopcb"
  -- AceConfigDialog's own window opens in combat too, unlike the game's
  -- settings panel.
  SlashCmdList.SLOPCB = function()
    if AceConfigDialog.OpenFrames[addonName] then
      AceConfigDialog:Close(addonName)
    else
      AceConfigDialog:Open(addonName)
    end
  end
end
