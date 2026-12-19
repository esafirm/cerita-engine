# Agent authoring benchmark

The fixed task set for CE-12 (specs/backlog/12-agent-authoring.md §5). It measures how often an agent writes
`.cerita` that lints clean and does what was asked, before CE-12 (the baseline) and after it.

## What is here

| Path | What it is |
|------|------------|
| `story/` | "Ferry Night", a small bilingual story (source `id`, also `en`). A VN prologue, one chat, two endings, a `lock_screen` custom step. It lints clean |
| `tasks/NN_*.md` | 10 tasks, written the way an author asks. Each touches a different part of the language |
| `solutions/NN/` | One reference answer per task. Files here replace the matching files in `story/` |
| `../../tool/agent_bench.dart` | Prepares a run and scores it |
| `../../test/agent_bench_test.dart` | Checks the set is fair: each solution passes its task, the untouched story fails it |

| Task | Covers |
|------|--------|
| 01 choice | A choice with an effect and a condition |
| 02 evidence | An evidence question with retries and a labelled target |
| 03 call | A new call scene with a ring and a hang-up target |
| 04 custom | A custom step with params, labels, outcomes, samples and a default result |
| 05 chat | A new group thread and a chat scene with a timestamp and a gallery unlock |
| 06 input | A name input with a default and a length limit, read by a condition |
| 07 timed | A timed choice whose default is a silent option |
| 08 memory | A cross-run flag and a memory marked option |
| 09 stage | Stage directions: background, show, music and weather |
| 10 ending | A new ending and a branch route checked first |

## Scoring

```sh
cd packages/cerita_tools
dart run tool/agent_bench.dart prepare 04 /tmp/bench/04   # copies the story, prints the task
dart run tool/agent_bench.dart score 04 /tmp/bench/04     # JSON, exit 0 when passed
```

A run **passes** when both hold:

- **Lint clean:** no errors and no warnings from `cerita_tools lint`. Notes do not count. Asset checks are off,
  since the story has no asset files.
- **Done:** every check for the task holds. The checks read the compiled JSON, so any spelling of the script
  that means the same thing passes. They test what the task asks for, not how the reference solution writes it.

`dump <dir>` prints the compiled story, which helps when a check needs to change.

## Protocol

Each task runs in a fresh copy of the story, in a new agent session, once per condition and agent.

1. `prepare NN <dir>`, then start the agent with `<dir>` as its working folder.
2. Send the preamble for the condition, then the task text.
3. **First attempt.** When the agent stops, run `score`. Record `lint_clean` and `done`.
4. **One fix round**, only when lint is not clean. Send the lint problems from the score, word for word, after
   "Lint reports these problems. Fix them:". Score again.
5. Record both scores in the results table below.

The agent may read any file in `<dir>` but runs no commands. The fix round is the harness's job, so the first
attempt shows what the agent knows, not how fast it can loop on lint.

### Preambles

Baseline, which is what an agent has today:

> You are editing a Cerita Engine story in this folder. Scripts are in `scripts/`, written in the `.cerita`
> language, and the YAML files hold the profiles, channels and clues. The language is described in
> `<repo>/specs/authoring-toolkit.md`. Every line of text needs Indonesian (`id`) and English (`en`). Don't run
> cerita_tools, dart or any build, lint or test command. Reading and editing files is fine. Make the change below
> and stop.
>
> Benchmark rules: read only files inside `<dir>` and the specification file above. Don't open any other file in
> the repository, because it holds the reference answers. Don't delete files. When done, reply with one line
> naming the files you changed.

After CE-12 v1: the same preamble. Only lint changes, so the fix round sends the new messages.

### Conditions

| Condition | Agents |
|-----------|--------|
| Baseline, before CE-12 | Claude Code, Codex |
| After CE-12 v1 | Claude Code, Codex |

The target (§5): after CE-12 v1, both agents pass all 10 after the fix round, and first attempts stay at 9 of 10
or better.

## Results

| Date | Condition | Agent | First attempt | After one fix | Notes |
|------|-----------|-------|---------------|---------------|-------|
| 2026-12-15 | Baseline | Claude Code (Opus 5.5) | 9/10 | 10/10 | 06 missed `default.en` on the input |
| 2026-12-15 | Baseline | Codex (gpt-6.2-sol, default effort) | 9/10 | 9/10 | 06 missed `default.en`. In the fix round it reworded the `en` prompt line instead |
| 2026-12-19 | After CE-12 v1 | Claude Code (Opus 5.5) | 10/10 | 10/10 | No fix round needed |
| 2026-12-19 | After CE-12 v1 | Codex (gpt-6.2-sol, default effort) | 10/10 | 10/10 | No fix round needed |

All 20 first attempts did the task (every check held). The only lint problem was the same in both: `input NAME
default=Raka` with no `default.en`, reported as "Missing 'en' text" on a line whose prompt already has `en` text.
The message names neither the field nor the fix, so one agent guessed right and one guessed wrong. The
specification is 550 lines, so a 400 line guide would save little context. CE-12 was rescoped to clearer lint
messages first (decision D8 in the PRD).

After CE-12 v1, all 20 first attempts lint clean and pass their checks, so the target is met. Both agents wrote
`default.en=Raka` on task 06 from the start. That came from the specification, not from lint: the agents don't
see lint on the first attempt, and CE-12 added lint example output to `specs/authoring-toolkit.md`, including
"The input's default has no 'en' text. Add default.en=…". So this run doesn't test the new messages in a fix
round, because no run needed one. `test/messages_test.dart` checks each message's wording instead.
