# PRD: Authoring with agents (CE-12)

## 1. Document information

| | |
| :--- | :--- |
| **Status** | Done (v1). 10.1 to 10.5 built 2026-12-19. The benchmark after v1 passed 10 of 10 first attempts for both agents (§5). 10.6 and v2 stay open |
| **Author** | Esa Firman |
| **Last updated** | 2026-12-19 |
| **Type** | Lean PRD (product scope only) |
| **Priority** | Should. No story milestone: it serves every story written in `.cerita` |
| **Related features** | `.cerita` scripts (authoring toolkit §2), `cerita_tools lint`, `stats` and `coverage`, Story authoring toolkit (CE-02), Custom item types (CE-11), Route coverage (CE-09) |

## 2. Executive summary

Story authors now write much of a Cerita story by directing an AI coding agent: "add a call on Day 4 where Bima
hangs up if Raka pushes too hard". The agent writes the `.cerita` script, runs `cerita_tools lint` and fixes what
it reports. So lint's messages are how the agent learns what it got wrong, and a vague message costs a wrong
guess.

This feature makes lint the agent's best teacher. Every problem says which statement and attribute is wrong and
how to fix it. A problem about a name that doesn't exist says "did you mean `d3_boat`?" when one is close. Lint
gives output an agent can read reliably, and a lookup command answers where a conversation, label, speaker,
variable or clue is defined and what uses it. The author spends their time on the story, not on watching the
agent fix syntax.

## 3. Problem & opportunity

**Context.** Seawall is 10 scripts and 6,227 lines in two languages. The language has more than 20 statements,
each with its own attributes and modifiers, and targets, labels and names that cross files. Its specification is
about 550 lines. `cerita_tools lint` catches almost every mistake with its file and line, and a full lint of
Seawall takes about 0.05 seconds.

**What the baseline showed.** On 10 writing tasks, Claude Code and Codex each wrote a correct script on the first
attempt in 9, with only the specification to go on. Both failed the same task the same way: an `input` with a
`default` and no `default.en`. Lint said "Missing 'en' text" on a line whose prompt already had `en` text. One
agent guessed the fix, and the other reworded the prompt and still failed. The language is learnable from the
specification. The weak point is what lint says when something is wrong.

**The gap.**
- **Some lint messages don't say what is wrong.** A message names the line but not always the attribute, and
  rarely the fix. A person can look at the line and work it out. An agent guesses.
- **Lint output is written for people.** It is plain text lines, and a problem about a name that doesn't exist
  says only that. For `-> d3_boot` the agent has to search the story to find `d3_boat` itself.
- **No way to ask about names.** To find where `#ask` is, which expressions `dinda` has, or where `trust_bima` is
  set, an agent searches by text. A search for `ask` matches every line with the word, and a search can't tell a
  label in one conversation from the same label in another.

**Why now.** The language has settled: both stories are finished, and CE-11 added the last planned statement.
The author's way of working has moved to agents, so the tools should meet them there.

## 4. Goals & objectives

- **Story author:** describe a change and get a script that lints clean, with fewer rounds of fixes.
- **Agent:** fix its own mistakes from lint alone, and look up names instead of searching for them.
- **Engine:** keep one source of truth. Lint's messages, its JSON and lookup all come from the same checks, so
  they never disagree.

## 5. Success metrics

The benchmark is in `packages/cerita_tools/benchmark/agent/`. Baseline, 2026-12-15, specification only: Claude
Code 9 of 10 on the first attempt and 10 of 10 after one fix round, Codex 9 of 10 and 9 of 10.

| Type | Metric |
| :--- | :--- |
| **Primary** | On the 10 benchmark tasks, both Claude Code and Codex reach 10 of 10 within one round of fixes, from lint's messages alone |
| **Primary** | Every error and warning lint can report names the statement and attribute it is about, and the fix when there is one. Checked by a test that goes through every message (10.1) |
| **Primary** | Every problem about a target, label, speaker, expression, clue or custom step name that doesn't exist names the closest existing name, when one is close enough (10.3) |
| **Primary** | The lookup command finds the definition and every use of each conversation, label, speaker, variable and clue in Seawall, the same ones lint knows about |
| **Guardrail** | First attempts stay at 9 of 10 or better for both agents |
| **Guardrail** | Plain lint output and exit codes stay as they are, apart from the clearer messages and the suggestions |

### Counter-metrics
- AI features in the tools. The tools call no model and write no story text. They give agents facts, checks and
  answers.
- Human editor features. Colors and live problems in an editor stay in Ideas.

## 6. Non-goals

- ❌ Writing or suggesting story text. The agent and the author write the story.
- ❌ Fixing problems automatically. Lint suggests, and the agent decides (D5).
- ❌ An agent guide in v1. The baseline met the guide's own target without one (D8). It stays a Could (10.6).
- ❌ Editor support: colors, live problems and go to definition in an editor. In Ideas.
- ❌ A dedicated agent connection (an MCP server). Every agent can run commands. v2 (§15).
- ❌ Stories written directly in JSON. They keep `cerita lint` from `cerita_core`.

## 7. Key product decisions

| # | Decision | Chosen | Why / alternatives |
| :--- | :--- | :--- | :--- |
| D1 | Who it's for | AI coding agents working in a story's repository, such as Claude Code and Codex, and the author directing them | Editor features help a human typing, and the author rarely types scripts now. Both kinds of tool could come later, but agents come first |
| D2 | Where a guide would come from, if built | It ships with `cerita_tools` and a command prints it, so it always matches the installed version | A hand-written guide in each story repository falls behind when the language changes, as it would have when CE-11 added `custom` |
| D3 | How long a guide would be, if built | A short reference with one worked example per scene mode and the mistakes lint reports most. Rare details point to the specification | The specification is only 550 lines, so a guide is worth it only if it teaches something the specification doesn't |
| D4 | Output for agents | `lint --json` gives the same problems as the text output, with file, line, severity, message, the check that found it and any suggestion. Same exit codes | Agent-only checks would disagree with what the author and CI see. Reading text lines works but breaks on a message with a colon in it |
| D5 | Suggestions | Named only when an existing name is close to the wrong one. Never applied by the tools | Applying a guess silently could jump to the wrong conversation, and no one would see it. A far-off suggestion is worse than none |
| D6 | Lookup | Answers from the story as lint reads it: definitions and uses of conversations, labels, speakers and expressions, variables and clues, across files | Text search can't tell a label from a word, or `#ask` in one conversation from `#ask` in another |
| D7 | How agents reach it | Plain commands with text and JSON output | A dedicated agent connection works with only some agents and needs setup. Commands work with all of them |
| D8 | Messages before a guide | Clear lint messages are a Must, the guide a Could | The baseline passed 9 of 10 tasks on the first attempt with the specification alone, which already meets the target first set for the guide. The one failure was a vague lint message, and a guide would not have fixed it. A guide comes back only if harder tasks show first-attempt failures that clearer messages don't fix |

## 8. Target users

The story author, from the [shared personas](README.md#shared-personas), who directs agents rather than typing
scripts. And the agent itself, which runs lint and lookup and acts on what they say.

## 9. User stories

- As a story author, I want the agent to write a scene that lints clean in one round of fixes at most, so that I
  review the story, not its syntax.
- As an agent, I want every lint problem to say which attribute is wrong and how to fix it, so that I fix it
  without guessing.
- As an agent, I want lint output I can read without guessing at its format, so that I fix every problem it
  reports.
- As an agent, I want lint to name the closest existing target or speaker when I mistype one, so that I fix it
  without searching the story.
- As an agent, I want to ask where a label is and what jumps to it, so that I can follow or change a route
  safely.
- As an agent, I want to list a speaker's expressions and the story's variables, so that I use names that exist.

## 10. Functional requirements

**MoSCoW:** 10.1 to 10.4 are Must. 10.5 is Should. 10.6 is Could.

### 10.1 Clear lint messages (Must)
- Every error and warning names the statement and the attribute it is about, not only the line. A problem
  about translated text says which text: the line itself, a choice option, an `input` default, a label of a
  custom step, a chapter or a title.
- When a problem has a usual fix, the message says it, in the script's own syntax.
- Given `input NAME default=Raka` with `id` and `en` prompt lines and no `default.en`, the problem reads
  "The input's default has no 'en' text. Add default.en=…".
- Given a choice option with no `en` text, the problem names the option by its source text.
- Every message lint can report is reviewed once against these rules, and a test keeps new ones to them.

### 10.2 Lint for agents (Must)
- `lint --json` lists every problem the text output lists, each with its file, line, severity, message, the
  check that found it and its suggestion when it has one, plus the totals (D4).
- The check names stay the same from one version to the next, so an agent or a script can rely on them.
- Exit codes and `--release` work as they do for text output.

### 10.3 Suggestions (Must)
- A problem about a name that doesn't exist names the closest existing one when it is close enough: targets,
  labels, speakers, expressions, clues, custom step names and locales (D5). Both the text and the JSON output
  show it.
- For a variable that is read but never set, the closest variable that is set is suggested.
- Given `-> d3_boot` where only `d3_boat` exists, the problem reads "Target 'd3_boot' doesn't exist. Did you mean
  'd3_boat'?".
- Given a name with nothing close to it, there is no suggestion.

### 10.4 Lookup (Must)
- A command takes a name and reports where it is defined and every place that uses it, with file and line (D6).
  Names are conversation keys, labels (`#ask` or `d3_pier#ask`), speakers, `speaker:expression`, variables and
  clue ids.
- For a variable it tells setting apart from reading. For a conversation it gives its chapter and title.
- The same command can list every name of one kind: conversations in story order with chapter and title, the
  labels of a conversation, speakers with their expressions, variables, and clues.
- Text and JSON output (D7). A name that doesn't exist gets the same suggestion lint would give.

### 10.5 Story map (Should)
- A short overview of the story for an agent starting a task: each conversation with its chapter, title and
  where it can lead, in story order. On Seawall it fits in a few hundred lines.

### 10.6 Agent guide (Could)
- Built only if a harder task set (§16) shows first-attempt failures that 10.1 to 10.3 don't fix (D8).
- If built: a command prints it for the installed version (D2). It covers what those failures show the
  specification teaches badly, with one worked example per scene mode (D3). Every example compiles and lints
  clean, checked by a test, and it stays under 400 lines.

## 11. Key flows

1. The author asks: "Add a call on Day 4 where Bima hangs up if Raka pushes too hard."
2. The agent reads the specification and the Day 4 script.
3. It looks up Day 4's conversations, `bima`'s expressions and the trust variables, and finds where Day 4 already
   jumps.
4. It writes the call scene with a `hangup=` target and a choice, and runs `lint --json`.
5. Lint reports one problem: "Unknown expression 'irritate' for 'bima'. Known: neutral, charming, irritated,
   panicked, ashamed. Did you mean 'irritated'?". The agent fixes it and runs lint again. It's clean.
6. It looks up the new conversation to check that the old Day 4 route still leads there, and reports to the
   author.

## 12. Relations to existing features

| Feature | Today | Relationship |
| :--- | :--- | :--- |
| `cerita_tools lint` | Text output for people and CI | Same checks, with clearer messages, JSON output and suggestions. Still the CI gate. People benefit from the clearer messages too |
| `cerita_tools coverage` | Has `--json` | Its JSON and lint's follow the same habits, so an agent reads both the same way |
| `cerita_tools stats` | Reading time per route | Unchanged |
| Authoring toolkit specification | The full language reference | Stays the source of truth, and what agents read today |
| Story authoring toolkit (CE-02) | Named editor highlighting as v2 | Unchanged. Editor support stays in Ideas |
| Developer panel Check | Lints the bundled story in the app | Separate, for checking on a device. Shows the clearer messages |

## 13. Dependencies & assumptions

- Assumes agents can run commands in the story's repository and read their output, as coding agents do.
- Needs `cerita_tools` to report where each name is defined and used. It works this out today for its checks but
  doesn't report it.
- The benchmark, its baseline and its protocol are in `packages/cerita_tools/benchmark/agent/README.md`. The
  same protocol measures v1.

## 14. Risks & mitigations

| Risk | Mitigation |
| :--- | :--- |
| The benchmark is too easy to show a difference | Its first attempts are already at 9 of 10. The harder task set (§16) is written before deciding on 10.6 |
| A message names the wrong fix | Fixes are named only where there is a usual one, and lint checks the result again |
| A suggestion leads the agent to the wrong name | Only close names are suggested, and nothing is applied without the agent choosing (D5). Lint and coverage still check the result |
| Clearer messages get longer and harder for people to scan | One sentence for the problem and one for the fix, at most |

## 15. Phasing

- **v1:** 10.1 to 10.4, then 10.5. Measure with the benchmark.
- **Later:** the harder task set (§16). 10.6 only if it shows the need.
- **v2:** a dedicated agent connection (MCP) offering lint and lookup as tools, if agents run commands less
  reliably than expected. Editor support stays in Ideas, and can reuse the lookup.

## 16. Open questions

- What is in the harder task set? Recommendation: about 5 tasks on Seawall itself, asked the vague way an author
  would ("make the Day 4 call harder to get through"), each touching more than one file. Owner: Esa.
- Should the tools write starter agent instructions into a new story's repository? Recommendation: no for v1. A
  README line is enough while there are two stories. Owner: Esa.

## 17. Glossary

See the [shared glossary](README.md#shared-glossary). Additional terms:

| Term | Meaning |
| :--- | :--- |
| Agent | An AI coding assistant, such as Claude Code or Codex, that edits files and runs commands in a repository for the author |
| Agent instructions | A file an agent reads at the start of a task: `AGENTS.md` for most agents, `CLAUDE.md` for Claude Code |
| Agent guide | A short `.cerita` reference that would ship with the tools. A Could (10.6) |
| Benchmark | The 10 writing tasks, their reference answers and the scorer, used to measure how often agents write clean scripts |
| Baseline | The benchmark's results before any CE-12 change |
| `.cerita` script | A story source file in the Cerita script language (authoring toolkit §2) |
| Problem | An error or warning `cerita_tools lint` reports |
| Suggestion | The closest existing name, added to a problem about a name that doesn't exist |
| Lookup | Asking where a name is defined and what uses it |
| Target | Where the story goes next: a conversation key, `#label` or `key#label` after `->`, in a branch route or in `hangup=` |
| Label | A step id given with `label=`, which targets can jump to |
