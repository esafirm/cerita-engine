# Authoring Tools Specification

Tools for writers working on a story: a linter that finds mistakes before a player does, a graph of how the story flows, a developer panel inside the running story, and route coverage, which checks that every ending can be reached.

These tools work on story JSON. Stories written as `.cerita` scripts go through the [story authoring toolkit](authoring-toolkit.md) (`cerita_tools`), which compiles them and runs this linter on the result, reporting each issue at its script line.

---

## 1. Story Linter (`StoryLinter`)

Reads every conversation through an `EngineLoader` and reports issues. Pure Dart, so it runs in the CLI (§3), in tests and in the developer panel (§4).

Each issue has a severity, the conversation file, the item index (when it belongs to an item), the part of the item
it's about (when it names one: `choices[2]`, `branches[0]`, `fallback_target`, `effects[1]`, `actions[0]`, or nested
like `choices[2].effects[0]`) and a message:

```text
error   cvn_day2.json #14 choices[1].target  Target 'ending_tru' doesn't exist. Did you mean 'ending_true'?
warning index.json #9      Variable 'curiousity' is read but never set. Did you mean 'curiosity'?
```

Each issue also has a check name (§1.5) and, for a name that doesn't exist, a suggestion.

### 1.1 Errors
The story breaks or behaves wrongly when it gets there.

| Check | Example |
| :--- | :--- |
| A file fails to load | Bad JSON, an unknown item `type`, a `CUSTOM` item without `custom`, an unknown `STAGE` action or transition. |
| A `target` points nowhere | `"day3"` without `cvn_day3.json`, `"#hub"` without an item with `"id": "hub"`. Covers `CHOICE`, `BRANCH` (and `fallback_target`), `JUMP` and `CALL`, and `CUSTOM` outcomes and `fallback`. |
| Unknown character | `profile` / `show` with an id missing from `profiles.json`. |
| Missing sprite | `"123aaa:5"` when the profile has 3 sprites. |
| Bad expression | A `condition`, branch condition or effect `expr` that doesn't parse, or calls an unknown function. |
| Duplicate label | Two items with the same `id` in one conversation. |
| Empty choice | A `CHOICE` without options, or a `default_choice` that isn't one of them. |
| Chat without a thread | A `CHAT` scene without `channel_id`. |
| Missing file | A background, sprite, avatar, music, ambience, sound, voice, media or clue image file that isn't there. Only checked when the linter is told which files exist. A voice clip or voice note passes with its shared file (`vo.mp3`) or with one for every story locale (`vo.id.mp3`, `vo.en.mp3`), the files the player tries (data schema §7.4). |
| Bad `clues.json` | A clue without `id` or `title`, an `id` that isn't `[a-zA-Z0-9_]+`, or two clues with the same `id`. |
| Undeclared clue | A `clue_<x>` variable read or set, or an evidence response for clue `x`, when `x` isn't in `clues.json`. The `clue_` variables are only checked in stories that have a `clues.json`. |
| Bad evidence question | No `responses`, two responses for one clue, `choices` or `default_choice` on it, or negative `retries`. |
| Evidence question without an answer | No clue with a response is awarded before the question can be reached (see below). |
| Bad credits | `credits.json` doesn't load (a section without `title`, a person without `name`, an asset without `title`, `author`, `source` or `license`), or its `roll_after` names an `ending_id` no `ENDING` has. |
| Undeclared custom step | A `CUSTOM` step whose `custom` name isn't in the names the linter is given: `--custom` or `cerita.yaml` `custom_steps` in the CLI, the registered names in the developer Check (§4). None given means every `CUSTOM` step is reported. |
| Bad custom step | Two outcomes with the same `value`, a sample equal to an outcome `value`, an outcome `value`, sample or `default_result` that isn't a string, number or boolean, a `default_result` that is neither an outcome `value` nor a sample, a `persistent.*` or `meta.*` `variable`, a `variable` with no outcome and no sample, or `outcomes`, `fallback`, `samples` or `default_result` on a step without a `variable`. Values match by value and type, so `"1"` and `1` aren't duplicates. |

### 1.2 Warnings
Probably a mistake, but the story still runs.

| Check | Example |
| :--- | :--- |
| Unknown text tag | `{shaek}` is shown as written. An escaped `{{b}` is not reported. Checked in every text field, a custom step's labels and replies included. |
| Variable read but never set | A condition, `expr` or `{{VAR}}` uses a variable that no effect, `CHOICE`, `INPUT` or `CUSTOM` step sets. Usually a typo. |
| Variable set but never read | Nothing reads it, so it has no effect. A `CHOICE`, evidence question or `CUSTOM` step's own `variable` isn't reported: it names the question for route tests, the developer panel and saves. |
| Unreachable conversation | No `target` from `index.json` leads to it, directly or through other conversations. |
| Dead items | Items right after a `JUMP` or `RETURN` without a condition, that no label leads to. |
| Unknown chat thread | A `channel_id` that `channels.json` doesn't list (when the file exists). |
| Clue never awarded | A clue in `clues.json` that no effect sets. Clue variables are not reported as "set but never read": the board reads them. |
| Custom step without a fallback | A `CUSTOM` step with an outcome that has a `target`, and no `fallback`: a result that matches none carries on after the step, which is rarely meant. When no outcome has a `target`, every result carries on after the step anyway, so it isn't reported. |
| Story stops | A conversation entered by a target (or `index`) can run out of items with no `ENDING`, `JUMP`, `RETURN` or `BRANCH` fallback after its last entry point (its start, or a label a target uses). The engine then ends the story without an ending. Reported at the last item. Conversations only reached through `CALL` return to their caller instead and aren't checked. A `CHOICE` leads on when every option has a target and one of them has no condition and isn't `once`. An evidence question (`"source": "clues"`) leads on when every response and its `fallback` (and `timeout`, if given) have a target. A `CUSTOM` step with a `variable` leads on when every outcome and its `fallback` have a target. One without a `variable` always carries on. Conditions aren't evaluated. |
| Reply sent twice | In a `CHAT` scene, the first item the player sees after an option that isn't `silent` is a player `TEXT` line in the same thread. A `CUSTOM` outcome or `fallback` with a `reply` counts as such an option. The option is sent as the player's message and then the scripted line repeats it. Warning, reported at the option. See §1.4 for how the linter follows the story after the pick. |

### 1.3 Clues awardable before an evidence question

An evidence question needs at least one clue with a response on the board when it is asked (PRD CE-06). The
linter checks it per question with the story graph (§2), approximating "before" as:

- an award earlier in the same conversation (a lower item index, in item or choice effects), or
- an award in any conversation that can reach the question's conversation through targets, in a
  conversation those `CALL`, or in one the question's conversation `CALL`s before the question.

It doesn't follow conditions, so a clue awarded on another branch of the same day still counts. A full
path check needs the automated playthroughs of the story authoring toolkit (CE-02).

### 1.4 What plays after a chat option

For "Reply sent twice" the linter plays the story forward from each option that isn't `silent`, without a
player:

- **What it knows.** The pick stores the option's `value` in the `CHOICE` variable (its text when it has no
  `value`), then runs the option's effects. A custom outcome stores its `value` in the step's variable. A `fallback` leaves the variable unknown, since any undeclared result can lead there. These are the only values it knows. Effects that need anything
  else, and `random()`, make their variable unknown.
- **Conditions.** An item whose condition is false with these values is skipped, like the engine skips it. A
  condition that reads an unknown variable might go either way, so the linter stops there and reports nothing.
  A player line that only might play isn't reported.
- **Items nobody sees.** `SET`, `STAGE` and `WAIT` are walked past, with their effects. A `WAIT` notification
  isn't a chat message, so it doesn't count either.
- **Targets.** It follows the option's target, `JUMP`, `CALL`, `RETURN` and `BRANCH` (when its conditions
  are known), to `#label`, `conv` or `conv#label`. A conversation with another scene or chat thread stops the
  walk: the line isn't next to the reply there.
- **The first item the player sees** decides it: a player `TEXT` is reported, anything else isn't.

A conversation without a `scene` keeps the one it is entered from. It is checked as a chat when every
conversation whose targets lead to it plays in the same chat thread. A conversation entered from different
scenes, or from nowhere, isn't checked. Coming back from a `CALL` isn't followed for this.

### 1.5 Check names and suggestions (CE-12)

Every issue names the check that found it (`LintIssue.check`), so a tool or an agent can tell problems apart
without reading the message. The names are stable: a check can be added, but a name is never changed or reused.
`LintChecks.all` lists them.

| Check | Issues |
| :--- | :--- |
| `load` | A file or `credits.json` fails to load |
| `asset` | A missing file |
| `character` | An unknown character, a sprite the profile doesn't have, a thread member or owner that isn't a character |
| `target` | A target that points nowhere, or at a label its conversation doesn't have |
| `label` | Two items with one `id` in a conversation |
| `condition` | A condition or `expr` that doesn't parse |
| `text-tag` | An unknown text tag |
| `unset-variable` | A variable read but never set, a fact read but never remembered |
| `unread-variable` | A variable set but never read |
| `memory` | A read-only `meta.*` variable set, an unknown memory variable |
| `ending` | A `meta.ending.<id>` or `roll_after` with no `ENDING` of that id |
| `choice` | A `CHOICE` without options, a `default_choice` that isn't one |
| `chat-thread` | A `CHAT` scene without a thread, or with one `channels.json` doesn't list |
| `clue` | A bad or duplicate clue id, an undeclared clue, a clue never awarded |
| `evidence` | A bad evidence question, or one no clue can answer |
| `custom-step` | An unregistered or bad custom step, or one without a fallback |
| `double-reply` | A reply sent twice |
| `unreachable-item` | Items after a `JUMP`, `RETURN` or `BRANCH` fallback that nothing reaches |
| `unreachable-conversation` | A conversation no target leads to |
| `story-stops` | A conversation where the story can run out of items |

**Suggestions.** An issue about a name that doesn't exist names the closest one that does, in
`LintIssue.suggestion` and at the end of its message: "Did you mean 'd3_boat'?". Each kind of name is compared
with the names of its own kind:

| Name | Compared with |
| :--- | :--- |
| Target `conv` | Conversation keys. For `conv#label`, the suggestion keeps the label when that conversation has it |
| Label in `conv#label` or `#label` | The labels of the target's conversation. The suggestion is the whole target, as written |
| Character | Profile ids |
| Chat thread | Thread ids in `channels.json` |
| Clue | Clue ids in `clues.json` |
| Custom step | The registered names |
| Variable read but never set | Variables that are set. A fact (`meta.flag.<name>`) is compared with remembered facts |
| `meta.ending.<id>`, `roll_after` | `ending_id`s |
| Text tag | The tags the engine knows |

A name is close when it is at most a third of its length away (at least 1) in edits: one letter added, removed,
changed, or two neighbours swapped. A different case counts as one edit. The nearest wins, and a tie goes to the
first in alphabetical order. Nothing close means no suggestion (CE-12 D5). `closestName` in cerita_core does it, so
`cerita_tools` suggests the same way for the names only scripts have.

---

## 2. Story Graph (`StoryGraph`)

The conversations and the `target`s between them, built from the same files. `toMermaid()` renders a [Mermaid](https://mermaid.js.org) flowchart: one node per conversation (labelled with its chapter and title, endings marked), one edge per target labelled with the choice text or branch condition. A `CUSTOM` outcome's edge is labelled with its `reply`, else its `value`, and its `fallback` like a branch fallback. `CALL` edges are dashed.

```mermaid
flowchart TD
    index["Prologue · A Quiet Evening"]
    day1["Day 1 · Unknown Number"]
    index -->|"Yeah, let me look."| day1
    index -.->|CALL| shared
```

### 2.1 Route Map (`RouteMap`)

The chapter-level view of the same graph, for the Chapters flowchart (presentation modes §4, CE-07).
`RouteMap(graph)` keeps only checkpoints and endings:

- **Nodes**: every conversation with `"checkpoint": true`, and every `ending_id`. A conversation that isn't a
  checkpoint (a call scene, a shared subroutine, an ending scene) is folded into the checkpoint that leads to it.
- **Edges**: a checkpoint leads to the checkpoints and endings it can reach through targets of any kind without
  passing another checkpoint. Conditions aren't evaluated, so every possible branch is drawn.
- **Roots**: `index` when it's a checkpoint, else the first checkpoints and endings reachable from it.
  Checkpoints no route reaches are left out (the linter warns about them).
- **Layers**: each node sits one row below the lowest node leading to it. Edges that go back to an earlier node
  (a route that loops) are kept for reachability but not drawn. Within a row, nodes follow the order of the nodes
  above them, then story order.
- `endingsAfter(node)` is every ending reachable from a node, for "1 of 3 endings found". `branches` tells whether
  any node leads to two or more nodes.

---

## 3. Command Line

`cerita_core` ships a `cerita` command that reads a story folder from disk:

```bash
dart run cerita_core:cerita lint example/assets/story
dart run cerita_core:cerita graph example/assets/story > story.mmd
```

- The story folder holds `index.json`, `profiles.json`, `channels.json`, the `cvn_*.json` files and the `bg/`, `sprites/`, `music/` and `media/` folders (data schema §1), so missing files are checked too.
- `lint` prints the issues and exits with `1` when there are errors, so CI can run it. `--strict` also fails on warnings. `--custom=lock_screen,map` names the custom steps the app registers (§1.1), since the CLI can't see the app. The flag can be repeated.
- `make lint-story` lints the demo story. It passes `--custom=lock_screen` for the demo's lock screen.
- For a story written as scripts, use `dart run cerita_tools lint <story>` instead. It runs the same linter on the compiled story plus the script checks ([authoring toolkit §3.1](authoring-toolkit.md#31-lint)).
- `coverage` plays every route and reports what no route reaches (§6).

---

## 4. Developer Panel

Opened from the in-game menu when `StorySetup.developer` is true (the demo turns it on in debug builds) or the player setting `developer_tools` is on (§5, engine and state §5). Never shown to players otherwise.

- **Variables**: every playthrough and `persistent.*` variable with its value. Values can be edited or added (numbers, `true` / `false`, or text), and take effect right away. Remembered facts (`meta.flag.*`) are listed too, read-only, since only the `meta_set` effect can remember one.
- **Jump**: every conversation and its labels. Picking one continues the story there, keeping the variables.
- **Check**: runs the linter (§1) on the bundled story, including missing assets. Custom step names are checked against the ones `StorySetup.customSteps` registers, not against `cerita.yaml` or `--custom`, which the app doesn't read.
- **Reload story**: reads the story files again and continues at the same conversation and item. A Flutter hot reload (`r` in `flutter run`) does it automatically, so edits to the JSON show up without restarting the story. If items were added or removed above the current one, the story continues at the same position, which may be another item.

## 5. Admin Tools

For testers and reviewers on a release build, where the developer panel is off. A story opens them through
`AdminGate`, which wraps any widget and shows the `AdminSheet` after seven quick taps on it (each within 600 ms of
the last, like the build number tap behind Android's developer options). Nothing on screen says it is there. Last
Seen puts the gate on the title screen's logo.

- **Unlock everything** (`StoryUnlocker.unlockAll`): every gallery item (`MEDIA` with an `unlock_id`), every ending
  and every music track is added to the meta-state, and every checkpoint to the chapter list. Progress already
  there stays, including a chapter's own snapshot.
- **Chapters** need the variables of a real playthrough, or the story after them misses its clues and flags. So
  the unlocker plays the story headlessly, once per policy, and keeps the first snapshot each run takes at each
  checkpoint:

  | Policy | Choices | Evidence |
  | :--- | :--- | :--- |
  | `defaults` | A timed choice's timeout option, else the first | The first response |
  | `defaultsLast` | A timed choice's timeout option, else the last | The first response |
  | `first` | The first option | The first response |
  | `last` | The last option | The last response |

  Inputs get their `default_value`, or nothing, so a puzzle goes through its wrong answers until its own hints
  solve it. A custom step gets its `default_result`, or finishes with no result when it has no `variable`. A step with
  a `variable` and no `default_result` stops that run there, and the report names it with the chapters no run
  reached (`UnlockReport.stops`). A run stops at an ending or after 5,000 items. A chapter no run reaches is unlocked with no variables
  and named in the report. The runs keep a meta-state of their own, so what they read, choose or remember never
  reaches the player's: read-skip, choice marks and `meta.flag.*` stay as the player left them.
- **Developer tools**: a switch for the `developer_tools` player setting, which adds the developer panel (§4) to
  the in-game menu in any build. It persists like the other settings.

There is no "lock again". Unlocking is meant for test devices, whose progress can be cleared with the app data.

---

## 6. Route coverage

*Backlog CE-09. Design notes, measured on a prototype on 2026-12-13.* Coverage plays a story headlessly through
every decision and reports, for each ending, clue and story-awarded gallery item, whether a route reaches it. It
plays the real engine (PRD D2) and merges points whose futures can't differ (D3). The numbers in §6.8 come from a
prototype outside the repo that forks a copy of the engine.

### 6.1 Commands and API

- `dart run cerita_core:cerita coverage <story>` for JSON stories. `dart run cerita_tools coverage <story>` for
  script stories: it compiles them first and names script lines in the report.
- Both call `RouteCoverage(loader, options).run()`, which returns a `CoverageReport`. A story's tests call it too,
  from `package:cerita_core/coverage.dart`. That library needs the Dart VM, so `cerita_core.dart` doesn't export it.
- `replayRoute(loader, route)` plays a reported route from New game and returns where it ends: at an ending, where
  the story stops, or at the first prompt after the route's last decision. A route to a clue or gallery item ends
  that way.
- Flags:

  | Flag | Default | Meaning |
  | :--- | :--- | :--- |
  | `--runs` | 3 | Most runs in a chain (D4). Memory earned in the last run allowed starts no further run |
  | `--max-states` | 5,000,000 | State cap. Reaching it makes what is left undetermined. The report then names the variables with the most values seen in every 16th new point (PRD §14), since they keep points apart |
  | `--random-limit` | 12 | Most values tried for one `random()` roll. A wider roll is sampled |
  | `--locale` | the story's source language | The language `default_value` and choice values are read in |
  | `--strict` | off | Exit code `1` on what PRD D6 lists |
  | `--quick` | off | Stops once every ending, clue and story-awarded gallery item is reached (PRD 10.4, §6.6) |
  | `--routes <dir>` | none | Writes one route test per reached item, in `<dir>/coverage_routes_test.dart`. Each replays from the JSON story. `cerita_tools` needs `out` in `cerita.yaml` for it |
  | `--json` | off | The report as JSON instead of text |

### 6.2 Forking a playthrough

`RealFsseEngine.fork()` returns an engine that plays on from the same point without touching the original.

- The copy shares what the engine loaded (conversations, profiles, channels, clues) and the loader. It copies the
  variables, position, scene, call stack, `once` choices used, evidence retries, stage, a pending `CHOICE` or
  `INPUT`, and the meta-state's memory (gallery, endings, facts, `persistent.*`).
- `RealFsseEngine.headless` keeps no transcript, no rollback frames and no read lines. It marks no choice as
  chosen in the meta-state and writes no debug log. Coverage and the admin unlocker set it. A headless fork
  copies no history.
- A fork has no storage, listener, observers or playthrough id, so it saves nothing and fires no story events.
- `RealFsseEngine.tracer` tells coverage each item played or skipped, the branch route taken, the option picked
  and the evidence outcome. That is how it knows what was reached.
- Coverage forks at a decision with the prompt still pending and answers each copy with
  `next(prevResult: answer)`. Nothing is replayed from a save slot.
- Measured on Seawall, a fork costs about a third of a save slot restored into a new engine (§6.8).

### 6.3 `random()`

The engine draws `random()` rolls from `RollLog`. Coverage gives it a scripted source.

- Each answer is played from the decision's fork with a script of rolls, empty at first. A roll past the script
  gets `0`, and the source records its range.
- After the step, each other value of each new roll is queued as another play from the same fork, with the script
  extended. So a roll is never forked inside a step, and the decision's fork is the only copy kept.
- A range wider than `--random-limit` is sampled at evenly spaced values. Everything that depends on it stays
  undetermined (PRD D5).

### 6.4 Hanging up

Coverage hangs up with `RealFsseEngine.hangUp()` (engine and state §8.2) wherever PRD 10.1 says End or Decline
shows: in a `CALL` scene with a `hangup` target, at each line and during a `WAIT`, but not at a prompt or in a
silent chain. Each such line is one more decision point with two answers, carry on or hang up. Seawall and Wrong
Number have no `hangup` targets, so this cost isn't measured. A story with long calls adds a decision per line, and
D3 merges them like any other point.

### 6.5 What two points share (D3)

A static pass over the story's items runs before the search. For each item it works out what the story can still
tell apart from there. The key of a point is its position, its call stack, and the value class of each variable
that pass keeps.

- **The graph.** Each item has edges to what can follow it: the next item, jump and branch targets, each option
  and evidence outcome, and itself for an evidence question asked again. Each edge has the effects applied on it and
  the conditions that hold on it. A `RETURN` has an edge to after every `CALL`, which keeps more than needed but
  never less.
- **What counts as a read.** A condition counts when it decides a route, an effect or a reward: on a `CHOICE`,
  option, `BRANCH`, `JUMP`, `SET`, `INPUT`, evidence question, `ENDING`, an item with effects, or a `MEDIA` or `STAGE`
  item that awards a gallery item. A plain line's condition only picks which text shows, so it doesn't count. An
  effect's `expr` reads its variables.
- **Variables.** A variable no later read uses before it is set again is left out. A variable compared only as
  `var op number` keeps its cut points: `>= 10` is a cut at 10, and an `add 3` on the way moves it to 7. Two values
  between the same cuts are the same. Unset counts as `0`, as the evaluator compares it. Anything else is compared
  exactly.
- **Ranges.** A forward pass works out the lowest and highest value each counter can have at each item, narrowed
  by the `var op number` conditions on each edge. A cut no value can fall on either side of is dropped. This is what
  lets a loop that adds to a counter, like a passcode that counts wrong tries, settle on a few classes.
- **Loops.** A counter whose cuts keep moving inside a loop, after 100 rounds, is compared exactly.
- **Evidence.** A question reads each answering clue, and only whether any other clue is found. If the story later
  compares the question's variable with a clue that doesn't answer it, every clue counts and each is presented (PRD
  10.1).
- **Other state.** A `once` option used, the retries left on an evidence question, and `meta.flag.*`,
  `meta.ending.*` and `persistent.*` count only where a read ahead uses them.

### 6.6 The search

- **Depth first.** Each run explores depth first. Its open points stay few (under 64 for one run on Seawall), so
  memory goes to the set of points seen.
- **Later runs start right away.** After each step, coverage checks the memory the story reads (D4). Memory not
  tried yet starts a New game with it as soon as it is earned, unless that run would pass `--runs`.
- **Runs take turns,** one decision each, so a later run doesn't wait for the run before it to finish.
- **New ground first.** A point whose route delivered an item no route had delivered yet is explored before the
  others of its run. This is PRD D2's order: it needs no goals picked by hand.
- **One set of points for all runs.** A point's key also holds the memory the story reads, so two runs share a
  point only when their memory is the same too. The set keeps the earliest run that explored each point. An
  earlier run reaching a point again explores it again, since only it can start runs from what lies ahead.
- **Keys are stored as 128-bit hashes.** Full keys average 259 characters on Seawall, about 1 GB for the full
  search. At this size the chance of two keys sharing a hash is far below one in a billion.
- **Answers tried.** Every option that shows. A timed choice's timeout picks one of its options, so it adds no
  answer. For evidence: each answering clue found, one other clue found, and the timeout if there is one. For input: PRD 10.3. For a custom step: each outcome `value` and each sample, in story order, or no
  result when it has no `variable` (PRD 10.6). A fallback with no sample leaves the fallback and what it leads to
  undetermined. A result the story compares with an undeclared value or another variable, or that an effect copies,
  leaves everything after the step undetermined, as for an input.
- **Stopping early with `--quick`.** After each step coverage checks whether every ending, clue and story-awarded
  gallery item the story defines has been reached. When all are, the search stops and the report marks it as
  stopped early: no verdict for options, branch routes or stops. When one is never reached the search finishes as
  usual, so its verdict is a full search's.

### 6.7 Report

- **Routes.** Each open point keeps a link to the point it came from and the answer given there, so the route to
  something reached is rebuilt only when it is first reached. A route from a later run starts with the route that
  earned its memory, up to that point, then a New game.
- **Verdicts** are D5's. Unreachable needs the search to have finished with no limit hit, nothing sampled and no
  memory left untried.
- **What was never reached** also lists options, branch routes and conditional jumps no route took (PRD 10.2).
  For each, the report gives the condition and, for each variable in it, the values that variable had there.
  When a branch route's condition held but a route above it was taken every time, it says that instead. A
  fallback never taken always reads that way. On Seawall this finds two dead routes at `d7n_cold#13`: whenever
  `bima_confessed` is true there, a route above `d7_low_tide` is taken too.

### 6.8 Measurements

Seawall on a laptop, one Dart process, from New game with no memory. "Points" are the merged decision points
explored.

| Search | Points | Time | Result |
| :--- | :--- | :--- | :--- |
| Save slots, exact values, breadth first | stopped at 300,000 | 2m37s | No ending |
| Forks, exact values, breadth first | stopped at 60,000 | 9.5s | No ending |
| Forks, §6.5 merging, one run | 137,390, finished | 59s | The 8 endings one run reaches |
| Forks, §6.5 merging, up to 3 runs (§6.6) | 1,899,256, finished | 20m17s to 22m25s | All 10 endings, 24 clues and 19 gallery items, from 26 starting memories, peak 349 MB |
| The same, with the secret-ending option given `trust_bima >= 99` | 1,899,256, finished | 21m26s | 9 endings. No starting memory was left untried, so the secret ending is unreachable |
| Built (`RouteCoverage`), `--quick` | 178,192, stopped early | 58s to 1m02s | All 10 endings at 1.3 to 1.6 seconds, everything else at 58s to 1m01s |
| Built, full search | 1,899,256, finished | 10m12s to 11m30s | All 10 endings, 24 clues and 19 gallery items, from 26 starting memories in 37 runs |
| Built, the blocked copy above | 1,899,256, finished | 11m5s to 11m14s | 9 endings. The secret ending is unreachable, blocked at `d6h_sekar#24` option 0 |

- **Finding routes.** The 8 one-run endings came within 1.3 seconds, the true ending (run 2) at 1.6 seconds and
  the secret ending (run 3) at 3.5 to 4.0 seconds. That meets PRD §5's target for finding routes.
- **Everything reached.** Every ending, clue and gallery item was reached at 1m26s with new ground first, and at
  2m41s without it. That is how long `--quick` takes on Seawall. The last two (`photo_cctv_still` and the notebook page) take the longest.
- `--quick` saves nothing when something is unreachable: the blocked copy above still runs the full 21 minutes.
- **The build** (2026-12-14, `test/seawall_coverage_test.dart`, tagged `seawall`) explores the same 1,899,256
  points as the prototype in about half the time, after the engine's found-clue check got cheaper. Every reported
  route replays to its ending. The secret ending's route quits run 1 after `d6n_night#15` with three of the four
  `heard_unsent_*` flags and finishes on run 2, since the story reads `meta.flag.*` as soon as it is set. There are
  37 runs for 26 starting memories: a memory found again on a shorter chain starts one more run (§6.6).
- Wrong Number: 40 points, all 4 endings, under a second.
- Most points left come from Seawall's trust counters. Different options add and subtract different amounts, so at
  most points nearly every value of `trust_dinda` can still land on either side of its `>= 10` check. Merging can't
  remove that and stay sound.
- Each merge rule was checked by taking random routes to an ending and replaying the rest of each route from the
  search's own copy of every point on it. Each reached the same ending.

### 6.9 Not in v1

- A search aimed at a named goal, like Sol's probe for the true ending. New ground first finds every ending on
  Seawall in 4 seconds (§6.8). It comes back if a story's endings are found late.
- Several isolates. Runs could be shared out across cores, but they would no longer share their set of points.
