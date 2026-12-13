# PRD: Story observer (CE-10)

## 1. Document information

| | |
| :--- | :--- |
| **Status** | Approved after three review rounds (see the decisions log) |
| **Author** | Esa Firman |
| **Last updated** | 2026-12-12 |
| **Type** | Lean PRD (product scope only) |
| **Priority** | Should. No story milestone: Seawall's playtests and store release are the first users |
| **Related features** | `EngineListener`, story gate, saves, rollback, Skip and Auto, calls, developer panel and admin sheet, Route coverage (CE-09), Custom item types (CE-11) |

## 2. Executive summary

A story observer tells the app what the player does in the story: which chapter they start, what they pick and
how long they took, which ending they reach, and where they stopped playing. The app forwards it to whatever
analytics it uses, or keeps it as a playtest log. The engine sends nothing anywhere itself, and nothing the
player types is ever in an event.

Seawall sells Day 3 onwards, and the decisions log brings features back "if playtesters" do something. Where
players stop before the purchase and what playtesters do can't be measured today without patching the engine.

## 3. Problem & opportunity

**Context.** The engine calls an `EngineListener` when a scene starts, a gallery item, ending or checkpoint
unlocks, and a clue is found. `StoryController` is the only listener, and it uses those calls for the UI. Their
timing follows the UI's needs: an ending is reported each time, a gallery item only the first time ever, and a
save load or rollback can report a conversation start. Nothing reports choices, inputs, evidence answers,
rollback, Skip, calls being hung up, or where a session stopped.

**The gap.**
- An integrating developer who wants analytics has to read the engine's internals or fork it.
- A playtest is notes on paper. Which choices testers hesitate on or roll back has no data.
- A paid story can't see where free players stop before the gate, or which endings paying players reach.

**Why now.** Seawall is the first story with a store release, a purchase and playtests.

## 4. Goals & objectives

- **Integrating developer:** wire story events to any analytics in one place, without touching the engine.
- **Story author:** see what playtesters do, route by route, without watching over their shoulder.
- **Player:** nothing they type leaves the device through the engine.

## 5. Success metrics

| Type | Metric |
| :--- | :--- |
| **Primary** | Seawall reports its funnel (chapter starts, gate reached, ending reached) to an analytics service with one observer and no engine change |
| **Primary** | A playtest log from one session answers: which options were picked, how long each choice took, where rollback was used, and the last position played |
| **Guardrail** | No event carries text the player typed, their name, or a value a step stored from them. Checked by a test that plays a name and a PIN and searches every event |
| **Guardrail** | Loading a save, starting from a checkpoint and rolling back never send the story events of the restored past again |
| **Guardrail** | Headless runs (admin unlocker, route coverage, tests) send no events unless a test asks for them |
| **Guardrail** | An observer that throws or is slow never stalls the story |

### Counter-metrics
- An analytics SDK in the engine. The engine adds no service and no new package dependency.

## 6. Non-goals

- ❌ Sending data anywhere. The app owns consent, the service and the upload.
- ❌ Consent screens or privacy settings. Those belong to the app, like Seawall's paywall.
- ❌ Store achievements. Dropped on 2026-12-12, and an app can award them from these events anyway.
- ❌ Dashboards or reports. The app's analytics service does that.
- ❌ Events for every line shown, or for each autosave. Too many, saying little.
- ❌ Detecting what a player tried to do with a control that isn't there, like rolling back a chat reply. That
  is a question for playtesters, not an event.

## 7. Key product decisions

| # | Decision | Chosen | Why / alternatives |
| :--- | :--- | :--- | :--- |
| D1 | Where events come from | Story events from `cerita_core`, so headless tools could get them too. Measurements only the UI has (how long a choice was on screen, whether it timed out, Skip, Auto, the app going to the background) come from `cerita_flutter`. Both reach the observers the app gives to `StorySetup` | Core alone can't see the screen. Flutter alone would tie events to the default UI |
| D2 | Relation to `EngineListener` | A new observer, separate from `EngineListener` | `EngineListener` drives the UI and its timing suits the UI (§3). Several observers can be given, `EngineListener` has one |
| D3 | What events carry | Ids and numbers the story or engine owns: conversation keys, labels, an option's authored position, clue, gallery and ending ids. An option's `value` only when the story wrote one, as written, and never when it holds a `{{variable}}`. Never shown text, typed text or a stored result | A name or a typed guess is personal. Shown text can be interpolated with it, and an option without a `value` gets one from its shown text. Where the player went next already says whether a puzzle was solved |
| D4 | Three kinds of moment | Every event is an action (the player did it now), a restore (a load, Continue, rollback or reopening after a gate put the same playthrough back at a position, sent once as Position restored, not as replayed events), or part of a replay (every event of a Chapter replay is marked so). 10.1 lists what each entry sends | Mixing them distorts a funnel: a load would look like a new chapter start |
| D5 | Delivery | Observers are called without the engine waiting on them. Each observer gets its events in order through its own bounded queue. When a queue overflows, the oldest events are dropped and the next event says how many | An observer must never block a tap or a save, and a stalled one mustn't use up memory |
| D6 | Ready-made playtest log | A built-in observer that keeps events in the story's own storage and exports them as text: copied from the developer panel or admin sheet, or handed to the app's share action when the app gives one | Small teams have no analytics service. Using the story's storage keeps it working on the web and adds no dependency |

## 8. Target users

The integrating developer first, the story author second (through playtest logs).

## 9. User stories

- As an integrating developer, I want one place to receive story events, so that I can send them to my analytics.
- As an integrating developer, I want the last position a session played, so that I can see where players quit.
- As a story author, I want each choice with the option picked and how long it took, so that I see which
  choices players struggle with.
- As a story author, I want rollback, Skip and reloads recorded, so that I know where players change their mind.
- As a story author, I want a playtester's session exported as text, so that I can review it without an
  analytics account.
- As a player, I want what I type to stay on my phone, so that my name and answers aren't collected.

## 10. Functional requirements

**MoSCoW:** 10.1 to 10.4 are Must. 10.5 is Should. 10.6 is Could.

### 10.1 Observer (Must)
- An app gives any number of observers to the story (D5).
- Every event carries the position (conversation, item, and label when there is one), the chapter (its
  source-language name, so a language switch doesn't split a funnel), the locale, the time, its kind (D4), a
  session id for this app session, and a playthrough id. Gate reached is the one event that can come before
  a playthrough has a position or id (10.2).
- **Playthrough id:** made at New game and kept in the save, so it survives loads. A checkpoint start or Chapter
  replay makes a new one, marked with where it started. A save from before this feature gets a new id when
  loaded, marked as such.
- **Developer changes:** when the developer panel edits a variable or jumps, an event says so, and every later
  event of that playthrough is marked as modified, so a playtest log doesn't mistake a jump for a route. The
  mark is kept in the save. Hanging up a call is not a developer change.
- Headless runs send no events by default.

**What each entry sends.** No entry sends Chapter started or replays past events.

| Entry | Events |
| :--- | :--- |
| New game | Playthrough started (new game), new id |
| Checkpoint start from the Chapters screen | Playthrough started (checkpoint, with which), new id |
| Chapter replay | Playthrough started (replay), new id. Every later event is marked replay |
| Continue, load or quick load | Position restored (load), same id. A save from before this feature first gets Playthrough started (old save) with a new id |
| Rollback | Position restored (rollback), same id |
| Reopening after a gate hit during play | Position restored (gate reopened), same id. The autosave it plays from is not a new playthrough |
| Reopening after a gate that blocked an entry above | What that entry sends, since reopening runs it again |

### 10.2 Story events (Must)
| Event | Says |
| :--- | :--- |
| Playthrough started | How: New game, a checkpoint (which), a replay, or an old save given a new id (10.1) |
| Position restored | Why: a load, quick load or Continue, a rollback (from, to and how many lines back), or reopening after a gate |
| Chapter started | The chapter changed during play, not on a restore or a `RETURN`. A conversation without a `chapter` keeps the current one. Whether the chapter's opening line was seen on this device before |
| Choice made | The option's authored position and `value` (D3). Whether it is a memory choice: the option's or the choice's condition reads `meta.*`. Whether the player answered this same choice earlier in this session and rolled back past it to answer again |
| Evidence answered | What happened: a clue presented (its id), the timer ran out, or no clue was found, so the question was never shown. What played: a response, `retry`, `fallback`, `timeout`, the question asked again (a wrong clue with retries left and no `retry` target), or nothing (no outcome, so the story carried on). The attempt number, empty when the question was never shown |
| Input answered | Answered or left to its default. Nothing about the answer (D3) |
| Custom step answered | The registered name, and what played: an outcome by its position, the `fallback`, or nothing (the story carried on, always the case for a step without a variable). Never the result itself (D3, CE-11) |
| Clue found | The id, and whether it's the first time in this playthrough. Clues belong to the playthrough, so the device keeps no history of them |
| Gallery item unlocked, checkpoint unlocked, ending reached | The id, and whether it's the first time on this device |
| Gate reached | The conversation the story gate closed, and whether it was hit during play or blocked an entry (New game, a checkpoint start, a replay or a load). During play it carries the playthrough's id and position, and getting past it later shows as that chapter starting in the same playthrough. A blocked entry has no position yet, and carries the save's id for a load and no id otherwise |
| Call hung up | The call, and whether it was declined while ringing |
| Developer change | A variable edited or a jump from the developer panel (10.1), with the variable's name or the jump target. Never the value |

### 10.3 Player events (Must)
| Event | Says |
| :--- | :--- |
| Skip and Auto | Turned on or off by the player, or stopped by the story (at a choice, an unseen line, an ending), with which |
| Saved | Manual saves and quick saves, with the slot kind. Not autosaves. Loads are Position restored (10.2) |
| Session paused and resumed | The app went to the background or the story screen closed, with the current position, and after how long it came back |

**Choice timing.** The UI adds two fields to Choice made, Evidence answered, Input answered and Custom step
answered: the seconds from the step appearing to the answer, not counting time in the background or behind a
sheet, and, for timed choices and timed evidence questions only, whether the timer ran out. Both are empty in
headless runs, and for an evidence question that was never shown.

**Last position.** Session paused carries where the player is. An app killed in the background may never send
it. Then the position of the most recent event is the last observed position, named that way in the playtest
log, and the player may have read a few lines past it.

### 10.4 Privacy (Must)
- D3 applies to every event, the playtest log included.
- An automated test plays a story that asks a name and a PIN and checks that neither appears in any event or in
  the exported log. The story puts the name in a choice's `value` through `{{NAME}}`, and has a localized
  option without a `value`.

### 10.5 Playtest log (Should)
- A built-in observer keeps events as lines of JSON in the story's storage, up to a size limit (D6).
- The developer panel and the admin sheet can export it and clear it. The admin sheet opens from the title
  screen, so the log belongs to the story setup, not to a playthrough.
- The log is written to storage when the session pauses. An app killed before that loses the events since the
  last write. An overflowing log drops its oldest events and records how many.
- Reset progress keeps the log, like player settings. Only clearing it from the developer panel or the admin
  sheet removes it.

### 10.6 Settings snapshot (Could)
- One event when the story screen opens with the player's text speed, auto delay, skip unread and chat pace,
  so pacing feedback can be read against the settings used.

## 11. Key flows

1. Seawall's app adds an observer that forwards events to its analytics service after the player agrees.
2. A player starts Day 1, makes four choices, rolls back once in a VN scene and picks differently, then closes
   the app on Day 2.
3. The service shows the choices with their times, the rollback and the changed pick, and Day 2 as the last
   position.
4. A playtester on a release build plays to an ending and exports the playtest log from the admin sheet.
5. The author reads it: the tester rolled back the Day 2 choice twice and took 40 seconds over it, longer than
   any other choice.

## 12. Relations to existing features

| Feature | Today | Relationship |
| :--- | :--- | :--- |
| `EngineListener` | One listener, timed for the UI | Kept for the UI (D2). The observer's events state their own rules (10.2) |
| Story gate | The app closes a conversation | Reported as gate reached, so a paid story sees where free players stop |
| Developer panel, admin sheet | Debug and tester tools | Export and clear the playtest log (10.5). Edits and jumps are marked (10.1) |
| Admin unlocker, route coverage (CE-09) | Headless runs | Send nothing by default (guardrail) |
| Custom item types (CE-11) | Not built yet | Report which outcome played, never the result |

## 13. Dependencies & assumptions

- Saves gain a playthrough id and the developer mark. Old saves still load (10.1).
- Hanging up a call goes through the same jump the developer panel uses today. `cerita_core` needs a hang-up
  of its own, so hang-ups aren't marked as developer changes. CE-09 needs the same one.
- Assumes the app handles consent before adding an observer that sends data.

## 14. Risks & mitigations

| Risk | Mitigation |
| :--- | :--- |
| Rollback and replay make the same choice appear twice | Choice events say when a choice is made again after a rollback, and restores send no replayed events (D4) |
| Events leak player text through interpolated fields | Events carry ids and numbers only (D3), checked by a test (10.4) |
| A slow or stalled observer stalls the story or fills memory | D5 |
| Event names change and break dashboards | Event names and fields are part of the spec, changed like the save format: added to, not renamed |

## 15. Phasing

- **v1:** section 10.
- **v2:** a coverage report (CE-09) merged with playtest logs, showing which routes playtesters actually took.

## 16. Open questions

- Should the playtest log record lines shown, for a full replay of the session? Recommendation: no for v1, it
  is large and a save already holds the transcript. Owner: Esa.
- Should an app be able to add its own events (a purchase, a paywall shown) to the same stream?
  Recommendation: yes, through the observer the app already owns, not through the engine. Owner: Esa.

## 17. Glossary

See the [shared glossary](README.md#shared-glossary). Additional terms:

| Term | Meaning |
| :--- | :--- |
| Observer | Code the app gives to the story to receive events. It can't change the story |
| Event | One thing that happened in a playthrough, with its position, time and kind |
| Playthrough id | An id made at New game, kept in the save, that every event of that playthrough carries |
| Session | One run of the app, from opening to closing or going to the background for good |
| Playtest log | The built-in observer's record of events |
