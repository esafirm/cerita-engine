# PRD: Custom item types (CE-11)

## 1. Document information

| | |
| :--- | :--- |
| **Status** | Approved after three review rounds (see the decisions log) |
| **Author** | Esa Firman |
| **Last updated** | 2026-12-12 |
| **Type** | Lean PRD (product scope only) |
| **Priority** | Should. No story milestone: the next story with a mechanic of its own is the first user |
| **Related features** | Conversation item types (data schema §4), `.cerita` statements (authoring toolkit §2.2), story linter, `stats`, rollback, saves, skins, developer panel, Route coverage (CE-09), Story observer (CE-10) |

## 2. Executive summary

A story can use a step the engine doesn't have: a phone lock screen, a map to pick a place on, a photo to search,
a small minigame. The app registers a widget for it under a name, and the story uses it like any other item. The
step asks the player something, stores the result in a variable, and leads on to where that result says.

Every custom step has the same outer shape, written in the story, so the linter, the route graph, `stats`,
coverage (CE-09), saves and rollback understand it without the app's code. Only the widget is the app's own.

## 3. Problem & opportunity

**Context.** The engine has 13 item types, and the list is closed: an item with any other `type` stops the
story with an error. Every mechanic a story has needed so far went into the engine: evidence questions (CE-06)
for Seawall, digits and lengths on `INPUT` for a passcode.

**The gap.**
- A story-specific mechanic means a change to `cerita_core`, `cerita_flutter`, `cerita_tools`, the linter and
  the specs, even when no other story will use it.
- An integrating developer can restyle every screen through a skin but can't add a step.
- Puzzles built from `INPUT` and `CHOICE` stand in for what the story wants to show, like typing a PIN where the
  scene is a lock screen.

**Why now.** Both stories are done, so the item set has settled. The next story will bring its own mechanic,
and it should be able to without forking the engine.

## 4. Goals & objectives

- **Integrating developer:** add a step with a widget and a registration, in the app, without changing the engine.
- **Story author:** write the step in JSON or `.cerita` and get the same checks as built-in items.
- **Engine:** stop growing an item type per story.

## 5. Success metrics

| Type | Metric |
| :--- | :--- |
| **Primary** | Wrong Number's Day 2 passcode prompt can be rebuilt as a custom lock screen in the demo app with no change to any package. It stores `PASSCODE` as a string, so the lines and branches after it play as today for `2019` and for a wrong code. A blank answer, stored as `????` today, can't be given on a four-digit lock screen. It played what a wrong code plays, so no route is lost |
| **Primary** | The linter reports a missing target in a custom step's outcome, as it does for a choice, and the route graph and admin unlocker follow its outcomes |
| **Guardrail** | A save made at a custom step loads, and rollback across one in a VN scene works, like a choice |
| **Guardrail** | A step name the story's configuration doesn't declare fails CLI lint. A name the story uses that the app didn't register fails the developer Check. At runtime the step is never skipped (D7) |
| **Guardrail** | The value a step stores is never in a CE-10 event, and never shown in the backlog unless the story says what to show |

### Counter-metrics
- Moving built-in items to the custom mechanism. `CHOICE`, `INPUT` and the others stay built in.

## 6. Non-goals

- ❌ Custom stage actions, effects or condition functions. Steps only, for v1.
- ❌ Loading code from the story's files. Steps are registered by the app in Dart. A story's files hold data only.
- ❌ Saving a step's own state halfway. A load or rollback at a custom step starts it again.
- ❌ Rollback in chat and call scenes. Custom steps follow the scene's rules, like choices (dropped on 2026-12-12).
- ❌ Steps that show without asking. v2 (§15).

## 7. Key product decisions

| # | Decision | Chosen | Why / alternatives |
| :--- | :--- | :--- | :--- |
| D1 | Item shape | One built-in `CUSTOM` type with a `custom` name and shared fields (10.1). The engine reads it without the app's registration, so saves, transcripts and rollback restore it like any item | A new `type` per step would leave the linter, graph and coverage blind to its targets, and saves would need the app to read them back |
| D2 | What the app registers | A name and a widget, in `StorySetup` | Everything the tools need is in the story (D1). The registration is only how it looks |
| D3 | Results | A string, number or boolean, stored in `variable` like a choice's `value`. Matching is by value and type, so `"0530"` and `530` differ. The first outcome whose `value` matches plays, else `fallback`, else the story carries on | Matches how choices and branches already lead on |
| D4 | What tools answer | Story data, never guessed. The story declares the outcome values, and in `samples` examples of results that match no outcome. Samples are examples, not a full list: a lock screen accepts any four-digit code and declares one or two wrong ones. A debug build reports a result that isn't a string, number or boolean. The admin unlocker uses `default_result`. With none, that unlocker run stops at the step, and the report names the step for each chapter it left unplayed | Picking the first outcome could unlock a success the widget never gives. A wrong answer needs a real example to explore the fallback |
| D5 | Text | `params` hold settings only: never localized, interpolated or shown as written. Text the widget shows goes in `text` and in named `labels`, which are localized, interpolated and linted like every other player-visible field | A free map can't be told apart from a locale map (`id` is Indonesian), and lint can't check translations it can't find |
| D6 | What the player sees afterwards | Nothing by default. An outcome can give a `reply`, shown as the player's line in the backlog and the chat thread, like a picked option's text. The stored result itself is never shown | A raw `true` or `0530` reads badly as a reply, and the result may be personal |
| D7 | Unregistered step | The CLI lint checks names against the ones the story declares: `cerita.yaml` for script stories, a `--custom` flag for JSON stories. None declared means any `CUSTOM` item fails lint. Only the developer Check, in the app, sees what `StorySetup` registered, and it reports any name the story uses that the app didn't register. It doesn't read `cerita.yaml` or `--custom`. At runtime, meeting an unregistered step stops the story with that error rather than skipping it | The CLI can't see the app's code. Skipping a puzzle breaks the story worse than stopping. Scanning every conversation at each launch would slow the start |
| D8 | `.cerita` statement | `custom <name> [<VARIABLE>]`. `by=`, `label=`, `default=` and `sample=` are the step's own attributes, and any other `key=value` goes into `params`. Text and labels go under it, and `?` lines are outcomes, like evidence outcomes. A quoted value stays a string, an unquoted number or `true`/`false` doesn't | One generic statement means no Dart plugin in the CLI. Quoting keeps a PIN's leading zero |
| D9 | Timing | A step blocks like a choice: Skip and Auto stop at it, and in a VN scene rollback can return to just before it | It asks the player something, which is what a choice is |

## 8. Target users

The integrating developer, who builds the widget, and the story author, who places the step.

## 9. User stories

- As an integrating developer, I want to register a widget for a step, so that my story gets a mechanic the
  engine doesn't have.
- As an integrating developer, I want my widget to receive its labels in the player's language and the story's
  assets, so that it fits the rest of the story.
- As a story author, I want to write a custom step in `.cerita`, so that I don't drop to JSON for one puzzle.
- As a story author, I want lint to catch a wrong target or an unknown step name, so that a typo doesn't ship.
- As a story author, I want coverage and the admin unlocker to get past my custom steps, so that the rest of the
  story is still checked and unlockable.
- As a player, I want a custom step to look like the rest of the game and to come back after a reload, so that
  it doesn't feel bolted on.

## 10. Functional requirements

**MoSCoW:** 10.1 to 10.5 are Must. 10.6 is Should.

### 10.1 Story format (Must)
- A `CUSTOM` item has `custom` (the registered name) and, like other items, `id`, `condition`, `effects` and
  `profile`. Optional: `text`, `labels`, `variable`, `params`, `outcomes`, `fallback`, `samples` and
  `default_result`.
- Each outcome has a `value`, and optional `target`, `effects` and `reply`. `fallback` takes `target`,
  `effects` and `reply`.
- Results, outcome values and samples are strings, numbers or booleans. `samples` gives examples of results
  the widget can give that match no outcome (D4). `default_result` must be an outcome value or a sample.
- A step with a `variable` finishes with a result, and declares at least one outcome or sample, so tools have
  a result to try. The variable is a playthrough variable, never `persistent.*` or `meta.*`, so rollback can
  take it back.
- A step without a `variable` has no outcomes, `fallback`, samples or `default_result`. It finishes with no
  result and the story carries on, and the tools pass it the same way.
- Given `{"type": "CUSTOM", "custom": "lock_screen", "variable": "PASSCODE", "params": {"digits": 4},
  "outcomes": [{"value": "2019", "target": "#unlocked"}], "fallback": {"target": "#locked_out"},
  "samples": ["0000"], "default_result": "2019"}`, entering `2019` plays `#unlocked` and any other code plays
  `#locked_out`.

### 10.2 Registration and display (Must)
- The app registers each name with a widget builder through `StorySetup` (D2).
- The widget receives the step with its text and labels in the player's language, its `params`, the scene mode,
  the skin and theme, access to the story's assets, and whether the story is paused (a sheet holds it, or the
  call is on hold), as the choice list and evidence picker do. Reduced motion and text size come from the
  platform, as for the rest of the UI.
- It finishes the step once. A finish from a widget left over after a load, rollback or scene change is ignored.
- **VN:** shown over the stage and under the HUD, like the evidence picker, so the backlog, Case Board, saves and
  menu stay reachable. Holding the stage doesn't hide the UI while a step is up.
- **Chat and call:** shown where choices and inputs appear, not in the thread history. In a call it takes the
  place of Hold and End while it's up, as choices and inputs do.
- Every control it adds must be named for screen readers. The demo's example is covered by the same labeled tap
  target test as the other screens.

### 10.3 Saves, rollback and transcript (Must)
- A load at a custom step starts it again (non-goal). Once given, the result is in the save like any variable.
- In a VN scene, rollback to a custom step shows it again and gives its variable back the value it had before
  the step, like a choice. A test covers a variable that was already set.
- The step's `text` shows with the step while it's up, and on the NVL page like an input's prompt. Once
  answered, the backlog and the chat thread show only the outcome's `reply`, when it has one, as the player's
  line (D6).

### 10.4 Tools (Must)
- The linter checks a custom step's targets, effects, conditions, `text`, `labels` and every `reply` like a
  choice's, including missing locales in `lint --release`. It reports an undeclared name (D7), duplicate
  outcome values, a sample equal to an outcome value, a result that isn't a string, number or boolean, a
  `default_result` that is neither an outcome nor a sample, a `persistent.*` or `meta.*` variable, a step with
  a variable and no outcome or sample, and outcomes, `fallback`, samples or `default_result` on a step without
  a variable. It warns on a step with outcomes and no fallback.
- A custom step's `variable` is treated like a choice's: not reported as "set but never read".
- For "story stops", it leads on only when every outcome and the fallback have a target, like an evidence
  question. A step without a variable always carries on. For "reply sent twice", each outcome's and the
  fallback's `reply` counts as a player line, like a choice option's text.
- The route graph and the flowchart follow its outcome targets. `stats` times it like a choice.
- The admin unlocker answers with `default_result` (D4).

### 10.5 `.cerita` statement (Must)
- `custom <name> [<VARIABLE>]` compiles to a `CUSTOM` item (D8). `default=` sets `default_result`, and each
  `sample=` adds one sample, so `sample="0000" sample="1111"` gives two.
- `<locale>: text` under it is the `text`. A label is written like any other field, `<label> <locale>: text`,
  such as `hint en: Our year`. Label names are lowercase letters, like other field names, and can't be `text`.
- `? <value>` lines are outcomes and `? [fallback]` the fallback, each with effects and `->` in its body. Its
  reply is written in the body as `<locale>: text` lines, like an option written as a bare `?`.
- In a multi-locale story, `lint --release` reports a label missing a locale, as for any text.

### 10.6 Coverage (Should, once CE-09 ships)
- Coverage explores each outcome value and each sample (CE-09 §10.6).

## 11. Key flows

1. The integrating developer builds a `LockScreen` widget and registers it as `lock_screen`.
2. The author writes, in a VN scene:
   ```text
   custom lock_screen PASSCODE digits=4 default="2019" sample="0000"
     id: Masukkan kode
     en: Enter the code
     hint id: Tahun kita
     hint en: Our year
   ? "2019"
     -> #unlocked
   ? [fallback]
     -> #locked_out
   ```
3. `cerita_tools lint` passes. The admin unlocker reaches `#unlocked`.
4. The player meets the lock screen, enters a wrong code, and the story plays `#locked_out`.
5. They roll back, and the lock screen shows again, empty, with `PASSCODE` back to what it was before.

## 12. Relations to existing features

| Feature | Today | Relationship |
| :--- | :--- | :--- |
| Conversation item types | 13 built-in, closed list | One more built-in type, `CUSTOM`, open to apps (D1) |
| `INPUT` and `CHOICE` | The only steps that ask the player | Stay. A custom step is for what they can't show |
| Skins | Restyle every built-in screen | Custom widgets receive the skin and theme (10.2) |
| Developer panel Check | Runs the linter on the bundled story | Also checks custom names against the registered ones (D7) |
| Story observer (CE-10) | Not built yet | Reports which outcome played, never the result |
| Route coverage (CE-09) | Not built yet | Explores outcomes and samples (10.6) |

## 13. Dependencies & assumptions

- Assumes results are small values a condition can compare. A step that produces more stores what the story
  needs through several steps or its outcomes' effects.
- Assumes the app registers every name before the story starts.
- The admin unlocker lists chapters no run reached with empty snapshots today. D4 needs it to name the custom
  step that stopped a run.
- `.cerita` attributes lose their quotes when read today, so `"0530"` and `0530` look the same, and the parser
  rejects an attribute given twice. D8 needs the parser to keep the difference and to allow repeated `sample=`.

## 14. Risks & mitigations

| Risk | Mitigation |
| :--- | :--- |
| Authors use `CUSTOM` for things a built-in item does | The data schema says when to use it, and the demo's example is something `INPUT` can't show |
| A widget forgets accessibility or the skin | 10.2 says what it receives, and the demo's example is tested like the built-in screens |
| A typo in a `params` key isn't caught, since lint doesn't know a widget's settings | The widget reports params it doesn't understand in debug builds. Declared params are an open question |
| A result that matches no outcome and no fallback lets the story carry on by accident | The lint warning in 10.4 |

## 15. Phasing

- **v1:** 10.1 to 10.5, and 10.6 once CE-09 ships.
- **v2:** steps that show without asking, such as a phone vibration pattern. Whether a step waits will then be
  part of the item, so the engine and tools know it without the app.

## 16. Open questions

- Should a registration declare the `params` it reads, so lint can catch typos? It would have to live in
  `cerita.yaml` too, since the CLI can't see the app. Recommendation: no for v1, revisit if authors trip on
  typos. Owner: Esa.

## 17. Glossary

See the [shared glossary](README.md#shared-glossary). Additional terms:

| Term | Meaning |
| :--- | :--- |
| Custom step | A `CUSTOM` item, shown by a widget the app registered |
| Registration | The name and widget an app gives the story for a custom step |
| Outcome | A result value of a custom step, where the story goes for it, and an optional reply |
| Sample | An example of a result the widget can give that matches no outcome, declared so tools can explore the fallback. Not a full list |
| Params | A custom step's settings, passed to its widget as written and never shown |
| Labels | A custom step's named texts, localized like other story text |
