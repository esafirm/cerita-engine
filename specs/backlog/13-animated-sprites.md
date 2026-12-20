# PRD: Animated sprites (CE-13)

## 1. Document information

| | |
| :--- | :--- |
| **Status** | Done. Written and built in one pass, without a review round (see the decisions log) |
| **Author** | Esa Firman |
| **Last updated** | 2026-12-19 |
| **Type** | Lean PRD (product scope only) |
| **Priority** | Should. No story milestone: Seawall's voiced lines are the first user, once its art has frames |
| **Related features** | Character profiles (data schema §2), the VN sprite stage (presentation modes §2.1), voice lines and the audio system (§3), `profiles.yaml` (authoring toolkit §1.2), story linter, asset checks, player settings (CE-04), reduced motion |

## 2. Executive summary

Characters on the VN stage blink now and then, and the speaker's mouth moves while their voice clip plays. Each
expression can name a few extra images: eyes closing, and a mouth open. The stage draws them over the
expression's sprite at the right moments. A story without them looks exactly as it does today.

It's the cheap version of a living character. No rig, no Live2D or Spine runtime, and no new tool for the
artist: the frames are layers exported from the same file as the sprite.

## 3. Problem & opportunity

**Context.** A VN character is one still image per expression. Seawall has voice clips for its lines, and the
character on screen stays frozen while they speak.

**The gap.**
- A voiced line from a still face reads like a narrator over a photo.
- Live2D or Spine would fix it, but they need rigged art, a runtime per platform and a licence. A small team
  can't make that art for a cast of eight.
- Layered blink and mouth frames are the usual middle ground in VNs, and the engine has no way to use them.

**Why now.** Both stories are done and Seawall's voice clips exist, so the mouths are the most visible thing
missing from its VN scenes.

## 4. Goals & objectives

- **Player:** characters look alive, and it's clear who is talking.
- **Story author:** add frames to an expression in `profiles.yaml` and get the animation with no other change.
- **Integrating developer:** no code needed, and a story without frames pays nothing.

## 5. Success metrics

| Type | Metric |
| :--- | :--- |
| **Primary** | The demo's Miki blinks on stage, and her mouth moves while her lines type out. Her other frames-free castmates look as they do today |
| **Primary** | With a voice clip playing, the speaker's mouth moves until the clip ends, and stops when the player moves on |
| **Guardrail** | A story without frames builds the same widget tree as before: no timers and no extra images |
| **Guardrail** | A missing frame file fails lint like a missing sprite, and at runtime shows the plain sprite instead of breaking the scene |
| **Guardrail** | Save slot thumbnails stay still |

### Counter-metrics
- Frames that don't line up with their sprite. The format says frames are drawn on the sprite's canvas (D1), so
  a misaligned frame is an art bug, not an engine setting to tune.

## 6. Non-goals

- ❌ Lip sync to the audio's loudness or phonemes. The mouth moves while a clip plays, at a natural pace.
  audioplayers gives no level meter, and a pre-computed track per clip is a pipeline for later (§15).
- ❌ Rigged animation (Live2D, Spine) or body motion beyond what a motion map moves (10.5).
- ❌ Animated chat avatars or call portraits. VN stage only.
- ❌ Making the frames for Seawall. That's an art task for its own pipeline, not engine work.

## 7. Key product decisions

| # | Decision | Chosen | Why / alternatives |
| :--- | :--- | :--- | :--- |
| D1 | Frame shape | Overlays on the sprite's canvas: the same width and height as the sprite, transparent except for the eyes or mouth. The stage draws the sprite, then the eyes frame, then the mouth frame | Full replacement frames can't blink and talk at once without a frame for every pair. Cropped overlays with an offset are smaller in memory but need a position per frame, which is easy to get wrong by hand. An artist exports overlays as layers from the sprite's file |
| D2 | Where frames live | Per expression, since eyes and mouths differ between poses. In `profiles.json` a `frames` map keyed by sprite file. In `profiles.yaml` an expression can be a map with `sprite`, `blink` and `talk` | Keeps `sprites` a plain list, so nothing that reads it changes. A list parallel to `sprites` would break silently when an expression is inserted |
| D3 | Blink | Every character on stage with `blink` frames blinks on its own clock, every 2 to 6 seconds, sometimes twice. The frames play in order and back, with 40 ms fades. Steps take 50 ms while closing and 75 ms from fully shut through reopening | A fixed interval looks mechanical, and characters blinking in sync look like puppets |
| D4 | When the mouth moves | While the speaker's voice clip plays and can be heard. A line with no voice, or with the voice turned off, moves the mouth while its text types out instead. Only the speaker's mouth moves. An offstage line, narration and skipped lines move no mouth | Voice is what the player hears, so it leads. Without it, typing is the only cue for "talking now". A muted clip moving the mouth with no sound looks like a bug |
| D5 | Mouth pace | A lip flap as most VN engines do it (Ren'Py's lip flap, Naninovel's layered characters): the sprite's own mouth, then the `talk` frames in order and back. Each step includes a 70 ms fade. The closed step lasts 100 to 140 ms and each other step lasts 140 to 180 ms. One `talk` frame is enough | The first build picked a random frame every 100 ms, and a painted demo mouth looked wrong. Varying the holds softens the beat while keeping the order artists draw for. Real lip sync is a non-goal |
| D6 | Reduced motion | Blinks and mouths keep moving | They are small and in place, like the fades that already stay. Reduced motion stops what moves across the screen: shake, pans, weather, wavy text |
| D7 | Still pictures | Save slot thumbnails don't animate. Title screens that put the cast on a `Poi` do | A thumbnail is a record of the moment. A title screen is meant to feel alive |
| D8 | Idle motion | A profile can name a motion map: one blurred image over the sprite, red for hair, green for cloth, blue for the shoulders. The shoulders rise 0.8% of sprite height about every 4 seconds. The hair drifts up to 2.2% about every 5 seconds and the cloth up to 0.6% about every 6. The head and legs stay still. Each character has their own pace and phase. Off without a map, and off with reduced motion | Asked for after the first demo: a character that only blinks still looks pasted on. Tilting or bending the whole sprite didn't read as a person standing. Layers for the hair and skirt would need the hidden parts painted, while a map is one small image. Opt-in because a robot or a statue shouldn't breathe. Unlike a blink, the whole body moves, so reduced motion stops it |

## 8. Target users

The story author, who adds frames to the cast, and the player, who sees them.

## 9. User stories

- As a player, I want the speaking character's mouth to move with their voice, so that I know who is talking and
  the scene feels alive.
- As a player, I want characters to blink, so that they don't look like cut-outs.
- As a story author, I want to add frames to one expression at a time, so that I can animate the main cast first.
- As a story author, I want lint to report a missing frame, so that a typo doesn't ship as a frozen face.

## 10. Functional requirements

**MoSCoW:** all Must, except 10.4 which is Should.

### 10.1 Story format (Must)
- `profiles.json`: a profile can have `frames`, a map from one of its sprite files to `{"blink": [...],
  "talk": [...]}`. Both lists are optional, and are files in `sprites/` like the sprite itself.
- `profiles.yaml`: an expression is a file name as today, or a map with `sprite` and optional `blink` and `talk`,
  each one file or a list. It compiles to the `frames` entry for that sprite.
- Given `neutral: { sprite: raka_neutral.webp, blink: [raka_neutral_blink1.webp, raka_neutral_blink2.webp],
  talk: raka_neutral_talk.webp }`, Raka blinks through both blink frames and back, and alternates the closed and
  open mouth while he speaks.

### 10.2 Stage (Must)
- Blinks and mouths as D3 to D5. The eyes and mouth frames are drawn over the sprite, so a character can blink
  mid-sentence.
- An expression change cross-fades the whole character, frames included, as today.
- The frames of the expression on stage are loaded before they're used, so the first blink doesn't flash.
- A frame that fails to load shows nothing, so the plain sprite shows through.
- With no frames, the stage builds what it builds today.

### 10.3 Tools (Must)
- The linter (JSON and `.cerita`) reports a missing frame file like a missing sprite, at the expression's line
  in `profiles.yaml`.
- It reports a `frames` key that isn't one of the profile's sprites.
- `cerita_tools assets` lists frames as sprites.
- `profiles.yaml` rejects unknown keys in an expression map, an expression map without `sprite`, and an empty
  frame list.

### 10.4 Size check (Should)
- A debug build reports a frame whose size isn't its sprite's (D1), once per file.

### 10.5 Idle motion (Must)
- `motion: miki_motion.png` on a profile (JSON and `profiles.yaml`) names a motion map in `sprites/`, and the
  character moves on the VN stage as D8. A value that isn't a file name is a `profiles.yaml` error.
- An expression can have its own map, for a pose that moves differently: `motion` in its `profiles.yaml` map, or
  in its `frames` entry in JSON. It takes the place of the profile's map for that pose only.
- Only what the map marks moves, more where it is brighter. Black, like the head, stays still. The sprite and its
  blink and talk frames bend together, from one pose. In an expression change, the pose fading out keeps its own
  map.
- The linter reports a missing map like a missing sprite, at its `profiles.yaml` line, or at the expression's for
  an expression's map. `cerita_tools assets` lists maps as sprites.
- In a pose without a map, with a map that can't be read, and with reduced motion, the character stands still.
  Save thumbnails stand still too.

## 11. Key flows

1. The artist exports `raka_neutral_blink1`, `_blink2` and `_talk` as layers of the neutral pose's file.
2. The author turns `neutral: raka_neutral.webp` into the map form in `profiles.yaml` and compiles.
3. `cerita_tools lint` passes.
4. The player reaches a voiced Raka line. He blinks while he waits on stage, and his mouth moves until the clip
   ends.

## 12. Relations to existing features

| Feature | Today | Relationship |
| :--- | :--- | :--- |
| Sprite stage | One still image per expression, cross-faded | Draws the frames over it (10.2) |
| Voice lines | Played and ducked by the audio system | The audio system also says whose voice is playing (D4) |
| Player settings | Voice volume, per-character volume | A muted voice falls back to typing (D4) |
| Reduced motion | Stops shake, pans, weather, wavy text | Leaves blinks and mouths moving (D6) |
| Save slots | Thumbnails draw the stage | Stay still (D7) |

## 13. Dependencies & assumptions

- Assumes the art is drawn at one framing per expression, as `head` already assumes.
- Assumes decoded frames fit in memory: a full-canvas overlay decodes as big as its sprite (D1). Three characters
  on stage with three frames each is twelve sprite-sized images instead of three.

## 14. Risks & mitigations

| Risk | Mitigation |
| :--- | :--- |
| Memory on low-end phones with big sprites and many frames | Only the frames of expressions on stage are loaded. Cropped overlays (D1) are the fallback if a device struggles |
| A clip that is mostly silence moves the mouth through the pauses | Accepted for v1 (non-goal). A pre-computed mouth track is v2 |
| Misaligned frames | D1 makes them an art bug, and 10.4 reports a size mismatch |

## 15. Phasing

- **v1:** 10.1 to 10.4.
- **v2:** a mouth track per voice clip, generated by the voice tool from the audio's loudness, so the mouth closes
  in pauses. Cropped overlays if memory needs it.

## 16. Open questions

- Should Seawall get frames? It needs art for 40-odd expressions. Recommendation: the main three characters'
  neutral poses first, and judge the effect on a device before the rest. Owner: Esa.

## 17. Glossary

See the [shared glossary](README.md#shared-glossary). Additional terms:

| Term | Meaning |
| :--- | :--- |
| Frame | An overlay image drawn on an expression's sprite: eyes closing (`blink`) or a mouth open (`talk`) |
| Blink frames | The images an expression shows, in order and back, when the character blinks |
| Talk frames | The open mouths an expression flaps through while the character talks, usually one. The sprite itself is the closed mouth |
