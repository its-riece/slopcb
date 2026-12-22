# Working on SlopCB

For coding agents making a change to SlopCB. `SlopCB/AGENTS.md` describes how the
addon works and the platform rules behind it: read it before changing code.

## Prose for people

People write the Markdown that people read: `README.md`, `CHANGELOG.md` and any other
`.md` written for a human reader. Don't create or edit those files. You can help the
person you're working with: point out typos and mistakes, check claims against the code,
or outline what a section should cover. They write the prose. `AGENTS.md` files are
written for agents and stay yours to keep current.

## Changes and pull requests

- Don't change the version in `SlopCB/SlopCB.toc`. The maintainer sets it at
  release.
- One change per PR.
- The PR description says how to reproduce the bug, what was checked in game and on which
  game build.
- Changed Lua files have no Lua language server warnings under the repo's `.luarc.json`.
- The repo holds the addon and its docs. Add no scripts, test harnesses, build tools or CI
  files. Releases are zips of the addon folder, and addon sites reject anything else that
  executes.
- Don't edit `SlopCB/Libs/` (other projects' libraries).
- When a change removes, renames or replaces something `SlopCB/AGENTS.md` describes,
  update it in the same change. It states how things work now, with no history.
- `SlopCB/AGENTS.md` ships to players. It never tells an agent to run anything
  (commands, scripts, exports); it says where information lives. In-game lookups are fine
  phrased as something the person can do (`/api search`).
- Commit messages: one short lowercase line saying what a player would notice ("fix focus
  cast bar colour", "add party cast bars"). No body, no code identifiers. Describe the effect,
  not the implementation.

## Secret values

Forever enforces secret values in full. Treat unit identity (name, GUID, class), health,
power, cast information and the like as secret by default.

- Don't hedge ("might be off in this build") and don't use
  `C_Secrets.HasSecretRestrictions()` as a test.
- Claim an exemption only with evidence, such as a `NeverSecret = true` field tag.
- Prefer answers the game computes and secret-safe sinks (`*FromBoolean` setters,
  StatusBar values, `C_ClassColor.GetClassColor`, `AbbreviateNumbers`) over comparing
  values in Lua. `C_Secrets` has no helpers for comparing secret numbers, only
  `Should*BeSecret` predicates.
- Reading an API that is only sometimes secret is acceptable for a side detail with one
  harmless fallback: one `issecretvalue` check, and the fallback keeps the bar correct.
  A feature that hinges on such a read is out: find an untagged API, or say there isn't
  one. Don't design around per-unit `Should*BeSecret` checks.
- Pass secrets only to functions documented to accept them (`SecretArguments =
  "AllowedWhenTainted"`). String operations on secrets aren't a documented route.
- Secret is not the same as combat. The person testing can force secrecy outside a
  battleground with `/console addonPvPMatchRestrictionsForced 1` and a `/reload`
  (siblings: `addon{Combat,Encounter,ChallengeMode,Map,Chat}RestrictionsForced`).

## Code

- Keep code lean. Delete debug scaffolding and diagnostic slash commands once they've done
  their job; don't leave them switched off.
- Comments describe the code as it is now. No history: no dates, "before X", "used to",
  "(tested)", "changed from", or which addon an idea came from.
- Comments explain; they don't teach. Write them for the next developer: why it's done this
  way, which game constraint forces it (secret values, combat lockdown, Blizzard file and
  line), what a non-obvious value means. No tutorials, and no walkthroughs of what the code
  plainly says.
- Don't work around Ace3. If AceConfig or AceGUI can't do a layout or behaviour, say so and
  use what it offers (`SetDefaultSize`, `GetStatusTable`, `NotifyChange`). No buttons
  anchored onto AceGUI's pooled frames, no reaching into widgets to move them.
- Pick the control that fits each setting: a checkbox where one direction matters, a
  dropdown where both do, even when its neighbours use another kind.

## Text a player sees

Tooltips, labels, descriptions, status lines, confirm prompts and chat prints.

- A tooltip only when it says something the label, or the confirm behind it, doesn't.
  Otherwise none: the control shows just its name.
- Same thing, same words. Once a concept has wording, reuse it exactly everywhere it
  appears: a hover and its page, every button that does the same thing, every confirm.
- Labels name their object ("Reset bar", "Reset text"). Tooltips start with a verb and
  say "this <thing>" ("Moves this bar up one pixel").
- Tooltips state what the control does in one or two flat sentences. No asides, hints about
  other settings, or personality. A checkbox tooltip says what ticking does; never
  "Untick to …".
- Say only what happens. Check each claim against the code.
- Ask the person you're working with to review every tooltip longer than one short
  sentence before it's committed.
- A lone sentence has no trailing period ("Shows this bar's icon"). Two or more
  sentences keep normal punctuation.
- No serial comma: "the name, the time or the icon".
- Active voice, no adverbs, no em dashes, no "not X but Y". Name the specific thing.

## Settings layout (AceConfig)

AceConfigDialog flows controls left to right and wraps wherever it runs out of room, which
makes panels look messy. Lay every panel out deliberately:

- Every row is explicit: end it with a full-width empty description
  (`{ type = "description", name = "", width = "full" }`). Never rely on wrapping.
- One kind of control per row. Dropdowns, sliders and text inputs (label above) go
  together, at most three per row at normal width. Checkboxes (label beside) get their own
  rows, two per row at `width = 1.5` (numeric widths are multiples of 170px) so long labels
  aren't cut off.
- A control alone in its row stays alone: don't pair it with something unrelated to fill
  space.
- Buttons that belong together sit together; reset and action buttons go on their own row,
  usually last.
- Before handing over a layout, write out the rows it produces and check each against these
  rules.
