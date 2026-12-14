# PRD: Route coverage (CE-09)

## 1. Document information

| | |
| :--- | :--- |
| **Status** | Approved after three review rounds (see the decisions log). The §13 Seawall measurement missed the 2-minute target, so on 2026-12-13 the target was split into finding routes and finishing the search (§5). On 2026-12-14, after the design notes, D2, D3 and §5 were worded to match what was measured, and `--quick` was added (10.4) |
| **Author** | Esa Firman |
| **Last updated** | 2026-12-14 |
| **Type** | Lean PRD (product scope only) |
| **Priority** | Should. No story milestone: it guards every story from here on |
| **Related features** | Story linter, `cerita_tools stats`, admin unlocker (authoring tools §5), route tests, Cross-playthrough memory (CE-03), Present evidence (CE-06), Custom item types (CE-11) |

## 2. Executive summary

A `coverage` command plays a story headlessly down every route a player can take, across more than one
playthrough, and reports what no route reaches: endings, conversations, labels, choice options, evidence
outcomes, clues and gallery items. For each ending it gives one route that reaches it, which a test or a tester
can replay.

The linter finds content that no jump leads to. It can't find content that a jump leads to but no combination
of choices, state and memory ever opens, like an option behind a remembered fact that no run remembers. Today
only hand-written route tests and playtesters catch that, and only for the routes someone thought to write.

## 3. Problem & opportunity

**Context.** Three tools look at a story's routes today:
- The linter reads the story as a graph. A conditional jump counts as reachable whatever its condition.
- `stats` measures the shortest and longest run to each ending, also without evaluating conditions.
- The admin unlocker plays the story four times from the start with fixed answers (every choice's first or
  last option, each with and without taking a timed choice's timeout option first), and keeps the checkpoints
  those runs reach.

Seawall's route tests in `samples/last_seen/test/story_test.dart` play chosen routes and check where they end.

**The gap.**
- Seawall has 50 choices, plus evidence questions and inputs, and 10 endings. Four fixed runs miss whatever
  needs a mix of options, and nobody can check it by hand.
- A condition that can't be met looks fine to the linter. The ending behind it ships unreachable.
- Content that needs an earlier playthrough, like Seawall's true and secret endings, depends on remembered facts
  (`meta.flag.*`), endings already reached (`meta.ending.*`) and `persistent.*` variables. No tool models that.

**Why now.** Two finished stories give real material to test it on, and CE-11 will let stories add steps the
linter can't see into. Coverage is how an author checks a story they can no longer hold in their head.

## 4. Goals & objectives

- **Story author:** know before release that every ending, clue and gallery item the story awards can be
  reached, and have a route that shows it.
- **Engine:** turn "unreachable under real state" from a playtest finding into a CI failure.

## 5. Success metrics

| Type | Metric |
| :--- | :--- |
| **Primary** | Finding routes: on Seawall, coverage finds a route to all 10 endings in under 2 minutes on a laptop, the true and secret endings on a later run, with no routes supplied by the author. With `--quick` (10.4) it stops once every ending, clue and story-awarded gallery item is reached, in under 3 minutes. A route test replays each route to the same ending |
| **Primary** | Finishing the search: on Seawall, the full search finishes in under 30 minutes on a laptop. Adding a condition no route can meet to Seawall's secret-ending choice then makes coverage report that ending unreachable, naming the choice and its condition |
| **Primary** | Wrong Number finishes the full search in under 2 minutes on a laptop |
| **Guardrail** | Nothing is reported unreachable that forward play from New game reaches in a route test or a playtest (D7) |
| **Guardrail** | A search cut short by a limit, that sampled, or that hit the run limit with starting memory left untried never reports anything unreachable: it reports undetermined |

### Counter-metrics
- Proving a story correct. Coverage reports what can be reached. It doesn't judge whether the story makes sense.

## 6. Non-goals

- ❌ Replacing route tests. A route test checks that a chosen route ends where the author meant. Coverage
  checks that every ending has some route.
- ❌ Timing or playtime. That's `stats`.
- ❌ Counting routes, or saying which choices decide an ending. Once routes merge and loop, neither has a clear
  meaning. v1 gives one route per ending (v2 may add more).
- ❌ Content the app grants, like Seawall's purchase-only wallpapers. Only what the story awards is checked.
- ❌ A visual report in the app. The developer panel can show it later (v2).

## 7. Key product decisions

| # | Decision | Chosen | Why / alternatives |
| :--- | :--- | :--- | :--- |
| D1 | Where it runs | `cerita_tools coverage <story>` for script stories, `cerita_core:cerita coverage <story>` for JSON stories like Wrong Number, and a `cerita_core` API that both commands and a story's tests use | Matches how `lint` is offered today. The API lets a story's own tests assert coverage |
| D2 | How it explores | Plays the real engine and forks the playthrough at every decision. It tries first what reaches a part of the story no route has reached yet, and memory a route earns starts a later run (D4) as soon as it is earned, not only once the current run is searched. The full search still runs behind that order, so nothing is skipped | Evaluating conditions statically would mean a second evaluator that drifts from the engine. Searching in plain order hit the state cap on Seawall before it reached any ending (§13) |
| D3 | When two points count as one | When nothing ahead can tell them apart: the same position, the same place each pending `CALL` returns to, the same `once` options and evidence attempts used, and variables and cross-run memory (`meta.flag.*`, `meta.ending.*`, `persistent.*`) that no condition or effect ahead can tell apart. Only a condition that decides a route, an effect or a reward counts. One that only picks which line shows doesn't. A variable or memory nothing reads again is left out. Two counter values count as the same when every condition ahead comes out the same for both, whatever the story adds on the way | Merging on less loses routes, for example two visits to a shared `CALL` that return to different callers. Merging only on exact values doesn't finish on Seawall (§13) |
| D4 | Later playthroughs | Each later run starts as a real New game from the memory one earlier route had at some point, not only at its ending: a player can quit mid-run and start a New game from the title screen. Never from a mix of several routes' memory. Memory is compared as in D3, so only what the story reads counts, and a changed `persistent.*` value is new memory. The search stops when no run finds a starting memory not yet tried. Up to 3 runs by default | A mix would make an ending that needs three routes' memory look reachable on run 2, and would break conditions that read memory negatively, like `!meta.ending.end_09_the_storm` |
| D5 | Three verdicts | Each item is reached (with a route), unreachable (the search finished, nothing was sampled, and no starting memory was left untried), or undetermined (with the reason: a limit, sampling, the run limit hit with starting memory left untried, or answers the search can't list, 10.3 and 10.6) | A partial search that says "unreachable" is a false alarm. One that says "fine" is worse |
| D6 | Exit code | `--strict` fails on anything unreachable or undetermined among endings, clues and story-awarded gallery items, and on any route that stops without an ending (not looked for when `--quick` stopped early, 10.4). Without it the command only reports | A CI gate must not pass on an incomplete search. Same flag name as `cerita_core:cerita lint --strict` |
| D7 | What counts as a route | Forward play from New game, across runs (D4). Rollback and checkpoint starts aren't explored: both can bring memory found later into an earlier point of a playthrough. The report says its verdicts are for forward play | Rollback and checkpoint starts multiply every point by every memory state. Seawall's memory content is designed for a second run, not for rollback |

## 8. Target users

The story author, and the integrating developer who runs it in CI.

## 9. User stories

- As a story author, I want to know which endings no route can reach, so that I fix them before players find out.
- As a story author, I want a route to each ending that I can replay, so that I can check it or turn it into a
  route test.
- As a story author, I want endings that need an earlier playthrough to count as reachable, so that a
  second-run ending isn't reported as dead.
- As a story author, I want clues and gallery items no route awards listed, so that the Case Board and Gallery
  can be completed.
- As an integrating developer, I want coverage to fail CI on an unreachable ending, so that a story change
  can't silently cut a route.

## 10. Functional requirements

**MoSCoW:** 10.1 to 10.4 are Must. 10.5 is Should. 10.6 is Should, once CE-11 ships.

### 10.1 Decisions explored (Must)
- **Choices:** every option the player can pick there. Locked and hidden options are skipped and used `once`
  options respected. A timed choice's timeout picks one of those options, so it needs no branch of its own.
- **Evidence questions:** only clues found in that state can be presented, as on the Case Board. Each response
  whose clue is found, and the timeout when the question is timed. Found clues that have no response reach
  `retry` and `fallback`, and the question's variable stores which one was presented: when the story reads that
  variable later, each such clue is explored, otherwise one. With no clue found, the fallback plays by itself,
  as in the engine.
- **Inputs:** the answers in 10.3.
- **Calls with `hangup=`:** hanging up wherever Decline or End is on screen and the state (D3) changed since
  the last hang-up tried: before the first line when the call rings (`ring=`), after each line, and during each
  `WAIT`, whose effects apply before the pause. Not while a choice, evidence question, input or custom step is
  up, since those take End's place, and never inside a run of silent steps (`SET`, `BRANCH`, `JUMP`), which
  play without a pause.
- **`random()`:** every value when the range is small (up to 6 values by default). A larger range is sampled
  with a seed the report prints, and then anything not reached is undetermined (D5).
- **Story gates:** coverage runs without the app, and a gate is app code, not story data. So app gates, like
  Seawall's purchase gate, don't apply, and the report says app gates weren't checked.

### 10.2 Report (Must)
- **Endings:** for each ending, its verdict (D5). A reached ending shows the run it was first reached on and a
  route to it: every decision of each run in order, earlier runs included. That is each option picked, clue
  presented or timeout, input answer, custom step result, hang-up with the line it followed, and `random()`
  value. With the locale the report names, the route replays to the same ending.
- **Unreached:** conversations, labels, conditional choices, choice options, `BRANCH` routes and conditional
  jumps, evidence outcomes, custom step outcomes and fallbacks, clues, and story-awarded gallery items (`MEDIA`
  items and `STAGE` `cg` actions with an `unlock_id`), each with its verdict. When a condition stood in the way,
  the report names it and what the search saw there for what it reads: the lowest and highest value of each
  number, the values of each string and boolean, and the remembered facts and endings no run had by then.
- **Stops:** a route that runs out of items without an ending, with the route. The linter warns about this from
  the graph, and coverage confirms it with a real route.
- **Search:** whether it finished, the limits hit, whether starting memory was left untried, the rolls sampled
  with their seed, the locale used, and the caveats: forward play only (D7), app gates not applied (10.1).
- Plain text by default, `--json` for the same data as JSON, like `stats`.

### 10.3 Input answers (Must)
- A blank submission, when the input accepts one. It stores `default_value`, or an empty string when there is
  none. The stored default isn't checked against the input's rules, as in the engine.
- Every string the story compares the input's variable with that the input accepts as typed (its keyboard and
  length rules, data schema §4.5), such as `'0530'` in `PASSCODE == '0530'`.
- One more answer the input accepts, not empty and matching none of the above, such as `0000` for a four-digit
  code, so the wrong-answer route is explored. When no such answer can be made, the report says so.
- Together these cover a condition that reads the variable as true or false, like `!ANSWER`: an empty string
  is false and any other string true.
- When coverage can't show these answers cover every way the story reads the variable, for example a
  comparison with another variable or an effect that copies it, anything not reached after that input is
  undetermined, never unreachable (D5).
- Answers that lead to the same state merge right after the input (D3), so a password with 16 accepted
  spellings doesn't multiply the search.
- `default_value` can differ by locale. The search runs in the source locale, or the one `--locale` names.

### 10.4 Limits (Must)
- Flags for the number of runs, the state cap and the `random()` range limit. Defaults fit Seawall.
- `--quick` stops the search once every ending, clue and story-awarded gallery item is reached, for a check on
  each pull request. When something stays unreached the search runs on to the end, so an unreachable or
  undetermined verdict is the same as without `--quick`. A search that stopped early doesn't look for routes
  that stop without an ending or list unreached options, and the report says so. The full search can then run
  nightly or before a release.

### 10.5 Replayable routes (Should)
- `--json` routes can be fed to a `cerita_core` test helper that plays them and returns the ending, so an
  author can turn a reported route into a route test.

### 10.6 Custom steps (Should, once CE-11 ships)
- A CE-11 custom step is explored through the results the story declares (CE-11 D4 and §10.1): each outcome
  value and each sample. Samples are examples, not a full list. A step without a variable finishes with no
  result and carries on.
- The fallback is explored through the samples. With no sample, the fallback and anything only it leads to are
  undetermined, never unreachable.
- Coverage never tries a value the story doesn't declare. When the story compares the step's variable with an
  undeclared value or another variable, or an effect copies it, anything not reached after that step is
  undetermined, never unreachable (D5).

## 11. Key flows

1. While rewriting Day 7, the author adds `&& meta.flag.heard_unsent_05` to the condition of the
   `ASK_0612` choice that leads to the secret ending. No line remembers `heard_unsent_05`.
2. CI runs `cerita_tools coverage story --strict`. It fails: `end_10_off_the_record` unreachable, the
   `ASK_0612` choice never showed, and its condition needs `meta.flag.heard_unsent_05`, which no run remembers.
3. The author removes it and reruns. The secret ending is reached on a later run, with the earlier runs'
   choices listed first. The true ending, `end_01_undertow`, shows its route the same way: a Network run, then
   a Harbor run.

## 12. Relations to existing features

| Feature | Today | Relationship |
| :--- | :--- | :--- |
| Story linter | Graph checks, conditions not evaluated | Unchanged. Coverage adds the checks that need real state |
| `stats` | Shortest and longest run per ending, conditions not evaluated | Complement. Coverage reports which routes exist, `stats` how long they take |
| Admin unlocker | Four runs from the start with fixed answers | Could take its chapter snapshots from coverage's routes later (v2) |
| Route tests | Hand-written routes, checked step by step | Kept. Coverage's routes can become new ones (10.5) |
| Cross-playthrough memory (CE-03) | Remembered facts unlock options on later runs | Modeled by later runs (D4) |

## 13. Dependencies & assumptions

- The engine has no cheap way to fork a playthrough today. A save slot carries the whole transcript and
  rollback log, the unlocker never forks, and `random()` rolls happen inside a step, where nothing outside can
  pick the value. `cerita_core` needs a light headless fork of a playthrough and a way to choose `random()`
  rolls. This is the main engineering cost, and the design notes size it first.
- Merging on exact values doesn't finish on Seawall. Five trust counters (`trust_dinda`, `trust_hendra`,
  `trust_yusuf`, `trust_tasya`, `trust_bima`) and about a dozen flags from Days 1 to 3 are still read in Days 4
  to 7, and their exact values multiply into far more states than a search can visit.
- Measured on 2026-12-13 with save-slot forks: searching in plain order stopped at a 300,000-state cap after
  about 2.5 minutes without reaching any ending, with exact counter values and with counters clamped. Random
  play found 9 of the 10 endings in under a minute but never the true ending. A search aimed at it, with memory
  passed to the next run as soon as it was earned, found it in about a second and replayed it from a fresh New
  game. Its goals were picked by hand, so the design notes show the search picks them itself.
- So the 2-minute target is for finding routes (§5). The design notes measure a light fork and D3's counter
  merging on Seawall before they set the time for finishing the search.
- Measured on 2026-12-13 with a light fork and D3's merging (authoring tools §6.8): the full search on Seawall
  finishes in 20 to 22 minutes, finds all 10 endings in 4 seconds, and reaches every ending, clue and gallery
  item in 1m26s. Hence the 30-minute target for finishing the search and `--quick` for pull requests.
- Hanging up a call is a `StoryController` action today, done through the same jump the developer panel uses.
  `cerita_core` needs a headless hang-up.

## 14. Risks & mitigations

| Risk | Mitigation |
| :--- | :--- |
| A story's states never merge (a counter that only grows, many distinct memories across runs), so the search hits the cap | The state cap, undetermined verdicts (D5), and a hint naming the variables that differ most between states |
| Forking the engine is slower than planned, or counters don't merge enough, and Seawall misses the time targets | Measure on Seawall first in the design notes (§13). Sharpen D3's merging before raising the cap |
| Sampled `random()` misses a rare branch | It's undetermined, never unreachable (D5), and the range limit can be raised |
| Authors read "reachable" as "fine" | The report states it checks reachability only (counter-metric) |

## 15. Phasing

- **v1:** section 10.
- **v2:** the report in the developer panel, the admin unlocker taking chapter snapshots from coverage's
  routes, and more than one route per ending.

## 16. Open questions

- Should coverage run every locale in one go, since `default_value` can differ by locale? Recommendation: no,
  one locale per run with `--locale`. Stories rarely branch on a localized default. Owner: Esa.
- Should later runs also start from the checkpoints earlier routes unlocked, as a player does from the
  Chapters screen with memory they have since gained? Recommendation: no for v1 (D7), revisit if a story puts
  content behind that. Owner: Esa.

## 17. Glossary

See the [shared glossary](README.md#shared-glossary). Additional terms:

| Term | Meaning |
| :--- | :--- |
| Coverage | What headless runs down every route reach, and what they don't |
| Decision | A point where a run can go more than one way: a choice, an evidence question, an input, a custom step, a hang-up or a `random()` roll |
| State | Everything that changes what can happen next (D3) |
| Run | One playthrough from New game in the search. Later runs start from memory an earlier route had at some point (D4) |
| Undetermined | Neither reached nor shown unreachable, because a limit or sampling left a gap |
