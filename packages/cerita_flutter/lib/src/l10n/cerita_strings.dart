import 'package:cerita_core/cerita_core.dart';

/// Text the engine shows itself: menus, HUD, toasts, dialogs and meta screens. Story text comes from the
/// story. Built in: [en] and [id]. Subclass it to add a language and pass it to `StoryLanguage(strings:)`.
abstract class CeritaStrings {
  const CeritaStrings();

  static const CeritaStrings en = EnglishCeritaStrings();
  static const CeritaStrings id = IndonesianCeritaStrings();

  static const builtIn = {"en": en, "id": id};

  /// The language's own name, for the language picker.
  String get languageName;

  // Title screen, for apps that want it.
  String get newGame;
  String get continueGame;
  String get load;

  // In-game menu and dialogs.
  String get saveGame;
  String get loadGame;
  String get backlog;
  String get storyVariables;
  String get noVariables;
  String get gallery;
  String get endings;
  String get chapters;
  String get language;
  String get backToTitle;
  String loadError(Object error);

  // HUD. Keep these short: they share one row with the chapter label.
  String get log;
  String get auto;
  String get skip;
  String get menu;

  // Toasts.
  String savedToSlot(int slot);
  String galleryUnlocked(String name);
  String get newGalleryItem;
  String checkpoint(String chapter);

  // Chat and call.
  String get typing;
  String day(int day);

  /// An in-world time of day, as the story's timestamps write it: "11:58 PM" in English, "23.58" in Indonesian.
  String clock(int hour, int minute);

  static final _sceneTimePattern = RegExp(r"^(\d{1,2})[:.](\d{2})$");

  /// A scene's `time` ("23:58" or "23.58") in [clock]'s format. Any other text is shown as written.
  String sceneTime(String time) {
    final match = _sceneTimePattern.firstMatch(time.trim());
    if (match == null) return time;
    final hour = int.parse(match.group(1)!);
    final minute = int.parse(match.group(2)!);
    return hour < 24 && minute < 60 ? clock(hour, minute) : time;
  }

  String get chat;
  String get profile;
  String get messageHint;
  String get calling;
  String get unknownCaller;

  /// Call screen: the status while the phone rings, its buttons, and the status once the call is cut.
  String get incomingCall;
  String get answer;
  String get decline;
  String get callEnded;
  String get onHold;
  String get mute;
  String get speaker;
  String get keypad;
  String get hold;
  String get hideKeypad;
  String get endCall;
  String get send;

  /// Screen-reader label of the VN dialogue box, read before the line.
  String get dialogue;

  /// Shown when the player tries to end a call the story can't do without, and the scene sets no `stay` line.
  String get cantHangUp;

  /// The prompt at the end of a scene that waits for a tap before the next one.
  String get tapToContinue;

  /// The player's name until the story sets `NAME`.
  String get you;

  // Prompts and media.
  String get typeHere;
  String get showTranscript;
  String get hideTranscript;
  String get video;

  // Endings.
  String get theEnd;
  String get allEndings;
  String endingBadge(EndingCategory category);
  String endingsProgress(int unlocked, int total);
  String get lockedEnding;

  // Credits.
  String get credits;
  String get thirdPartyAssets;
  String creditAuthor(String author);
  String creditSource(String source);
  String creditLicense(String license);
  String get openSourceLicenses;
  String get tapToSkip;

  // Save slots and chapters.
  String get autosave;
  String slot(int id);
  String get emptySlot;
  String get cancel;
  String get deleteSave;
  String deleteSaveBody(String slot);
  String get delete;
  String get overwriteSave;
  String overwriteSaveBody(String slot);
  String get overwrite;
  String get notReachedYet;

  // Chapters flowchart.
  String get showFlowchart;
  String get showList;
  String get playFromHere;
  String endingsFound(int found, int total);

  // Quick save, rollback and replay.
  String get quickSave;
  String get quickLoad;

  /// Short forms for the VN HUD.
  String get quickSaveShort;
  String get quickLoadShort;
  String get quickSaved;
  String get quickLoaded;
  String get noQuickSave;
  String get back;
  String get hide;
  String get playVoice;

  /// Screen reader label of the VN stage, which moves on to the next line when tapped.
  String get nextLine;
  String get pauseVoice;
  String get rollbackToLine;
  String get replayChapter;
  String get endOfReplay;

  /// Shown when the story reaches a part the app keeps closed and gives no screen of its own for it.
  String get storyClosed;

  /// Screen-reader label of the marker on choices unlocked by past runs.
  String get memoryMarker;

  // Developer panel entry and its toast. The panel itself is a writing tool and stays English.
  String get developer;
  String get storyReloaded;

  // Settings.
  String get settings;
  String get reset;
  String get text;
  String get preview;

  /// The sample line that shows the text speed.
  String get textPreview;
  String get textSpeed;

  /// Names of `SettingsScreen.textSpeeds`, slowest first.
  List<String> get textSpeeds;
  String get autoForwardDelay;
  String get skipUnread;
  String get skipUnreadHint;
  String get chatPacing;

  /// Names of `SettingsScreen.chatPacings`, the author's pace first.
  List<String> get chatPacings;
  String get sound;
  String get music;
  String get soundEffects;
  String get voice;
  String get characterVoices;

  // Music room.
  String get musicRoom;
  String get noMusic;
  String tracksHeard(int heard, int total);
  String track(int number);
  String get notHeardYet;

  /// Header of the full-screen picture sheet.
  String get photo;

  // Gallery.
  String get photosAndCgs;
  String get voiceNotes;
  String get videos;
  String galleryProgress(int unlocked, int total);
  String unlockedIn(String chapter);

  /// The Gallery of a story with nothing to collect.
  String get galleryEmpty;

  // Case Board and evidence questions.
  String get caseBoard;

  /// The board's HUD label. Keep it short, like the other HUD labels.
  String get caseBoardShort;

  /// The in-game menu entry, with the count of clues not viewed yet.
  String caseBoardEntry(int newClues);
  String get noCluesYet;
  String get newClue;
  String get keyClue;
  String cluesFound(int found, int total);
  String clueFound(String title);
  String get chooseEvidence;
  String get present;

  /// The player's line after presenting a clue, in the backlog and the NVL page.
  String presented(String title);

  // Phone apps (CE-14).
  /// The in-game menu entry that reopens the apps.
  String get phone;
  String get mail;
  String get feed;
  String get notes;

  /// The app's name in its header and in the Phone menu.
  String appName(SceneMode mode) => switch (mode) {
    SceneMode.mail => mail,
    SceneMode.feed => feed,
    SceneMode.notes => notes,
    _ => chat,
  };

  /// Under the app's name when it's on another character's phone.
  String phoneOf(String name);
  String get mailTo;
  String get mailCc;
  String replySubject(String subject) => subject.startsWith("Re: ") ? subject : "Re: $subject";
  String get unread;
  String get posts;
  String get nothingHereYet;

  /// A count as the language groups its digits: 1,284 or 1.284.
  String count(int value);
  String likes(int count);
  String comments(int count);

  /// Groups [value]'s digits with [separator].
  static String grouped(int value, String separator) {
    final digits = value.abs().toString();
    final out = StringBuffer(value < 0 ? "-" : "");
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(separator);
      out.write(digits[i]);
    }
    return out.toString();
  }
}

class EnglishCeritaStrings extends CeritaStrings {
  const EnglishCeritaStrings();

  @override
  String get phone => "Phone";
  @override
  String get mail => "Mail";
  @override
  String get feed => "Feed";
  @override
  String get notes => "Notes";
  @override
  String phoneOf(String name) => "$name's phone";
  @override
  String get mailTo => "to";
  @override
  String get mailCc => "cc";
  @override
  String get unread => "Unread";
  @override
  String get posts => "Posts";
  @override
  String get nothingHereYet => "Nothing here yet.";
  @override
  String count(int value) => CeritaStrings.grouped(value, ",");
  @override
  String likes(int count) => count == 1 ? "1 like" : "${this.count(count)} likes";
  @override
  String comments(int count) => count == 1 ? "1 comment" : "${this.count(count)} comments";
  @override
  String get languageName => "English";
  @override
  String get newGame => "New game";
  @override
  String get continueGame => "Continue";
  @override
  String get load => "Load";
  @override
  String get saveGame => "Save game";
  @override
  String get loadGame => "Load game";
  @override
  String get backlog => "Backlog";
  @override
  String get storyVariables => "Story variables";
  @override
  String get noVariables => "No variables yet.";
  @override
  String get gallery => "Gallery";
  @override
  String get endings => "Endings";
  @override
  String get chapters => "Chapters";
  @override
  String get language => "Language";
  @override
  String get backToTitle => "Back to title";
  @override
  String loadError(Object error) => "Can't load the story:\n$error";
  @override
  String get log => "Log";
  @override
  String get auto => "Auto";
  @override
  String get skip => "Skip";
  @override
  String get menu => "Menu";
  @override
  String savedToSlot(int slot) => "Saved to slot $slot";
  @override
  String galleryUnlocked(String name) => "Gallery unlocked: $name";
  @override
  String get newGalleryItem => "new item";
  @override
  String checkpoint(String chapter) => "Checkpoint: $chapter";
  @override
  String get typing => "typing…";
  @override
  String day(int day) => "Day $day";
  @override
  String clock(int hour, int minute) =>
      "${(hour + 11) % 12 + 1}:${minute.toString().padLeft(2, "0")} ${hour < 12 ? "AM" : "PM"}";
  @override
  String get chat => "Chat";
  @override
  String get profile => "Profile";
  @override
  String get messageHint => "Message";
  @override
  String get calling => "Calling…";
  @override
  String get unknownCaller => "Unknown";
  @override
  String get incomingCall => "Incoming call";
  @override
  String get answer => "Answer";
  @override
  String get decline => "Decline";
  @override
  String get callEnded => "Call ended";
  @override
  String get onHold => "On hold";
  @override
  String get mute => "Mute";
  @override
  String get speaker => "Speaker";
  @override
  String get keypad => "Keypad";
  @override
  String get hold => "Hold";
  @override
  String get hideKeypad => "Hide";
  @override
  String get endCall => "End call";
  @override
  String get send => "Send";
  @override
  String get dialogue => "Dialogue";
  @override
  String get cantHangUp => "Not now. I need to hear this.";
  @override
  String get tapToContinue => "Tap to continue";
  @override
  String get you => "You";
  @override
  String get typeHere => "Type here";
  @override
  String get showTranscript => "Show transcript";
  @override
  String get hideTranscript => "Hide transcript";
  @override
  String get video => "Video";
  @override
  String get theEnd => "The End";
  @override
  String get allEndings => "All endings";
  @override
  String endingBadge(EndingCategory category) => "${category.key} ENDING";
  @override
  String endingsProgress(int unlocked, int total) => "$unlocked / $total endings";
  @override
  String get lockedEnding => "??? — keep playing to discover this ending";
  @override
  String get credits => "Credits";
  @override
  String get thirdPartyAssets => "Third-party assets";
  @override
  String creditAuthor(String author) => "by $author";
  @override
  String creditSource(String source) => "Source: $source";
  @override
  String creditLicense(String license) => "License: $license";
  @override
  String get openSourceLicenses => "Open-source licenses";
  @override
  String get tapToSkip => "Tap to skip";
  @override
  String get autosave => "Autosave";
  @override
  String slot(int id) => "Slot $id";
  @override
  String get emptySlot => "Empty";
  @override
  String get cancel => "Cancel";
  @override
  String get deleteSave => "Delete save";
  @override
  String deleteSaveBody(String slot) => "Delete the save in $slot? This can't be undone.";
  @override
  String get delete => "Delete";
  @override
  String get overwriteSave => "Overwrite save?";
  @override
  String overwriteSaveBody(String slot) => "$slot already holds a save. Saving here replaces it.";
  @override
  String get overwrite => "Overwrite";
  @override
  String get notReachedYet => "Not reached yet";
  @override
  String get showFlowchart => "Show flowchart";
  @override
  String get showList => "Show list";
  @override
  String get playFromHere => "Play from here";
  @override
  String endingsFound(int found, int total) => "$found of $total endings found";
  @override
  String get photo => "Photo";
  @override
  String get photosAndCgs => "Photos & CGs";
  @override
  String get voiceNotes => "Voice notes";
  @override
  String get videos => "Videos";
  @override
  String galleryProgress(int unlocked, int total) => "$unlocked / $total unlocked";
  @override
  String unlockedIn(String chapter) => "Unlocked in $chapter";
  @override
  String get galleryEmpty => "Nothing to collect in this story yet";
  @override
  String get caseBoard => "Case Board";
  @override
  String get caseBoardShort => "Board";
  @override
  String caseBoardEntry(int newClues) => newClues == 0 ? caseBoard : "$caseBoard ($newClues new)";
  @override
  String get noCluesYet => "No clues yet. Keep an eye out.";
  @override
  String get newClue => "New";
  @override
  String get keyClue => "Key clue";
  @override
  String cluesFound(int found, int total) => "$found of $total found";
  @override
  String clueFound(String title) => "Clue found: $title";
  @override
  String get chooseEvidence => "Choose a clue to present";
  @override
  String get present => "Present";
  @override
  String presented(String title) => "Presented: $title";
  @override
  String get quickSave => "Quick save";
  @override
  String get quickLoad => "Quick load";
  @override
  String get quickSaveShort => "Q.Save";
  @override
  String get quickLoadShort => "Q.Load";
  @override
  String get quickSaved => "Quick saved";
  @override
  String get quickLoaded => "Quick loaded";
  @override
  String get noQuickSave => "No quick save yet";
  @override
  String get back => "Back";
  @override
  String get hide => "Hide";
  @override
  String get playVoice => "Play voice";
  @override
  String get nextLine => "Next line";
  @override
  String get pauseVoice => "Pause voice";
  @override
  String get rollbackToLine => "Go back to this line";
  @override
  String get replayChapter => "Replay this chapter";
  @override
  String get endOfReplay => "End of replay";
  @override
  String get storyClosed => "This part of the story isn't available";
  @override
  String get memoryMarker => "Unlocked by a past run";
  @override
  String get developer => "Developer";
  @override
  String get storyReloaded => "Story reloaded";
  @override
  String get settings => "Settings";
  @override
  String get reset => "Reset";
  @override
  String get text => "Text";
  @override
  String get preview => "Preview";
  @override
  String get textPreview => "The phone buzzes again. This time, you read the message.";
  @override
  String get textSpeed => "Text speed";
  @override
  List<String> get textSpeeds => const ["Slowest", "Slow", "Normal", "Fast", "Faster", "Instant"];
  @override
  String get autoForwardDelay => "Auto-forward delay";
  @override
  String get skipUnread => "Skip unread text";
  @override
  String get skipUnreadHint => "Skip also fast-forwards lines you haven't read yet.";
  @override
  String get chatPacing => "Chat typing";
  @override
  List<String> get chatPacings => const ["Story pace", "Fast", "Faster", "Instant"];
  @override
  String get sound => "Sound";
  @override
  String get music => "Music";
  @override
  String get soundEffects => "Sound effects";
  @override
  String get voice => "Voice";
  @override
  String get characterVoices => "Character voices";
  @override
  String get musicRoom => "Music room";
  @override
  String get noMusic => "This story has no music.";
  @override
  String tracksHeard(int heard, int total) => "$heard / $total tracks heard";
  @override
  String track(int number) => "Track $number";
  @override
  String get notHeardYet => "Not heard yet";
}

class IndonesianCeritaStrings extends CeritaStrings {
  const IndonesianCeritaStrings();

  @override
  String get phone => "Ponsel";
  @override
  String get mail => "Email";
  @override
  String get feed => "Beranda";
  @override
  String get notes => "Catatan";
  @override
  String phoneOf(String name) => "Ponsel $name";
  @override
  String get mailTo => "kepada";
  @override
  String get mailCc => "cc";
  @override
  String get unread => "Belum dibaca";
  @override
  String get posts => "Postingan";
  @override
  String get nothingHereYet => "Belum ada apa-apa.";
  @override
  String count(int value) => CeritaStrings.grouped(value, ".");
  @override
  String likes(int count) => "${this.count(count)} suka";
  @override
  String comments(int count) => "${this.count(count)} komentar";
  @override
  String get languageName => "Bahasa Indonesia";
  @override
  String get newGame => "Main baru";
  @override
  String get continueGame => "Lanjutkan";
  @override
  String get load => "Muat";
  @override
  String get saveGame => "Simpan permainan";
  @override
  String get loadGame => "Muat permainan";
  @override
  String get backlog => "Riwayat";
  @override
  String get storyVariables => "Variabel cerita";
  @override
  String get noVariables => "Belum ada variabel.";
  @override
  String get gallery => "Galeri";
  @override
  String get endings => "Ending";
  @override
  String get chapters => "Bab";
  @override
  String get language => "Bahasa";
  @override
  String get backToTitle => "Kembali ke menu utama";
  @override
  String loadError(Object error) => "Cerita tidak bisa dimuat:\n$error";
  @override
  String get log => "Log";
  @override
  String get auto => "Auto";
  @override
  String get skip => "Lewati";
  @override
  String get menu => "Menu";
  @override
  String savedToSlot(int slot) => "Tersimpan di slot $slot";
  @override
  String galleryUnlocked(String name) => "Galeri terbuka: $name";
  @override
  String get newGalleryItem => "item baru";
  @override
  String checkpoint(String chapter) => "Titik simpan: $chapter";
  @override
  String get typing => "mengetik…";
  @override
  String day(int day) => "Hari $day";
  @override
  String clock(int hour, int minute) => "${hour.toString().padLeft(2, "0")}.${minute.toString().padLeft(2, "0")}";
  @override
  String get chat => "Chat";
  @override
  String get profile => "Profil";
  @override
  String get messageHint => "Pesan";
  @override
  String get calling => "Memanggil…";
  @override
  String get unknownCaller => "Tidak dikenal";
  @override
  String get incomingCall => "Panggilan masuk";
  @override
  String get answer => "Angkat";
  @override
  String get decline => "Tolak";
  @override
  String get callEnded => "Panggilan berakhir";
  @override
  String get onHold => "Ditahan";
  @override
  String get mute => "Bisukan";
  @override
  String get speaker => "Speaker";
  @override
  String get keypad => "Papan tombol";
  @override
  String get hold => "Tahan";
  @override
  String get hideKeypad => "Tutup";
  @override
  String get endCall => "Akhiri panggilan";
  @override
  String get send => "Kirim";
  @override
  String get dialogue => "Dialog";
  @override
  String get cantHangUp => "Jangan sekarang. Aku harus dengar ini.";
  @override
  String get tapToContinue => "Ketuk untuk lanjut";
  @override
  String get you => "Kamu";
  @override
  String get typeHere => "Ketik di sini";
  @override
  String get showTranscript => "Tampilkan transkrip";
  @override
  String get hideTranscript => "Sembunyikan transkrip";
  @override
  String get video => "Video";
  @override
  String get theEnd => "Tamat";
  @override
  String get allEndings => "Semua ending";
  @override
  String endingBadge(EndingCategory category) =>
      "ENDING ${switch (category) {
        EndingCategory.trueEnding => "SEJATI",
        EndingCategory.good => "BAIK",
        EndingCategory.normal => "BIASA",
        EndingCategory.bad => "BURUK",
        EndingCategory.secret => "RAHASIA",
      }}";
  @override
  String endingsProgress(int unlocked, int total) => "$unlocked / $total ending";
  @override
  String get lockedEnding => "??? — terus main untuk menemukan ending ini";
  @override
  String get credits => "Kredit";
  @override
  String get thirdPartyAssets => "Aset pihak ketiga";
  @override
  String creditAuthor(String author) => "oleh $author";
  @override
  String creditSource(String source) => "Sumber: $source";
  @override
  String creditLicense(String license) => "Lisensi: $license";
  @override
  String get openSourceLicenses => "Lisensi open source";
  @override
  String get tapToSkip => "Ketuk untuk melewati";
  @override
  String get autosave => "Simpan otomatis";
  @override
  String slot(int id) => "Slot $id";
  @override
  String get emptySlot => "Kosong";
  @override
  String get cancel => "Batal";
  @override
  String get deleteSave => "Hapus simpanan";
  @override
  String deleteSaveBody(String slot) => "Hapus simpanan di $slot? Ini tidak bisa dibatalkan.";
  @override
  String get delete => "Hapus";
  @override
  String get overwriteSave => "Timpa simpanan?";
  @override
  String overwriteSaveBody(String slot) => "$slot sudah berisi simpanan. Menyimpan di sini akan menggantinya.";
  @override
  String get overwrite => "Timpa";
  @override
  String get notReachedYet => "Belum tercapai";
  @override
  String get showFlowchart => "Tampilkan diagram alur";
  @override
  String get showList => "Tampilkan daftar";
  @override
  String get playFromHere => "Main dari sini";
  @override
  String endingsFound(int found, int total) => "$found dari $total ending ditemukan";
  @override
  String get photo => "Foto";
  @override
  String get photosAndCgs => "Foto & CG";
  @override
  String get voiceNotes => "Pesan suara";
  @override
  String get videos => "Video";
  @override
  String galleryProgress(int unlocked, int total) => "$unlocked / $total terbuka";
  @override
  String unlockedIn(String chapter) => "Terbuka di $chapter";
  @override
  String get galleryEmpty => "Belum ada koleksi di cerita ini";
  @override
  String get caseBoard => "Papan Kasus";
  @override
  String get caseBoardShort => "Papan";
  @override
  String caseBoardEntry(int newClues) => newClues == 0 ? caseBoard : "$caseBoard ($newClues baru)";
  @override
  String get noCluesYet => "Belum ada petunjuk. Tetap waspada.";
  @override
  String get newClue => "Baru";
  @override
  String get keyClue => "Petunjuk kunci";
  @override
  String cluesFound(int found, int total) => "$found dari $total ditemukan";
  @override
  String clueFound(String title) => "Petunjuk ditemukan: $title";
  @override
  String get chooseEvidence => "Pilih petunjuk untuk ditunjukkan";
  @override
  String get present => "Tunjukkan";
  @override
  String presented(String title) => "Ditunjukkan: $title";
  @override
  String get quickSave => "Simpan cepat";
  @override
  String get quickLoad => "Muat cepat";
  @override
  String get quickSaveShort => "Q.Simpan";
  @override
  String get quickLoadShort => "Q.Muat";
  @override
  String get quickSaved => "Tersimpan cepat";
  @override
  String get quickLoaded => "Simpanan cepat dimuat";
  @override
  String get noQuickSave => "Belum ada simpanan cepat";
  @override
  String get back => "Kembali";
  @override
  String get hide => "Sembunyi";
  @override
  String get playVoice => "Putar suara";
  @override
  String get nextLine => "Baris berikutnya";
  @override
  String get pauseVoice => "Jeda suara";
  @override
  String get rollbackToLine => "Kembali ke baris ini";
  @override
  String get replayChapter => "Mainkan ulang bab ini";
  @override
  String get endOfReplay => "Akhir putar ulang";
  @override
  String get storyClosed => "Bagian cerita ini tidak tersedia";
  @override
  String get memoryMarker => "Terbuka dari permainan sebelumnya";
  @override
  String get developer => "Developer";
  @override
  String get storyReloaded => "Cerita dimuat ulang";
  @override
  String get settings => "Pengaturan";
  @override
  String get reset => "Atur ulang";
  @override
  String get text => "Teks";
  @override
  String get preview => "Pratinjau";
  @override
  String get textPreview => "Ponselmu bergetar lagi. Kali ini, kamu membaca pesannya.";
  @override
  String get textSpeed => "Kecepatan teks";
  @override
  List<String> get textSpeeds => const ["Paling lambat", "Lambat", "Normal", "Cepat", "Lebih cepat", "Instan"];
  @override
  String get autoForwardDelay => "Jeda otomatis";
  @override
  String get skipUnread => "Lewati teks yang belum dibaca";
  @override
  String get skipUnreadHint => "Lewati juga mempercepat baris yang belum pernah kamu baca.";
  @override
  String get chatPacing => "Kecepatan mengetik chat";
  @override
  List<String> get chatPacings => const ["Tempo cerita", "Cepat", "Lebih cepat", "Instan"];
  @override
  String get sound => "Suara";
  @override
  String get music => "Musik";
  @override
  String get soundEffects => "Efek suara";
  @override
  String get voice => "Suara karakter";
  @override
  String get characterVoices => "Suara tiap karakter";
  @override
  String get musicRoom => "Ruang musik";
  @override
  String get noMusic => "Cerita ini tidak punya musik.";
  @override
  String tracksHeard(int heard, int total) => "$heard / $total lagu sudah didengar";
  @override
  String track(int number) => "Lagu $number";
  @override
  String get notHeardYet => "Belum didengar";
}
