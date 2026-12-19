# Backlog

Work that is known but not scheduled. Specs come first: update `specs/` before the code, like the rest of the engine. Why an item was deferred, and the calls made while finishing others, are in [`docs/decisions.md`](docs/decisions.md).

## Device checks

Most of the engine was checked on an Android emulator (see "Device checks" in the decisions log). These still need a real device or a desktop:

- **By ear:** music and ambience fades, the volume sliders, the ringtone loop of a `ring=` call and the keypad click.
- **By hand:** the vibration while a call rings.
- **On a desktop:** mouse wheel rollback.
- **In a debug run on a device:** story reload on hot reload.

## Next

- **[CE-12 Authoring with agents](specs/backlog/12-agent-authoring.md).** Lint messages that say which attribute is wrong and how to fix it, `lint --json` with "did you mean" suggestions, and a lookup command for where names are defined and used, so AI agents fix their own scripts from lint alone. v1 is built: clearer messages, `lint --json`, suggestions and `lookup`, with `lookup --list conversations` as the story map. What is left is the benchmark run after v1. A language guide is a Could, built only if harder tasks show the need.

[CE-09 Route coverage](specs/backlog/09-route-coverage.md), [CE-10 Story observer](specs/backlog/10-story-observer.md) and [CE-11 Custom item types](specs/backlog/11-custom-item-types.md) are done. The CE-09 and CE-10 PRDs each list a v2: coverage in the developer panel and more than one route per ending (CE-09), and coverage merged with playtest logs (CE-10).

## Ideas

Bigger features worth doing, not scheduled yet.

- **More phone apps.** An email inbox, a social feed or notes next to the messenger, so a hybrid story can put a clue in a post or a mail. Seawall's plot already turns on an email, told through chat and narration.
- **Animated sprites.** Eye blinks and mouth flaps from layered frames, with the mouth moving while a voice clip plays. Much cheaper than Live2D or Spine.
- **Editor support for `.cerita`.** Colors, live lint problems and go to definition in an editor, through the standard language protocol. Parked while scripts are mostly written by agents (CE-12). It can reuse CE-12's lookup.
- **Downloadable episodes.** Story packs fetched after install, so new chapters ship without an app update. Needs a remote source for the asset loader, pack versions that old saves can still load, and an integrity check. Seawall sells Day 3 onwards but bundles every day.

## Dropped until a story asks

Crossfade music, rollback in chat and call scenes, achievements, gallery unlock conditions and real-time waits. Neither story needs them. The decisions log says what would bring each one back ("Four backlog features are dropped until a story asks for them" and "Real-time waits are dropped until a story asks for them").
