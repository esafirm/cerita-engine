# Backlog

Work that is known but not scheduled. Specs come first: update `specs/` before the code, like the rest of the engine. Why an item was deferred, and the calls made while finishing others, are in [`docs/decisions.md`](docs/decisions.md).

## Device checks

Most of the engine was checked on an Android emulator (see "Device checks" in the decisions log). These still need a real device or a desktop:

- **By ear:** music and ambience fades, the volume sliders, the ringtone loop of a `ring=` call and the keypad click.
- **By hand:** the vibration while a call rings.
- **On a desktop:** mouse wheel rollback.
- **In a debug run on a device:** story reload on hot reload.

## Dropped until a story asks

Crossfade music, rollback in chat and call scenes, achievements and gallery unlock conditions. Neither story needs them. The decisions log says what would bring each one back ("Four backlog features are dropped until a story asks for them").
