# Flashcard Studio for iPhone

Flashcards that live in plain Markdown notes, studied on an iPhone. On a folding iPhone the question is on the left page and the answer on the right.

It reads the same notes as the [Flashcard Studio plugin for Obsidian](https://github.com/Almalkiid/flashcard-studio) and writes the same schedule under each card. It is a separate app, written in Swift. It has no account, no ads and no tracking, and it does not use the network.

## What it does

- **Decks are folders.** Pick a folder of notes and the app copies it in. The folder you picked is only read.
- **Courses first.** The first screen shows the courses you are studying: a folder with its units. One tap starts today's cards.
- **Units in order.** New cards follow the order of the notes, and any unit can be studied alone.
- **Exam date.** Set it for a course, and the app works out how many new cards a day finish it in time.
- **Weak cards.** Practise the ones you keep forgetting. Practice does not change their schedule.
- **Every kind of text card:** `question::answer`, `question:::answer` in both directions, several lines with `?` or `??`, blanks with `{{word}}` (and `==word==` if you turn it on), and callouts.
- **Multiple choice** from a task list in the answer.
- **Spaced repetition with FSRS-7**, with daily limits, undo, flags, and cards set aside.
- **Read aloud** with the best voice on the phone, or with your own recordings: put them in **On My iPhone › Flashcard Studio › Recordings**, each named by the first 20 characters of the SHA-256 of the spoken text, such as `052d71d32f3aa290f9a5.m4a`.
- **Add and edit cards,** and see statistics.

Cards drawn on pictures are left as they are in the note and are not asked yet.

## Build it

Built with Xcode 27.3, for iOS 17 and later. Open `FlashcardStudio.xcodeproj`, choose your team under Signing, change the bundle identifier to your own, and run.

The first start offers a small sample deck.

## Your notes

The app's notes are in the Files app, in **On My iPhone › Flashcard Studio › Decks**. Deleting the app deletes them, so keep a copy.

**Update cards**, in the menu on the first screen, reads the folder you copied in again. New and changed cards come in, cards that are gone from the folder are removed, and every card that did not change keeps its schedule. Cards you added or changed in the app are kept. The notes as they were before are in **Before updates**, next to **Decks**.

## Tests

```
swift test
```

runs the rules on a Mac. They are checked against the plugin itself: `parity/` runs the plugin's own code on made-up notes and answers, and the Swift code must give the same results. To make those files again, with a copy of the plugin that has its packages installed:

```
node parity/build.mjs <plugin folder> parity/notes.ts parity/out/notes.cjs
node parity/out/notes.cjs > FlashcardStudioTests/Fixtures/notes.json
node parity/build.mjs <plugin folder> parity/schedule.ts parity/out/schedule.cjs
node parity/out/schedule.cjs > FlashcardStudioTests/Fixtures/schedule.json
```

The screen tests run from Xcode. They start with only the sample deck, and only in the simulator.

## Licence

MIT. See [LICENSE](LICENSE) and [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
