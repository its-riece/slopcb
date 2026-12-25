# How SlopCB works

For agents: how SlopCB works, and the game rules behind it. Changing its code also
follows the rules in `AGENTS.md` at the root of the repo, which isn't part of a release.

SlopCB is a cast bar addon for World of Warcraft: Forever, a Classic-based client (game
type `camelot`) with Midnight-style secret values. It draws cast bars for the player, the
target, the focus, `party1`-`party4` and nameplates, each anchored to the frame another
addon draws for that unit (player, target and focus bars can go on the screen instead). It
draws no unit frames.

## Files

Load order is the `.toc` order.

| File | What it does |
|---|---|
| `Libs/` | LibStub, CallbackHandler, AceGUI-3.0 and AceConfig-3.0 (settings panel; Ace3's licence, `Libs/Ace3-LICENSE.txt`) and LibSharedMedia-3.0 (fonts and bar textures, LGPL v2.1). |
| `Media/` | `glowv.tga`, Grid2's vertical glow (zlib, `Media/Grid2-LICENSE.txt`), for the spark. `MSBT-Cooldown.ogg`, the cooldown sound of Mik's Scrolling Battle Text, for the cast sound. `FiraSansCondensed-Medium.ttf`, `FiraSansCondensed-Regular.ttf` and `FiraSans-Regular.ttf` (SIL OFL 1.1, `Media/Fira-LICENSE.txt`), and `Statusbar_Clean.blp`, WeakAuras' bar texture (GPL v2, `Media/WeakAuras-LICENSE.txt`), registered with LibSharedMedia as the fonts "Fira Sans Condensed Medium", "Fira Sans Condensed Regular" and "Fira Sans Regular" and the statusbar "Clean" when SlopCB.lua loads, so every addon's font and texture lists have them. |
| `SlopCB.lua` | Saved settings (`DEFAULTS`, `BAR_DEFAULTS`, `LoadSettings`), the kinds of bar (`KINDS`, `ns.NewBar`), party bars fading with their frames, finding a unit's frame (`PROVIDERS`, `ns.FrameFor`, the party frame hooks), following a SlopAuras group (`ns.AuraSpan`, the `GroupsChanged` callback), Blizzard's player bar on or off, test bars, `ns.ScreenAnchor`, `ns.Apply` and the events that aren't a bar's own. |
| `Texts.lua` | A bar's texts: compiling code lines (`Compile`), styling them (`ns.LayoutTexts`), placing them (`ns.PlaceTexts`) and filling them per state (`ns.CastTexts`, `TestTexts`, `EndTexts`, `InterruptTexts`). |
| `Bar.lua` | One bar (`ns.CreateBar`, the `Bar` methods): its parts, `Layout`, `Fit`, `Place`, its states, and its unit's spellcast events (`SetUnit`). |
| `Plates.lua` | Nameplate bars: one per plate frame, the nameplate provider (`ns.PlateFrame`), following the plate's alpha and scale, and Blizzard's plate cast bar off (`ns.SilenceBlizzardPlates`). |
| `Share.lua` | Import/export strings: validation, export, import (`ns.Share`). |
| `Options.lua` | The settings panel (`/slopcb`): an AceConfigDialog window with an "All bars" page, a page per bar and a page per text under each. |

## Settings

`SlopCBDB = { shared = { ... }, bars = { [kind] = { ... } } }` (kind "player", "target",
"focus", "party", "nameplate"), account-wide, no profiles. A kind has one bar per unit in
its `units` (party: `party1`-`party4`; your own party frame gets none), all sharing its
settings; nameplate bars are made per plate frame instead (Plates.lua). `LoadSettings`
runs at `PLAYER_LOGIN`. Each table holds only changed keys. `ns.shared` is the saved shared table ("All bars"), falling back to
`DEFAULTS`. `ns.settings[kind]` (also `bar.settings`) is the bar's saved table, falling
back to the kind's `defaults` (nameplates: `PLATE_ANCHOR`, along the plate's bottom edge,
and `PLATE_TEXTS`), then `BAR_DEFAULTS` (what only a bar has: `enabled`, `width`, `anchor`, `castSound`,
`castSoundWait`;
nameplates only: `plates`, "enemy" / "friendly" / "both"), then `ns.shared`.
The two defaults tables share no keys, so any bar can override any shared key, and
clearing it returns to the All bars value. Tables (colours, `anchor`) are replaced whole,
since editing one in place would write into the table it was inherited from.

`texts` is the exception: a list of `{ codes, anchor, justify, width, gap }` plus any font
keys of its own, `anchor` being `{ to, point, relativePoint, x, y }` with `to` "bar" (the
status bar), "icon" or "all" (both) and X/Y in screen pixels. `DEFAULTS.texts`
(`DEFAULT_TEXTS`: `[spellName]` left, `[remaining]` right) is All bars' list and every
bar's but nameplates' (`PLATE_TEXTS` adds `[target]` under the bar). A page reads the list
it inherits until one of its texts changes; `ns.OwnTexts(kind)` (All bars without a kind)
then copies it into the page's saved table, edited in place from then on. A text's font
keys fall back to its bar through `ns.TextView`, a view rather than a metatable, since an
inherited text belongs to no single bar.

Colours are `{ r, g, b[, a] }` tables. `texture` and `font` are LibSharedMedia names,
fetched in `Layout`. `anchor` is `{ to, point, relativePoint, x, y[, group] }`, `to` being "frame"
(the unit's frame) or "screen" (`UIParent`), `group` a SlopAuras group's name (see
"Following a SlopAuras group"); the default, `FRAME_ANCHOR`, puts the bar's
top edge 4 below the frame's bottom edge. `width` 0 on a frame spans it: `Place` attaches
the bar's left and right edges to the frame's at the anchor's height (the vertical part of
each point). On the screen `width` is fixed; the panel keeps it at 20 or more there. A kind
with `frameOnly` (party, nameplate) is always on its frames: on the screen its bars would
share one spot. X/Y are UI units, except on a kind with `inPixels` (nameplate), where
they're screen pixels (`Bar:Pixel`), so a bar can sit flush under a plate's pixel border
at any plate scale.

## Finding frames

`PROVIDERS` is one function per frame addon, each asked for a unit token's frame; the first
frame found wins:

1. SlopFrames: its oUF spawn names (`oUF_SlopFramesPlayer`, `...Target`, `...Focus`).
2. SlopFrames' party cells, party units only (`SlopFramesPartyFrame`): a visible cell of its
   Party layout's group headers (`oUF_SlopFramesParty1`-`8`) whose `unit` attribute is the
   token. Its raid layouts show raid tokens, so a raid gets none. In SlopFrames' test mode
   the first header's empty slots show you, placed before the real members
   (`SlopFramesTestCell`): the Nth party unit with no cell of its own takes the Nth visible
   cell whose unit is `"player"`, leaving out the last one while the header's `showPlayer`
   attribute is set (your real cell, after the test slots). Outside test mode that leaves
   none.
3. Grid2, party units only: `Grid2:GetUnitFrames(unit)`, a set of frames keyed by exact
   token (GridFrame.lua); any one of them. In Grid2's test mode (`Grid2.testMaxPlayers`
   set) a header is filled with extra buttons on unit `"player"` (`SetupTestMode`,
   GridGroupHeaders.lua), so a party unit with no frame of its own takes the header's
   button N + 1 (party N, after you) while that button's unit is `"player"`
   (`Grid2TestFrame`). Turning test mode on or off hands the buttons units, so the
   `SetFrameUnit` hook places the bars again.
4. Blizzard: `PlayerFrame`, `TargetFrame`, `FocusFrame`.
5. Blizzard party: the raid-style `CompactPartyFrame.memberUnitFrames` (sorted, so matched
   by `frame.unit`), else `PartyFrame.MemberFrame1-4` (party1-4 in order). Only while
   visible: Grid2 hides them by parenting them to a hidden frame, and in a raid they hide.
6. Nameplates (`ns.PlateFrame`): the frame a nameplate addon draws the unit in,
   `plate.unitFrame` on the plate from `C_NamePlate.GetNamePlateForUnit` (oUF's
   `SpawnNamePlates` makes it, so SlopFrames' plates), else the plate itself (not
   `plate.UnitFrame`, which nameplate addons hide). oUF makes `unitFrame` on a plate's
   first `NAME_PLATE_UNIT_ADDED`, from a handler that can run after SlopCB's, so a bar whose
   plate has none yet is placed again a frame later (`C_Timer.After(0)`). Only for units `plates` wants
   (a friend is `UnitIsFriend("player", unit)` and not `UnitCanAttack`, neither secret;
   neutral counts as enemy, a duel opponent or a mind-controlled player too), or every plate
   while test bars show (`ns.SetTesting` places every bar again). Forbidden plates
   (friendly ones in instances) give nil.

SlopFrames' and Blizzard's unit frames exist while hidden, so `Place` runs once per
`PLAYER_ENTERING_WORLD`, after frame addons have spawned at `PLAYER_LOGIN`. Party frames
change units, so party bars (`PlaceParty`: `Place` and `Start` for each) are placed again
on `GROUP_ROSTER_UPDATE` and from hooks on `SecureGroupHeader_Update` (SlopFrames' party
headers only; a frame later, `QueuePlaceParty`, since SlopFrames' own hook on it fills its
test slots after SlopCB's runs), `Grid2:SetFrameUnit`,
`CompactUnitFrame_SetUnit` (only for a `CompactPartyFrame` member; it also runs for
nameplates) and `PartyFrame:InitializePartyMemberFrames`. A bar whose unit has no frame
(`host` nil) stays hidden, test bars included. Other frame addons get no bars.

## Following a SlopAuras group

A player, target, focus or party bar on its frame can follow one of SlopAuras' groups on
its unit (`anchor.group`, the group's name): it sits where that group's next row would
start, so it moves as the rows fill and empty. SlopAuras provides, through its
`SlopAuras` global: `GetTrailingAnchor(groupName, unit)` (a 1px frame centred there, or
nil), `GetGroups()` (names, Units kinds, whether each is built on this character) and a
`"GroupsChanged"` callback (CallbackHandler) after every editor apply and when its hosts
appear. SlopCB registers it at `PLAYER_LOGIN` when SlopAuras is loaded; on it, every bar
with `anchor.group` runs `Place` again and the panel redraws.

`ns.AuraSpan` (SlopCB.lua) turns the anchor into what `Place` attaches to. Only its height
counts: two guide frames each take one of the frame's side edges and the anchor's height,
as the corner of a rect reaching 4096 down and sideways (so it never turns inside out),
and a span between them is as wide as the frame at that height. `Place` then treats the
span as the frame, with the relative point's top or bottom replaced by the span's top. So
Bar's point (its top or bottom) attaches to the row line, X/Y offset from there, and width
0 still spans the frame. A group of columns moves its anchor sideways, which the bar
ignores. No anchor (SlopAuras not loaded, no group by that name, not built here, the unit
has no host) leaves the bar on its frame as usual; a renamed or deleted group breaks the
link this way.

The anchor's position comes from aura containers, so it can be secret: SlopCB never reads
it, and `ns.ScreenAnchor` falls back to the screen's centre when the bar's centre is
secret. The game refuses an anchor to a container, or to a frame anchored to one, from a
frame that runs untrusted layout scripts, so every frame in a bar and the guides use
`DisableUntrustedLayoutScriptsTemplate` (Blizzard's target cast bar takes the same aspect,
TargetFrame.lua `AdjustPosition`).

## The bar

A bar is a frame parented to `UIParent` (a nameplate bar: to a holder beside its plate) and at
most anchored to the unit's frame, so it never takes that frame's alpha or visibility. The
player's bar draws in the `HIGH` strata (`strata` on its `KINDS` entry), as Blizzard's
`PlayerCastingBarFrame` does, so it shows over panels such as the profession window, which
are `MEDIUM` and raise themselves when clicked; the other bars keep `MEDIUM`. A
kind with `fadesWithFrame` (party) fades with its frame instead, since party frames fade a
member who is out of range: each of its bars sits in a holder on `UIParent` (`bar.holder`),
and `Bar:FollowAlpha` gives the holder `host:GetAlpha()`, the frame's own alpha, before the
bar shows and, from an `OnUpdate` in SlopCB.lua, every frame while it does (no event says a
frame's alpha changed). That alpha can be secret (frame addons set it from `UnitInRange`),
so it goes straight to `SetAlpha` and is never compared. The bar's own alpha stays its
fade-out's. Parts: `border` (a colour texture reaching
`borderSize` past the bar and its icon (UI units; screen pixels on nameplate bars,
`inPixels`) while they make a rectangle; otherwise past the
status bar only, and `iconBorder` past the icon, and `spacing` then runs between the two
borders), `status` (the StatusBar, with `background` in
the same texture), `icon` (a square, `iconSize` on a side or the bar's height at 0, at the
`iconSide` end, lined up with the bar's top, middle or bottom by `iconPosition` and moved
by `iconX`/`iconY` screen pixels. `iconPlacement` "INSIDE" takes its room from the bar's
width, `spacing` screen pixels from the status bar; "OUTSIDE" leaves the status bar the
whole width and puts the icon past its edge, `spacing` away. Pixels are converted with `PixelUtil.GetPixelToUIUnitFactor()` over the bar's
effective scale, re-applied on `UI_SCALE_CHANGED` and `DISPLAY_SIZE_CHANGED`; `Layout` sets
the style, then `Fit` places everything measured in pixels, the texts included, and runs
again on its own when a nameplate bar's scale changes),
the spark, and the texts on `textLayer`, above the spark (`bar.texts`, see "Texts").

`state` is "cast" or "channel" while one runs, "finished" or "interrupted" while the bar
leaves, nil while hidden or showing the test cast. `channel` and `notInterruptible` are
kept from the start: the fill colour is re-applied when interruptibility changes, and a
channel ends where it drained to.

- **Start** (`UNIT_SPELLCAST_START`, `_CHANNEL_START`, a change of target or focus,
  `PLAYER_ENTERING_WORLD`, `PlaceParty`): reads `UnitCastingInfo`, then `UnitChannelInfo`. Neither
  answering hides the bar. Only the player's bar shows profession casts. The fill runs
  from `UnitCastingDuration` / `UnitChannelDuration` through `SetTimerDuration`: casts
  fill up (`ElapsedTime`), channels drain (`RemainingTime`). The same duration feeds the
  time texts' bindings. `_DELAYED` and `_CHANNEL_UPDATE` re-read it. The cast's target is
  read here once, as Blizzard does (`UpdateTargetNameText`): `UnitShouldDisplaySpellTargetName`
  (not secret), then `UnitSpellTargetName`, `PlayerIsSpellTarget` and `UnitSpellTargetClass`
  (secret returns), the class turned into `targetColor` by `C_ClassColor.GetClassColor`. No
  API gives the target's reaction or whether it's a player.
- **Sound** (`castSound`, off by default): `OnEvent` plays it after `Start` on the two start
  events only, and only if a cast is then running, so a change of focus or a settings change
  stays silent and so does a bar that's off or has no frame. The events arriving isn't
  secret, their payload is: the sound can't depend on the spell or on whether it can be
  interrupted. `ns.PlayCastSound` plays `Media/MSBT-Cooldown.ogg` with
  `PlaySoundFile` on the Master channel, which takes no volume. `CastStarted` skips it
  within `castSoundWait` seconds (3 by default) of the last one played for that kind of bar;
  a skipped cast doesn't restart the wait, and the panel's Play sound ignores it.
- **Colour**: `SetVertexColorFromBoolean(notInterruptible, grey, own colour)` on the fill
  texture, own colour being `castColor` or `channelColor`. `_INTERRUPTIBLE` and
  `_NOT_INTERRUPTIBLE` set the flag from the event name.
- **Spark**: `glowv.tga`, 4px wide, additive, centred on the right edge of
  `GetStatusBarTexture()`, so it follows the fill without reading the bar's value. It sits
  in a child frame with `SetClipsChildren(true)`, which cuts the half that would stick out
  near empty and full. Hidden once the cast ends.
- **Finished** (`_STOP`, or `_CHANNEL_STOP` without an interrupter): a cast fills to full,
  a channel stays where it drained to; the fill turns `finishedColor`; the bar holds
  0.2s, then fades over 0.3s.
- **Interrupted** (`_INTERRUPTED`, `_CHANNEL_STOP` with an interrupter) and **failed**
  (`_FAILED`): the fill goes full in `interruptedColor`; texts with `[spellName]` show
  "Interrupted (<name>)" in their place and every other text hides (`ns.InterruptTexts`):
  `SetFormattedText` with everything but the name wrapped in colour escapes of the text's
  font colour, and the font string coloured by the interrupter's class with
  `SetTextColor`, so only the name takes it. Without a name they show "Interrupted" or
  "Failed" in the font colour. With no `[spellName]` text there's no message. The bar holds 1s, then fades over 0.3s.

End events count only when their `castBarID` matches the one read at the start.

- **Time up** (`Tick`, the bar's `OnUpdate` while a cast runs): a cast whose end event
  never comes, or comes with another cast's `castBarID`, would stay up for good.
  Blizzard's bar ends a cast from `OnUpdate` once its time is up (CastingBarFrame.lua
  `OnUpdate`); SlopCB asks the duration object, `HasExpired`. Cast information is secret
  for every unit but you and your pet (`SecretWhenUnitSpellCastRestricted`), so the
  answer only drives FromBoolean setters: the fill turns `finishedColor`
  (`SetVertexColorFromBoolean`, falling back to `runColor`, the running colour as a value
  from `C_CurveUtil.EvaluateColorFromBoolean`), the spark and the time texts go to alpha 0
  (`ns.ExpireTimeTexts`), and 0.5s later, the time a finish takes to leave, the bar itself
  does, from a copy of the duration (`lagged`) on a manual clock set 0.5s behind every
  tick (`laggedClock`). Nothing else changes: `state` stays as it was, the time bindings run
  on invisibly, and the next start or clear resets everything. An end event that arrives
  late still runs its state, so the bar shows again for its leave.

## Texts (Texts.lua)

A code line compiles once (`Compile`, cached by line) into one of two kinds:

- **Time lines** hold only `[remaining]`, `[elapsed]`, `[total]` and literal text: a
  `DurationTextBinding` per text writes them every frame from the cast's duration
  (`SetTextFormat(format, components)`, one `{}` per code, each with the seconds
  formatter).
- **Other lines** (`[spellName]`, `[target]`, literal text) are one
  `SetFormattedText(format, ...)` (`%s` per code), so Lua never joins a secret.

`SetTextFormat` is `AllowedWhenUntainted`: its format can't hold a secret, so a line can't
mix the two. In a mixed line time codes print `[code?]` (`ns.MixedLine`; the panel warns),
as do unknown codes. Each text has a font string and a twin in the same spot. A line with
`[target]` fills its twin with "You" (in `youColor`, a colour escape) in the target's
place, and the two take opposite alphas from `SetAlphaFromBoolean(PlayerIsSpellTarget)`,
so the game shows one. While `UnitShouldDisplaySpellTargetName` says no, `[target]` is
empty and the twin hidden. A `[target]` text with `classColor` (a text's own key, no
fallback) colours only the target with the bar's `targetColor`: the font string is filled
from `classFormat`, the line with every other part (codes and literal text) wrapped in
escapes of the text's font colour, then `SetTextColor` (which accepts secrets) gives the
whole string the class colour, which the escapes override for their spans. The secret colour
never becomes text. `fontColor`'s alpha stays; the "You" twin keeps its colours. NPCs have
classes too, so an NPC target takes its class's colour. The test cast fills fixed values
and shows the twin.

`ns.PlaceTexts` (local `Place`): the text's point on its region (status bar, icon or the whole bar), moved by X/Y.
Width above 0 is a fixed width. Width 0 with the point inside the region (its left/right
side matching the relative point's) adds a second point at the region's far edge, `gap`
short (both edges for a centred point), so the game cuts the line with "..." without any
width being read. Outside the region a text is as wide as its line.

## Nameplates (Plates.lua)

- One bar per plate frame (`plateBars`), made on the plate's first `NAME_PLATE_UNIT_ADDED`
  (`ns.NewBar("nameplate")`), since plate frames are reused. Each add hands it the unit
  (`Bar:SetUnit` re-registers its spellcast events), then `Place` and `Start`; a removal
  sets no unit, so it hides. At `PLAYER_ENTERING_WORLD` plates already up (`nameplate1`-`40`
  that exist) are added, since a `/reload` sends no add for them. `UNIT_FACTION` and
  `UNIT_FLAGS` add the plate again (for the player: every plate), so a duel or mind control
  starting while a plate is up changes whether it's wanted.
- Each bar sits in its own holder frame, a sibling of its plate: parented to the plate's
  parent (`WorldFrame`, whose frames draw under the whole UI, which a frame on `UIParent`
  doesn't). The holder's strata is `MEDIUM`, as a nameplate addon's frames on the plate
  are; the plate's `WORLD` can't be taken (`SetFrameStrata` ignores it). Not under the plate: plate descendants cost every frame while hidden too
  (the game fades and scales plates by distance). The holder copies the plate's own alpha
  and scale exactly (they share a parent; the game fades plates and grows the target's over
  several frames, and a rounded copy jumps beside them) while the
  bar shows (`Follow`, from an `OnUpdate`, and from a hook on the plate's `OnSizeChanged`,
  which fires in the frame the plate's scale changes, so the bar doesn't trail the target's
  plate as it grows). `Follow` also sets the holder's frame level from the plate's. The
  game keeps plates one level apart, so a bar at its plate's own level would draw into
  the plates above: each plate level gets a band of
  `PLATE_BAND` (60) levels, and the holder sits at plate level × 60 + `BAR_LEVEL` (12).
  A higher plate's bar then draws over all of a lower plate's. The game doesn't keep the
  target's plate above the rest, so the target's bar takes `TARGET_BAND` (165), above
  every plate's band. SlopFrames puts its
  plate frame at the start of the same band and SlopAuras its rows at 18 and up, so on
  SlopFrames' plates the frame, bar and icons of one plate stack together; on plates
  levelled any other way, Blizzard's included, bars draw over every plate. Plate levels
  past `MAX_BANDS` (164) share the last band under the target's, since frame levels stop at 10000. A secret
  frame level (`GetFrameLevel` has the `FrameLevel` aspect) leaves the level as it was. The bar's own alpha stays its fade-out's. A new scale runs `Fit` and
  `Place`, so the border, spacing, text offsets and anchor X/Y stay the same number of screen
  pixels on the target's larger plate (`nameplateSelectedScale`).
- **Blizzard's plate cast bar** (`plate.UnitFrame.CastBarsContainer.castBar`) is off on
  plates SlopCB draws on: `UnregisterAllEvents` and `Hide` (`Silence`), on each add and
  from a `hooksecurefunc` on that bar's `SetUnit`, which `CompactUnitFrame_SetUnit` calls on
  every add and which registers its events again. `ns.Apply` silences plates newly wanted.
  Calling the mixin's Lua methods would taint its fields, so a plate SlopCB stops drawing on
  gets Blizzard's bar back only at its next `SetUnit` (the plate's next add).

Blizzard's `PlayerCastingBarFrame` is off while the player bar's `enabled` is set: its
events are unregistered and it's hidden. Turning the player bar off registers the events
`CastingBarMixin:SetUnit` registers, plus `PLAYER_ENTERING_WORLD` (`SetBlizzardPlayerBar`).
The pet's bar stays Blizzard's.

A bar with `enabled` off clears itself on every start. With test bars on
(`ns.SetTesting`), `Bar:Clear` shows a test cast (60% full, cast colour, question mark icon)
instead of hiding, so every bar that's on shows either a real cast or the test. Target
and focus bars (`testNeedsUnit` on their KINDS entry) show it only while `UnitExists`
says the unit is there: their frames exist while hidden, and on the screen there's no
frame to go by. A change of target or focus runs `Start`, so the test bar follows.
Party bars can't use the check: their test cells stand in for party units that don't
exist.
`ns.TestInterrupt` calls `Bar:TestInterrupt` on each bar: one showing the test cast runs
`Interrupt` with `UnitGUID("player")`, the same path as a real interrupt.

## Applying changes and the panel

`ns.Apply(kind)` runs `Layout`, `Place` and `Start` for a kind's bars, or every bar without a
kind, then sets Blizzard's player bar and silences Blizzard's bar on plates now wanted. Bars aren't protected, so it works in combat (only
the pixel rounding in `Layout` waits). It runs at every `PLAYER_ENTERING_WORLD`.

Panel: above the tree, Show test bars / Hide test bars and Test interrupt (only while
test bars show); Export full config, Import full config. Export opens a box with the
string, selected on click (`arg.selectAll`, an `OnEditFocusGained` hook). Import opens a
multi-line box whose Accept checks the string; a valid one asks before Replace all
settings (`ns.ReplaceSettings`, which refills the saved tables in place, then `ns.Apply`
and `Invalidate`). The share state (open box, pasted text, message, waiting import) is an
upvalue in Options.lua, outside the options table. The options table is built once and rebuilt (`Invalidate`) when texts
are added, deleted or reset. "All bars" page: Bar (show icon, height, icon size, icon
side, icon placement, icon alignment, icon X, icon Y), Texture and border, Colors (cast, channel, can't be interrupted, finished,
interrupted, targeting you), Font, then Add text. Bar pages (Player, Target, Focus, Party,
Nameplates): Bar (show bar, show icon, height, width, the same icon controls), on
Nameplates a Nameplates group (Show on: `plates`), Anchor (anchor to, which the Party and
Nameplates pages leave out; SlopAuras group, on a frame with SlopAuras loaded, not on
Nameplates: None, then `GetGroups` for the page's unit, gray when not built here or no
longer there; both points, X, Y), the same four groups, Sound (play a sound when a cast starts,
seconds between sounds, Play sound), Add text, Reset texts (while the
bar has its own list) and Reset bar (empties the bar's saved table, so every key returns
to All bars or the bar defaults). Under each page, a page per text (`t<index>`, named by
its codes): Codes with the code list and the mixed-line warning; Position (anchor to, both
points, X, Y, alignment, width, gap while it stretches); Font (falling back to the bar, plus
Class color, enabled for lines with `[target]`);
Delete text. A text page reads through `ns.TextView` and writes to `ns.OwnTexts`, so the
first change on a bar copies the list. On a bar page
shared keys use `Inherited`: an asterisk marks the bar's own values and right-click clears
them (`arg.reset`, called by an `OnMouseUp` hook on the widget frames, checked against the
widget's `appName` because AceGUI pools frames across addons). Width is two sliders on
one key, shown by anchor: from 0 on a frame, from 20 on the screen. Changing Anchor to
"Screen" keeps the bar in place (`ns.ScreenAnchor`: its centre's offset from the screen's)
and turns width 0 into 200; "frame" restores `FRAME_ANCHOR`.
`ns.Refresh` redraws the panel; it does nothing until `ns.InitOptions` runs at
`PLAYER_LOGIN`.

## Import / export (Share.lua)

- `SlopCB:<VERSION>:<addon version>:<kind>:<payload>`. `VERSION` is the string format
  version (now `2`); the addon version is the `.toc` `## Version` of the copy that exported
  it. Export writes format `2`, whose payload is the JSON compressed with zlib
  (`C_EncodingUtil.CompressString`, `Enum.CompressionMethod.Zlib`) and then Base64
  (standard alphabet, padded), a fraction of the JSON's length, because pasting a long
  string into the game's edit box lags. In format `1` the payload is the JSON itself, so a
  string written by hand or by an agent can be `SlopCB:1:<addon version>:config:<json>`.
  Both import. Every format keeps the addon version right after `VERSION`, so older copies can name it when they
  can't read the rest. The only kind is `config`: every setting, replacing the current
  ones. When a string fails validation and its addon version is later than this copy's,
  the error names both versions and suggests updating; a string from a later format is
  refused with the same suggestion. Bump `VERSION` only for incompatible changes; a new
  key doesn't need one.
- Import is strict: every key must be in the spec tables (`BAR_STYLE`, `TEXT_STYLE`,
  `BAR_ONLY`, `TEXT_ONLY`), Share.lua checks every value and range (the panel's slider
  ranges), and nothing changes until the whole string passes. Party and nameplate bars
  must have `anchor.to` "frame". Parsing uses `C_EncodingUtil`, so nothing pasted runs as
  code. Export writes only keys the spec tables know, so every export imports: a new saved
  key goes into them too, or exports leave it out.
- JSON is the saved table (see "Settings"):
  - A config is `{ "shared": { ... }, "bars": { "<kind>": { ... } } }`, kinds `player`,
    `target`, `focus`, `party`, `nameplate`. Either can be left out, and so can any bar:
    what's missing is defaults.
  - A bar's `anchor` is `{ "to", "point", "relativePoint", "x", "y" }` (`to` "frame" or
    "screen", offsets -2000 to 2000) plus an optional `"group"`, a SlopAuras group's name.
  - `texts` is a list; every text needs `codes`, `anchor` (`{ "to", "point",
    "relativePoint", "x", "y" }`, `to` "bar", "icon" or "all", x -400 to 400, y -200 to
    200), `justify`, `width` and `gap`, and may hold font keys and `classColor`. A `texts` on `shared` is
    All bars' list; one on a bar is that bar's own copy.
  - Colours are `[r, g, b]` or `[r, g, b, a]`, each 0 to 1. Font and texture names are
    LibSharedMedia names; one the importer lacks falls back to LibSharedMedia's default.
- Writing a config for a player: start from the player's own export (Export full config)
  and change only what was asked. Its JSON is the payload Base64-decoded, then
  zlib-inflated; the string you give back can carry the JSON as format `1`. Leave out keys that would equal the default
  (`DEFAULTS`, `BAR_DEFAULTS`, a kind's `defaults` in SlopCB.lua) or the value they fall
  back to.
- Giving a player a string: put the whole string in your reply, in a code block, however
  long, so they can copy it.

## Platform rules that shape the code

- Cast information (`UnitCastingInfo`, `UnitChannelInfo`, spellcast event payloads) is
  `SecretWhenUnitSpellCastRestricted`. Only `castBarID`, `isTradeskill`, `isEmpowered`,
  `numEmpowerStages` and `delayTimeMs` are `NeverSecret`. `isTradeskill` is never nil
  during a cast, so it tells whether there is one.
- Nothing compares or tests a value that can be secret. `Present` and `HasText` in
  Bar.lua call `issecretvalue` first: a secret value counts as there. `Flag` turns a
  plain nil `notInterruptible` into false for `SetVertexColorFromBoolean`.
- Secret-accepting calls used: `SetText`, `SetFormattedText`, `SetTexture`, `SetTextColor`,
  `SetVertexColorFromBoolean`, `SetAlphaFromBoolean`, `UnitNameFromGUID`, `UnitClassFromGUID` and
  `C_ClassColor.GetClassColor` (`SecretArguments = "AllowedWhenTainted"`).
- A frame whose alpha was set from a secret (`SetAlpha`, `SetAlphaFromBoolean`:
  `SecretArgumentsAddAspect`, the Alpha aspect) returns a secret from `GetAlpha`
  (`SecretReturnsForAspect`), and `GetEffectiveAlpha` fails on it
  (`RequiresScriptObjectAlphaAccess`). `SetAlpha` accepts the secret
  (SimpleFrameAPIDocumentation.lua).
- `PixelUtil.SetRoundLayoutToNearestPixelRecursively` is protected; `Layout` skips it in
  combat.
- Frames anchored to an aura container, or to a frame anchored to one, need
  `DisableUntrustedLayoutScriptsTemplate` (see "Following a SlopAuras group").
- Check an API's `SecretWhen*` / `SecretReturns` tags in `Blizzard_APIDocumentationGenerated`
  (or `/api search` in game) before relying on it.
