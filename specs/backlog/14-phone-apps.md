# PRD: Phone apps (CE-14)

## 1. Document information

| | |
| :--- | :--- |
| **Status** | Done 2026-12-20. Approved 2026-12-19 with the recommendations in §16. Design notes: presentation modes §1.3 and §1.4, data schema §4.14, authoring toolkit §2.2 |
| **Author** | Esa Firman |
| **Last updated** | 2026-12-20 |
| **Type** | Lean PRD (product scope only) |
| **Priority** | Should. No story milestone: Seawall is the first story to use it |
| **Related features** | Messenger and call scenes (presentation modes §1), Case Board (CE-05), Present evidence (CE-06), Gallery, Custom item types (CE-11), Route coverage (CE-09), Story observer (CE-10), Bilingual stories (CE-01) |

## 2. Executive summary

A phone story is told through what is on a phone, and today Cerita's phone has two apps: the messenger and calls.
Everything else the plot needs, an email, a social post, someone's notes, is faked. Seawall shows the forwarded
email that drives its plot as a photo of a mail app, and Sekar's last post as a photo of a feed. Both pictures are
in Indonesian, so an English player reads the story's key evidence in a language they chose not to play in.

This feature adds three apps next to the messenger: an **email inbox**, a **social feed** and **notes**. The story
opens them the way it opens a chat or a call, and everything in them is real story text: in the player's language,
at their text size, read by a screen reader, and reread later from the in-game menu. Authors write a mail or a post
as easily as a chat message, and lint checks it like any other line. Seawall moves its email, its last post and
Sekar's notes into the real apps as the first story to use them.

## 3. Problem & opportunity

**Context.** Seawall's premise is that Raka "rebuilds Sekar's last week from her phone, her group chats, the
harbor and the people who lied to her". The engine shows a phone as chat threads, including threads on another
character's phone, and calls. It has no other app.

**What Seawall does instead.**
- **Bima's email (Day 5)** is the proof that decides which Day 7 ending the player reaches. It is shown as a
  picture of a mail app, with the English text only in the caption under it. The picture's buttons, labels and
  body are Indonesian.
- **Sekar's last post (Prologue)** is a picture of a feed post, sent by Dinda as a chat photo. Its caption, time
  and like count are Indonesian text inside the picture.
- **Sekar's notes app (Day 4)** is a chat thread named "Notes" on Sekar's phone, with her notes as chat bubbles,
  because there is no notes screen.

**The gap.**
- **Text inside a picture can't be translated.** Each language needs its own picture, or players read the other
  language. Seawall has one picture per screen, in Indonesian.
- **It isn't accessible.** A screen reader reads a picture's caption, not the mail in it, and the text doesn't
  follow the player's text size.
- **It costs the author.** A change to one word of the email means a new picture. The text in the picture and
  the caption under it can drift apart, and nothing checks them.
- **It reads as a stand-in.** A notes app drawn as a chat, or an email as a photo, tells the player the story
  couldn't show the real thing.

**Why now.** Seawall is finished, so its three stand-ins are known and can be measured. Any phone story will
need the same apps, and with CE-11 the engine already lets a story add a one-off step, so the line between what
the engine should own and what a story builds itself is clear (D7).

## 4. Goals & objectives

- **Player:** read every email, post and note in the language they play in, at their text size, and reread them
  later.
- **Story author:** write an email, a post or a note in the script as easily as a chat message, checked by lint
  for missing translations and wrong names.
- **Engine:** cover the phone apps a phone story needs most, so stories stop faking them with pictures and chat
  threads.

## 5. Success metrics

| Type | Metric |
| :--- | :--- |
| **Primary** | Seawall's three stand-ins (Bima's email, Sekar's last post, Sekar's notes) are in the real apps, and no text a player must read in them is inside a picture |
| **Primary** | An English player of Seawall reads all three in English, and an Indonesian player in Indonesian |
| **Primary** | Every field a player reads in the three apps is checked by lint for each of the story's languages, like a chat line |
| **Guardrail** | Saves made before CE-14, in both stories, load and play on |
| **Guardrail** | Chat, call and VN scenes look and behave as they do now |
| **Guardrail** | The three apps pass the engine's accessibility checks: named controls for screen readers, and 2x text on a 360 x 640 phone |
| **Guardrail** | Seawall still lints clean, and its route coverage reaches every ending as before |

### Counter-metrics
- Looking like a real app. The apps look like a generic phone app, never like a real brand's.
- Social interaction. Likes and comment counts are what the author wrote. The player doesn't scroll, like or
  follow for its own sake.

## 6. Non-goals

- ❌ Free browsing: a phone home screen the player opens any time and reads in any order. The story opens each app
  (D2). Later (§15).
- ❌ A real email client or social app. The player doesn't type free text into a mail or a post. What they can
  send is a choice the author wrote, as in chat.
- ❌ Apps beyond the three. A browser, maps or a bank app can be a custom step (CE-11) until a second story needs
  one.
- ❌ Search, folders, filters or settings inside the apps.
- ❌ Notifications outside the app, from the phone's own system.
- ❌ Replacing the messenger. Chat threads stay as they are, and stay the place for conversations.

## 7. Key product decisions

| # | Decision | Chosen | Why / alternatives |
| :--- | :--- | :--- | :--- |
| D1 | Which apps | Email inbox, social feed and notes. Each is a list and one opened item: mails, posts, notes | Seawall fakes exactly these three. **Inbox only** would leave the post and the notes faked. **One generic "app" screen** with free layout would make every story design its own, and lint couldn't tell a subject from a body |
| D2 | How the player gets there | The story opens the app, like it opens a chat or a call. The app shows what the story delivers, at the story's pace | It keeps the story in order, so routes, coverage, saves and rollback work as they do for chat. **Free browsing** lets the player read in any order, and the story would need to check what was read. That is a bigger change to how a story flows, kept for later (§15) |
| D3 | Rereading | What the story showed in an app stays there for the rest of the playthrough. The in-game menu gets a **Phone** entry that opens each app the story has used, read-only, with everything shown so far | A mail the plot turns on should be there to check again, like a clue on the Case Board. The backlog alone loses it after a chapter |
| D4 | Whose phone | The player's character's, or another character's, like chat threads with an owner. Another character's phone says so in the app's header | Seawall reads Sekar's notes on her phone, and Bima forwards the email to Raka's |
| D5 | Text | Every field a player reads is story text: translated, filled with variables, shown at the player's text size and read by screen readers. Pictures are for photos only, like a post's photo or a mail's attachment | That is the gap in §3. **Screenshots** are what Seawall does today |
| D6 | What the player does in an app | Reads, and answers the same prompts chat has: choices, inputs and evidence questions open in the app. A picked option can be sent as the player's own mail, comment or note | Choices already drive every route, so routes and coverage need nothing new. Free typing, likes and follows add interaction no story asked for |
| D7 | Engine feature, not custom steps | Built into the engine, for every story | Every phone story needs these, and their text must be translated, linted, saved, reread and searched by lookup, which a custom step's widget can't offer (CE-11 D5 keeps a step's text to a few labels). Custom steps stay for one-off widgets |
| D8 | First story | Seawall moves its three stand-ins into the apps | A feature with no real story using it isn't proven. Seawall's three cover all three apps |

## 8. Target users

From the [shared personas](README.md#shared-personas): the **player**, who reads the apps, the **story author**,
who writes them, and the **integrating developer**, who restyles them through the skin.

## 9. User stories

**Player**
- As a player, I want to read an email in the language I play in, so that I understand the evidence the plot
  turns on.
- As a player, I want to see a post with its account, time, photo and comments, so that I know who said what and
  when.
- As a player, I want to read the notes on someone's phone as notes, so that it feels like their phone.
- As a player, I want to reread a mail or a post later from the menu, so that I can check a detail without
  replaying.

**Story author**
- As an author, I want to write a mail with sender, recipients, subject and body in my script, so that I don't
  make a picture for it.
- As an author, I want a mail or a post to award a clue or unlock a gallery photo, so that it works like a chat
  photo does today.
- As an author, I want lint to tell me when a mail's subject has no English text, so that I don't ship it
  half translated.

**Integrating developer**
- As an integrating developer, I want to restyle the three apps through the skin, so that they match my game's
  phone without forking the engine.

## 10. Functional requirements

**MoSCoW:** 10.1 to 10.7 are Must. 10.8 is Should. 10.9 is Could.

### 10.1 Email inbox (Must)
- The inbox lists mails, newest first: sender, subject, time and the start of the body, with a mark on unread
  mails.
- An opened mail shows its sender, recipients (to and cc), subject, time, body and attached photos. A tap on a
  photo opens it full screen, like a chat photo.
- The story can deliver a new mail, which arrives at the top with a sound, and open a mail.
- **Acceptance:** given Seawall in English on Day 5, when Bima forwards the email, then Raka's inbox shows it on
  top and opens it, and its subject, recipients and body read in English.

### 10.2 Social feed (Must)
- The feed shows posts: account name, handle and avatar, time, text, an optional photo, like and comment counts as
  the author wrote them, and the comments under it.
- An account's profile shows its name, handle, avatar, bio and its posts.
- The story can show a post, open an account's profile, and add a comment under a post.
- **Acceptance:** given Seawall's prologue in English, when the player sees Sekar's last post, then its text,
  time and like count are in English and the teaser picture is the post's photo.

### 10.3 Notes (Must)
- The notes app lists notes by title and date. An opened note shows its title, its date and its text, which can
  hold dated entries, as Sekar's notes do ("Three weeks ago", "Two weeks ago").
- The story can open a note, and add to it so the player reads it entry by entry.

### 10.4 Every app (Must)
- **Scenes:** the story switches to an app like it switches to a chat or a call, and the app moves on at the
  chat pacing. The end of an app scene waits for a tap, like a chat (presentation modes §7.1).
- **Whose phone:** an app on another character's phone says so in its header (D4).
- **Prompts:** choices, inputs and evidence questions open in the app, in the same tray as chat. A picked option
  can be sent as the player's mail, comment or note (D6).
- **Clues and gallery:** a mail, post or note can award a clue, and its photo can unlock a gallery item, like a
  chat photo.
- **History:** the backlog lists what the app showed. Saves, load and rollback bring the app back as it was.
- **Language:** switching language mid-story changes the app's text, like chat.
- **Accessibility:** every control has a name for screen readers, and the apps hold up at 2x text on a 360 x 640
  phone (presentation modes §8).
- **Skins:** the integrating developer restyles each app through the skin. Seawall and the anime skin in
  `cerita_ui` style all three.

### 10.5 Phone in the menu (Must)
- Once the story has opened an app, the in-game menu has a **Phone** entry. It lists the apps used so far in the
  playthrough, each on the phone it belongs to, and opens them read-only with everything shown so far (D3).
- It belongs to the playthrough: a new game starts with nothing, and a load shows what that save had.

### 10.6 Writing and checking (Must)
- Authors write mails, posts, comments, notes and accounts in `.cerita` scripts and YAML, the way they write chat
  messages and channels. Each language's text sits side by side, as everywhere else.
- Lint checks every player-visible field for each language, names that don't exist (accounts, mails, notes) with
  a suggestion (CE-12), and photos that are missing.
- The route graph, `stats`, coverage (CE-09) and lookup (CE-12) count app scenes and their names like chat.
- The story observer (CE-10) reports app scenes like other scenes.

### 10.7 Seawall (Must)
- Bima's email (Day 5) is a mail in Raka's inbox, still awarding the `bima_email` clue.
- Sekar's last post (Prologue) is a post on the Suara Pesisir account, with the teaser art as its photo, still
  awarding the `ep12_teaser` clue.
- Sekar's notes (Day 4) are a note in her notes app, on her phone.
- Seawall's routes, endings and clues stay the same, and its English and Indonesian text is reviewed for the
  moved scenes.

### 10.8 Sent items (Should)
- The player's sent mails, comments and notes (10.4) show as their own: in the inbox's sent mails, under the post
  with the player's account, or in the note.

### 10.9 Links from chat (Could)
- A chat message can carry a link to a mail or a post. Tapping it opens the app on that item, read-only, and
  back.

## 11. Key flows

**Seawall, Day 5, the email**
1. On Day 5 of the Network route, at Sekar's gate, Bima takes out his phone and forwards an email to Raka.
2. The story switches to Raka's inbox. The forward arrives on top with a sound and opens.
3. The player reads it in their language: from R. Hartono, to Aditya N., cc Bima S., "FYI - SA podcast", and the
   body. The `bima_email` clue is awarded, and the Case Board shows its notice.
4. A tap moves on, and the story goes back to the VN scene with Bima.
5. On Day 7 the player opens Phone from the menu, opens the inbox and rereads the email before deciding what to
   give the police.

**Exception paths**
- The player switches language while the mail is open: the mail's text changes, and it stays open.
- The player loads a save from before Day 5: the inbox in the menu has no forward, or the Phone entry isn't there
  yet.
- The player rolls back past the mail's arrival: the inbox is as it was before.
- A pre-CE-14 save from Day 6 loads: the story plays on. The inbox in the menu shows what the save holds, which is
  nothing for the email, since the old save saw it as a photo.

## 12. Relations to existing features

| Feature | Today | Relationship |
| :--- | :--- | :--- |
| Messenger (chat scenes) | The phone's only app besides calls | Stays separate, and the model for the new apps: same pacing, prompts, tap to continue and owner's phone |
| Calls | A call screen | Unchanged |
| Chat photos and media | A photo in a chat, opened full screen | A mail's attachment and a post's photo open the same way |
| Case Board (CE-05) and Present evidence (CE-06) | Clues from any line | A mail, post or note awards clues like any line. Evidence questions open in an app like in chat |
| Gallery | Photos collected across playthroughs | A photo in a mail or post can unlock a gallery item. The mail or post itself isn't collected |
| Backlog | Recent lines | Lists what the apps showed |
| Custom item types (CE-11) | One-off steps an app registers | Stays for one-off widgets. The three apps are built in instead (D7) |
| Route coverage (CE-09), `stats`, lookup (CE-12) | Read every scene and name | Count app scenes and their names |
| Story observer (CE-10) | Reports scenes and choices | Reports app scenes like other scenes |
| Bilingual stories (CE-01) | Text side by side in each language | Every app field follows it |
| Skins | Restyle every screen | Restyle the three apps too |

## 13. Dependencies & assumptions

- Assumes a story moves through its apps in order (D2). A story that needs free browsing waits for the later
  phase.
- Assumes mails, posts and notes are short enough to read on one screen with a scroll, as Seawall's are.
- Seawall needs its three scenes rewritten, its email and post pictures reworked (the teaser art without the app
  around it), and a review of both languages.
- Needs the anime skin in `cerita_ui` and Seawall's skin to style three new screens.

## 14. Risks & mitigations

| Risk | Mitigation |
| :--- | :--- |
| The feed grows into a social app | Counts are written, not played. Likes, follows and scrolling stay out (§6) |
| Three apps cost three times one | They share one shape: a list and an opened item, with the same scene, prompt and history behavior (D1) |
| The apps look like a real brand | Generic phone look, and skins give each game its own (counter-metric) |
| Old saves meet new content | Guardrail: pre-CE-14 saves load and play on. The menu's Phone shows only what a save holds |
| The Phone entry confuses players who never saw an app | It shows only after the story opens one (10.5) |

## 15. Phasing

- **v1:** 10.1 to 10.7, then 10.8. Seawall moves its three stand-ins.
- **Later:** links from chat (10.9). Free browsing from a phone home screen, if a story wants the player to dig
  through a phone in any order.
- **When a second story asks:** more apps, such as a browser or a gallery app.

## 16. Open questions (decided 2026-12-19)

- Decided: Seawall's gallery drops the email screenshot. The email becomes text, so the picture is
  gone. The teaser art stays as the post's photo and stays collected. Owner: Esa.
- Decided: the story opens the feed on Raka's phone after Dinda's message, so v1 doesn't need links from chat
  (10.9). Owner: Esa.
- Decided: unread marks carry from one app scene to the next. A mail stays unread until the story opens it, as
  on a phone. Owner: Esa.

## 17. Glossary

See the [shared glossary](README.md#shared-glossary). Additional terms:

| Term | Meaning |
| :--- | :--- |
| App | One of the phone apps a story can open: messenger, calls, and with CE-14 the inbox, the feed and notes |
| App scene | A part of the story shown in an app, like a chat scene is shown in the messenger |
| Inbox | The email app: a list of mails and one opened mail |
| Mail | One email: sender, recipients, subject, time, body and attached photos |
| Feed | The social app: posts, their comments, and account profiles |
| Post | One entry in the feed by an account, with text, an optional photo, counts and comments |
| Account | Who posts and comments in the feed: a name, handle, avatar and bio. Can be a character or not |
| Notes | The notes app: a list of notes and one opened note |
| Note | One note with a title, a date and its text, which can hold dated entries |
| Owner's phone | The phone an app or chat thread is on, when it isn't the player's character's |
| Phone (menu) | The in-game menu entry that reopens the apps used so far, read-only |
| Stand-in | What a story uses today in place of a missing app: a screenshot, or a chat thread posing as notes |
