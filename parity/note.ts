import type { TagCache, TFile } from "obsidian";

import type { IVaultNoteFile } from "src/data/data-structures/file/vault-note";
import type { ScheduleState } from "src/scheduling/schedule/schedule-state";
import { parseObsidianFrontmatterTag, TextDirection } from "src/utils/text";

const TAG = /(^|\s)(#[\p{L}\p{N}\p{M}\p{Emoji_Presentation}_\-/]+)/gu;
const HEADING = /^(#{1,6})\s+(.+?)\s*#*\s*$/;

/** A note held in memory. The app reads and writes the files; `onWrite` tells it what changed. */
export class MemoryNote implements IVaultNoteFile {
    constructor(
        public path: string,
        public content: string,
        private readonly onWrite: (note: MemoryNote) => void,
    ) {}

    get basename(): string {
        return this.path.replace(/^.*\//, "").replace(/\.md$/i, "");
    }
    get tfile(): TFile {
        return { path: this.path, basename: this.basename } as never;
    }

    /** The lines of the frontmatter, without its fences; empty when there is none or it is never closed. */
    private get frontmatter(): string[] {
        const lines = this.content.split(/\r?\n/);
        const end = lines[0] === "---" ? lines.indexOf("---", 1) : -1;
        return end > 0 ? lines.slice(1, end) : [];
    }

    getFrontmatter(): Promise<Map<string, string>> {
        return Promise.resolve(new Map());
    }

    private frontmatterTags(): string[] {
        const lines = this.frontmatter;
        const at = lines.findIndex((line) => /^tags?:/i.test(line));
        if (at < 0) return [];
        const inline = lines[at].replace(/^tags?:\s*/i, "").replace(/^\[|\]\s*$/g, "");
        const items = [inline];
        for (let i = at + 1; i < lines.length; i++) {
            const item = /^\s*-\s+(.+?)\s*$/.exec(lines[i]);
            if (!item) break;
            items.push(item[1]);
        }
        const clean = items.map((item) => item.replace(/["']/g, "").trim()).filter(Boolean);
        return parseObsidianFrontmatterTag(clean.join(","));
    }

    getAllTagsFromCache(): string[] {
        return this.getAllTagsFromText().map((entry) => entry.tag);
    }

    getAllTagsFromText(): TagCache[] {
        const found: TagCache[] = this.frontmatterTags().map((tag) => positioned(tag, -1, -1));
        const skip = this.frontmatter.length > 0 ? this.frontmatter.length + 2 : 0;
        let fence: string | null = null;
        this.content.split(/\r?\n/).forEach((line, number) => {
            if (number < skip) return;
            const mark = /^\s*(`{3,}|~{3,})/.exec(line)?.[1] ?? null;
            if (fence !== null) {
                if (mark?.startsWith(fence)) fence = null;
                return;
            }
            if (mark) {
                fence = mark;
                return;
            }
            const text = line.replace(/`[^`]*`/g, (code) => " ".repeat(code.length));
            for (const match of text.matchAll(TAG)) {
                if (!/^#[\p{N}/]+$/u.test(match[2]))
                    found.push(positioned(match[2], number, match.index + match[1].length));
            }
        });
        return found;
    }

    getTextDirection(): TextDirection {
        const line = this.frontmatter.find((entry) => /^direction:/.test(entry));
        if (!line) return TextDirection.Unspecified;
        return /rtl/i.test(line) ? TextDirection.Rtl : TextDirection.Ltr;
    }

    read = (): Promise<string> => Promise.resolve(this.content);
    cachedRead = (): Promise<string> => Promise.resolve(this.content);

    write(content: string): Promise<void> {
        if (content !== this.content) {
            this.content = content;
            this.onWrite(this);
        }
        return Promise.resolve();
    }

    async edit(change: (text: string) => string | null): Promise<boolean> {
        const changed = change(this.content);
        if (changed === null) return false;
        await this.write(changed);
        return true;
    }

    // Whole notes are not reviewed in the app, only their cards
    getNoteSchedule = (): Promise<ScheduleState | null> => Promise.resolve(null);
    setNoteSchedule = (): Promise<void> => Promise.resolve();

    /** The headings above a line, from the top level down. */
    getQuestionContext(cardLine: number): string[] {
        const open: { level: number; text: string }[] = [];
        for (const line of this.content.split(/\r?\n/).slice(0, cardLine + 1)) {
            const heading = HEADING.exec(line);
            if (!heading) continue;
            while (open.length > 0 && open[open.length - 1].level >= heading[1].length) open.pop();
            open.push({ level: heading[1].length, text: heading[2] });
        }
        return open.map(({ text }) => text);
    }
}

function positioned(tag: string, line: number, col: number): TagCache {
    const spot = { line, col, offset: col };
    return { tag, position: { start: spot, end: spot } };
}
