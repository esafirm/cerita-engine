# Backlog

Work that is known but not scheduled. Specs come first: update `specs/` before the code, like the rest of the engine. Why an item was deferred, and the calls made while finishing others, are in [`docs/decisions.md`](docs/decisions.md).

## Device checks

Most of the engine was checked on an Android emulator (see "Device checks" in the decisions log). These still need a real device or a desktop:

- **By ear:** music and ambience fades, the volume sliders, the ringtone loop of a `ring=` call and the keypad click.
- **By hand:** the vibration while a call rings.
- **On a desktop:** mouse wheel rollback.
- **In a debug run on a device:** story reload on hot reload.

## Next

Agreed, in this order. Each stands alone. The PRDs are in review.

- **[CE-09 Route coverage](specs/backlog/09-route-coverage.md).** A `cerita_tools coverage` command that plays every route headlessly, across up to three playthroughs, and reports the endings, clues and gallery items no route reaches, the condition in the way, and a replayable route to each ending.
- **[CE-10 Story observer](specs/backlog/10-story-observer.md).** Story and player events (choices, endings, rollback, the last position played) that the app forwards to its own analytics, plus a playtest log. Events carry ids and numbers only, never what the player typed.
- **[CE-11 Custom item types](specs/backlog/11-custom-item-types.md).** A `CUSTOM` item whose widget the app registers, with outcomes the linter, graph and coverage can follow, and a `custom` statement in `.cerita`.

## Ideas

Bigger features worth doing, not scheduled yet.

- **More phone apps.** An email inbox, a social feed or notes next to the messenger, so a hybrid story can put a clue in a post or a mail. Seawall's plot already turns on an email, told through chat and narration.
- **Animated sprites.** Eye blinks and mouth flaps from layered frames, with the mouth moving while a voice clip plays. Much cheaper than Live2D or Spine.
- **Downloadable episodes.** Story packs fetched after install, so new chapters ship without an app update. Needs a remote source for the asset loader, pack versions that old saves can still load, and an integrity check. Seawall sells Day 3 onwards but bundles every day.
- **Editor support for `.cerita`.** Syntax highlighting, lint results in the editor and go to label, built on `cerita_tools`' parser and linter.

## Dropped until a story asks

Crossfade music, rollback in chat and call scenes, achievements, gallery unlock conditions and real-time waits. Neither story needs them. The decisions log says what would bring each one back ("Four backlog features are dropped until a story asks for them" and "Real-time waits are dropped until a story asks for them").
