# Decisions

Judgment calls that the specs and code don't explain on their own. Each one says what was decided, why, and
when to revisit it. Add an entry when you make a call that someone could reasonably have made the other way.
The specs in [`specs/`](../specs/README.md) stay the source of truth for behaviour; this file keeps the reasons.

## Saves keep the full rollback log

*2026-11-15. Engine §5.2, §7.*

Saves carry the rollback frames, so rollback reaches back past a load. Only rollback targets and the frame the
save was made in are written; stage directions and waits in between are dropped, since rollback never stops on
them. Up to 100 frames are kept, the same as in memory.

- **Why:** a capped or manual-save-only log would make rollback depth depend on how the player got there.
- **Cost:** about 650 bytes per frame in the demo, so a full log adds about 65 KB to every autosave, which is
  written after each line. The demo's largest autosave went from 11 KB to 28 KB.
- **Revisit if** autosaves get slow on a device or on the web. Options, cheapest first: keep fewer frames in
  saves than in memory, write the log only for manual and quick saves, or store frames as diffs.

## `random()` replays after a rollback, whatever the player picks next

*2026-11-15. Engine §7.*

Every `random()` roll is recorded with its range. Moving forward after a rollback replays the rolls in order,
even if the player picks another choice. A call with another range drops the recorded rest and rolls fresh.
The rolls are saved with the rollback log.

- **Why:** rollback can't be used to reroll a result, and replaying by position needs no knowledge of which
  item rolled what. Dropping on a range mismatch keeps a replayed value from falling outside its range.
- **Revisit if** a story wants a new roll after a different choice. Then drop the recorded rolls when a
  CHOICE or INPUT is answered differently from the frame it was rolled back to.

## Variable values never carry text tags

*2026-11-15. Data schema §6.*

`{{VAR}}` values inserted into `text` fields (lines, prompts, choice options) have their `{` escaped, so tags
in them show as written. This applies to every variable, not only those set by `INPUT`.

- **Why:** the backlog asked for INPUT values, but limiting it to them would mean tracking which variables
  came from INPUT, in the save too. Values are data and tags belong in the story text, so escaping all of
  them is simpler and closes the same hole.
- **Cost:** an author can't keep styled text in a variable (`SET title = "{b}Boss{/b}"`) and have it render.
- **Revisit if** a story needs that. Add an explicit raw form, such as `{{!VAR}}`, rather than going back to
  unescaped values.

## `{{` is the escape for a literal `{`

*2026-11-15. Data schema §6.*

The markup parser reads `{{` as a `{` that doesn't start a tag. Interpolation runs first and only matches
`{{NAME}}`, so the two don't clash. A line that used `{{` on its own now shows a single `{`. The linter doesn't
report an escaped `{{b}` as an unknown tag.

- **Why:** the same escape as Ren'Py, and it needs no new syntax.

## HIDE pauses both auto and skip

*2026-11-15. Presentation modes §2.*

While the VN UI is hidden, neither auto nor skip advances. Both carry on once a tap brings the UI back.
WAIT items and stage directions still run, since they aren't player-driven.

- **Why:** hiding is for looking at the stage, and lines changing behind it defeat that.

## The codebase is not run through `dart format`

*2026-11-15.*

The code is formatted by hand to 120 columns, and `dart format --line-length 120` would rewrite most files.
Match the style around your change instead of formatting whole files.

- **Revisit if** we want a formatter in CI. Then format everything in one commit of its own.
- **Superseded** on 2026-12-15 by "The codebase is formatted with `dart format`" at the end of this file.

## Remembered facts are their own set, not `persistent.*` variables

*2026-11-15. Engine §2 Cross-Playthrough Memory, §5.1. Backlog CE-03.*

`meta_set` adds a name to `remembered_facts` in the meta-state, read back as `meta.flag.<name>`. It doesn't
write `persistent.<name>`, even though persistent variables already survive new games.

- **Why:** the CE-03 contract is a write-once fact list. Keeping it apart means a fact can't be overwritten,
  decremented or clash with an author's persistent counter of the same name, and the linter can tell facts
  from variables. Reset progress clears both, since it wipes the whole meta-state.
- **Cost:** two cross-run mechanisms. The spec says when to use which.
- **Revisit if** authors keep mixing them up. Then `meta.flag.x` could become an alias of a persistent bool.

## A locked choice that reads memory is hidden, not shown locked

*2026-11-15. Engine §2 Cross-Playthrough Memory, data schema §4.4. Backlog CE-03.*

A choice whose `condition` reads `meta.*` and fails is left out of the menu. Choices gated only on run
variables keep the locked look.

- **Why:** the PRD wants first playthroughs to look exactly as they would without the feature, and wants a
  memory-gated choice to stay hidden until earned. A lock would spoil the reward on run one.
- **Cost:** it's implicit. A condition like `meta.ending.a || trust > 5` hides the choice when locked even
  though part of it is run state.
- **Revisit if** an author wants a visible "locked until you've seen more" teaser. A per-choice flag can
  override the rule then.

## The memory marker is a sparkle with no screen-reader label yet

*2026-11-15. Engine §2 Cross-Playthrough Memory. Backlog CE-03.*

`memory_marker: true` on a choice shows `StorySkin.memoryMarker`, by default an `Icons.auto_awesome` icon,
while the choice is available. Skins restyle it by overriding the hook or hide it by returning null.

- **Why:** an icon needs no text, so it doesn't touch the UI strings that CE-01 is localizing.
- **Revisit when** CE-01 lands: give the marker a localized semantics label, e.g. "Unlocked by a past run".
  Done in CE-01: `CeritaStrings.memoryMarker`.

## The player's language is our own notifier, not Flutter's `Localizations`

*2026-11-15. Presentation modes §5, CE-01.*

`StoryLanguage` (a `ChangeNotifier` provided by `StoryLanguageScope`) holds the active locale and the engine
strings. `MaterialApp.locale` and `LocalizationsDelegate` aren't used.

- **Why:** the language is a player setting that changes mid-game, not the app's locale. Feeding `id` to
  `MaterialApp.locale` needs `flutter_localizations` for Material's own widgets, a new dependency for strings
  the engine barely shows.
- **Cost:** Material's built-in text (tooltips on back buttons, date pickers) stays in the app's locale.
- **Revisit if** an integrating app needs Material's own strings to follow the story language.

## A missing locale key falls back, an empty string doesn't

*2026-11-15. Data schema §5.2.*

Fallback only happens when the active locale has no key in the text object. `{"id": "Halo", "en": ""}` shows an
empty line in English.

- **Why:** the shared contract defines the order by key presence. Treating `""` as missing would be a second
  rule the authoring toolkit (CE-02) has to mirror.
- **Revisit if** CE-02 emits empty strings for untranslated lines. Then either it omits the key or the engine
  treats `""` as missing.

## A localized choice without `value` stores its source-language text

*2026-11-15. Data schema §5.3.*

- **Why:** state and conditions must not depend on the language the player picked, so a save made in English
  plays the same in Indonesian. Plain-string options keep storing their text, so Wrong Number is unchanged.
- **Cost:** an author who wants the shown text in a variable has to interpolate it in each language.

## Engine screens fall back to English, not the story's source language

*2026-11-15. Presentation modes §5.2.*

`CeritaStrings` lookup is the active locale, else English. Without a picked locale (no `StoryLanguageScope`,
or before `load`) the engine screens are English and story text is in its source language.

- **Why:** a player whose language has no engine strings is more likely to read English than the story's
  source language. And apps that never set up a language keep the English screens they had before CE-01.
- **Cost:** an English-only story must declare `"source_locale": "en"`, since the contract's default source is
  `"id"`. Wrong Number now declares it.

## The language is a player setting, not a separate store

*2026-11-15. Engine §5.3, §9.4.*

The active language is `PlayerSettings.locale`, saved with the other player settings and kept by "reset
progress". `StoryLanguage` reads and writes it through `StorySetup.settings`, so the Settings screen and the
language picker never overwrite each other.

- **Why:** one settings store, and the Settings screen is where players look for it (PRD 10.3, CE-04).

## Indonesian HUD labels stay short

*2026-11-15. CE-01 risk "longer text overflows".*

The VN HUD reads "LOG · AUTO · LEWATI · MENU" in Indonesian instead of "RIWAYAT · OTOMATIS", and the
quick save buttons read "Q.SIMPAN · Q.MUAT". The in-game menu still says "Riwayat".

- **Why:** the HUD shares one row with the chapter label, and "Auto"/"Log" are common in Indonesian games.

## The developer panel stays English

*2026-11-15. CE-01.*

The in-game menu entry and its "story reloaded" toast are localized. The panel itself (variables, jumps, story
check) is not.

- **Why:** it is a writing tool behind `StorySetup.developer`, off in release builds, so players never see it.
- **Revisit if** writers on a team want it in Indonesian.

## `cerita_tools` stays its own package, and lints through core's `StoryLinter`

*2026-11-15. Authoring toolkit §3.1, authoring tools §1.*

The toolkit's commands stay under `cerita_tools` instead of moving into cerita_core's `cerita` command.
`cerita_tools lint` compiles the story and runs `StoryLinter` on the JSON, once per locale, and maps each issue
back to the script line of the item it's about. The toolkit only adds checks for what exists in the scripts
alone: syntax, speaker and expression names, unused cast, missing translations. It has no condition parser of
its own any more.

- **Why:** cerita_core is the engine and runs on the web, while the toolkit reads YAML and script folders from
  disk and only matters to authors. One linter means a check added for JSON stories also covers scripts, and the
  two can't disagree about what a valid story is.
- **Cost:** cerita_tools now depends on cerita_core at runtime. A JSON check can only point at an item's
  header line, not at the exact body line, since the engine reports item indexes.
- **Revisit if** core issues need finer positions (an option index, a field name). `LintIssue` would need them.
  Done: `LintIssue.path` names the option, route, effect or stage action, and the toolkit reports at its line.

## `lint` compiles partially so both layers report in one run

*2026-11-15. Authoring toolkit §3.1.*

When a script has errors, the linter still compiles it without the broken statements, writing `""` for missing
required text, and runs the story checks on the result.

- **Why:** PRD 10.3 asks for every error, not just the first. Without this, one typo hides every JSON problem
  until it's fixed.
- **Cost:** a broken statement that was dropped can cause a knock-on issue, such as a label nothing defines.

## Text in a multi-locale story always compiles to an object

*2026-11-15. Authoring toolkit §2.7, CE-01.*

With one locale, script text compiles to a plain string, so Wrong Number's JSON is unchanged. With more, it's
always `{locale: text}`, even when only the source locale is written. Plain YAML values in `profiles.yaml` and
`channels.yaml` (names) stay plain strings, since they're the same in every language. CE-01 accepts single-key
objects.

- **Why:** one shape per story is simpler for the engine and for diffs than switching shape as translations
  arrive.

## Voice follows CE-01's file name convention

*2026-11-15. Authoring toolkit §2.2, CE-01 D5, data schema §5.4 on the CE-01 branch.*

`voice=` and a voice note's file stay one file name. The player tries `name.<locale>.mp3`, then `name.mp3`, so
the script has no per-locale voice syntax. `tts-manifest` names each entry's output `name.<locale>.mp3`, and an
asset check passes with either the shared file or every locale's own file.
The core linter applies the same rule, so `cerita lint` on the compiled folder agrees with `cerita_tools lint`.

- **Why:** CE-01's design. An earlier draft of the toolkit compiled per-locale clips to a locale object, which
  CE-01 didn't adopt.

## `--release` fails on warnings

*2026-11-15. Authoring toolkit §3.1, PRD D2.*

While drafting, issues keep the severity the linter gives them: core's warnings (unreachable conversations,
variables read but never set) and the toolkit's (missing translations, unused cast) don't fail `lint`. With
`--release`, every warning is an error, like `cerita lint --strict`.

- **Why:** PRD D2 says every check blocks release builds, and drafting needs room for half-linked scenes and
  untranslated lines. This replaces the first draft, where every toolkit check was an error even while drafting.

## Effects stand alone as `SET`

*2026-11-15. Authoring toolkit §2.4.*

An effect line at column 0 compiles to a `SET`, and effect lines that follow each other share one. `set` with
a body is the form that takes `[if]` and `label=`.

- **Why:** most state changes sit between lines, and a `set` keyword on each one is noise. Merging keeps the JSON
  close to what a person would write.
- **Cost:** two consecutive effect lines can't become two `SET`s without something in between.

## Playtime runs are bounds, not predictions

*2026-11-15. Authoring toolkit §3.2, PRD D3.*

The shortest run to an ending skips every conditional item, the longest shows every one and counts each loop
once. The critical path is the longest of the longest runs. A `CALL` counts the whole called section, from its
target to a `RETURN`.

- **Why:** conditions aren't evaluated, so the toolkit can't know which conditional lines a real run shows.
  Bounds are honest and cheap. Pacing defaults (200 wpm, 4 s per choice, 8 s per input, 4 s per media item) are
  guesses until the M1 playtest calibrates them in `cerita.yaml`.
- **Revisit after** the M1 playtest if real runs sit far from the middle of the bounds.

## Smaller script calls

*2026-11-15. Authoring toolkit §2.*

- File names are written with their extension (`bg=pier_dusk.webp`). Defaulting extensions would make the
  compiled JSON depend on a setting authors forget about.
- `[default]` marks the timeout option instead of a number, so reordering options can't change it.
- `-> target` is a `JUMP`. A `BRANCH` with only a fallback is written as `branch` with a `-> target` body, which
  Wrong Number needs to compile to its hand-written JSON.
- `compile` never deletes stale `cvn_*.json` files. It warns, and `compile --check` fails on them.
- Asset checks are skipped with a note when no asset folder is set, and `--release` makes that an error.

## A clue is found when `clue_<id>` is true

*2026-11-15. Data schema §8.1, engine §10. Backlog CE-05.*

Clues are declared in `clues.json`, but finding one is an ordinary effect on the playthrough variable
`clue_<id>`. There is no new item type, effect op or clue set in the save.

- **Why:** saves, checkpoints, scene replay and rollback already restore variables, which is exactly the
  lifetime the PRD asks for (D1). Conditions like `clue_pier_photo == true` work as they are, and CE-02's
  `clue` keyword only has to compile to one effect.
- **Cost:** the `clue_` prefix is reserved in stories that have a `clues.json`, and a story can take a clue
  away by setting it to `false`, which the PRD says shouldn't happen.
- **Revisit if** authors trip over the prefix, or a story needs clues that can't be unset. Then add an
  `award` op that only ever sets `true`, and have the linter flag other writes.

## Retries only cover clues without a response

*2026-11-15. Data schema §4.4. Backlog CE-06.*

A clue listed in `responses` always plays its response, which is final. Only the other clues are wrong
answers that use a retry (`retry` plays) until none remain (`fallback` plays). Running out of time plays
`timeout` and doesn't use a retry.

- **Why:** the PRD's acceptance test is "the retry plays after the first wrong clue and the fallback after the
  second", which needs one retry outcome and one final outcome. Letting a specific response also be a retry
  would need a second target per response, one for "ask again" and one for "no tries left".
- **Cost:** a specific reply that leads back to the question (Tasya brushing off the pier photo) lets the
  player try again without using a retry.
- **Revisit if** a deduction needs a specific wrong reply that also counts against the limit. A per-response
  `"wrong": true` could route it through the retry count.

## An evidence question with no clue found plays its fallback

*2026-11-15. Engine §10.2. Backlog CE-06 open question.*

The question isn't shown. Its `fallback` plays straight away, as if a wrong clue was presented with no
retries left.

- **Why:** the PRD recommends it, and an empty picker would be a softlock. The linter reports questions that
  can be reached before a clue with a response is awarded, so a finished story shouldn't hit it.

## Viewed clues live in the save, not in rollback frames

*2026-11-15. Engine §10.2. Backlog CE-05.*

Which clues the player has seen on the board is saved per playthrough (`viewed_clues`). Closing the board
marks everything it showed as viewed. Rollback leaves it alone, and a checkpoint or an old save counts every
clue already found as viewed.

- **Why:** "new" is about what the player has looked at, not about story state, so going back a line shouldn't
  make a clue new again. Marking on close means the player doesn't have to open every clue to clear the badge.
- **Revisit if** players miss clues because opening the board clears them. Then mark a clue viewed only when
  its detail is opened.

## Credits roll when the player leaves the ending summary

*2026-11-15. Presentation modes §4, data schema §9. Backlog CE-08.*

An ending listed in `roll_after` shows its summary as usual. Tapping Back to title or All endings rolls the
credits first, then goes there. The endings that roll credits are listed in `credits.json`, not marked on the
`ENDING` item.

- **Why:** the PRD wants credits after the summary. Starting them on a timer would cut the summary short for slow
  readers, and leaving is the moment the player is done with it. Keeping `roll_after` in the credits file needs
  no new item field and no script syntax, and the linter checks the ids.
- **Revisit if** a story wants credits before its summary, or in the middle of the story. Then an item or a
  `STAGE` action would roll them.

## `credits.json` is written by hand, also for script stories

*2026-11-15. Data schema §9, authoring toolkit §2.8. Backlog CE-08.*

`cerita_tools` doesn't compile or lint credits. A script story keeps a hand-written `credits.json` in its output
folder next to the compiled files, and `cerita lint` on that folder checks it. `compile` never deletes it, since
it only warns about stale `cvn_*.json` files.

- **Why:** credits are a short list with no dialogue, references or translations to keep in step with the
  scripts. A YAML form would only change the brackets.
- **Revisit if** Last Seen's credits grow long enough to want comments, or authors forget to lint the output
  folder. Then add `credits.yaml` to the story folder and compile it like `channels.yaml`.

## Wrong Number ships with sample credits

*2026-11-15, updated 2026-11-26. Backlog CE-08.*

Wrong Number originally shipped without `credits.json` because the origins of its individual bundled sample assets were not recorded. It now ships a `credits.json` listing the story/engine credits, honest sample-asset attribution, and `roll_after` for `end_01_true` and `end_04_secret`, so the Credits screen and rolling credits can be exercised in the demo app.

- **Revisit when** individual third-party demo asset sources are tracked: expand `assets` in `example/assets/story/credits.json` with per-file authors and licenses.

## The route map's nodes are checkpoints, not chapters

*2026-11-15. Authoring tools §2.1, presentation modes §4. Backlog CE-07.*

The Chapters flowchart draws one node per checkpoint conversation and one per `ending_id`. Conversations that
aren't checkpoints (call scenes, shared subroutines, ending scenes) fold into the checkpoint that leads to them.
Routes that loop back to an earlier checkpoint count for "endings found" but aren't drawn.

- **Why:** a checkpoint is what the player can replay from, which is the point of the chart. Grouping by the
  `chapter` text would merge two routes that are both called "Day 5", which is exactly the split the PRD wants
  to show. Lines drawn back up the chart cross every row and make a phone-sized chart hard to read.
- **Cost:** a route split inside a chapter, without a checkpoint at the split, shows as one node with several
  endings below it. Authors put checkpoints at the major beats, as the PRD asks.
- **Revisit if** a story needs non-checkpoint scenes on the chart, or loops matter to players. Then draw loops as
  a side marker on the node rather than a line.

## The Chapters view isn't remembered

*2026-11-15. Presentation modes §4. Backlog CE-07, D1.*

The flowchart/list switch lasts until the screen closes. Opening Chapters again picks the default: the flowchart
for a branching story, the list otherwise.

- **Why:** D1 sets a default per story, and a stored preference would be one more player setting for a screen
  visited a few times per run.
- **Revisit if** playtesters switch to the list every time.

## Wide flowchart rows wrap instead of scrolling sideways

*2026-11-15. Presentation modes §4. Backlog CE-07.*

The Chapters flowchart fits the screen's width and only scrolls down. Nodes are at least 136 dp wide, so a
360 dp phone gets two columns. A row with more nodes than columns wraps onto more lines, checkpoints first and
endings after, and lines into and out of a wrapped row run down the gaps between its columns. Every node is as
tall as the tallest reached node's text, measured in the player's language and text size, so titles get two lines
and the endings count is never cut.

- **Why:** Last Seen's last row holds 7 endings and the whole story has 10. Fitting them in one row made nodes
  84 dp wide on a phone, which cut "0 dari 4 ending ditemukan" and titles, and pushed the fourth ending of Wrong
  Number off a 360 dp screen while the trunk stayed centered. Sideways scrolling would put most of a 10-ending
  row out of sight, and zooming to fit makes the text unreadable. Wrapping keeps one scroll direction, and
  endings are leaves, so the extra lines don't hide any route.
- **Cost:** in a wrapped row the lines share the gaps between columns, so it reads like a bus rather than one
  line per ending. Which checkpoint leads to an ending on a lower line is less obvious than in a single row. A
  title longer than two lines is cut with an ellipsis.
- **Revisit if** playtesters can't tell which checkpoint leads to an ending in a wrapped row. Then group a
  wrapped row's endings under their parent, or show the parent's name on a reached ending.

## Chat pacing scales the typing, not the pause after a message

*2026-11-15. Engine §5.3. Backlog CE-04, D2.*

`chat_pacing` multiplies how long the "is typing..." indicator shows: an explicit `typing_delay_ms`, or the
default typing time of a message without one. The pause after a delivered message, before the next one starts,
stays as it is. The Settings screen offers four steps: the story's pace, half, a quarter and instant.

- **Why:** the PRD defines chat pacing as the typing indicator's time. The pause after a message is the
  player's time to read it, and a chat moves on by itself, so cutting it would push lines past unread.
- **Revisit if** instant chats still feel slow in playtests. Then let a tap skip the pause, rather than
  scaling it.

## A story that can run out of items is a warning

*2026-11-15. Authoring tools §1.2.*

`StoryLinter` warns at the last item of a conversation the story enters at the top level when nothing after its
last entry point ends the story or leads on: no unconditional `ENDING`, `JUMP`, `RETURN`, `BRANCH` fallback, or
`CHOICE` whose options all have targets and one of them is always there, or evidence question whose responses,
`fallback` and `timeout` all have targets. Conversations only reached through `CALL` aren't checked, since running
out there returns to the caller.

- **Why:** the engine doesn't crash there. It ends the story with a plain "The End" and no ending is recorded,
  which is usually a mistake but can be a deliberate demo stop. Warnings already fail `cerita lint --strict` and
  `cerita_tools lint --release`, so a release can't ship with one.
- **Cost:** conditions aren't evaluated, so a route that always meets a conditional `JUMP` is reported anyway.
  Add an unconditional fallback, which also guards against the condition changing later.
- **Revisit if** authors get false warnings from `RETURN` in conversations that are both called and jumped to.
  `RETURN` counts as leading on, so a top-level `RETURN` with nothing to return to isn't reported.

## Clues are declared in `clues.yaml`, and scripts only award them

*2026-11-15. Authoring toolkit §1.4, §2.4. Backlog CE-02, CE-05.*

A story's clues live in `clues.yaml`, in story order, and compile to `clues.json`. In a script, `clue <id>` is an
effect line that sets `clue_<id>` to `true`, at column 0 (a `SET` where the scene finds it) or in any body that
takes effects, such as a choice option or an evidence outcome.

- **Why:** data schema §8 declares each clue once and has scenes only say it was found. A clue found on two routes,
  or only through a choice, would need a declaration in one script and bare awards elsewhere if declarations lived
  in the scripts. A YAML file next to `channels.yaml` keeps the board's order in one place.
- **Cost:** the title and description of a clue sit away from the scene that finds it.
- **Revisit if** authors keep forgetting to add new clues to `clues.yaml`. The lint error at the `clue` line
  already names the file.

## Evidence outcomes are `?` lines with a bracketed name

*2026-11-15. Authoring toolkit §2.2. Backlog CE-02, CE-06.*

Under `evidence`, `? <clue_id>` is a response and `? [retry]`, `? [fallback]` and `? [timeout]` are the outcomes.
The toolkit shows `clues.yaml` in place of `clues.json` in core lint messages.

- **Why:** an evidence question is a choice whose options are clues, so it reads like one. Brackets keep the
  outcomes apart from clue ids: a clue named `retry` is still a valid id. Authors never see `clues.json`.
- **Cost:** `[retry]` looks like the option modifiers (`[default]`, `[once]`), which don't apply here and are
  reported as an invalid answer.

## The evidence picker sits below the VN HUD, and no clue notification shows over it

*2026-11-15. Presentation modes §6.2, §6.3. Backlog CE-05, CE-06.*

In VN the picker fills the space under the HUD instead of the whole safe area, so the HUD stays visible and
usable above it. No "Clue found" notification shows while an evidence question is up, in any mode.
Notifications still queued when the question comes are dropped, not shown after it.

- **Why:** on an Android emulator the HUD was drawn over the picker and hid its prompt, the "pick a clue" line
  and the countdown for as long as the picker was open. A clue awarded right before the question also put its
  notification over the picker header for 3 seconds while the countdown ran. Hiding the HUD would also fix the
  overlap, but the backlog is the one place to read again what a witness said before presenting a clue, so
  the HUD stays and the picker moves. The notification has no free spot during the question, and tapping it
  opens the board, which the question hides on purpose. The clue isn't lost: the picker lists it, and it stays
  new, so the board's badge counts it once the question is answered. Showing it after the question would
  announce a clue the player has just looked at.
- **Cost:** the picker is shorter in VN by the HUD's height, about 90 dp in the anime skin. A skin with a very
  tall HUD leaves the picker little room. A clue found just before a question never gets its notification.
- **Revisit if** stories award clues in the line before a question and players miss them. Then the picker
  could mark clues found during this question.

## Settings slider values are as wide as their longest option

*2026-11-15. Backlog CE-04.*

The value next to each settings slider sits in a column measured from the longest option in the tile's text
style, capped at 120 dp. Text speed, auto-forward delay and chat typing share one column, built from all their
options in the active language, and the volumes share another. A value that still doesn't fit, e.g. at a large
text scale, is scaled down instead of wrapped. The labels themselves stay as they are.

- **Why:** the fixed 56 dp column wrapped "Story pace" in English and "Paling lambat", "Lebih cepat" and "Tempo
  cerita" in Indonesian. Shortening the labels would make them vaguer, and every new language would need to fit
  56 dp. Measuring all options, not the current one, keeps the slider the same length while it is dragged, and a
  shared column keeps the sliders lined up.
- **Cost:** the text sliders are roughly 30 dp shorter than before in Indonesian, and about 10 dp in English.
- **Revisit if** a language has a value label longer than 120 dp at the normal text scale. It would show
  scaled down.

## A finished playthrough leaves no autosave

*2026-11-15. Engine §5.2. Backlog CE-08.*

The autosave was written after every item, including the `ENDING` item, and loading a save that stops at an
ending shows the summary again. So after finishing, the title screen still offered Continue, named after the
ending's chapter, and it only led back to the summary. Now the controller deletes the autosave when the
playthrough reaches an `ENDING` (or the story runs out of items), so a finished story offers no Continue until
a new game starts.

- **Why:** Continue should lead somewhere new. Skipping the write at the ending instead would leave the
  autosave on the line before it, which replays the ending and is worse.
- **Kept:** a manual or quick save made on the ending summary still reopens it, as it always has. Rolling
  credits don't change anything here: both ending paths leave no autosave, and a widget test checks that.
- **Cost:** after finishing, a player who wants to see the summary again uses the Endings screen.
- **Revisit if** players want to pick up right after an ending, e.g. for a post-ending epilogue.

## The demo's own title strings stay in the demo

*2026-11-15. Example app.*

The title screen's Features and Reset entries and the reset dialog are translated by a small map in
`example/lib/home_screen.dart`, keyed by the active story locale, with English as the fallback. The Features
screen itself and the subtitle stay in English.

- **Why:** `CeritaStrings` is for strings every app built on the engine needs. A demo-only entry there would
  make every app and every added language carry it. The Features screen lists engine capabilities for
  developers, not story text.
- **Revisit if** the demo gets more app strings or more languages. Then a demo strings class like
  `CeritaStrings` would be cleaner than a map.

## Choice options can be silent

*2026-11-17. Data schema §4.4, authoring tools §1. Found in the Last Seen M1 playtest.*

In a chat, the picked option is always sent as the player's message. Last Seen's prologue has a choice whose
options are actions ("Type \"sorry\"", "Close the app"), so the action itself showed up as a sent bubble. Three
other chats write the reply as an option and then as a scripted player line with chat casing and a send sound,
so it showed up twice. Options and choices now take `silent`, which sends nothing, and the linter warns when a
chat option that isn't silent is followed by a player line.

- **Why a flag and not a rule:** the engine can't tell an action from a message, and a scripted line right after
  a choice is sometimes a different line on purpose. A flag keeps the author in charge, and the lint warning
  catches the common mistake.
- **Why not drop the scripted lines instead:** they carry the chat voice (lower case, slang) and the send sound,
  which the option text shown on a button shouldn't have.
- **Cost:** one more flag to remember. The warning covers the case that matters.
- **Revisit if** authors want a reply that differs from the button text without a scripted line, e.g. a
  `reply` field per option.

## Characters stand side by side on a portrait stage

*2026-11-17. Presentation modes §2. Found in the Last Seen M1 playtest.*

*Its width cap was replaced on 2026-11-18, see "A portrait crowd overlaps instead of shrinking".*

On a phone held upright, a sprite drawn at 82% of the stage height is as wide as the stage, so the `left` and
`right` slots couldn't move it and two characters both landed in the middle, one hidden behind the other. Every
speaker change then swapped which one was in front in a single frame, and an expression change cross-faded both
sprites to half opacity, so the character behind showed through. Now a sprite is capped to a share of the stage
width when several characters are on stage, the paint order stays fixed, and an expression change fades the new
sprite in before the old one fades out.

- **Why side by side and not only the speaker:** scripts say who is on stage, and a reply lands better when the
  listener stays visible. Dimming already shows who speaks.
- **Cost:** with two characters on a phone, each is smaller, about 60% of the stage width. A lone character
  keeps its size, and landscape stages don't change because their sprites are already narrower than the cap.
- **Revisit if** a story needs close-ups of two people at once. A per-scene option to show only the speaker
  would fit there.

## Characters spread edge to edge on a portrait stage

*2026-11-17. Presentation modes §2. Found in the Last Seen M1 bug sweep.*

*Replaced on 2026-11-18, see "A portrait crowd overlaps instead of shrinking".*

With two or more characters on a stage narrower than it is tall, they are placed evenly from edge to edge in
slot order instead of at the fixed slot positions, and the width cap eases to its new value over the sprite
transition when someone enters or leaves.

- **Why:** a phone held upright has no room for five slots. `far_*` slots pushed a third character off screen and
  `center` covered most of `left`. A cap that changed in one frame made everyone jump about 30% in size.
- **Cost:** on a phone `left` and `center` look the same as `left` and `right`, and a character slides when
  another enters further out. The character layer rebuilds every frame for about 250 ms during the ease.
  The zoom focus still uses the landscape slot positions.
- **Revisit if** a story needs exact slot placement on phones, or profiling shows the eased rebuild.

## Off-stage speakers and who comes on stage by speaking

*2026-11-17. Data schema §4.1, §4.4. Found in the Last Seen M1 bug sweep.*

A `TEXT` line can be `offstage` (`[offstage]` in scripts): it shows the speaker's name, dims everyone on stage
and leaves the stage as it is. Only a `TEXT` speaker comes on stage by speaking. A `CHOICE`, `INPUT` or `MEDIA`
speaker changes expression if already there, but is never added.

- **Why:** Last Seen plays recordings of a missing character. Her sprite walked into rooms she isn't in and
  pushed the protagonist out. A prompt's asker is often the point-of-view character, and with no position on
  those items they always landed at center.
- **Cost:** a script that relied on a choice speaker appearing now needs a `stage show`.
- **Revisit if** off-screen voices need their own look, such as a nameplate style.

## The reply-twice check plays the story forward

*2026-11-17. Authoring tools §1.4.*

The double-reply lint now follows what plays after a chat option: it applies the option's `value` and effects,
walks past items the player doesn't see, follows jumps, calls and labels into other conversations, and works out
the scene of a conversation that has none from the conversations that lead to it. It reports only when a player
line definitely plays next.

- **Why:** strict lint fails CI, and the first version flagged options whose player line was gated on another
  answer, with advice that would have removed the only reply.
- **Cost:** a condition that reads anything the pick didn't set stops the check without a report, so a mixed
  condition like `R == 'no' && trust > 2` isn't checked. Scene-less conversations entered from different scenes
  aren't checked, and every `WAIT` is walked past, even one with a notification.
- **Revisit if** real double replies slip through. A three-valued evaluator would close the gap.

`silent` on a `choice` line is always the keyword. `choice silent silent` is an error, and lint reports a bare
`choice silent` when the story reads a variable named `silent`, which catches scripts that meant a variable.

## INPUT digits and length

*2026-11-17. Data schema §4.5.*

`INPUT` takes `keyboard` (`text` or `digits`), `min_length` and `max_length` (`keyboard=digits length=4` in
scripts). The answer is still text, so "0530" keeps its leading zero, and the send button waits until it fits.

- **Why:** Last Seen asks for a four-digit code and a letter keyboard opened and accepted any length.
- **Cost:** with `min_length`, an empty answer can't fall back to `default_value`.
- **Revisit if** stories need decimals, signs or a masked PIN field.

## The chat header shows the time and a status, not the day

*2026-11-17. Presentation modes §1.1, data schema §3.*

The chat subtitle shows the scene time first, in the player's language ("11:58 PM", "23.58"), then the status,
wrapping to a second line before anything is cut. It no longer shows the day. A scene can override the
channel's status with `status`, or hide it with `null` (`status=none` in scripts). The VN HUD uses the same clock.

- **Why:** "Day 0 · 02:1…" cut off the time, "Day 0" read oddly, and a flashback showed the thread's present-day
  "last seen" while the contact was still typing.
- **Cost:** a slightly taller app bar, and the day is gone from the chat header.
- **Revisit if** players lose track of the day in long chat-only stretches.

## No engine "Call ended" duration

*2026-11-17. Presentation modes §1.*

The engine doesn't add a call-duration line. Stories write their own "Call ended" line and don't state a
duration.

- **Why:** the call timer is real time, which means nothing under skip, auto or after a load, and isn't saved.
  A story's hard-coded duration contradicted the timer.
- **Revisit if** call records become a feature, like a "Voice call · 0:43" line in the thread.

## Didit first writes on Day 3

*2026-11-17. Last Seen spec §2, M2 beat plan §8.*

Didit's first contact moves from Day 4 to Day 3, as a chat. Day 4 keeps his first call. The early bad end
*Handed Over* is sending him the spare phone by courier.

- **Why:** the Day 3 bad end needs someone to hand the phone to, and Didit is chat and call only, so he can't
  come to the house.
- **Cost:** Day 3 carries four threads (the auction, Hendra, Yusuf, Didit), so it's the fullest day of M2.
- **Revisit if** the M1 playtest shrinks the day budgets enough that Day 3 can't hold all four.

## A chat thread can be on another character's phone

*2026-11-17. Data schema §2, presentation modes §1.1.*

A thread in `channels.json` takes an `owner`, a profile id. The owner's messages in it sit on the outgoing side
like the player's, without avatar, name or typing indicator. The header still shows the thread's contact.

- **Why:** Last Seen's Day 2 reads Sekar's threads on her phone. Her messages there are the ones she sent, and
  showing them as incoming made her phone look like Raka's.
- **On the thread, not the scene:** a thread's history is shown across every scene that uses it. An owner per
  scene would flip old bubbles from side to side when a later scene left it out.
- **Cost:** the player's own replies in such a thread are outgoing too, so a choice there reads as the owner
  sending it. That fits Raka typing on Sekar's phone.
- **Revisit if** a story needs one thread seen from two phones. That is two threads today.

## Public domain recordings count as CC0 for Last Seen's sound

*2026-11-17. Last Seen spec §6.*

Three M2 sounds (the harbor, the generator night and the courier's motorbike) come from PDSounds recordings on
Wikimedia Commons, marked public domain by their authors. `credits.json` lists them as "Public domain" with the
Commons page as the source.

- **Why:** the spec asks for CC0 so the sound needs no attribution rules. A public domain release gives the same
  freedom. OpenGameArt had no CC0 harbor, motorbike or diesel recordings, and freesound downloads need a login.
- **Not accepted:** "free" sounds without a stated license, CC-BY, Pixabay, and packs whose CC0 label is doubtful
  (an OpenGameArt gull pack ripped from a video was skipped).
- **Revisit if** a store review or the M5 license pass wants CC0 by name. The three files would then be replaced.

## A call ends where `hangup=` leads, or can't be ended

*2026-11-17, changed 2026-11-18. Presentation modes §1.2, data schema §3.*

A `CALL` scene with `ring=` rings until the player answers, and its first line waits for the answer. Every call
button works: mute, speaker and the keypad are the player's own, and hold stops the line and the story. Ending or
declining the call goes where the scene's `hangup=` target leads, after "Call ended" shows for 1.2 seconds.
Without `hangup=` the call can't be ended: a narration card says what the player's character thinks of hanging up
(the scene's `stay=` line, or the engine's "Not now. I need to hear this."), and the call goes on.

- **Why:** the first version made the caller call back after a hang-up. The playtest found that odd: the story
  should say why the character stays on the line, in their own voice, and a call that can be skipped should be
  the engine's job, not a callback trick.
- **Dinda's call** can't be ended. Raka thinks "Don't. Dinda wouldn't call at this hour unless it mattered."
- **Mute and speaker change nothing in the story.** They are there for the feel of the phone.
- **Cost:** a declined ringing call that has a `hangup=` target drops its first line, which the engine has
  already put in the backlog.
- **Revisit if** a puzzle wants tones typed during a call. The keypad plays the platform's key click, not real
  phone tones, because the engine ships no sounds.

## The outgoing scene is frozen while it fades out

*2026-11-17. Presentation modes §1 and §2.*

During a scene switch the outgoing view is shown as a snapshot of how it last looked.

- **Why:** the views read the story state as it is now, which already holds the incoming scene. The call view
  redraws every second for its timer, so after Dinda's call the outgoing call lost its background and caption
  mid-fade. Any rebuild of the outgoing view (a language switch, a line still typing) had the same risk.
- **Cost:** anything animated in the outgoing scene stops for the 0.45 s it takes to fade out.

## A chapter card that comes with its scene starts fully shown

*2026-11-17.*

When a scene arrives with a chapter card, the card is up from the scene's first frame and the scene fades in as
the card. A new chapter in a scene already on screen still fades its card in over it.

- **Why:** the card used to start its own fade in after the scene had faded in, so the new scene showed for a
  moment and was then covered. The playtest called the Prologue's start and the switch after Dinda's call
  glitchy.
- **Cost:** the card fades in 0.5 s sooner and is shown that much longer behind the scene transition.

## Sprites stand on the bottom edge of the stage

*2026-11-17. Presentation modes §2.1.*

A sprite sits at the bottom of its slot. Before, the expression cross-fade centered it, and on a portrait stage
the slot is taller than the sprite, so the cut-off legs floated about 110 dp above the screen edge. The title
screen showed it most.

Holding the stage (or the title screen) hides the UI until the finger lifts, so the art can be seen whole.

## The cast shares one scale, from each character's height and framing

*2026-11-18. Presentation modes §2.1, data schema §2. Found in the Last Seen M1 playtest.*

*Its `framing` was replaced the same day, see "Sprites are sized by their heads".*

A profile can give its `height` and its sprites' `framing` (the share of the body they show from the top of the
head). The stage sizes every sprite with one scale for the whole cast, so the tallest head reaches 82% of the
stage, a shorter character stands shorter, and each sprite's cut sits below the bottom edge at its height above
the floor. Without heights every sprite is as tall, as before.

- **Why:** every Last Seen sprite fills the same 887 × 1774 canvas, but they are cut at different points: Raka's
  at the knee, Dinda's and Yusuf's at the thigh. Drawn at one height, Raka's head came out smaller than theirs
  although he is the tallest. Only the writer knows how tall a character is, and the cut can't be read from the
  image, so both are data.
- **Why the whole cast and not who is on stage:** sizes measured on the people present would change when
  someone walks in. With the cast measured once, a character keeps their size all story.
- **Last Seen's numbers** are estimates from the sprites' landmarks: Raka 178 cm, framing 0.72; Bima 180, 0.63;
  Yusuf 175, 0.62; Hendra 168, 0.62; Tasya 165, 0.64; Sekar 162, 0.68; Dinda 156, 0.62. Tune them in
  `profiles.yaml` if a pair looks off.
- **Cost:** a short character alone has more background above them. The writer has two numbers to fill in per
  character.

## A portrait crowd overlaps instead of shrinking

*2026-11-18. Presentation modes §2.1. Replaces "Characters stand side by side" and "Characters spread edge to edge" for portrait stages.*

On a portrait stage the camera barely pulls back for a crowd (80% with two, 66% with three) and the characters
overlap, half the stage width apart with two and 34% with three. On a landscape stage the slots are fixed
shares of the width and the far ones are half on screen.

- **Why:** the width cap shrank two characters to 60% of the stage width, small against the background. The
  playtest found the proportions off. Overlap reads as people in one shot, and the dimming shows who speaks.
- **Also fixed:** on a landscape phone the `far_*` slots put their character fully off screen.
- **Three, tuned after the second playtest:** at 72% and 40% the middle one hid most of the one at the side and
  pushed the other half off the screen. At 66% and 34% all three faces are clear and nobody is a doll.
- **Cost:** with three on a phone the middle one covers part of the other two. The paint order stays fixed, so
  the speaker can be behind someone.
- **Revisit if** a scene with three needs everyone fully visible: a per-scene option to show only the speaker
  would fit there.

## A scene that ends by itself waits for a tap

*2026-11-18. Presentation modes §7.1, engine `peekExit`.*

When a scene would end with nothing but the clock moving it on (chat pacing, a `wait`, a stage direction), the
story stops with a "Tap to continue" prompt before the next scene. The engine looks ahead without moving
(`RealFsseEngine.peekExit`) to see whether the next item is in another scene.

- **Why:** chats ended and cut to the next scene a second after their last message, which the playtest found
  too fast. A VN line already waits for a tap, so only these ends needed one.
- **What counts as another scene** follows what the player sees switch: another mode or thread, any new VN
  conversation, a new chapter, or the end. A chat continuing in the same thread doesn't wait.
- **Auto and Skip don't wait.** The player asked the story to move for them.
- **Cost:** the look-ahead reads conditions as they are now, without the effects of `SET` items on the way. A
  route that a `SET` just before the end decides may be judged wrong, and then the scene doesn't wait.

## Holding a control doesn't hide the UI

*2026-11-18. Presentation modes §2.1.*

Holding the stage hides the UI, but a hold that starts on a button, a choice or a menu entry does nothing. A
control is anything with a `MouseRegion` under the finger, which every `InkWell` and Material button has. Last
Seen's own buttons (the MENU tag, choices, menu rows, title menu) are `GestureDetector`s, so they now sit in a
`MouseRegion` with the click cursor.

- **Why not the click cursor alone:** on Android an `InkWell`'s cursor resolves to the basic arrow, so the cursor
  says nothing on a phone. The region itself is there on every platform.
- **Cost:** a skin's button made of a bare `GestureDetector` still peeks until it gets a `MouseRegion`.

## Every bottom sheet shares one frame

*2026-11-18. Presentation modes §7.2.*

The in-game menu, the backlog, a clue's detail, the route chart's chapter actions and the developer tools open
through `StorySheet.show`, which the skin draws with `StorySkin.sheet`: a handle, an icon and title, a close
button and a rule. A sheet is as tall as its body, between 40% and 88% of the screen. A picture opened full
screen (a clue's image, a chat photo, a gallery CG) is a sheet too, the whole screen tall. Last Seen draws it as
its framed retro window.

- **Why:** the playtest asked for nicer sheets, the Case Board's most of all. They were stock Material panels
  in a pixel-art game, the backlog opened at 80% height with one line in it, and the menu ran past the screen.
- **The menu** puts Save, Load, Case Board and Backlog in a row of big buttons and the rest in a short list.
- **The 40% floor:** a sheet as tall as one line read as a strip at the bottom of the screen, not a panel (second
  playtest note). The floor keeps every sheet the same kind of object, and the body starts at its top.
- **The picture viewer** was a black page with an app bar, the one screen that looked like a stock app. As a sheet
  it keeps the skin's frame and closes like the rest.
- **The picture grows out of its thumbnail** (third playtest note). A Hero can't do it: Flutter flies heroes only
  between page routes, and the clue's thumbnail sits in a modal sheet. So the viewer has its own route, which
  fades the skin's frame in, and the picture flies above the fade from the thumbnail's box to its fitted box in
  the viewer, cropped like the thumbnail at the start. The viewer's own copy shows once it lands.

## Sprites are sized by their heads

*2026-11-18. Presentation modes §2.1, data schema §2. Found in the second Last Seen playtest. Replaces `framing`.*

A profile gives `head: {top, chin}`, where the top of the hair and the bottom of the chin are on its sprites, as
shares of the sprite height. The stage takes the head as 1/6 of the character's height with the top of the hair at
that height. From that it knows how long the whole sprite is in the cast's unit and where it stands, so every head
comes out in proportion to its character.

- **Why:** `framing` (the share of the body a sprite shows) was a guess from where the art cuts, and it was off
  where it mattered. The art draws Raka with a small head on a long frame, so he looked shorter than Dinda. Players
  compare heads, not knees, so the head is what has to come out right. A head is also easy to measure, where a body
  cut isn't.
- **Why the whole head and not the face:** the first try measured eyes to chin, as 1/15 of the height. It made
  Dinda look big-headed: the art draws the girls with big eyes set low and a short chin, and Bima with a long jaw,
  so Dinda's whole head is 3.1 times her eyes to chin and Bima's 1.8 times. Sized by the face, her head came out
  half again as big as his. Side by side with the whole head and a mix of both, the whole head looked right.
- **Also found:** the story stage never passed the heights to the stage at all, only the probe that rendered it
  for screenshots did. On the phone every character was drawn as tall as the tallest and head to toe, which
  zoomed everyone into a chest-up close-up. A test now checks the story stage hands each actor its profile's
  height and head.
- **Last Seen's numbers** were measured on the neutral poses: the top as the first opaque row, the chin by eye.
  The other poses match within a few pixels, except where a hand is raised above the head.
- **Cost:** one measurement per character, and a character whose poses are drawn at different scales needs them
  redrawn to match. Hair counts, so a character with big hair or a hat (Hendra's cap) comes out a little smaller
  than their height says.

## A new expression waits for its image

*2026-11-18. Presentation modes §2.1. Found in the second Last Seen playtest.*

When a character changes expression, the cross-fade starts once the new sprite is decoded. Until then the old one
stays on screen.

- **Why:** a pose not shown before takes a moment to decode on a phone, and the 240 ms cross-fade faded the old
  one out on time over an empty slot. The character blinked out mid-change, but only the first time each pose
  showed, which made it look random.
- **Cost:** a first-time pose arrives a few frames after its line.

## Clue notifications show under the VN HUD

*2026-11-18. Presentation modes §6.*

In VN the "Clue found" notification slides in under the HUD instead of over it. A bar wrapped in
`ClueNotifications.below` reports where it ends, and the notifications show below the lowest one.

- **Why:** for 3 seconds the notification covered MENU, the backlog and the other quick controls.
- **Not in chat:** the chat header has nothing the player needs in those 3 seconds.

## bgm_unease loops at a quiet join

*2026-11-18. Last Seen assets.*

The track's first and last samples held the three largest jumps of the whole file, a click baked in at both
edges, heard as a tick every 48 seconds. The loop point now sits at a zero crossing in the middle of the track,
the old ends are joined inside the file with a 10 ms crossfade, and the file is encoded at 96 kbps. Its edges
now step no more than the music does next to them.

## Old messages on Sekar's phone show without typing

*2026-11-19. Last Seen Day 2, presentation modes §1.1.*

In Day 2 Raka scrolls back through Sekar's group, her thread with Tasya and her thread with Bima. Every
incoming message in that history has `typing=0`, so it appears at reading pace with no "typing…" bubble. Messages
that arrive while Raka is reading, like the group's answers after he replies as Sekar, keep the typing bubble.

- **Why:** chat gives incoming messages without a delay a default typing time. In history sent days ago a
  typing bubble says "someone is writing this now", which is wrong.
- **Not an engine change:** a "history" flag on a scene or thread would save writing `typing=0` 62 times. Worth
  it if Days 3 and 4 read more old threads (Sekar's notes app, `d4_notebook`).

## Days 2 to 7 are drafted short of their budgets

*2026-11-19. Last Seen spec §2, M2 plan §3 to §5, M3 plan §4 to §7, M4 plan §3 to §6.*

| Day | Words | Estimate | Budget |
| :--- | ---: | ---: | ---: |
| 1 (M1) | 2.7k | 16.4 min | 4.0k, 25 min |
| 2 | 2.8k | 16.3 min | 4.5k, 30 min |
| 3 | 2.0k | 13.1 min | 4.5k, 28 min |
| 4 | 1.8k | 10.7 min | 4.5k, 28 min |
| 5, Harbor / Network | 1.3k / 1.0k | about 8 / 6 min | 4.5k, 28 min each |
| 6, Harbor / Network | 1.2k / 0.6k | about 7 / 3 min | 4.5k, 28 min each |
| 7, Harbor / Network | 0.5k to 1.0k | about 3 to 6 min | 3.0k, 18 min |
| Each ending | 0.2k | about 1 min | 0.8k, 5 min |

They stay as written until the M1 timed playtest says whether the estimator or the budget is wrong. Padding
them now could mean cutting them again after the playtest. Day 4 was first drafted at 1.3k and grew with story,
not filler: the phone switched off on purpose, Bu Wulan and the boat, the report to Yusuf and the two clicks.
If the budgets hold, Days 4 and 3 grow first: the Bima call's aftermath, the Yusuf call and the evening at home
are the thinnest scenes.

## The true ending needs a second run, by design

*2026-11-19. Last Seen spec §2 and §3, M4 plan §2 and §5.*

- **Context:** the true ending needs key clues from both routes, and one run takes one route.
- **Decision:** the final deduction on the jetty asks two questions: the logbook (Harbor only) clears Hendra, and
  Bima's email (Network only) shows why Bentang lied. With one proof a run ends at *Low Tide* (Harbor) or *Episode
  12* (Network). Each key clue is remembered when found. On a later run of the other route, a choice that only
  memory shows turns it into the clue in this run: Yusuf has the logbook photographed, or Bima is made to forward
  the email. The narration calls it a feeling, like rereading a page.
- **Cost:** the Harbor route's best first-run ending is NORMAL. That's deliberate: *Low Tide* ends with Sekar
  saying someone close to her leaked it, which is the Network route's question.
- **Secret ending:** it needs all four unsent voice notes, two of them route-only, and is offered at the Harbor
  reunion only. The Network reunion happens in the morning with the police twenty minutes out, where a night scene
  of recording until the lamp goes out doesn't fit. A run can hear the last note and reach the secret in one go.
- **Test harness:** the route tests now fail when they present a clue the run hasn't found. The engine accepts any
  clue by id, and the Case Board only offers found ones, so without the check a test could pass on an answer no
  player can give. It caught exactly that while the true-ending test was being written.
- **Revisit if** playtesters miss the memory choices. They could then show on the Case Board as a faded clue.

## Admin tools hide behind seven taps, in every build

*2026-11-19. Authoring tools §5.*

Testers need every chapter on a release APK, where the developer panel is off. The admin sheet (unlock
everything, developer tools on) opens after seven quick taps on whatever the story wraps in `AdminGate`. Last Seen
uses its title logo.

- **Why hidden, not a debug-only flag:** the playtest builds are release builds, sent as APKs. A visible entry
  would be in front of players. A build flavor would mean a second APK to keep in step.
- **Why chapters are played, not just listed:** a chapter unlocked with no variables starts Day 3 without the
  Day 2 clues, and an evidence question with nothing to present has no right answer. The headless runs give each
  chapter a real state. Four answer policies reach both sides of a timed bad end (Day 3's handover takes the
  timeout option on two of them). A chapter no run reaches still unlocks, empty, and is named in the report. Evidence
  takes its first response on every policy but `last`, since authors list the right answer first: with last
  responses, the Network route ended at *Wrong Name* before Day 6 and its chapter stayed empty.
- **Cost:** four playthroughs of the bundled story. Last Seen's four days take under a second in tests.
- **Revisit if** M3's routes put a checkpoint behind a condition none of the four policies meets. Then a story
  could name the answers that reach it, or the unlocker could explore choices breadth first.

## Last Seen ships through the release lint

*2026-11-19. Last Seen spec §8 and §9 (M5).*

- **Context:** `lint --release` turns every warning into an error. After M4 it found 30, all "set but never read".
- **Decision:** the linter no longer reports a `CHOICE` or evidence question's own variable. The DSL makes the name
  optional, but Last Seen's route tests pick answers by it, and the developer panel and saves show it, so a named
  question isn't a mistake. Effect and `INPUT` variables are still reported. The other 18 were story flags set for a
  payoff that hadn't been written, so each now has one: Raka knows the BPM men from the pier stall, Yusuf's patience
  follows `trust_yusuf`, Bang Jaya's sighting speaks for Bima, Tasya owns up to the PR call in front of Sekar, the
  reunion answers the seawall photo and the voice notes, and a promise to Bu Wulan made in an earlier run is felt in
  the next. `make story`, `make story-check` and CI now lint in release mode.
- **Release builds:** `make release-last-seen` builds the Play bundle and per-ABI APKs. The upload key is read from
  a git-ignored `android/key.properties`, and without it the build falls back to the debug key, so it still installs
  for testing. No key was made: the first key that signs a Play upload can never change, so it's the owner's to make
  (README, *Release builds*). The version is 1.0.0+1.
- **Size:** 27 MB of assets, a 45 MB arm64 APK and a 77 MB bundle, well under the 200 MB budget. No WebP or Opus
  pass is needed.
- **Credits** roll after *Undertow* and *Off the Record*.
- **iOS:** `flutter build ios --release --no-codesign` stops in Xcode's asset catalog step on this Mac ("Failed to
  launch AssetCatalogSimulatorAgent"), with or without the sandbox. Only the iOS 17.0 simulator runtime is installed,
  so it looks like a local Xcode setup problem, not the project. Android and web release builds pass.
- **Open:** five sounds have no source in `credits.json` or the logs: `sfx_msg_receive`, `sfx_msg_send`,
  `sfx_notification`, `sfx_phone_ring` and `sfx_wrong_code`. They need a source or a replacement before a store
  release. The Indonesian review, the timed playtest and its pacing fixes wait for the owner.

## Sekar and Bima talk aku/kamu to each other

The cast table listed Bima as gue/lo only, but the script has Sekar and Bima on aku/kamu in their private chat.
The script is right, so the table now says so (`specs/last-seen.md` §2).

- **Why:** couples in Jakarta commonly switch to aku/kamu with each other while staying gue/lo with friends.
  It makes their chat read as intimate, and Bima's "ngelindungin kamu" on the jetty carries that over.
- **Cost:** new scenes have to follow it.

## Only the calque fixes from a model pass on the Indonesian were kept

A GPT-6.2 Sol pass rewrote 70 unvoiced `id:` lines to remove English word order and calques. 20 of them were
kept: lines that copied an English phrase ("dengan cara yang", "untuk catatan", "kehilangan bau", "sudah
berbagi"), Yusuf's police phrasing ("dimintai keterangan"), and Bima's "udah sampe?", which now matches how
Day 4 quotes it. The rest were dropped.

- **Why:** the brief asked for short, clipped lines with dropped subjects. Where the original wasn't a calque,
  the model chopped sentences into fragments, flattened wordplay, removed Tasya's intended English, and made
  Yusuf wordier.
- **Revisit if** the owner's own review wants another model pass. Give it the owner's marked lines as examples
  rather than a general style brief.

The same pass suggested new wording for eight voiced lines. The owner took all eight, and their Indonesian takes
were re-recorded (r2). The English takes are unchanged. Raka's voice note in *Unsent* echoes Sekar's first note, so
its opening changed to match ("Aneh juga, ya, ngomong sendiri gini").

## The phone sounds are synthesized

The five phone sounds (`sfx_msg_receive`, `sfx_msg_send`, `sfx_notification`, `sfx_phone_ring`, `sfx_wrong_code`)
came over from `example/` with no recorded source. `tools/phone-sounds.sh` now makes them with ffmpeg from sine
tones, the way `ui-sounds.sh` makes the menu blips, and the credits list them as made for the game.

- **Why:** a store release can't ship sounds of unknown origin, and simple phone tones are easy to synthesize.
- **Cost:** they sound cleaner and more synthetic than recorded ones. Peaks match the old files, so mixer
  volumes stay the same. `example/` still has the old copies.

## The upload key is committed, encrypted

The repo is public, so the Play upload key is committed only as `android/upload-key.tar.enc`: `key.properties` and
the keystore in a tar, encrypted with openssl (AES-256-CBC, PBKDF2 with 600,000 iterations). `tools/upload-key.sh
decrypt` restores both, git-ignored. The passphrase is in the owner's password manager.

- **Why:** the key survives a lost machine or a removed worktree, and a new checkout can sign without a copy sent
  around by hand.
- **Cost:** the passphrase is the only protection, and git history keeps every version of the blob. If the
  passphrase leaks, rotate the key (Play Console can reset an upload key) rather than just re-encrypting.

## Last Seen sells Day 3 onwards as one purchase

*2026-11-20. Last Seen spec §1.*

The Prologue, Day 1 and Day 2 (about 65 minutes) are free. One non-consumable, through RevenueCat, opens Day 3 to
Day 7 and all ten endings. The paywall shows over the story as it enters Day 3, and from an *Unlock full game* entry in
the title menu while the game is locked. Restore is on the paywall.

- **Why Day 3:** Day 2 ends on the first contradictions in the group chat, and Day 3 takes Raka to the harbor and
  Pak Hendra. It's also before the early bad end, so the free part never ends on a bad ending.
- **Why at the gate, not only in the menu:** a player who reaches Day 3 wants to go on now. The autosave sits on the
  last free line, so after buying the story plays on from there. A choice that led into Day 3 is asked again.
- **Entitlement, not meta-state:** `FullGame` decides from the store's answer, cached in shared preferences so an
  owner can play offline. It never writes to `GlobalMetaState`, which the engine saves over from its own copy. A
  refund the store reports closes the game again.
- **No bypass in store builds:** the admin sheet's *Unlock everything* still fills chapters, gallery and endings, but
  the gate still asks `FullGame`, so a paid chapter from the list opens the paywall. Anyone can find seven taps on a
  logo. Playtest APKs get `LAST_SEEN_TESTER=true` (`make release-last-seen TESTER=1`, which builds no store bundle),
  and debug builds default to it.
- **Players from 1.0.0:** every day was free in 1.0.0, so a player whose meta-state or saves already reach a paid
  chapter keeps the full game. It's checked once, on the first launch of 1.1.0, before anything can write progress,
  so a later *Unlock everything* doesn't count.
- **Free chapters by name:** the gate compares the conversation's Indonesian chapter name with `Prolog`, `Hari 1`,
  `Hari 2`. A route test plays the story locked and checks it stops entering `d3_angke`, and that every chapter is
  either free or one of Days 3 to 7, so renaming a chapter fails the tests.
- **Keys:** the public SDK keys come in with `--dart-define-from-file=revenuecat.json`, git-ignored. Without a key,
  and on the web, the store is off and Day 3 stays closed.
- **Entitlement name:** the dashboard's entitlement is `complete_content_bonus`, and the code follows it. RevenueCat
  can't rename an entitlement's identifier, and a new one would mean moving the product over.
- **Test Store key for testing:** RevenueCat's Test Store (`test_…` key) sells the dashboard's `lifetime` product
  through a dialog that passes, fails or cancels, with no Play account or Play track needed. The SDK crashes any
  non-debug build that uses one, and Flutter can't turn that off. So `make release-last-seen` refuses the key
  (except with `TESTER=1`), and `RevenueCatStore` ignores it outside debug builds, which keeps a build made by hand
  running with the store off. Checked on an Android 37 emulator: price, cancel, failure, restore with nothing owned,
  purchase, offline restart, and the Day 3 gate resuming after a purchase.
- **SDK version:** `purchases_flutter` 11.0.1, pinned, the newest release at least two weeks old. It uses Swift
  Package Manager on iOS, so CocoaPods isn't needed.
- **Revisit if** the free part converts badly or reviews call it a demo. Moving the gate is one constant in
  `FullGame`.

## Last Seen is called Seawall

*2026-11-20.*

Players see the name Seawall: the launcher label, the title logo, the web title. "Last Seen" is already a Steam
investigation game, and "Last Seen Online" is another, so store search would bury it. The story opens on the Pluit
seawall, and the seawall stands for the reclamation plot at the heart of the mystery. One name for both languages.

- **Code keeps the old name:** the `samples/last_seen` folder, the `last_seen` package, the make targets and
  `id.twk.lastseen`. Players never see them, and the package ID can't change on Play anyway.
- **Story text keeps "last seen":** those lines are the chat app's status and Sekar's missing-person notice, not the
  title.
- **Renamed on iOS too (2026-11-25):** `ios/Runner/Info.plist` now uses `Seawall`, and the "LS" app icon has been replaced (see the next entry).

## Seawall's icon and bonus wallpapers

*2026-11-21.*

The app icon is Sekar from behind, sitting on the seawall at night under one street lamp (`art/prompts/icon.txt`).
It was picked over a close-up of her face and over her phone on the wall. Those two, and the icon's scene
drawn tall, are three phone wallpapers in Extras.

- **One picture, every icon:** `tools/make-icon.sh` writes every launcher size from `art/icon/icon.png`. On Android 8+
  the icon is adaptive: the picture fills the 72dp a launcher can show, over the sky colour, so a circle or squircle
  mask only trims the corners. The Play listing icon is `art/icon/play-store.png`.
- **Off-model on purpose:** the icon's Sekar wears a pink shirt, not her olive jacket. It reads better at icon size,
  and the user chose it knowing that.
- **Wallpapers come with the full game:** they're bonus content, so a free player sees them dimmed under a lock, and
  a tap opens the paywall. The paywall's pitch names them. Moving them out is the `fullGame.unlocked` check in
  `WallpapersScreen`.
- **Save, don't set:** *Save to photos* (`gal` 2.3.3, the newest release at least two weeks old) works the same on
  Android and iOS, and the player sets the wallpaper from their photos. Setting it directly would be Android only.
  It needs `WRITE_EXTERNAL_STORAGE` up to Android 10, and the photo library keys in `Info.plist`.
- **JPEG, not WebP:** the files go to the player's photos as they are, and every gallery app opens a JPEG.
- **Ten wallpapers:** seven more joined on 2026-11-22, from places in the story: the Muara Angke harbor at dawn,
  Sekar's desk, Raka awake on his bed, the ferry deck, a warung at night, Sekar on a rooftop and the storm. All at
  night, dusk or dawn, so they share the palette. Nothing from Pulau Pari, which would give the true route away.
  `codex-image.sh wallpapers/<name>.jpg` writes one straight to `assets/wallpapers/`.

## Seawall's alternate app icons

*2026-11-22.*

The close-up of Sekar and her phone on the wall are also app icons. Players pick one in Extras → App icon
(`lib/app_icons.dart`). The main icon is free, the other two come with the full game, like the wallpapers.

- **Android and iOS (updated 2026-11-25):** on Android, each icon is a launcher entry in the manifest. MainActivity
  keeps its own entry for the main icon, because `flutter run` only finds the app through an `<activity>` with a
  launcher entry. The others are activity-aliases, off until picked. On iOS, `make-icon.sh --alt` writes
  `AppIcon<Name>.appiconset` sets, `project.pbxproj` lists them in `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES`,
  and `AppDelegate.swift` handles `seawall/app_icon` via `setAlternateIconName` (which switches immediately with the
  system alert).
- **The switch waits for the player to leave:** Android closed the game as soon as the entry it was opened through
  went off, even with `DONT_KILL_APP`. So MainActivity keeps the pick and switches on Home, Recents, another app or
  Back out of the game. Not when the screen turns off or a dialog opens on top, since the player didn't leave then. The pick survives a restart until it's applied.
- **No plugin:** it's one component switch, about 60 lines in MainActivity, and the timing stays ours.
- **A dev catch:** with an alternate icon on, MainActivity is off, so `flutter run` can't start it. Pick the main icon
  again, or reinstall after `adb uninstall`.

## The engine gates conversations, the app decides why

*2026-11-20. Engine and state §8.1.*

`RealFsseEngine.gate` is asked before the story enters any conversation and throws `StoryGateException` when it says
no. `StorySetup.gateBuilder` gives the screen shown over the story. The engine and `cerita_flutter` know nothing about
stores, and `purchases_flutter` is only a dependency of the sample.

- **Why in `_enterConversation`:** every way into a chapter goes through it: a new game, a save, a checkpoint from the
  chapter list, a jump, a return and a developer jump. A check in the chapter list alone would miss saves and jumps.
- **Why no retry in place:** the move that hits the gate may already have applied its effects. Undoing that would
  need a snapshot before every `next`. The autosave already is that snapshot, so `reopen` loads it, and a refused
  start just runs again.
- **Cost:** a replay saves nothing, so a gate inside a replayed chapter can only be left. Chapter-based gates never
  hit it, since the replay ends at the chapter's edge first.

## iOS needs Xcode 16 or later on macOS 26

*2026-11-20. Follows up the iOS note in "Last Seen ships through the release lint".*

The asset catalog failure was this Mac, not the project. It runs macOS 26.5.2 with Xcode 15.0.1, which Apple doesn't
support there, and Flutter 3.44 asks for Xcode 16. The iOS 17.0 simulator runtime boots and runs its own binaries,
but `launchd_sim` kills Xcode 15's `AssetCatalogSimulatorAgent` at exec (`OS_REASON_EXEC`, code 8: the exec security
policy), so `actool` reports "Failed to launch AssetCatalogSimulatorAgent via CoreSimulator spawn". Repairing the
runtime or CoreSimulator can't fix that.

- **Resolved (2026-11-26):** Xcode 27.2 is installed (`xcodebuild -runFirstLaunch` run) and `IPHONEOS_DEPLOYMENT_TARGET`
  was bumped from `13.0` to `15.0` (the minimum Xcode 27.2 accepts). `flutter build ios --release --no-codesign` now
  builds `Runner.app` cleanly with `Seawall` and both alternate app icons.
- **Signing:** a team still has to be set in `ios/Runner.xcworkspace` before a device or App Store build.

## Held CGs and the CG camera

*2026-11-22.*

A `MEDIA` CG shows for its own line only, so a VN-style CG scene (an illustration that stays while several lines
play over it, maybe stepping through variants) wasn't possible. The `cg` stage action holds one, and `cg_move`
pans or pushes in on it.

- **A stage action, not a `MEDIA` flag:** a held CG is stage state, like the background. It saves, rolls back and
  clears with the scene for free, and `cg none` reads like `background none`. `MEDIA` CG keeps its one-line
  behavior, so Seawall's ten CGs look the same until they're moved over.
- **A variant keeps the camera:** a `cg` swapped in for the one shown keeps its zoom and focus unless given, so
  the two line up while they cross-fade. Only a CG over none starts fresh.
- **`cg_move` doesn't block:** a Ken Burns move is 5 to 10 seconds. Waiting for it would freeze the story, so
  `blockingMs` is 0 and the move runs on under the next lines. Rollback and skip show where it ends.
- **One move, two framings:** `cg x focus=left` with `cg_move focus=right` in one `stage` starts the move from the
  `cg`'s framing. Otherwise the state already holds the end framing and the move would have nowhere to start.
- **Any new scene clears it:** unlike characters and weather, which carry over when the background stays. A CG
  belongs to the moment it shows, and one leaking into the next scene would cover it.
- **Pan room depends on the art:** focus moves the crop of a cover-fit image. Seawall's CGs are 9:16, so a
  taller phone leaves about 18% of the width to pan, and push-ins work anywhere. A wider CG pans further.
- **Seawall's held CGs:** all ten CGs now use held `stage cg` with a `_b` second frame, camera motion and localized
  Gallery titles (`Handed Over`, `The Storm`, `Wrong Name`, and all seven Day 7 endings). Handed Over was redrawn for
  it: the first version put the courier and Dinda at the edges, which a tall phone crops off. The new one looks down
  the alley from behind them, with both characters and the tail light in the middle 70% of the width, so a CG prompt
  that will be pushed in on should say where its subject sits.
- **Not done:** layered parallax CGs and full-screen video cutscenes. Revisit if a story needs them.

## Four backlog features are dropped until a story asks for them

*2026-12-12. Backlog triage.*

The backlog held four features that neither Wrong Number nor Seawall needs. They are off the backlog. Each one
says what would bring it back.

- **Crossfade music.** Every change from one track to another in Seawall comes with a new `@scene`, where the
  scene transition or a chapter card covers it. Its five `music` stage actions inside a scene all fade to or from
  silence, which a crossfade wouldn't change. Fading out and then in fits a scene break. A crossfade needs a second music
  player that plays without Android audio focus. The ambience player already does that. The hard part is the
  hand-over: when the player holding focus stops, the game gives up focus and another app's music can come back
  over it. **Revisit if** a story changes tracks in the middle of a scene, under lines.
- **Rollback in chat and call scenes.** A chat thread already scrolls back through everything said, and a call
  shows its captions in the backlog. Rolling back into a thread needs its pacing to pause and resume, and a
  design for what a paused thread shows, for a reread the player can already do. **Revisit if** playtesters try
  to roll back a chat reply they picked.
- **Achievements.** The Endings screen, the Gallery, checkpoints and `persistent.*` variables already track
  what a player found across runs. An achievement list would repeat them. Store achievements (Play Games, Game
  Center) are an app feature, like Seawall's paywall, and an app can award them from `persistent.*` today.
  **Revisit if** a story wants goals that aren't endings or collectibles, such as "finish Day 3 without lying".
- **Gallery unlock conditions.** Every gallery item in both stories is unlocked by showing it. Seawall's
  bonus wallpapers are unlocked by the purchase, which the app decides. **Revisit if** a story wants a reward
  for a condition, such as an epilogue CG after every ending. Then add an `unlock` effect that adds an id
  without showing the item, rather than conditions in the gallery.

## Real-time waits are dropped until a story asks for them

*2026-12-12. Backlog triage.*

`WAIT` says it covers real-time cooldowns with notification text (data schema §4.7), but `notification_text` only
shows inside the app. Nothing schedules a phone notification, and a wait doesn't survive the app closing. Making
it real means a save that keeps when the wait ends, a notification the app schedules through an adapter, and a
way to skip (a player setting, or an app hook a purchase can use). Every `WAIT` in Wrong Number and Seawall is a
dramatic pause of 1.2 seconds or less, so neither story needs it. **Revisit if** a story paces its chat in real
time, such as a thread that goes quiet for hours or a day that opens the next morning.

## CE-09 to CE-11 after their first review

*2026-12-12. PRDs [CE-09](../specs/backlog/09-route-coverage.md), [CE-10](../specs/backlog/10-story-observer.md) and
[CE-11](../specs/backlog/11-custom-item-types.md).*

Two reviewers, GPT-6.2 Sol and Gemini 4 Neon, read the first drafts against the code. Both found CE-09 and CE-10
needed rework and CE-11 needed changes. Every factual point checked out, and the PRDs were revised. The calls
that changed them:

- **Coverage merges states only when nothing ahead can differ.** The draft merged on position and variables. That
  loses routes: two visits to a shared `CALL` return to different callers, and used `once` options and evidence
  attempts change what can happen. It also kept every variable, so Seawall's 50 choice variables would never
  merge. Now the state holds what can still matter, and only that.
- **Coverage has three verdicts.** Reached, unreachable, or undetermined when a limit or sampling left a gap.
  `--strict` fails on undetermined too. A CI gate that passes on an incomplete search is worse than none.
- **A later run starts from one route's memory, not a mix.** A mix would show an ending that needs three routes
  as reachable on run 2, and breaks conditions that read memory negatively.
- **Coverage gives one route per ending, not route counts or "the choices that decide it".** Neither is well
  defined once routes merge and loop. The draft's Key flow also named a `BRANCH` and a variable Seawall doesn't
  have. It now uses the real `ASK_0612` choice.
- **Forking a playthrough is the main cost of CE-09.** The draft said the unlocker and save slots showed it was
  cheap. The unlocker never forks, a save carries the whole transcript and rollback log, and `random()` rolls
  inside a step. The PRD now says so, and the design notes size it first.
- **Observer events carry ids and numbers, never results.** The draft sent a custom step's result unless its
  registration marked it private, and an input's length and whether it matched. A registration lives in Flutter,
  where core can't read it, and "matched" was wrong for Seawall's near-miss codes. Where the player went next
  already says whether a puzzle was solved.
- **Restores aren't replayed as events.** A load, checkpoint start or rollback sends one "position restored"
  instead of the conversation starts and unlocks `EngineListener` reports for the UI.
- **The playtest log uses the story's storage and exports as text.** A file plus a share sheet would add two
  packages and fail on the web, where Seawall also builds.
- **The chat rollback example went.** Both CE-10 and CE-11 used rolling back in a chat scene, which the engine
  doesn't allow and which was dropped the same day. Neither PRD reopens it.
- **Custom steps keep settings and text apart.** `params` are never localized or shown. Shown text goes in
  `text` and named `labels`, which lint can check. A free map can't be told from a locale map, since `id` is
  Indonesian.
- **Tools answer custom steps from story data.** The draft let the unlocker pick the first outcome, which could
  unlock a success the widget never gives. Now the step declares `samples` and a `default_result`.
- **Quoted `.cerita` values stay strings.** `0530` unquoted is read as the number 530 today. D8 needs the parser
  to keep the quotes.

Not taken yet: Sol's suggestion that coverage run every locale, since `default_value` can differ by locale. It
runs one locale, named in the report, and the question stays open in CE-09. Hanging up a call, which both
reviewers said coverage missed, is explored at the call's start and wherever its state changes, not after every
line: that reaches the same states for less.

## CE-09 to CE-11 after their second review

*2026-12-12. PRDs [CE-09](../specs/backlog/09-route-coverage.md), [CE-10](../specs/backlog/10-story-observer.md) and
[CE-11](../specs/backlog/11-custom-item-types.md).*

Sol and Neon read the revised PRDs. Sol still found CE-09 and CE-10 needed rework and CE-11 needed changes. Neon
found CE-09 needed rework and CE-10 and CE-11 needed changes. Their code claims checked out again. The calls:

- **Coverage can't merge on exact values.** Seawall keeps five trust counters and about a dozen flags live from
  Day 3 to Day 7, so exact states multiply past what a search can visit. D3 now merges two counter values when
  every condition ahead comes out the same for both. That is unproven on Seawall, so the design notes measure it
  first, and the 2-minute target is revisited here if it can't be met.
- **Coverage covers forward play only.** Rollback and checkpoint starts can carry memory found later into an
  earlier point of a playthrough. Exploring that multiplies every point by every memory state, and Seawall's
  memory content is built for a second run. The report says its verdicts are for forward play.
- **The run limit counts as a limit.** Stopping at run 3 while a run still adds memory gives undetermined, not
  unreachable. The search stops early once a run adds nothing the story reads.
- **Answers the search can't list give undetermined.** An evidence question stores the presented clue, so two
  clues without a response can lead apart, and each is explored when the story reads that variable. An input
  compared with another variable, or a custom result compared with an undeclared value, makes what follows
  undetermined.
- **A route records every decision.** Hang-ups, timeouts, custom results and `random()` values too, so it
  replays. Hang-ups are now tried only where a player can tap End, which revises the first round's call.
- **Gallery coverage includes `STAGE` CGs.** All ten of Seawall's ending CGs unlock that way.
- **Choice values are sent only as written.** An option without a `value` gets one from its shown text, and a
  `value` can hold `{{NAME}}`. Either would leak through Choice made, so the event carries an authored value only
  when it has no variable in it.
- **Each way into a story sends a fixed set of events.** A load, Continue, rollback or reopening after a gate is
  one Position restored. New game, a checkpoint start and a replay are Playthrough started. Rollback moved from
  the player events into Position restored, and loads out of Save and load.
- **"First time" means what the device keeps.** Clues live in the playthrough, so Clue found says first in this
  playthrough. Gallery items, checkpoints and endings say first on the device.
- **A custom step without a variable has no outcomes.** It finishes with nothing and carries on, which the
  tools can do without a declared result. A step's variable can't be `persistent.*` or `meta.*`, since rollback
  can't take those back.
- **CLI lint checks declared names, the developer Check registered ones.** The CLI can't see `StorySetup`.
- **The lock screen demo drops blank answers on purpose.** Wrong Number's prompt stores `????` for a blank
  answer, which plays what a wrong code plays. A four-digit lock screen can't be left blank, so no route is lost.
- **`.cerita` follows its own conventions.** Labels are `<label> <locale>: text` like other fields, samples are
  one `sample=` each, and an outcome's reply is body text like a bare `?` option's.

## CE-09 to CE-11 after their third review

*2026-12-13. PRDs [CE-09](../specs/backlog/09-route-coverage.md), [CE-10](../specs/backlog/10-story-observer.md) and
[CE-11](../specs/backlog/11-custom-item-types.md).*

Sol and Neon were asked for blocking gaps only. Sol found CE-09 needed rework and CE-10 and CE-11 needed changes.
Neon found all three needed changes. Their code claims checked out. The calls:

- **Custom step samples are examples, not a full list.** The second revision said the story declares every
  result a widget can give, and its own lock screen accepts any four-digit code while declaring two. Samples are
  now examples, a debug build reports only a result of the wrong type, and CE-09 never tries an undeclared value:
  a comparison with one makes what follows undetermined. A step with a variable must declare at least one
  outcome or sample, and a step without one can't have a `fallback`.
- **The developer Check checks names the story uses.** It can't read `cerita.yaml` or `--custom`, so it reports
  any name the story uses that the app didn't register. CLI lint still checks the declared names.
- **A later run can start from mid-run memory.** A player can quit before an ending and start a New game with what
  they remembered so far. The search now starts later runs from memory a route had at any point, and stops when
  no starting memory is left untried. A changed `persistent.*` value counts as new memory.
- **Inputs cover blank and true-or-false reads.** `!ANSWER` is true for an empty string, so the blank submission
  and a non-empty wrong answer are both tried. The stored default isn't checked against the input's rules, as in
  the engine.
- **Hang-ups are tried during waits too.** A `WAIT` applies its effects before its pause, and End is on screen
  then. Hang-ups are tried wherever Decline or End shows and the state changed, which settles the second round's
  rule.
- **A gate can block an entry, not only a move during play.** Then there is no position or playthrough yet.
  Gate reached says which case it was, and reopening a blocked entry sends what that entry sends.
- **Evidence events cover every engine outcome.** A wrong clue with retries left and no `retry` target asks
  again, a missing outcome carries on, and a question with no clue found is never shown, so its attempt and
  timing are empty.
- **Smaller fixes.** The chapter in events is its source-language name. The developer change event got a row
  in the event table. Every custom step `reply` is linted like other text. Label names are lowercase letters,
  as the `.cerita` field pattern requires.

All three PRDs are Approved after this round. CE-09 carries one condition: its design notes measure Seawall's
state count with D3's counter merging first, and if the 2-minute target can't be met, the target is revisited
here before the design is approved.

## Story observer design (CE-10)

*2026-12-13. Engine §8.2, §11. Presentation modes §9.*

- **One event class with a flat field map, not a class per event.** The wire form is JSON either way, analytics
  forwarders want maps, and the UI's timing fields join core events without a second type tree. Event names and
  fields are fixed in the spec instead. **Revisit if** apps keep switching on fields by string and ask for types.
- **Timing travels in `ItemResult`.** D1 splits the source of an answer event between core (what was picked) and
  the UI (how long it took). Putting the UI's two numbers on the answer keeps it one event, sent by core, in order
  with what the answer causes. Headless runs leave them empty.
- **Queues drain on the next event loop turn, 500 events each.** `Timer.run` keeps observers off the engine's call
  stack. An observer that computes for a long time synchronously still blocks the isolate, as any Dart code does.
  The spec says to do slow work asynchronously.
- **The session id lives in `StorySetup`, one per app run.** Going to the background and back keeps it.
  `session_paused` and `session_resumed` mark the gap, which is what "where players stop" needs.
- **An entry sends one event and nothing else.** A checkpoint that New game or a checkpoint start enters is still
  unlocked in the meta-state but not sent. Playthrough started already says it, and a funnel counting checkpoint
  events would count it twice.
- **Chapter started waits for the chapter's first delivered line.** Entering a conversation may pass items by
  condition or jump on, so the first line is only known on delivery, and `seen_before` reads that line's seen
  flag. A `RETURN` restores the caller's chapter without an event.
- **"First" for clues and "again" for choices count from when the engine started or loaded the playthrough.** A
  device-wide record per playthrough id would be needed to say more, and loading an older save of the same
  playthrough, then finding its clue again, is rare. Gallery items, checkpoints and endings use the meta-state, so
  they are exact.
- **An old save gets a new id on every load.** The engine doesn't write to the slot it loads. The next autosave
  keeps the new id, so Continue is stable from then on.
- **Skip and Auto also report being cleared by a load, rollback, jump or gate.** Otherwise a log can't tell
  whether Skip was still on after a restore.
- **The playtest log is in `cerita_core` and stored as one string.** It works headless and on the web, and needs
  no new storage API beyond a load and a save. It is written on `session_paused`, so a killed app loses what came
  after the last pause (PRD 10.5). 256 KB keeps a SharedPreferences write cheap.
- **`hangUp` doesn't check that End is on screen.** Whether End shows is the UI's rule, and CE-09 tries hang-ups
  exactly where it shows. The engine checks only that the scene is a call with a `hangup` target.
- **Custom step answered is reserved, not sent.** CE-11 isn't built. The name and fields are in the spec so CE-11
  adds the sending, not the contract.
- **Authoring tools §4 and §5 aren't updated yet.** CE-09 is editing that file. Presentation modes §9.3 holds the
  developer panel and admin sheet changes until a cross-reference can be added there.

## CE-09's time target is split after the Seawall measurement

*2026-12-13. CE-09 §5, §7 D2, §13.*

CE-09 was approved on the condition that its Seawall measurement meets the 2-minute target. It didn't.
Forking with save slots and searching in plain order stopped at a 300,000-state cap after about 2.5 minutes,
with no ending reached, both with exact counter values and with counters clamped. Sol's finer check of which
variables are still read cut states by about a fifth and still reached no ending within a 60,000 cap. The busiest point varied by `trust_dinda` alone across 35 values, though only
one condition (`>= 10` on Day 5) decides a route with it.

Random play reached 9 of the 10 endings in under a minute but never the true ending. Sol wrote a search aimed at
it that passes memory to the next run as soon as it is earned. It found the true ending in every seed tried,
in 0.4 to 1.2 seconds, and replayed it from a fresh New game.

- **The target is split, not the design.** "Finding routes" keeps 2 minutes on Seawall with no author routes.
  "Finishing the search" gets a time the design notes set after measuring a light fork and smarter counter
  merging. An author mostly needs the routes. The finished search is what earns an "unreachable" verdict, and
  that isn't worth guessing a time for before the fork exists.
- **D2 gains a search order.** The search tries first what moves toward something not reached yet, and memory
  starts a later run as soon as it is earned. The full search still runs behind it, so D3's merging, D5's
  verdicts and `--strict` are unchanged.
- **Author seed routes aren't needed.** I first thought the true ending would need one. The aimed search showed
  it doesn't.
- **Revisit if** the aimed search can't pick its own goals. Sol's goals were picked by hand, so the design notes
  show it working without that first.

## Route coverage design (CE-09)

*2026-12-13. Authoring tools §6.*

- **Forks copy the engine, not a save slot.** A save slot carries the transcript and rollback log, and restoring it
  replays the pending prompt. A headless copy keeps neither and costs about a third as much on Seawall.
- **A plain line's condition doesn't count as a read.** It only picks which text shows, so it can't change a
  route, an effect or a reward. In the first probe, leaving them out halved Seawall's points.
- **An evidence question reads each answering clue, and only whether any other clue is found.** The engine
  behaves the same for every other clue, and the search presents just one of them. This dropped Seawall's one-run
  points from 224,201 to 137,390.
- **Counter ranges use the conditions on each edge.** Seawall's `d5n_bima` branch loops back once through a flag.
  Without the `trust_dinda >= 10` on its edge the range never settled and the counter turned exact everywhere
  before it.
- **The set of points keeps the earliest run that explored each one.** Sharing points across runs first lost 6 of
  Seawall's 26 starting memories: a point run 3 explored first was skipped when run 2 got there, and only run 2
  could start runs from it. Exploring it again costs 355,611 revisits, about a fifth of the search.
- **New ground first, not an aimed search.** Depth first with new memory starting a run at once already found
  every ending in 4 seconds. Exploring first a point whose route delivered something new halved the time to every
  clue and gallery item (1m26s). It needs no goals, which settles the "Revisit if" above.
- **Keys are stored as 128-bit hashes.** Full keys would take about 1 GB on Seawall. A shared hash would merge two
  points wrongly, but at this size the chance is far below one in a billion.
- **`random()` rolls are replayed from the decision's fork with a script,** not forked inside a step. A step that
  rolls is short, and this keeps the engine free of a fork point in the middle of a step.
- **Checking the merging.** Each rule was checked by replaying the rest of random routes from the search's own
  copy of each point on them. The checker caught a missed `expr` read (`route = route_lean`) that had hidden 3 of
  Seawall's 8 one-run endings.
- **`--quick` for pull requests, the full search nightly** (2026-12-14). The full search takes 20 to 22 minutes on
  Seawall, too long for every pull request. `--quick` stops once every ending, clue and gallery item is reached
  (1m26s on Seawall). It never weakens a verdict: when something stays unreached it runs to the end. What it skips
  is the check for routes that stop without an ending and the list of unreached options. The PRD's D2, D3 and §5
  were reworded the same day to match what was measured, with 30 minutes as the target for finishing the search.

## Route coverage build (CE-09)

*2026-12-14. Authoring tools §6, engine and state.*

- **A fork tells no observer and saves nothing.** `fork()` copies no storage, listener, observers or playthrough
  id. Coverage plays millions of forks, and a playtest log full of them would bury the real playthrough. A tool
  that wants to watch a fork can pass it observers of its own.
- **Headless also skips choice marks and debug logging.** Besides the transcript, rollback frames and read lines,
  a headless engine marks no choice as chosen in the meta-state and writes no `developer.log` line. Choice marks
  would leak from one route into the next through the shared memory. The log line alone cost a third of the
  search's time when a debugger was attached.
- **The engine reports what it plays through a tracer.** `RealFsseEngine.tracer` is told each item played or
  skipped, the branch route taken, the option picked and the evidence outcome. Working the same out from state
  changes after each step missed silent items, like a `BRANCH` whose route changes nothing.
- **Cheaper found-clue checks.** The engine worked out each clue's variable name again for every item it played,
  about a quarter of the search's time. It now keeps them per clue catalog, and an engine with no listener and no
  observers skips the check. Text with no `{{` skips variable replacement. One Seawall run went from 70 to 27
  seconds.
- **A report entry keeps the shortest chain of runs.** Runs take turns, so run 2 often gets to an ending before
  run 1 does. The report would then say an ending needs memory when it doesn't. An item reached again on a shorter
  chain keeps that route instead.
- **A blocker follows the variable back.** On the blocked Seawall copy the first condition that never held was
  the `JUMP` at `d6h_sekar#25`, `ASK_0612 == 'ask'`. That is true but not useful: the cause is option 0 of the
  choice before it, which never showed. So a condition that never held is followed to the options, routes and
  items that set what it reads and were never taken, and those are listed too.
- **A branch route shadowed by one above it says so.** On Seawall, `d7n_cold#13` route 2 and its fallback are
  never taken. Its condition, `bima_confessed == true`, did hold, but a route above was taken each time. Listing
  the values seen there (`unset, true`) read as a contradiction.
- **Measured on Seawall** (§6.8): `--quick` in about a minute, the full search in 10 to 11.5 minutes, the blocked
  copy in about 11 minutes. All under PRD §5's targets.
- **A route to a clue or gallery item stops at the next prompt.** `replayRoute` plays the last run until its
  decisions run out and returns there. That is where the clue or gallery item was found.
- **Route tests go in one file.** `--routes <dir>` writes `coverage_routes_test.dart` with one test per item
  reached, replaying from the JSON story. `cerita_tools coverage --routes` needs `out` in `cerita.yaml`, since route
  tests replay the compiled files.
- **The code lives in `route_coverage/`.** The repository's `.gitignore` ignores every `coverage/` folder, for test
  coverage output.
- **`random()` sampling is evenly spaced, not seeded.** The PRD says a wide roll is sampled with a fixed seed.
  Evenly spaced values give the same result on every machine too, and they always include both ends of the range.
  The limit is 12 values, as authoring tools §6.1 sets, not the PRD's 6. Wrong Number's only roll has 2 values and
  Seawall has none, so neither number is measured yet.
- **Custom steps went in with the CE-11 merge** (2026-12-15, PRD 10.6). The search tries what
  `CustomItemType.declaredResults` lists. The tracer reports an outcome as a response and an unmatched result as
  a fallback, so the search, the blockers and the report reuse the evidence question slots. The report lists the
  steps it couldn't cover in `unlisted_custom_steps` and `unsampled_fallbacks`. A step whose `variable` declares no
  result at all counts as unlisted, since nothing after it can be reached through it.
- **`--custom` stays a lint flag.** It names the widgets the app registers, which only the linter checks. Coverage
  reads every result it needs from the story, so `cerita coverage` doesn't take it.
- **A headless engine skips a custom step's reply,** like every other transcript line.

## Accessibility: names, system text size, no font option

*2026-12-12. Presentation modes §8.*

The default UI now names every control a screen reader reaches, and holds Android's largest text size. A test
runs Flutter's labeled tap target guideline over each screen.

- **The system text size is the larger text option.** Flutter scales text with the phone's own setting, and the
  engine doesn't clamp it. An in-app slider would be a second control for the same thing, and the player who
  needs larger text has usually set it on the phone already. The screens that broke at 2x were fixed instead:
  the VN HUD, the call screen and the voice note row. **Revisit if** players ask to change only the story text.
- **No dyslexia font.** Studies of OpenDyslexic and similar fonts found no gain in reading speed or accuracy, and
  a skin can already set any font through the theme. **Revisit if** a player asks for one.
- **Tap targets stay as they are.** The default HUD's buttons are 40 dp, under Material's 48 dp, and choices are
  45 dp. The HUD is compact on purpose over the stage, and stories ship with their own skin. The test checks
  names only, not sizes.
- **The stage is "Next line".** The stage's tap area held the background and sprites as unnamed pictures. They
  are now left out, so the tap area reads as what it does. It says "Next line" during a choice too, where a tap
  does nothing.
- **The anime HUD caps its text at 1.3x.** Its tags sit in glass pills, and a pill that wraps onto two lines
  reads as broken. Up to 1.3x the tags grow, and past what fits the pill shrinks as a whole. Dialogue and choices
  follow the full system size. The default HUD wraps its buttons instead, since they are separate chips.
  **Revisit if** players at large text sizes find the HUD hard to read.

## Device checks

*2026-11-15, Android 14 emulator (arm64), profile build via `make install`.*

Checked on the device: rollback across a full app restart (back to the name prompt), tags typed into the name
showing as written, a tagged choice option rendering in italics and its backlog reply without tags, and auto
mode waiting while HIDE is on and resuming after.

*2026-12-12, same emulator, at 360 x 640 dp (density 480), profile builds of Wrong Number and Seawall (tester).*

Checked: the Chapters flowchart on a 360 dp phone (two columns, the endings row wraps, no text cut), rolling
credits after the true ending (steady and readable, "Tap to skip"), holding the stage to hide the UI and a hold
that starts on a HUD button not hiding it, the cast's heights (Raka and Dinda on Day 2), emoji in the Day 2 group
chat (color glyphs in bubbles and a photo caption), chat typing running at the default pace, and the call, VN and
title screens at system font size 2.0. A uiautomator dump showed the screen reader names on the call and VN
screens.

Found and fixed on the way: at 2.0 the anime HUD and the title menu's small entries ran off the screen, a group
chat's name was cut to four letters by a profile button that opened its first member, the stage read the HUD's
chapter name and disabled Back as part of "Next line", and the developer Jump list showed chapter names in the
source language.

Not yet checked: fades and volumes by ear, the ringtone loop, the keypad click, the vibration while a call
rings, the desktop mouse wheel rollback and story reload on hot reload on a device. Whether the chat pace feels
right is for playtesters. See the backlog.

## Custom item types design (CE-11)

*2026-12-14. Data schema §4.13, engine §12, presentation modes §10, authoring toolkit §2.2, authoring tools §1 to §5.*

- **`CustomItemType` is its own class, not a `ChoiceItemType` subclass.** Evidence questions went the subclass way,
  and every `case ChoiceItemType()` (the choice list, `_prepare`, Choice made, the unlocker, the double reply check)
  then needed an evidence case before it. A custom step has no options, so the few places that treat a pending
  prompt alike list it next to `CHOICE` and `INPUT` instead. That keeps the edits to `fsse_engine.dart` to a few
  lines while CE-09 works in the same file.
- **The engine picks the outcome, not the widget.** The widget hands back the raw result and the engine matches it,
  as it does for a presented clue. Outcomes stay story data, so the linter, the graph, the unlocker and coverage
  read the same thing the engine plays. `CustomItemType.declaredResults` is the list coverage needs (CE-09 §10.6).
- **A result of the wrong kind is refused in every build.** PRD D4 says a debug build reports it. Core throws
  `ArgumentError` and changes nothing, and the controller reports the error through `FlutterError.reportError`
  (loud in debug, logged in release) and keeps the step up. Playing the fallback in release would store nothing
  and hide a widget bug behind a wrong route. **Revisit if** a shipped widget gets stuck this way.
- **The fallback warning needs an outcome with a target.** PRD 10.4 warns on any step with outcomes and no
  fallback. When no outcome has a `target`, every result carries on after the step anyway, and the warning would
  push authors to write an empty `fallback` to silence it. Wrong Number's lock screen is such a step: its lines
  after the prompt read `PASSCODE` as they do today.
- **The UI shows the step's `text`, not the widget.** It goes above the widget in every mode, like a choice's
  prompt in the chat tray. Every step then shows its prompt the same way, and a widget only draws its mechanic. The
  widget still gets the text, for a screen reader label or a layout that needs it. In VN the text isn't typed out
  in the dialogue box first: the widget covers the box, so typing would be wasted.
- **No `timeout_ms` on a custom step.** A widget with a clock finishes with the result the story declares for
  running out, like a sample. The engine then has no second timeout path, and coverage tries that result like any
  other.
- **Labels take text tags and `{{VAR}}`, like `text`.** D5 says they are treated like every other shown field.
  `TaggedText` is already exported, so a widget renders them in one line.
- **`params` hold any JSON in a JSON story, and single values in `.cerita`.** A map or list in params is a widget's
  business. The script statement keeps one `key=value` per param, which covers every example so far.
- **An unregistered step shows an error in place of the widget.** D7 says the story stops there. A new error phase
  would touch every view's `switch`, while a message in the widget's place stops the story the same way and keeps
  the menu and loads reachable. The controller also reports it, so it shows in a debug console.
- **The unlocker names stops, not the chapter each stop cost.** D4 asks the report to name the step for each
  unplayed chapter. Which run would have reached which chapter isn't known once a run stops, so the report lists
  the unplayed chapters and the custom steps runs stopped at (`UnlockReport.stops`). With one stop, which is the
  usual case, that reads the same.
- **`--custom` takes a comma list and can be repeated.** It matches how `make lint-story` passes one name.

Two points in the approved PRD read differently from the code:

- **Missing locales are a script check only.** PRD 10.4 says `lint --release` reports a label or reply missing a
  locale. That is `cerita_tools lint`, which has a "Missing translation" check. `cerita lint` on a JSON story has
  no locale check today, for any field, and CE-11 doesn't add one.
- **Converting Wrong Number touches CE-09.** The primary metric rebuilds Wrong Number's Day 2 prompt as a custom
  step in the demo. If CE-09 lands first, its coverage meets a `CUSTOM` item it doesn't know, and if CE-11 lands
  first, CE-09 does. Whichever merges second wires `declaredResults` into the search (CE-09 §10.6). It's a small
  change, since the results are already a list.

## Custom item types build (CE-11)

*2026-12-15. Calls made while building the design above.*

- **A `reply` is filled when the step is answered, not when it is shown.** The design filled replies with `text`
  and labels at delivery. A reply that quotes the result, like `"Code {{PASSCODE}}"`, then failed, because the
  variable isn't set until the answer. The engine now fills the reply right after it stores the result. Data
  schema §4.13 and engine §12.1 say so.
- **Wrong Number's lock screen gives `"2019"` to the unlocker.** Its `default_result` is the right code, so the
  admin unlocker's runs reach Day 2's end the way a player who knows the code does. The INPUT it replaces gave
  `????`, a wrong code. The headless route tests give the first sample, `"0000"`, when a test names no code, so
  their routes are the same as before.
- **A widget left over from an earlier showing can't finish the step.** `StoryController.customSerial` counts the
  showings of custom steps. `CustomStep.finish` sends only while its showing is the current one, and the widget is
  keyed by it, so a rollback to the same step gets a fresh widget. `finishCustom` itself checks that the item is
  the one on screen.
- **The admin sheet names the stops only when a chapter wasn't reached.** `UnlockReport.stops` lists every stop,
  but a stop that cost no chapter is nothing an admin needs to act on.
- **New code follows the files' current layout, without `dart format`.** The repo's files aren't in the
  formatter's current style, so running it on a file rewrites all of it. That would bury the change and collide
  with CE-09's edits to `fsse_engine.dart`.

## The codebase is formatted with `dart format`

*2026-12-15. Replaces "The codebase is not run through `dart format`".*

Every Dart file went through `dart format` in one commit of its own, after CE-09 and CE-11 merged. Each package's
`analysis_options.yaml` sets `formatter: page_width: 120`, so a plain `dart format .` and the IDEs keep the old
120 columns without a flag. Run it on the files you change.

- **Why:** hand formatting drifted between files, and two branches editing the same files made it worse. With both
  merged, one formatting commit no longer collides with work in progress.
- **Lint fixes in the same commit.** The formatter moved 8 one-line `if` statements onto two lines, which the
  `curly_braces_in_flow_control_structures` lint reports. `dart fix` added the braces.
- **Long strings and comments stay over 120.** The formatter doesn't break them. 24 lines are over today.
- **Revisit if** we want CI to check it: `dart format --output=none --set-exit-if-changed .`.

## CE-09 and CE-10 closed

*2026-12-15. Backlog [CE-09](../specs/backlog/09-route-coverage.md), [CE-10](../specs/backlog/10-story-observer.md),
Last Seen spec §7.*

Both are Done. What was left, and the calls made finishing it:

- **CE-10's settings snapshot (10.6) was already built.** The story controller sends `settings` when the story
  screen opens, and a test covers it. Only the primary metric was open.
- **Seawall sends its funnel to Firebase Analytics.** The PRD names no service. Firebase was the user's choice, in a
  new project, `seawall-lastseen`, on the account the Firebase CLI is signed in with. The engine still adds no
  service: the observer and the SDK live in the sample.
- **Android reads `google-services.json`, iOS reads dart-defines.** The plan was dart-defines for both, like the
  RevenueCat keys. On Android that failed with "Missing google_app_id": Analytics there reads the app id from the
  app's resources before Dart starts. So Android keeps the generated file, git-ignored, and the Gradle plugin is
  applied only when it is there, so clones still build. The Android event was checked on an emulator, uploaded
  with a 204. **Revisit if** iOS shows no events: then iOS needs `GoogleService-Info.plist` too. iOS wasn't run.
- **Analytics is off in debug and tester builds.** Debug runs are authoring, and tester builds open the paid days
  without a purchase, so both would skew the gate numbers.
- **Events of a playthrough the developer panel changed aren't sent.** A jump isn't a route (CE-10 10.1).
- **The Prologue sends no `chapter_started`.** New game sends `playthrough_started` instead, as CE-10 10.1 says, so
  that event is the top of the funnel.
- **Booleans go as 0 or 1.** Firebase parameters take strings and numbers only.
- **Before a store release with analytics,** the Play data safety form and the privacy policy need to list app
  analytics. Nothing else about the store listing changes.
- **Seawall's analysis skips `build/`.** An iOS Swift package step copied `firebase_analytics`' sources, its tests
  included, into `build/ios/`, and the analyzer read them.
- **CE-09's state cap hint (PRD §14).** When the cap stops the search, the report names up to 5 variables with the
  most values in the keys of every 16th new point, at most 10,000 values kept per name. Sampling keeps the cost out
  of the full search. Counting every point would add work to all 1.9 million Seawall points for a hint that only
  shows when the cap is hit.

## CE-12 is authoring with agents, not editor support

*2026-12-15. PRD [CE-12](../specs/backlog/12-agent-authoring.md).*

CE-12 was first drafted as editor support for `.cerita`: colors, live lint problems and go to definition in VS
Code and other editors. The author now writes most scripts by directing AI agents and rarely uses VS Code, so
those features would help a way of working the author has left. CE-12 was rewritten for agents: a short guide
that ships with the tools, `lint --json` with suggestions, and a lookup command.

- **Why not move to an existing language** (Yarn Spinner, Ink, Ren'Py) for their editor tools? Their checkers
  know none of Cerita's scenes, clues, gates or custom steps, and all three keep translations apart from the line,
  while `.cerita` writes both languages side by side (CE-01). Moving would mean a new parser and rewriting
  Seawall's 6,227 lines, mostly for colors. `.cerita` already has a statement for every engine item, and 43% of
  Seawall's lines are the story's own text, so it stays.
- **Editor support is parked in Ideas.** It can reuse CE-12's lookup if a human editor becomes the main way of
  writing again.

## CE-12 benchmark

*2026-12-15. PRD [CE-12](../specs/backlog/12-agent-authoring.md) §5,
[benchmark](../packages/cerita_tools/benchmark/agent/README.md).*

The 10 tasks from §5 now exist as a benchmark in `cerita_tools`: a small bilingual story ("Ferry Night"), one
prompt per task, one reference solution per task, and a scorer.

- **A run passes when lint is clean and the task's checks hold.** Lint alone would pass an agent that changed
  nothing. The checks read the compiled JSON, not the script text, so any way of writing the same thing passes,
  and conditions accept equal forms such as `>= 3` and `> 2`.
- **The first attempt runs no commands.** If the agent could run lint itself it would loop until clean, and the
  score would show how patient it is, not what it knows. The harness runs lint and sends the problems back once,
  which is the "one round of fixes" in §5.
- **The baseline points the agent at the full specification.** That is what an agent has in a story repository
  today. The guide condition swaps that line for the guide command, so the two runs differ in one thing only.
- **A test keeps the set fair:** each reference solution passes its own task, and the untouched story fails
  every task.

## CE-12 baseline measured

*2026-12-15. [Benchmark results](../packages/cerita_tools/benchmark/agent/README.md#results).*

Without a guide, pointed at the full specification, Claude Code and Codex each passed 9 of 10 tasks on the first
attempt. Every attempt did what the task asked. Both failed task 06 the same way: an `input` with
`default=Raka` and no `default.en`. Lint said only "Missing 'en' text" on a line whose prompt already had `en`
text. After that message Claude added `default.en`, and Codex reworded the prompt instead and still failed.

The baseline already meets the target §5 set for the guide (8 of 10 first, 10 of 10 after one fix, missed only by
Codex's fix). The specification is 550 lines, close to the guide's 400 line limit. So on these tasks the guide
has little room to help, and the failure that did happen is a lint message problem, which 10.3 covers. The PRD's
priorities are open for review before any CE-12 code is written.

## CE-12 rescoped to lint messages first

*2026-12-15. PRD [CE-12](../specs/backlog/12-agent-authoring.md) D8.*

After the baseline, CE-12 leads with clear lint messages (10.1): every error and warning names the statement and
attribute it is about, and the fix when there is a usual one. `lint --json`, suggestions and lookup stay Musts.
The agent guide moves from Must to Could (10.6).

- **Why not keep the guide?** The baseline met the guide's own target without it, and the one failure came from
  a vague message that a guide would not have fixed. With a 550 line specification, a 400 line guide saves little.
- **When would it come back?** Only if a harder task set (vague asks on Seawall, across files) shows
  first-attempt failures that clearer messages and suggestions don't fix.
- **New target:** both agents pass all 10 tasks within one fix round, and first attempts stay at 9 of 10 or
  better.

## CE-12 design

*2026-12-19. [Authoring tools §1.5](../specs/authoring-tools.md), [authoring toolkit §3.1 and §3.5](../specs/authoring-toolkit.md).*

- **Check names are coarse.** There are 20 core checks and 8 script checks, one per kind of problem, not one per
  message. An agent or a script filters by kind ("every `target` problem"), and a name per message would change
  each time a message is reworded, which breaks the promise that names stay stable.
- **The suggestion is part of the message and also its own field.** The text output needs it in the sentence, and
  `--json` keeps it apart so a script can apply it without parsing English.
- **A name is close when at most a third of its letters differ** (at least one), counting swapped neighbours as
  one edit and a case-only difference as one. A tie goes to the alphabetically first name. Anything further is no
  suggestion, since a far guess is worse than none (D5).
- **The core keeps its engine words and `cerita_tools` rewords them per check.** `StoryLinter` also checks JSON
  stories, where `meta_set`, `default_result` and `JUMP` are the right words. The tools change those to script
  words (`remember`, `default=`, `->`) by check name, so script authors never see JSON terms.
- **The story map is `lookup --list conversations`.** 10.5 asks for conversations in story order with chapter,
  title and where each leads, which is that list. A second command would print the same thing. On Seawall it is
  one line per conversation, 74 in all.

## CE-12 build

*2026-12-19. Calls made while building v1.*

- **The message test goes per check, not per message.** `messages_test.dart` has an example for every check name,
  with its exact message, and fails when a check has none. Going per message would mean listing every message
  template, and most are built from parts. Two checks have no example because a script can't cause them: `load`
  (the compiler only writes JSON that loads) and `choice` (the parser needs options). The core tests cover both.
- **A mistyped keyword is a `character` problem.** `chioce` on its own line reads as a speaker, so it is reported
  as "Unknown character or statement 'chioce'. Did you mean 'choice'?" when no speaker is close.
- **lookup counts `+x` as a set, not a read.** It does read the old value, but an author asking "who reads
  `trust`?" means conditions and text.
- **A channel member isn't a use of the speaker's default expression.** A spoken line with no `:expression` shows
  the first expression and counts as its use. A member only names the speaker.
- **lookup works on a story with errors.** It reads the parsed scripts, not the compiled story, so an agent can
  look up names while lint still reports problems.
- **Fixed a stray table row at the top of `specs/authoring-tools.md`.** A §6.1 row had ended up above the title.

## CE-12 measured after v1

*2026-12-19. [Benchmark results](../packages/cerita_tools/benchmark/agent/README.md#results).*

After v1, Claude Code and Codex each passed all 10 tasks on the first attempt, up from 9 of 10. That meets the
§5 target, so CE-12 v1 is done.

- **The task 06 fix came from the specification, not from lint.** The agents don't see lint on the first
  attempt. CE-12 added lint example output to the specification, and one example is the exact task 06 fix
  ("Add default.en=…"). Both agents wrote `default.en` from the start. Examples of real messages in the
  specification help, so they stay.
- **No run needed a fix round, so the new messages weren't tested on agents.** `messages_test.dart` holds them to
  the rules instead. The harder task set on Seawall (PRD §16) would test them, and it is still open.

## Animated sprites (CE-13)

*2026-12-19. Data schema §2, presentation modes §2.1, authoring toolkit §1.2.*

The Animated sprites idea went from `BACKLOG.md` to a built feature in one pass, on its own branch and worktree.
The PRD was written and built without a review round, so its decisions are Claude's calls and are open to change
before the branch is merged.

- **Frames are overlays on the sprite's canvas**, not replacement frames and not cropped patches. Eyes and mouth
  can move at once without a frame for every pair, and an artist exports them as layers with no offsets to get
  wrong.
- **`frames` is a map keyed by sprite file**, next to `sprites`, so `sprites` stays a plain list and nothing that
  reads it changes. In `profiles.yaml` an expression becomes a map only when it has frames.
- **The mouth follows the voice, and typing only when there's no voice to hear.** `AudioHelper.voiceSpeaker` says
  whose clip is playing and audible. A muted clip falls back to typing, so a mouth never moves in silence while the
  player could expect sound.
- **Reduced motion keeps blinks and mouths.** They move in place, like the fades that already stay.
- **No `animate` flag on `Poi`.** Save thumbnails and title screens build actors without frames, so they stay still
  by default. A title screen that wants a blinking cast passes the frames.
- **The mouth flaps like other VN engines'.** The first build picked a random mouth every 100 ms among several talk
  frames. The user judged it not good on the screenshots and asked to do what most VN engines do, so the mouth now
  steps through the sprite's own mouth and the talk frames in order and back, and one talk frame is
  enough. Ren'Py's lip flap recipe and Naninovel's layered characters work this way.
- **The demo art is made by a script**, not drawn. Miki's blink frames paint skin over her eyes with a lid line.
  Her one talk frame is her own mouth stretched down 1.45 times with the top lip in place and the inside shaded,
  after a hand-painted round mouth looked out of style. It shows the feature, and it would not pass as finished art.
- **Cost:** a full-canvas overlay decodes as big as its sprite. With three characters on stage and three frames
  each, the stage holds twelve sprite-sized images instead of three.
- **Revisit if** a device runs short of memory with Seawall-sized sprites (cropped overlays then), or if mouths
  moving through pauses in a clip look wrong (a mouth track per clip from the voice tool, PRD v2).
- **2026-12-19** We keep the overlays mounted so frame changes only update opacity. Mouths fade over 70 ms
  and hold open a little longer. The timing varies to break up the steady beat. Blinks fade over 40 ms and
  reopen more slowly so the lids no longer snap between poses.

## Idle motion for VN characters (CE-13)

*2026-12-19. Presentation modes §2.1, data schema §2, PRD D8.*

After the blink and lip flap demo, the user asked for a character that moves while still standing. A profile with
`breathe: true` now breathes and sways on the VN stage: the sprite stretches up from the feet by 0.8% about every
4 seconds and leans 0.3° each way about every 7, at a pace and phase of its own.

- **A transform, not art.** It works on any sprite, with no frames to draw.
- **Opt-in per character.** A robot or a statue shouldn't breathe. And an endless animation keeps a widget test from
  settling, so turning it on for every character would have broken Seawall's full-game test and changed every
  story at once. Wrong Number's Miki turns it on as the demo.
- **Stops with reduced motion.** Unlike a blink or a mouth, the whole body moves, which is the kind of motion the
  setting is for.
- **Revisit if** the motion reads as too faint or too strong on a phone. The two amounts are constants on `_Idle`
  in `poi.dart`, and a per-character amount is the next step if one size doesn't fit the cast.

### 2026-12-19. A motion map says what moves

`breathe: true` is gone. A profile now names a motion map, `motion: miki_motion.png`, and only what the map marks
moves: the shoulders rise with each breath, and the hair and the skirt drift, while the head and the legs stay still.

We tried two transforms of the whole sprite first: a tilt from the feet, then a bend in 16 horizontal strips that
lifted the head and swayed it more than the waist. The user judged both on recordings and said that isn't how a
standing person moves. What they wanted was the shoulders rising, and the hair and clothes drifting.

- **A map, not layers.** Hair and a skirt that move on their own would usually be cut into layers, but the hair
  hidden behind the jacket would then need painting. A map is one small, blurred image per character: red for hair,
  green for cloth, blue for the shoulders. The artist paints it over the sprite in any image editor. The catch is
  that what borders the hair moves a little with it, like the jacket edge beside it. At these amounts it reads as
  cloth.
- **A mesh, not strips.** Each image is drawn once as a 25 by 49 grid of triangles (`drawVertices`), and each corner
  moves as far as the map says. That is one draw per image where the strips took 16. It needs no shader, so it works
  on mobile and web alike.
- **One map for every expression.** The expressions of a character share a body, so one map covers the sprites and
  their frames, and they bend from one pose. A pose that differs a lot would need its own map. That waits until a
  cast needs it.
- **Amounts.** The shoulders rise 0.8% of the sprite height about every 4 seconds. The hair drifts up to 2.2% about
  every 5 seconds and the hem 0.6% about every 6, with the tips trailing the roots like a wave. The user asked for
  more hair and a bit more shoulder after the first recording, which had 1% and 0.6%.
- **Opt-in still.** No map, an unreadable map and reduced motion all keep the character still, and `lint` reports a
  missing map at its `profiles.yaml` line.

### 2026-12-19. A pose can have its own motion map

The user asked for this right after the motion map landed, so it didn't wait for a cast that needs it. An expression
can now name its own map, and the profile's map serves every expression without one.

- **In the `frames` entry, not a new map.** A sprite's `frames` entry already holds what animates that pose, so
  `motion` sits next to `blink` and `talk` there, and an entry can hold only a map. In `profiles.yaml` the expression
  map takes `motion` beside `sprite`, `blink` and `talk`. A separate `motions` map keyed by sprite would have been a
  third list to keep in step with `sprites`.
- **Each image keeps its pose's map.** The map travels with the sprite on screen, like its frames, so in an
  expression change the pose fading out still bends by its own map while the new one fades in by its own.
- **The clock stops in a pose without a map.** Every character on a stage that allows motion now has the idle
  wrapper, so a change between a pose with a map and one without keeps the character's blink and fade state. Its
  clock runs only while the pose on stage has a map, so a story with no maps, like Seawall, still settles in tests.
- **The demo keeps one map.** Miki's three expressions share a pose, so one map is right for her. Tests cover the
  per-pose case instead of a made-up second map.

## CE-14 is phone apps, opened by the story

*2026-12-19. PRD [CE-14](../specs/backlog/14-phone-apps.md).*

"More phone apps" moved from Ideas to a PRD. Seawall fakes three: Bima's email and Sekar's last post are pictures
of a screen, in Indonesian only, and her notes app is a chat thread. The author chose:

- **All three apps in v1:** email inbox, social feed and notes. They share one shape, a list and one opened
  item, and Seawall has a use for each.
- **The story opens an app,** like a chat or a call, and the in-game menu reopens what was shown. Free browsing
  from a home screen changes how a story flows, so it waits for a story that needs it.
- **Seawall moves its three stand-ins into the apps** as the proof, the way CE-10 needed a real app.

CE-13 is taken by animated sprites on its own branch, so phone apps are CE-14.

## CE-14 design and build

*2026-12-19. PRD [CE-14](../specs/backlog/14-phone-apps.md), design in [presentation modes](../specs/presentation-modes.md#13-phone-apps-mail-feed-and-notes-scenes-ce-14).*

The author approved the PRD with the recommended answers: the gallery drops the email screenshot, the story opens
the feed for the prologue post, and unread marks carry over between scenes. Calls made while building it:

- **App state is rebuilt from the transcript.** Save, load, rollback and a language switch then work with no new
  save data. The transcript gained `owner` so Sekar's notes stay apart from Raka's apps.
- **A line in an app waits for a tap.** Narration and plain text show as a card over the tray. Mail and posts
  move on by themselves at the media pause. Reading a forwarded email on a timer felt rushed.
- **Phone is a list row in the menu, not a big button.** Five big buttons don't fit at 360 wide with large text.
- **The teaser art is cropped from the old screenshot.** The feed draws the post around it now. The Indonesian
  title stays on the art in both locales, as a podcast cover would.
- **Notes titles are short and lowercase** ("ep 12. whose sea"), the way Sekar writes.
- **The notebook photo entry only shows when the clue was found.** Its "Last Monday" header goes with it, so
  the false branch has no empty entry.
- **A `.cerita` text field may hold `_`,** so `image_title id:` parses. A custom step label still can't, so a
  typo in a field name isn't read as a label.
- **`photo_bima_email` is gone.** The email is real text now. `specs/last-seen-m3.md` still lists it, as the M3
  production list it was.
- **With nothing opened, a reply answers the newest item.** The feed already put it under the newest post. A
  review found a choice in the inbox before any `open mail` showed nowhere, so mail does the same now.
