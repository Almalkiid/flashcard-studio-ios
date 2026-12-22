// Writes how the plugin reads made-up notes and writes schedules into them, for the Swift tests to match.
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { MemoryNote } from "./note";
import { NoteQuestionParser } from "src/cards/note-question-parser";
import { cloneCardMeta } from "src/data/card-meta";
import { DataStore, DataStoreAlgorithm } from "src/data/data-store/store";
import { Sm2NoteStore } from "src/data/data-store/notes/comment-algorithm";
import { NotesDataStore } from "src/data/data-store/notes/notes-store";
import { CardType, Question } from "src/data/data-structures/card/question";
import { TopicPath } from "src/data/decks/topic-path";
import { scanImageClozeFences } from "src/occlusion/image-cloze-block";
import { FsrsState } from "src/scheduling/schedule/fsrs-state";
import { freshInstallSettings } from "src/settings/fresh-defaults";
import { moment } from "src/utils/moment-en";
import { TextDirection } from "src/utils/text";

// Every new card id is 000000
(globalThis as any).window = { crypto: { getRandomValues: (bytes: Uint8Array) => bytes.fill(0) } };
console.warn = () => {};

let seed = 77;
const random = () => {
    seed = (Math.imul(seed, 1103515245) + 12345) & 0x7fffffff;
    return seed / 0x7fffffff;
};
const pick = <T>(list: T[]): T => list[Math.floor(random() * list.length)];
const F = "```";
const T7 = "!fsrs,2026-03-01T08:00:00.000Z,5,5.12345678,4.5,2,3,1,0,2026-02-24T08:00:00.000Z";
const TRACE = ",f7=6.5:3.25:5.12345678:4.5:3:" + Date.UTC(2026, 1, 24, 8);
const NEW = "!fsrs,-,0,0,0,0,0,0,0,-";
const ACUTE = String.fromCodePoint(0x301);

const comments = [
    "<!--SR:" + T7 + ",id=abc123-->",
    "<!--SR:" + T7 + TRACE + ",id=abc123,flag=3-->",
    "<!--SR:" + T7 + ",f7=6.5:3.25:9.9:4.5:3:1,id=old1-->",
    "<!--SR:" + NEW + T7 + TRACE + ",id=zz9,susp-->",
    "<!--SR:" + T7 + ",id=a1" + T7 + ",id=a2,leech,bury=2026-04-01,later=5" + NEW + "-->",
    "<!--SR:!2026-02-10,12,250!2026-02-11,3,190-->",
    "<!--SR:!2026-02-10,1,130,id=sm2,susp-->",
    "<!--SR:!2000-01-01,1,250-->",
];
const cards = [
    "Capital of France::Paris",
    "Water:::H2O",
    "  indented question :: answer with spaces   ",
    "Code `a::b` stays in::the front",
    "only `x::y` code here",
    "What is a deck?\n?\nA group of cards\nwith two lines  \nand a third",
    "Front side\nsecond line\n??\nBack side",
    "No answer yet\n?",
    "No answer yet\n??\n   ",
    "The ==sun== is a ==star==",
    "Numbered ==1;;one== and ==2;;two;;a hint== and ==1;;again==",
    "Letters ==a;;first== ==sha;;second== ==ha;;third;;clue==",
    "Curly {{Oslo}} and {{Bergen;;a city}}",
    "Mixed ==1;;x== with {{plain}}",
    "First line of a paragraph\nwith a ==blank== in it\nand more",
    "> [!question] Why test?\n> To find mistakes\n> - one\n> - two",
    "> [!card]- Folded title\n> Body",
    "> [!tip] Not a card\n> Just text",
    "> [!question] Only a title",
    "> [!question] Has a blank\n> The ==answer==",
    "> [!question] Used as front\n> body\n?\nreal answer",
    "Which one?\n?\n- [ ] Red\n- [x] Blue\n- [ ] Green\n\nBlue it is",
    "Show code\n?\n" + F + "js\nlet a = 1;\n\nlet b::c = 2;\n" + F,
    "Tilde code\n?\n~~~\nx ==y== z\n~~~",
    F + "\nnot::a card\n\n==still== not\n" + F,
    F + "md\nnever closed::text",
    "#topic/sub Tagged question::tagged answer",
    "#topic\nTag above\n?\nThe answer",
    "Block id card::answer ^my-id",
    "Block id many\n?\nlines ^id2",
    "ما هي العاصمة؟::الدوحة",
    "Emoji 👩‍👩‍👧 family::👍🏽 yes",
    "Accents cafe" + ACUTE + " ::é",
    "Same card::twice",
    "Same card::twice",
    "::",
    "a::",
    "?",
    "x\n ? \ny",
    "Long\n?\nanswer\n<!-- a note -->\nafter",
    "<!-- hidden::card -->",
    "<!-- opens\nhidden::card\ncloses -->",
    "# Heading one",
    "## Heading two ##",
    "### Three",
    "Plain paragraph of text.",
    "- list\n- items",
    "$$\nx ==y== z\n$$",
    "Tab\there::and\tthere",
    "a :: b ::: c",
    "a ::: b :: c",
    "Metadata\n?\nanswer\n> [!sr|card-metadata] \n>  <!--SR:" + T7 + ",id=mm1-->",
    F + "image-occlusion\nimage: [[a.png]]\nmode: hide-all\nmask: m1 rect 0.1 0.1 0.2 0.2 | one\n" + F,
    F + "image-occlusion\nimage: [[a.png]]\nbroken::block\n" + F,
    F + "image-cloze\nimage: [[a.png]]\nmask: 1 | m1 rect 0.1 0.1 0.2 0.2 | one\n" + F,
    "Text ==1;;with== block\n" + F + "image-cloze\nimage: [[a.png]]\nmask: 2 | m1 rect 0.1 0.1 0.2 0.2 | one\n" + F,
];
const withComment = (card: string) => (random() < 0.4 && !card.includes("<!--") ? card + "\n" + pick(comments) + (random() < 0.1 ? " ^after" : "") : card);
const frontmatter = ["", "", "---\ntags: [flashcards]\n---\n", "---\ntitle: a::b\n---\n\n", "---\nnever closed\n"];

const notes: string[] = [];
for (const card of cards) {
    notes.push(card, card + "\n", "Before\n\n" + card + "\n\nAfter::word\n");
    for (const comment of comments.slice(0, 5)) if (!card.includes("<!--")) notes.push(card + "\n" + comment + "\n\nNext::one\n");
}
notes.push("#deck\n <!--anki-deck: Sample-->\nA::B\n", "#deck\n<!--anki-deck: Sample-->\nA::B\n", "A::B <!--SR:" + T7 + "-->\nC::D\n", "A::B\n<!--SR:" + T7 + "-->\n<!--SR:" + T7 + ",id=second-->\n");
for (let n = 0; n < 700; n++) {
    let text = pick(frontmatter);
    const count = 1 + Math.floor(random() * 9);
    for (let i = 0; i < count; i++) text += withComment(pick(cards)) + pick(["\n\n", "\n\n", "\n\n", "\n", "\n\n\n", "\n \t\n"]);
    if (random() < 0.15) text = text.trimEnd();
    if (random() < 0.15) text = text.replace(/\n/g, "\r\n");
    notes.push(text);
}

// With a folder: its own notes instead. Keep the result out of the repository.
const folder = process.argv[2];
if (folder) {
    notes.length = 0;
    for (const name of readdirSync(folder, { recursive: true }) as string[]) if (name.endsWith(".md")) notes.push(readFileSync(join(folder, name), "utf8"));
}
const syntaxes = folder ? [["{{[123;;]answer[;;hint]}}"]] : [["==[123;;]answer[;;hint]=="], ["{{[123;;]answer[;;hint]}}"], ["==[123;;]answer[;;hint]==", "{{[123;;]answer[;;hint]}}", "**[123;;]answer[;;hint]**"], ["{{c[123::]answer[::hint]}}"]];
const unsupported = (q: Question) =>
    q.questionType === CardType.ImageOcclusion || q.questionType === CardType.ImageCloze || scanImageClozeFences(q.questionText.original.split("\n")).length > 0;

const main = async () => {
    const out: object[] = [];
    for (const [at, text] of notes.entries()) {
        const clozePatterns = syntaxes[at % syntaxes.length];
        const settings = { ...freshInstallSettings(), convertFoldersToDecks: true, clozePatterns };
        DataStoreAlgorithm.instance = new Sm2NoteStore(settings);
        DataStore.instance = new NotesDataStore(settings, null as never);
        const file = new MemoryNote("Deck/Sample.md", text, () => {});
        const list = await new NoteQuestionParser(settings).createQuestionList(file, TextDirection.Ltr, new TopicPath(["Deck"]), true);
        const note = { questionList: list, filePath: file.path, file };
        for (const q of list) q.note = note as never;
        const questions = list.map((q) => ({
            kind: CardType[q.questionType],
            first: q.parsedQuestionInfo.firstLineNum,
            last: q.parsedQuestionInfo.lastLineNum,
            original: q.questionText.original,
            text: q.questionText.actualQuestion,
            blockId: q.questionText.obsidianBlockId,
            hash: q.questionText.textHash,
            headings: q.questionContext,
            cards: unsupported(q) ? [] : q.cards.map((c) => {
                const s = c.scheduleInfo instanceof FsrsState ? c.scheduleInfo : null;
                return {
                    front: c.front, back: c.back, isNew: c.scheduleInfo === null, fsrs: s ? s.formatScheduleAsComment().slice(1) : null,
                    // A date without a time is a day wherever the notes are read
                    due: s ? s.dueDate.valueOf() : null, dueDay: s ? null : c.scheduleInfo?.dueDate.format("YYYY-MM-DD") ?? null,
                    id: c.meta.id, suspended: c.meta.suspended, bury: c.meta.buryUntil, flag: c.meta.flag, leech: c.meta.leech, extras: c.meta.extras,
                };
            }),
        }));
        const steps: object[] = [];
        let content = text;
        const open = list.map((q, i) => ({ q, i })).filter(({ q }) => !unsupported(q) && q.cards.length > 0 && !/<!--SR:!\d/.test(q.questionText.original));
        for (let step = 0; step < 4 && open.length > 0; step++) {
            const { q, i } = pick(open);
            const cardAt = Math.floor(random() * q.cards.length);
            const card = q.cards[cardAt];
            card.meta = cloneCardMeta(card.meta);
            const action = pick(["answer", "answer", "answer", "suspend", "flag", "bury"]);
            const now = Date.UTC(2026, 4, 1 + step, 9, 30, 15, 7 * step);
            if (action === "answer")
                card.scheduleInfo = new FsrsState(moment(now + 3 * 86400000), 3, 5.5, 3.25 + step, 2, 1 + step, 0, 0, moment(now), { stability: 4.125, stabilityFast: 1e-4 * (step + 1) });
            else if (action === "suspend") card.meta.suspended = !card.meta.suspended;
            else if (action === "flag") card.meta.flag = 1 + step;
            else card.meta.buryUntil = "2026-05-0" + (step + 2);
            const written = q.rewriteWithinNoteText(content, settings);
            if (written !== null) content = written;
            steps.push({ question: i, card: cardAt, action, step, now, written });
        }
        out.push({ text, clozePatterns, questions, steps });
    }
    process.stdout.write(JSON.stringify(out));
};
void main();
