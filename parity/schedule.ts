// Writes what the plugin's own FSRS-7 answers for made-up cards, for the Swift tests to match.
import { moment } from "src/utils/moment-en";
import { globalDateProvider } from "src/utils/clock";
import { freshInstallSettings } from "src/settings/fresh-defaults";
import { DueDateHistogram } from "src/scheduling/due-histogram";
import { Fsrs7Scheduler } from "src/scheduling/fsrs7/fsrs7-scheduler";
import { FsrsState } from "src/scheduling/schedule/fsrs-state";
import { ReviewResponse } from "src/scheduling/schedule/review-item";

const RESPONSES = [ReviewResponse.Again, ReviewResponse.Hard, ReviewResponse.Good, ReviewResponse.Easy];
let seed = 20261222;
const random = () => {
    seed = (Math.imul(seed, 1103515245) + 12345) & 0x7fffffff;
    return seed / 0x7fffffff;
};
const pick = <T>(list: T[]): T => list[Math.floor(random() * list.length)];

const setups = [
    { fuzz: true, retention: 0.9, learning: "1m 10m", relearning: "10m", maximum: 36525 },
    { fuzz: false, retention: 0.9, learning: "1m 10m", relearning: "10m", maximum: 36525 },
    { fuzz: true, retention: 0.8, learning: "5m", relearning: "", maximum: 36525 },
    { fuzz: false, retention: 0.95, learning: "", relearning: "", maximum: 60 },
    { fuzz: true, retention: 0.85, learning: "1m 10m 1d", relearning: "7m 2h", maximum: 365 },
    { fuzz: false, retention: 0.97, learning: "30m 2d", relearning: "1d", maximum: 36525 },
];
const START = Date.UTC(2026, 0, 5, 7, 13, 21, 345);
const DAY = 86400000;
const gaps = [40000, 65000, 600000, 5400000, 0.4 * DAY, DAY, 3.3 * DAY, 17 * DAY, 90 * DAY, 900 * DAY];

const plain = (s: FsrsState) => ({
    due: s.dueDate.valueOf(),
    interval: s.interval,
    stability: s.stability,
    difficulty: s.difficulty,
    state: s.state,
    reps: s.reps,
    lapses: s.lapses,
    learningSteps: s.learningSteps,
    lastReview: s.lastReview?.valueOf() ?? null,
    fast: s.fsrs7 ? [s.fsrs7.stability, s.fsrs7.stabilityFast] : null,
    comment: s.formatScheduleAsComment(),
});

const groups = setups.map((setup) => {
    const settings = {
        ...freshInstallSettings(),
        fsrsEnableFuzz: setup.fuzz,
        fsrsDesiredRetention: setup.retention,
        fsrsLearningSteps: setup.learning,
        fsrsRelearningSteps: setup.relearning,
        maximumInterval: setup.maximum,
    };
    const cases: object[] = [];
    for (let chain = 0; chain < 60; chain++) {
        const path = "Notes/Sample " + chain + ".md";
        let now = START + Math.floor(random() * 300 * DAY);
        let card: FsrsState | null = null;
        // Every third chain starts from a card another FSRS version scheduled
        if (chain % 3 === 2) {
            const stability = Math.round((0.2 + random() * 80) * 1e8) / 1e8;
            const days = Math.max(1, Math.round(stability));
            card = new FsrsState(moment(now + days * DAY), days, Math.round((1 + random() * 9) * 1e8) / 1e8, stability,
                pick([1, 2, 2, 3]), 1 + Math.floor(random() * 9), Math.floor(random() * 3), 0, moment(now));
            now += Math.floor(pick(gaps));
        }
        for (let step = 0; step < 9; step++) {
            const before = card;
            const at = moment(now);
            const answers = RESPONSES.map((response) => {
                const scheduler = new Fsrs7Scheduler(settings);
                const histogram = new DueDateHistogram();
                return before === null
                    ? scheduler.scheduleNew(response, at, histogram, path)
                    : scheduler.schedule(before, response, at, histogram);
            });
            cases.push({ key: path, now, card: before ? plain(before) : null, answers: answers.map(plain) });
            card = pick([answers[0], answers[1], answers[2], answers[2], answers[2], answers[3]]);
            now += random() < 0.5 ? Math.max(1000, Math.floor(card.dueDate.valueOf() - now + random() * DAY)) : Math.floor(pick(gaps));
        }
    }
    return { ...setup, cases };
});
void globalDateProvider;
console.log(JSON.stringify(groups));
