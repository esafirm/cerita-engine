# Presentation Modes Specification

Cerita Engine separates narrative state from UI rendering. A story can use **Messenger / Chat Mode**, **Visual Novel Stage Mode**, or switch between them when `EngineListener.onNewScene(Scene)` fires.

---

## 1. Messenger / Chat Mode (*Salah Sambung 3* Style)

Activated when `scene.mode == "CHAT"`. Emulates a modern mobile messaging application.

### 1.1 Layout & Components
- **Top App Bar**:
  - Displays the active contact's avatar and `name`, and under them a subtitle: the scene's `time`, then the status.
  - The time is written the way the player's language writes a time, like the story's own timestamps: `"23:58"` shows as `"11:58 PM"` in English and `"23.58"` in Indonesian (`CeritaStrings.clock`). Time that isn't `HH:MM` shows as written. The header shows no day: a messenger doesn't, and the chapter and the story's timestamps already say it.
  - The status is the scene's `status` when it sets one (data schema §3), else the channel's `status`, else the contact's `bio`. A scene with `"status": null` shows none, for a flashback where the channel's "last seen" would contradict the story.
  - The time comes first and the subtitle wraps onto a second line before it is cut, so a long status is what gets cut short, never the time. While a message is being typed the subtitle says so instead (`"typing…"`).
  - Action buttons for **Profile Details** (one-on-one threads only: a group has no one profile), **Gallery**,
    **Case Board** (stories with clues, §6) and **Chapter/Settings**.
- **Scrollable Message Timeline**:
  - Renders the delivered transcript for the active `channel_id`.
  - **Incoming Bubbles**: Left-aligned with character avatar and name; styled according to character theme.
  - **Outgoing (Player) Bubbles**: Right-aligned; automatically appended when the player selects a `CHOICE` or submits an `INPUT`.
  - **Someone else's phone**: a thread with an `owner` (data schema §2, chat threads) is on that character's phone. Their messages are outgoing bubbles, and their typing isn't shown, so the player reads the thread the way its owner saw it.
  - **System / Timestamp Dividers**: Centered pills for `NARRATION` items (`"Day 2 — 09:15 AM"`, `"Luna sent a photo"`).
- **Typing Indicator & Pacing**:
  - When the next item is an incoming `TEXT` or `MEDIA` item with `typing_delay_ms`, displays an animated typing bubble (`"Miki is typing..."`) before revealing the message and playing a notification SFX.
- **Rich Media Bubbles (`MEDIA`)**:
  - **Photo (`IMAGE`)**: Inline thumbnail with optional caption; tapping opens a full-screen pinch-to-zoom viewer.
  - **Voice Note (`AUDIO`)**: Inline audio player bubble with play/pause button, waveform/progress bar, duration, and optional transcript toggle.
  - **Video (`VIDEO`)**: Inline preview with play overlay.
- **Bottom Composer / Interaction Tray**:
  - **Normal Progression**: the thread moves on by itself, at the chat pacing.
  - **End of a scene**: when the thread has played out and the story would leave it next (another mode or thread, a new chapter, or the end), the tray shows **Tap to continue** and the story waits for a tap there or on the thread (§7).
  - **Choice Selection (`CHOICE`)**: Expands a tray of selectable reply cards at the bottom of the chat (with an optional countdown bar if `timeout_ms` is set). An evidence question shows the Case Board picker there instead (§6.3), and the presented clue is sent as a clue message (§6.4).
  - **Text Input (`INPUT`)**: Activates the message text field and Send button. With `"keyboard": "digits"` the number pad opens and only digits can be typed. Typing stops at `max_length`, and Send stays disabled until the answer has `min_length` characters (data schema §4.5). The VN dialog and the call view use the same field.

### 1.2 Phone calls (`CALL` scenes)
- **Layout**: like a phone's call screen. The caller's avatar and name over the blurred scene background, a status line (the call timer once the first line is spoken, or a narration line), the line being said as a caption, and the call buttons at the bottom. A tap anywhere else moves the call on.
- **Ringing** (`scene.ring`, data schema §3): the call is incoming. The phone rings with the `ring` sound on loop and vibrates, the status reads "Incoming call", and the story waits with its first line until the player taps **Answer**. Without `ring` the call is already connected when the scene starts, like a call the player makes.
- **Call buttons**: every one works.
  - **Mute** and **Speaker** toggle. Mute shows a muted microphone next to the status.
  - **Keypad** swaps the buttons for a dial pad that plays key clicks and shows the keys pressed. **Hide** brings the buttons back.
  - **Hold** stops the line and the story, and the status reads "On hold". Taking the call off hold says the line again.
  - **End call** and **Decline**: with the scene's `hangup` target (data schema §3) the call ends ("Call ended") and the story goes on there after a moment. Without it the call can't be ended: the player's character says why in a narration card over the buttons (the scene's `stay` line, or "Not now. I need to hear this."), and the call goes on ringing or talking. The card goes after about 3 seconds.
- **Choices, inputs and evidence** take the place of the call buttons while they are open.

### 1.3 Phone apps (`MAIL`, `FEED` and `NOTES` scenes, CE-14)
Three apps next to the messenger: an **inbox**, a **feed** and **notes**. The story opens one the way it opens a
chat (data schema §3), and the app shows what the story delivers into it (data schema §4.14). Each app is a list
and one opened item, drawn by `PhoneAppView`.

- **Header**: the app's name ("Mail", "Feed", "Notes"), and under it whose phone it is when the scene has an
  `owner` ("Sekar's phone"). An opened item has a back arrow to the list. The scene's time shows like a chat's.
  Action buttons for **Gallery**, **Case Board** and the menu, like a chat.
- **Inbox**: mails newest first, each with its sender, subject, time and the start of its body. A mail the story
  hasn't opened yet is unread: bold, with a dot. An opened mail shows its subject, then the sender with avatar and
  time, the recipients (to and cc), the body and its photo. The player's replies follow it as their own mails,
  "Re:" its subject. With no mail opened, they answer the newest one.
- **Feed**: posts newest first, each with the account's avatar, name, handle and time, the text, the photo, and
  the like and comment counts as written (the comment count is at least the comments shown). Tapping a post opens
  it with its comments under it. Tapping an account opens its profile: avatar, name, handle, bio and its posts so
  far. The player's replies are comments by the phone's owner under the opened post, or the newest one.
- **Notes**: notes by title, newest change first, with the date of their last entry. An opened note shows its
  title, then each entry under its date, with its photo. The player's replies are entries of the opened note.
- **What the story opens**: the story opens a mail, a post, a note or a profile (`OPEN`). A note entry opens its
  note. The player can go back to the list and open anything already delivered, which doesn't change the story.
  A newly opened item scrolls to the top, a new note entry into view.
- **Photos** open full screen like a chat photo (`ImageViewerPage`).
- **Pacing**: mails, posts, comments and note entries move on at the chat pacing, a mail or a post with the media
  pause. A line in an app (`TEXT`, `NARRATION`, a `MEDIA` caption) shows over the tray as a caption card with the
  speaker's name, and waits for a tap like a VN line, since the next line takes its place. The end of a scene waits
  for a tap (§7.1).
- **Prompts**: choices, inputs, evidence questions and custom steps open in the tray, as in a chat. Without one
  the tray shows **Tap to continue** when the story waits.
- **Someone else's phone**: with an `owner`, the app is that character's, and their replies are written as them.
- **History**: everything the app shows comes from the transcript, so saves, load, rollback and a language switch
  bring it back as it was. An app's content is per app and per phone across scenes: Raka's inbox on Day 7 still
  has Day 5's mail.

### 1.4 Phone in the menu (CE-14)
Once the story has opened an app, the in-game menu has a **Phone** entry. It lists the apps used so far, each on
its phone ("Mail", "Notes · Sekar's phone"), and opens each read-only with everything delivered so far: the same
`PhoneAppView` without the tray. It reads the transcript, so a new game has none, and a load shows what that save
had. The story waits while it's open, like the Case Board.

---

## 2. Visual Novel (VN) Stage Mode

Activated when `scene.mode == "VN"` (default). Evolves `SimpleConversation`, `Poi`, and `DialogueBox`.

### 2.1 Layout & Components
- **Background Layer (`Poi`)**:
  - Full-screen scene background (`scene.background`) with cross-fade transitions when changing scenes.
  - Full-screen overlay support for `MEDIA` items of type `"CG"`.
  - **Held CGs** (the `cg` stage action): a full-screen CG over the background and characters, under the dialogue box, that stays while the lines after it play. Swapping in another image cross-fades under the same camera, so a scene can step through variants of one CG. Shake and flash still hit it. Weather is drawn under it.
  - **CG camera** (`cg_move`): a slow push-in or pan on the held CG, eased in and out, that keeps going while the player reads on. Rolled-back or skipped lines show the camera where it ends.
- **Character Sprite Stage (`Poi`)**:
  - Supports up to 5 simultaneous character slots (`far_left`, `left`, `center`, `right`, `far_right`). The 3 inner slots keep their wide spacing until a `far_*` slot is used.
  - Characters are tracked by profile id, so moving one to another slot slides it across instead of fading it out and in.
  - Active speaker is rendered at full opacity and slight scale-up; inactive sprites on stage are dimmed.
  - **One scale for the cast**: a profile's `height` and `head` (data schema §2) size its sprites against the others, like one camera on everyone. The head, from the top of the hair to the chin, says how big the art draws the character: it comes out as 1/6 of the character's height with the top of the hair at that height, so every head is in proportion to its character whether the art cuts them at the knee or the thigh. The whole head counts, hair included, because that is what the eye compares: measuring only the face (eyes to chin) made characters drawn with big low eyes and a short chin look big-headed. The sprite cut highest up the body sits on the stage's bottom edge and the others reach below it. The top of the highest sprite of the whole cast reaches 82% of the stage height, and a character keeps their size whoever else is on stage. Without heights every sprite is as tall and stands on the bottom edge.
  - **Crowds**: on a narrow (portrait) stage the camera barely pulls back for a crowd (80% with two, 66% with three or more) and the characters overlap a little instead of shrinking into dolls against the background. Two or more stand evenly around the middle, left to right in slot order, half the stage width apart with two and 34% with three, so all three faces stay clear. A lone character stands at its slot, kept on screen. On a wide stage the slots are fixed shares of the width, the far ones half on screen, and the size drops to 66% with three or more. When a character enters or leaves, the others ease to their new size over the sprite transition. Characters keep a fixed paint order: the speaker is not moved to the front.
  - A line spoken by someone off stage (`offstage`, data schema §4.1) leaves the stage as it is and dims everyone on it.
  - An expression change fades the new sprite in over the old one, then fades the old one out under it, so the character is never see-through midway. The change starts once the new sprite is decoded: until then the old one stays, so a pose not shown before doesn't blink out on a slow phone.
  - Smooth sprite swapping when a character changes expression (`123aaa:0` -> `123aaa:2`).
  - **Blinks and talking** (CE-13): an expression with `frames` (data schema §2) comes alive.
    - Every character on stage with `blink` frames blinks on its own clock, every 2 to 6 seconds and now and then
      twice, so the cast never blinks in sync. Frames fade over 40 ms. Steps take 50 ms on the way down and 75 ms from fully shut back to open.
    - The speaker's mouth moves while their voice clip plays and can be heard. A line that won't be heard, with no
      `voice` or with the voice or that character's volume at 0, moves the mouth while its text types out instead.
      Narration, offstage lines and skipped or rolled-back lines move no mouth.
    - While talking, the mouth flaps as in most VN engines: the sprite's own mouth, then the `talk` frames in order
      and back. Steps last 100 to 140 ms closed and 140 to 180 ms otherwise, including a 70 ms fade.
      With one `talk` frame it just opens and closes. It is not lip sync: a
      pause in the clip doesn't close the mouth.
    - The frames of the expression on stage stay mounted, so the first blink doesn't wait for one. A frame
      that fails to load shows nothing, and the sprite shows through. An expression change cross-fades the whole
      character, frames and all.
    - Reduced motion leaves blinks and mouths moving: they stay in place, like fades. Save slot thumbnails stay
      still. A title screen that draws the cast on a `Poi` with frames blinks.
  - **Idle motion** (CE-13). A character with a motion map (`motion`, data schema §2) moves only where the map says.
    The shoulders rise by 0.8% of sprite height about every 4 seconds. The hair drifts sideways up to 2.2% about
    every 5 seconds and the cloth up to 0.6% about every 6, the tips trailing the roots. The head and the legs stay
    still. Each character has their own phase and pace (within 10%). Eyes and mouth bend with their sprite. An
    expression can have a map of its own for a pose that moves differently, and a pose fading out in an expression
    change keeps its map. Motion is off in a pose without a map, with reduced motion and in save thumbnails.
- **Stage Direction (`STAGE` items)**:
  - Character and background `transition`s: `fade`, `dissolve`, `fade_black`, `slide_*`, `zoom`, `wipe_*`, `none`. Without one, the skin's default transition is used.
  - Camera: `shake` and `flash` play once; `zoom` scales the background and characters towards a slot.
  - Weather: a particle layer (`rain`, `snow`, `sakura`) between the characters and the dialogue box.
  - In Skip mode stage directions apply instantly.
- **Dialogue Box (`DialogueBox`)**:
  - Positioned at the bottom of the screen.
  - Speaker nameplate badge showing `Profile.name`.
  - Typewriter text animation with tap-to-complete (first tap finishes the typewriter animation; second tap advances to `engine.next()`).
  - Text tags (data schema §6): styles, `{shake}` / `{wave}` letters, speed changes and pauses. At a `{w}` the box shows its "next" indicator, and a tap types the rest of the line. The text keeps its final layout while it types, so words don't jump between lines.
- **Interactive Overlays**:
  - **`CHOICE` Modal**: Centered or bottom-anchored list of choice buttons over a dimmed stage; locked choices (failing `condition`) can either be hidden or shown disabled with a lock icon. Choice text can have text tags (data schema §6).
  - **`INPUT` Dialog**: Prompt modal with text field and confirmation button.
- **NVL Page** (`textbox: "nvl"`):
  - The lines of the current page fill a dimmed full-screen panel over the stage, newest at the bottom, older ones scrolling off the top. Characters stay visible behind the panel.
  - Speaker lines start with the character's name. Narration is plain. The player's answers are shown too.
  - Only the newest line types out. Choices and the input prompt appear over the page.
  - `STAGE` `page` actions and new conversations start a new page.
- **VN Quick Controls**:
  - **Backlog / History**: View recently spoken lines. Lines that can be rolled back to have a rewind button, and voiced lines a button to play their voice again.
  - **Back**: Rolls back to the previous line (engine §7). A mouse wheel scroll up does the same. Rolled-back lines and stage changes show instantly.
  - **Auto / Skip**: Auto-advance dialogue after a reading delay, or fast-forward previously read text (all text with the `skip_unread` setting).
  - **Quick Save / Quick Load**: Saves to and loads from the quick slot without leaving the stage.
  - **Hide**: Hides the dialogue box, overlays and controls to look at the stage or a CG. Any tap brings them back. Holding the stage anywhere but a control does the same until the finger lifts (`HoldToPeek`: a hold that starts on a button, a choice or a menu entry does nothing). Anything with a `MouseRegion`, which every `InkWell` and Material button has, counts as a control, so a skin's own buttons made of a plain `GestureDetector` wrap it in one. Auto and skip wait while the UI is hidden and carry on when it comes back.
  - **Case Board**: Opens the board (§6) in stories with clues, with a badge counting new clues.
  - **End of a scene**: a stage direction or wait that ends a scene leaves a pulsing **Tap to continue** over the stage, and the next scene waits for the tap (§7).
  - **Keyboard** (desktop and web): Space or Enter advances (or finishes the line typing out, like a tap), Escape opens
    the in-game menu (or brings a hidden UI back), Page Up or Arrow Up rolls back, and H hides or shows the UI. The
    keys reach the stage only while it has focus: a text field (the input prompt) keeps the keys it types, and an
    open menu, sheet or dialog takes them. Over a choice or the input prompt only Escape and H work, so Enter never
    picks for the player.
  - **Reduced motion**: with the platform's reduce-motion setting (`disableAnimations`) the stage doesn't shake,
    a flash is a soft tint instead of a full-screen strobe, weather particles hang still, a zoom or `cg_move` cuts
    to its framing instead of panning, and `{shake}` / `{wave}` text (data schema §6) stays still. Fades stay.
  - **Screen readers**: the dialogue box reads the whole line once with its speaker, not each letter as it types.
    Call buttons read as buttons with their label (**End call** for the red one), and the send buttons and the call
    menu have tooltips. The rest of the screen reader and text size rules are in §8.

---

## 3. Audio System (`AudioHelper`)

- **Channels**: music, ambience, sound effects and voice. Music, sound and voice volumes come from the player settings, ambience follows the sound volume, and each character's voice can be turned down on its own. Ducking lowers the music relative to its setting.
- **Background Music (BGM)**:
  - Loops `scene.music` via `AudioHelper`.
  - Avoids restarting the track if the new scene specifies the same `music` file already playing.
  - A track change fades the old track out and the new one in (`fade_ms`, default 1 s). Stopping fades out too.
- **Ambience**: Loops `scene.ambience` / `STAGE` `ambience` under the music, with the same fades and lifecycle.
  - Automatically pauses on `AppLifecycleState.paused` and resumes on `AppLifecycleState.resumed`.
- **Sound Effects (SFX) & Voice Notes**:
  - Separate audio channel for one-shot UI/message sounds (`item.sfx`) and voice-overs/voice notes (`item.voice` or `MEDIA` audio) so BGM continues uninterrupted (or ducks slightly in volume).
  - Sound effects can overlap: a few players take turns.
  - A voice line stops when the story moves on. Its speaker's voice volume applies.
- **Voice per language**: voice-overs and voice notes resolve `name.<locale>.mp3` before `name.mp3` against the
  asset manifest (`LocalizedAssets`, loaded once per bundle). The active locale picks the clip. A voice note
  that is not playing reloads its clip after a language switch.

---

## 4. Meta-Game Screens

1. **Collectibles Gallery**:
   - Grid view categorized into **Photos / CGs**, **Voice Notes**, and **Videos**.
   - Only the kinds the story has get a tab. A story with a single kind shows its grid without tabs, under the
     kind's name, and a story with nothing to collect says so instead of showing empty tabs.
   - A CG held with the `stage` `cg` action is listed like a `MEDIA` CG, by its `title` (data schema §4.12).
   - A voice note plays at the player's voice volume and, opened from a running story, ducks the music.
   - Locked items display a silhouette/placeholder with a hint (e.g., *"Unlocked in Day 3"*); unlocked items (matched against `unlocked_media_ids`) can be viewed or replayed at any time.
2. **Endings Collection**:
   - Displays all story endings (`unlocked_ending_ids` vs. total endings), showing the ending badge (`TRUE`, `GOOD`, `BAD`, `SECRET`), title, and summary for completed routes.
3. **Chapters** (CE-07):
   - Two views of the checkpoints, switched from the app bar: a **flowchart** and a **list**. The flowchart is the
     default when the story branches (a node leads to two or more nodes), otherwise the list.
   - **Flowchart**: the route map (authoring tools §2.1) drawn top to bottom, one row per layer, with lines from each
     node to the nodes it leads to. Reached checkpoints show their chapter (or day) and title, and how many of the
     endings after them were found ("1 of 3 endings found"). Unreached checkpoints show "???" and can't be tapped.
     Reached endings show their badge and title, unreached ones only a lock.
   - **Flowchart layout**: the chart fits the screen's width and only scrolls down. Nodes are at least 136 dp wide
     (two fit across a 320 dp phone, at most 200 dp), so as many columns as fit. A row with more nodes than columns
     wraps onto more lines: checkpoints first, then endings, every line on the first line's columns. Lines into and
     out of a wrapped row run down the gaps between its columns, never under a node. A title wraps to two lines and
     the endings count is never cut. Every node is as tall as the tallest reached node's text in the player's
     language and text size.
   - Tapping a reached checkpoint offers **Play from here** (continue from the checkpoint with its saved variables)
     and **Replay this chapter**, the same as the list.
   - **List**: every checkpoint in day order with a timeline, as before. Unlocked ones continue from there, and a
     button replays just that chapter.
   - **Replay** plays only that chapter (engine §8) and returns when it ends, without touching the saves.
4. **Save / Load Slots**:
   - Autosave, quick save and manual slots with chapter, title and time.
   - Each slot has a thumbnail drawn from its saved stage: background, characters, weather (still) and a CG held
     over them, so a save made during a held CG shows the CG, not the scene behind it. Chat and call saves show the
     mode instead.
   - Saving over a slot in use asks first (**Overwrite save?**). The quick save and manual saves have a delete
     button that also asks first. The autosave can't be deleted: the next scene writes it again.
   - Manual slots default to 1, 2 and 3. Apps pick others with `SaveSlotsScreen(slots:)`.
5. **Music Room**:
   - Every track of the story, in story order. Tracks in `heard_music` can be played, the rest are locked.
6. **Settings**:
   - Text speed (with a preview line), auto-forward delay, skip unread text, chat pacing (from the author's pace to instant), and music / sound / voice volumes (engine §5.3). Changes apply right away, also to a running story.
   - A voice volume for each character with voiced lines.
   - Language, when the story offers more than one (§5).
7. **Credits** (CE-08):
   - Shown from the title screen when the story has a `credits.json` (data schema §9). Without one, apps leave the entry out (`loader.loadCredits()` returns null).
   - The sections with each person and role, then the third-party assets with title, author, source, license and note, in the active language. A button at the end opens the open-source licenses page (`showLicensePage`).
   - **Rolling credits**: when the player leaves the summary of an ending listed in `roll_after` (Back to title or All endings), the credits scroll up over black, then the game goes where the player asked. A tap skips them.
   - Skins restyle both through `StorySkin.credits`.

---

## 5. Language

Implements [CE-01 Bilingual stories](backlog/01-bilingual-stories.md) in `cerita_flutter`.

### 5.1 `StoryLanguage`

A `ChangeNotifier` holding the active locale, the story's `StoryLocales` and the engine string tables. Apps
provide it above the navigator with `StoryLanguageScope`, the same way as `StorySkinScope`:

```dart
final language = StoryLanguage();
await language.load(setup); // reads index.json and the saved pick
runApp(MaterialApp(
  builder: (context, child) => StoryLanguageScope(language: language, child: child!),
  home: ...,
));
```

- `load(setup)` picks, in order: the saved language, the device language (PRD 10.6, D4), the story's
  `source_locale`. Saved and device languages only count if the story lists them in `locales`.
- `select(locale)` switches and saves it as `PlayerSettings.locale` through `StorySetup.settings`.
- `StoryLanguage.of(context)` returns the scope's language. Without a scope it is a fallback with English
  engine screens and the story in its source language, which is how the engine looked before CE-01.

`StoryScreen` passes the language to its `StoryController`, which sets `engine.locale` and re-reads the
current line, speaker, chapter and WAIT banner in the new language. Everything else re-renders from the
transcript (`controller.itemOf(entry)`), so a switch mid-chapter changes the current line, the backlog, chat
history and menus at once, without touching progress.

### 5.2 Engine screens (`CeritaStrings`)

Every string the engine draws itself (in-game menu, HUD, toasts, dialogs, chat and call chrome, Save, Load,
Chapters, Gallery, Endings, Settings and Music room screens, ending summary) comes from
`StoryLanguage.of(context).strings`, a `CeritaStrings`. Built in: `CeritaStrings.en` and `CeritaStrings.id`.

- **More languages**: subclass `CeritaStrings` and pass `StoryLanguage(strings: {"ja": JaStrings()})`.
- **Lookup**: the active locale, else English. Without a picked locale, English.
- **Skins** read `StoryLanguage.of(context)` for the locale and translate their own text. The default skin
  and `AnimeVnSkin` use `CeritaStrings` for their HUD labels.
- **Apps** can use the same strings for their title screen (`newGame`, `continueGame`, `load`, ...).

### 5.3 Language switch

`LanguagePicker.show(context)` lists the story's `locales` by their `CeritaStrings.languageName`. The Settings
screen shows a Language row when the story has more than one locale, and so does the demo title screen.

---

## 6. Case Board & Evidence

*Backlog CE-05 and CE-06.* Only for stories with a `clues.json` (data-schema §8). A story without clues shows
no board entry, button, badge or notification anywhere.

### 6.1 Case Board screen (`CaseBoardScreen`)
- **Entry points**: an in-game menu entry (with the count of new clues), a button in the VN HUD
  (`VnHud.onCaseBoard`, with the same count as a badge) and a button in the chat top bar.
- **Layout**: the found clues grouped by chapter, newest chapter first (data-schema §8.2). Each clue shows its
  title, its image as a thumbnail, a marker when it is a `key` clue, and a "New" highlight until viewed. With
  `show_counts`, each chapter heading says "3 of 5 found". Chapters with no clue found yet aren't shown.
  Before the first clue, the board says so.
- **Detail**: tapping a clue opens a sheet (§7.2) with its title in the header, a key-clue marker, its image and full
  description. Tapping the image opens it in a full-screen sheet with pinch to zoom.
- **Viewed**: closing the board marks every clue it showed as viewed (engine §10.2), which clears the
  highlights and the count.
- **Pausing**: while the board is open the story holds: chat pacing, auto and skip wait, and a timed choice's
  countdown stops. Closing the board resumes them.

### 6.2 Clue notification
- When a clue is found (`EngineListener.onClueFound`), a short notification slides in at the top: "Clue found:
  Pier photo", with the clue's image if it has one. It disappears after about 3 seconds. Several clues found at
  once queue up. In VN it slides in under the HUD, so the HUD's buttons stay usable (a bar wrapped in
  `ClueNotifications.below` is kept clear).
- Tapping it opens the board at that clue's detail.
- No notification shows during an evidence question (§6.3), in any mode: it would cover the picker and open
  the board the question hides. Notifications still queued when the question comes are dropped. Their clues
  stay new, so the picker lists them and the board's badge counts them once the question is answered.

### 6.3 Picker mode (evidence questions)
- When the story reaches an evidence question, its prompt is shown as for a `CHOICE` (dialogue box, NVL page
  or chat tray). Once the prompt has been read, the board opens in picker mode: in VN over the dimmed stage, in
  chat in place of the reply tray.
- In VN the picker fills the space below the HUD, so nothing covers its prompt or countdown, and the HUD's
  backlog stays at hand to read again what was said.
- The picker lists every clue found in this playthrough (PRD CE-06 D1), grouped like the board, with the
  prompt on top. Tapping a clue opens its detail with **Present** and **Back**. Presenting needs this second
  tap, so a stray tap can't answer.
- With `timeout_ms`, a countdown bar runs over the picker, as for timed choices. When it runs out the picker
  closes and the timeout outcome plays.
- The board's normal entry points are hidden while the picker is open, and saving is unavailable, as for any
  pending choice.

### 6.4 Presented clue
- **VN**: the backlog and the NVL page show the player's line as "Presented: Pier photo".
- **Chat**: the clue is sent as an outgoing message: its image (tap to view full screen) with the title under
  it, or the title alone with a clue icon when it has no image. It stays in chat history.
- **Call**: the picker opens in place of the call buttons. The call view shows no player lines, so the presented
  clue appears in the backlog only.

### 6.5 Skin hooks
The board and the notification are drawn through `StorySkin`, so a game can make them a cork board, a notebook
or a case file:

| Hook | Draws |
| :--- | :--- |
| `caseBoardBackground(context, child)` | The board's backdrop behind the clue list, for the board and the picker. Default: the theme surface |
| `clueGroupHeader(context, ClueGroupHeader)` | A chapter heading, with its found and total counts when `show_counts` is on |
| `clueCard(context, ClueCard)` | One clue on the board or in the picker: title, image, key marker, "New" highlight and tap handler |
| `clueNotification(context, ClueNotice)` | The "Clue found" notification |

Hooks get the clue's text already resolved in the active language, the image's asset path and the callbacks.
Every label (board title, "New", "Clue found", "Present", "Presented", the counts) comes from `CeritaStrings`
(§5.2), in English and Indonesian.

---

## 7. Between scenes and sheets

### 7.1 The end of a scene
A scene that plays out by itself doesn't cut straight to the next one. When the story would leave the scene
before it shows anything else (`RealFsseEngine.peekExit`: the conversation runs out, or jumps into a conversation
with its own scene, or the story ends), and nothing but the clock would move it on (chat pacing, a `wait`, a
stage direction), it waits for a tap: `StoryController.sceneEndHeld`. The chat tray shows a **Tap to continue**
button, the VN stage and the call screen a pulsing **Tap to continue** pill.

What counts as leaving follows what the player sees switch: another mode or thread, any new VN conversation, a
new chapter (its card) or the end of the story. A chat that goes on in the same thread, with no new chapter,
moves on by itself. Auto and Skip don't wait: the player asked the story to move for them. A scene whose last line
already waits for a tap (a VN line, a call line) needs no extra one.

### 7.2 Sheets (`StorySheet`)
Every bottom sheet of the engine opens through `StorySheet.show`: the in-game menu, the backlog, a clue's detail,
a chapter's actions on the route chart, a picture shown full screen and the developer tools. They share one
frame, drawn by `StorySkin.sheet(context, StorySheetFrame)`: a handle, a header with an icon, the title and a
close button, and the body under a rule. A sheet is as tall as its body, but at least 40% of the screen and at
most 88%, and its body scrolls from there. The developer tools take the full 88% (`expand`). A picture takes the
whole screen below the status bar (`fullScreen`), in the same frame (`StorySheet.frame`).

- **In-game menu**: the main actions as a row of big buttons (`StorySheetAction`): Save, Load, Case Board (with
  its new-clue count) and Backlog. Phone (once the story has opened an app, §1.4), Settings, Gallery, Endings, Story
  variables and Developer follow as a list, and Back to title is set apart at the end.
- **Backlog**: the transcript, newest line at the bottom. A short backlog starts at the top of a 40% sheet.
- **Clue detail**: the clue's title in the header, then the key-clue marker, its image and its description.
  An expand mark on the image says a tap opens it full screen.
- **Picture** (`ImageViewerPage.open`, from a clue, a chat photo or the gallery): "Photo" in the header, the
  picture with pinch to zoom, and its caption under it. It grows out of the thumbnail that was tapped while the frame
  fades in around it, and shrinks back into the thumbnail on close. It has its own route rather than a modal
  bottom sheet, because the frame fades instead of sliding up, and the picture flies above that fade.

The default frame is a raised panel with rounded top corners. Last Seen draws it as one of its framed windows,
with an uppercase title, a dotted rule and a CLOSE tag.

---

## 8. Accessibility

- **Screen readers**: every control a screen reader reaches has a name. The VN stage reads as **Next line**, since a
  tap moves the story on; its background, sprites and held CG are left out, so a tap doesn't land on an unnamed
  picture. A photo in a chat reads as a button named by its caption (or **Photo**), a video preview by its caption
  (or **Video**), and the voice note button as **Play voice** or **Pause voice**. Choice options read as buttons,
  and a locked option as a disabled one. Avatars are left out, since the name is always next to them. The VN HUD
  is a node of its own, so the stage doesn't read its chapter name. Skins draw
  their own buttons, so each skin names its own; `ChoiceList` marks the options for every skin.
- **Text size**: the player's system text size is the larger text option. The engine doesn't clamp it, and the
  default screens hold up to Android's 2x on a 360 x 640 phone: the VN HUD's top buttons wrap onto a second line,
  the call screen's avatar shrinks to make room (only then: at normal size it keeps its full size), the call
  buttons' labels wrap, and a voice note's waveform narrows. In `cerita_ui`, the anime HUD's tags grow to 1.3x at
  most and its pills shrink to fit, and the title screen's small entries widen with their labels, so fewer fit a
  row instead of words breaking.
- **Motion**: see reduced motion in §2.1.
- **Tests**: `cerita_flutter/test/accessibility_test.dart` runs Flutter's labeled tap target guideline over the
  VN stage, a chat, a call, the menu, the backlog and the meta screens, and plays them at 2x text. The anime skin's
  HUD, choices and title menu have the same check in `cerita_ui`. Seawall's screens were checked on an emulator
  (decisions log, "Device checks").

---

## 9. Story observer

*Backlog CE-10.* The events, their fields and delivery are in [engine and state §11](engine-and-state.md#11-story-observer).
This section is what `cerita_flutter` adds: the setup, the measurements only the UI has, and the playtest log.

### 9.1 Setup

- `StorySetup(observers: [...])` takes any number of `StoryObserver`s. The setup makes one `StoryObservers` from
  them, so every story screen of the app run shares one session id, and passes it to each `StoryController`, which
  gives it to its engine. No observers, no events.
- `StorySetup(playtestLog: true)` adds the built-in playtest log (§9.3) to them. `sharePlaytestLog`, a
  `Future<void> Function(String text)`, is the app's share action, when it has one.
- The app decides on consent before it adds an observer that sends data anywhere. The engine adds no package for
  it.

### 9.2 What the UI adds

- **Answer timing.** `StoryController` keeps a clock for the step on screen. It starts when a `CHOICE`, `INPUT`,
  evidence question or `CUSTOM` step appears (delivered, or restored by a rollback), stops while `storyHeld` (the menu, backlog,
  Case Board, gallery) or while the app is in the background, and is read when `choose`, `present`, `submitInput`,
  `evidenceTimedOut` or `finishCustom` sends the answer. It goes into the `ItemResult` as `seconds`, with `timed_out` for a step
  with `timeout_ms`: true when its countdown ran out (`ChoiceList.onTimeout`, which skins wire to
  `choose(choice, timedOut: true)`, and `evidenceTimedOut`), else false.
- **Inputs.** `submitInput` marks a blank answer that stored the `default_value` as `default`.
- **Hang-ups.** `endCall` hands the hang-up to `RealFsseEngine.hangUp` (engine §8.2), with `declined` while the
  phone rings, instead of the developer `jumpTo`.
- **Player events**, sent through `RealFsseEngine.report` with the engine's envelope:

  | `event` | Sent when | Fields |
  | :--- | :--- | :--- |
  | `skip`, `auto` | The mode turns on or off | `on`. `by`: `player` (the HUD toggle) or `story`. `reason`, when the story stopped it: `choice` (a choice, input, evidence question or custom step), `unread` (Skip reached an unread line), `ending`, `wait` (a `WAIT`), or `restore`, `jump` or `gate` when a load, rollback, jump or gate cleared it |
  | `saved` | A quick save or manual save is written. Never the autosave | `slot`: `quick` or `manual`. `slot_id` for a manual slot |
  | `session_paused` | The app goes to the background, or the story screen closes | `reason`: `background` or `closed`. `at` is where the player is |
  | `session_resumed` | The app comes back from the background | `away_seconds` |
  | `settings` | The story screen opens (PRD 10.6) | `text_ms_per_char`, `auto_delay_ms`, `skip_unread`, `chat_pacing` |

- **Last position.** `session_paused` carries where the player is. An app killed in the background may never send
  it, so the playtest log names the last event's position as the last observed one (§9.3). The player may have
  read a few lines past it.

### 9.3 Playtest log

`PlaytestLog` (`cerita_core`, so it works headless and on every platform) is a `StoryObserver` that keeps events
as JSON lines in the story's own storage.

- **Storage.** `StoryStorage.loadPlaytestLog` / `savePlaytestLog` hold it as one string. Storages that don't
  override them keep it in memory, like player settings. `SharedPrefsStoryStorage` writes `fsse.playtest.<namespace>`.
  `StoryStorage.clear` (Reset progress) leaves it.
- **Writes.** The log keeps new events in memory and writes the whole log when it gets `session_paused`, which
  covers the app going to the background and the story screen closing. An app killed before that loses the events
  since the last write.
- **Size.** Up to `maxBytes` (default 256 KB, about 1,000 events). Past that the oldest events are dropped and
  counted.
- **Export.** `PlaytestLog.export()` returns text: a summary line
  `{"playtest_log": 1, "events": n, "dropped": d, "last_position": {...}, "last_position_is": "session_paused" | "last_observed"}`,
  then one event per line, oldest first. `clear()` empties it.
- **Where.** The developer panel has a **Log** tab, and the admin sheet a **Playtest log** entry, both shown only
  when `StorySetup.playtestLog` is on: the event count, **Copy** (to the clipboard), **Share** (when the app gave
  `sharePlaytestLog`) and **Clear** (asks first). The admin sheet opens from the title screen, so the log belongs
  to the setup, not to a playthrough.

---

## 10. Custom steps

*Backlog CE-11.* The item format is in [data schema §4.13](data-schema.md#413-custom--a-step-the-app-draws), the
engine side in [engine and state §12](engine-and-state.md#12-custom-steps). This section is how an app registers a
widget and where the default UI shows it.

### 10.1 Registration

```dart
final setup = StorySetup.assets(
  customSteps: {
    "lock_screen": (context, step) => LockScreen(step: step),
  },
);
```

- `StorySetup.customSteps` maps each name to a `CustomStepBuilder`,
  `Widget Function(BuildContext context, CustomStep step)`. The app registers every name before the story starts.
- The builder gets a `CustomStep`:

  | Field | Value |
  | :--- | :--- |
  | `item` | The `CustomItemType` in the player's language: `name`, `text`, `labels`, `params`, `variable`, `outcomes`, `samples` |
  | `mode` | The scene mode: `vn`, `chat` or `call` |
  | `paused` | True while the story is held (a sheet covers it, or the call is on hold). A widget with a clock stops it |
  | `setup` | The `StorySetup`, for the story's assets: `setup.config` builds asset paths, `setup.assets` finds per-locale files |
  | `finish([result])` | Finishes the step with its result. `null` for a step without a `variable` |

- The skin and theme come from the `context` (`StorySkin.of`, `Theme.of`), and reduced motion and text size from
  `MediaQuery`, as for the rest of the UI. `text` and `labels` can hold text tags: `TaggedText` renders them, and
  `TextMarkup.plain` removes them.
- The widget is built with a key per delivered item, so a rollback or load gives it a fresh, empty state.

### 10.2 Finishing

- `StoryController.finishCustom(item, result)` sends the answer, with the answer clock's `seconds` (§9.2).
  `CustomStep.finish` calls it for its own item.
- Only the first finish counts. A finish from a widget left over after a load, rollback or scene change is
  ignored: the controller checks that its item is still the current one and that it is still waiting.
- A result of the wrong kind (not a string, number or boolean for a step with a `variable`, not `null` for one
  without) isn't sent. The controller reports it through `FlutterError.reportError`, which shows it in a debug
  build, and the step stays up so the widget can finish again.

### 10.3 Where it shows

- **VN**: once the step is delivered, its widget fills the space below the HUD over the stage, like the evidence
  picker (§6.3), with the step's `text` above it when it has one. The backlog, Case Board, saves and menu stay
  reachable. Holding the stage doesn't hide the UI while a step is up, so the widget can't be hidden by a long
  press. In an NVL scene the text is on the page too, under the widget.
- **Chat**: in place of the reply tray, with the step's `text` above it, as for a choice. Its height is the
  widget's own, up to most of the screen.
- **Call**: in place of the call buttons, as choices and inputs are, so Hold and End are gone while it's up.
  `paused` is also true while the call is on hold.
- **Skip and Auto** stop at it, with `reason: choice` in the player event (§9.2).
- **Answer clock**: it runs while the step is up, as for a choice (§9.2). `timed_out` is always null.

### 10.4 An unregistered step

Meeting a step whose name `StorySetup.customSteps` doesn't have stops the story there. In place of the widget the
UI shows "Custom step 'name' isn't registered", and the controller reports the same text through
`FlutterError.reportError`. Nothing finishes the step, so the player can only open the menu, load a save or roll
back. The developer Check (authoring tools §4) finds these names before the story is played.

### 10.5 Accessibility

Every control the widget adds needs a name for screen readers (§8). The demo app's lock screen labels each
key ("1", "Delete"), and `example/test` runs the labeled tap target guideline over it like the other screens.
