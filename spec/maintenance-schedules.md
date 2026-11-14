# Maintenance schedules

This file is the normative description of how a schedule, a set of resolutions, and a civil `today` become a phase, a pending occurrence, a last-resolved occurrence, and a last-done date. The numbers live in `spec/test-vectors/schedules/`. A statement here that no vector checks is not part of the specification.

The evaluation is one pure function. Nothing about a schedule is stored between evaluations. The caller supplies `today`. The result depends only on the schedule, the lead, the set of resolutions, and `today`.

## Terms

| Term | Meaning |
| --- | --- |
| Occurrence | One scheduled instance, described by `opens` and `closes`. |
| Resolution | An event linked to the rule. It has a date and an outcome, and it resolves at most one occurrence. |
| Outcome | `done`: the work was carried out. `skipped`: the owner chose not to carry it out. `unrecognised`: this client does not know the event's kind. |
| Evidence | A resolution with outcome `done`. Only evidence supports a statement about the property. |
| Pending occurrence | The first occurrence after the last resolved one. A rule has at most one. |
| Anchor | Completion-anchored schedules only: the computational date of the latest `done`. Nothing else moves it. |

A year-only or month-only resolution is used at the first civil day of that period. `lastDone` keeps the precision that was recorded.

## Phase

| Phase | Condition |
| --- | --- |
| `upcoming` | `today` is before `opens − lead` |
| `dueSoon` | `opens − lead ≤ today < opens` |
| `due` | `opens ≤ today ≤ closes` |
| `overdue` | `today` is after `closes` |
| `notScheduled` | No date can be computed |
| `unsupported` | The schedule type is unknown, or the document fails validation |

`lead` is `leadDays` for a completion-anchored schedule, and `min(leadDays, early_days)` for the other two forms. A negative lead is read as zero. Vectors: `completion-phase-day-before-lead`, `completion-phase-due-soon`, `completion-phase-due`, `completion-phase-overdue`, `completion-negative-lead-is-zero`, `calendar-lead-capped-on-early-window`, `calendar-lead-capped-day-before`.

A neglected rule has one overdue occurrence, not a backlog. Vector: `calendar-never-resolved`.

## Documents

Three forms are understood.

```json
{"type":"interval","every":{"count":24,"unit":"month"},"anchor":"completion","start":"2027-03-01"}
{"type":"interval","every":{"count":12,"unit":"month"},"anchor":"calendar","start":"2026-01-15","early_days":36}
{"type":"seasonal","window":{"from":"10-01","to":"11-15"},"start":"2026-09-01","early_days":36}
```

Units are `day`, `week`, `month`, and `year`. Adding months clamps to the last day of the target month, and each grid date is computed from the anchor or from `start`, so a month-end grid does not drift. Vectors: `completion-month-end`, `completion-month-end-leap`, `completion-month-end-no-drift`, `calendar-month-end-grid`.

`start` may be omitted from a completion-anchored schedule. It is required on the other two forms. A completion-anchored schedule rejects `early_days`. The other two forms require it. `early_days` is a whole number of days, zero or more, and strictly smaller than the shortest gap: `count`, `7 × count`, `28 × count`, or `365 × count` by unit, and for a seasonal window the number of days from `to` to the next `from` in a year without 29 February. That gap is 320 days for 15 November to 1 October. Vectors: `calendar-early-days-zero-on-day`, `calendar-early-days-at-bound`, `seasonal-early-days-319`, `invalid-early-days-on-completion`, `invalid-early-days-missing`, `invalid-early-days-negative`, `invalid-early-days-at-gap`, `invalid-seasonal-early-days-at-gap`.

A document that fails those rules, or whose `type` is not `interval` or `seasonal`, is kept as the original text and evaluates as `unsupported`. It is not rewritten. Vectors: `invalid-unknown-type`, `invalid-not-json`, `invalid-count-zero`, `invalid-fractional-count`, `invalid-boolean-count`, `invalid-unit`, `invalid-anchor`, `invalid-february-29-window`, and `invalid-early-days-on-completion` (a `done` in that history does not become `lastDone`). A known schedule may be re-encoded without insignificant whitespace and without keys this version does not read. Vectors: `completion-whitespace-normalized`, `calendar-extra-key-dropped`.

## Completion-anchored intervals

1. The anchor is the computational date of the latest `done`. With no `done`, there is no anchor.
2. With an anchor, grid date `k` (k = 1, 2, 3, …) is the anchor plus `k` intervals. With no anchor and a `start`, grid date `k` is `start` plus `k − 1` intervals, so the first date is `start`. With neither, the phase is `notScheduled` and no resolution changes that.
3. Resolutions other than `done` dated after the anchor — all of them, if there is no anchor — are taken in computational-date order. Each resolves one grid date: the latest grid date on or before its own date, or the pending grid date if that is later. The next grid date becomes pending.
4. A non-`done` resolution on or before the anchor is ignored.
5. The pending occurrence is the grid date left pending, with `opens = closes`.

Resolutions that share a computational date are taken `skipped` first, then `unrecognised`, then by timeline key. Vectors: `completion-same-day-outcome-order`, `completion-same-day-outcome-order-reversed`. Entering the same skips in reverse chronological order does not change the result. Vector: `completion-skips-reverse-order`.

`lastDone` is the anchor at its recorded precision. A skip never changes it. When nothing after the anchor has resolved a grid date, `lastResolved` is the anchoring completion itself; otherwise it is the last grid date resolved after the anchor.

Worked example, twelve months, last done 15 January 2026:

| Vector | What it fixes |
| --- | --- |
| `completion-nothing-since` | Pending 15 January 2027, last done unchanged |
| `completion-done-late` | Done 1 July 2027 re-anchors; pending 1 July 2028 |
| `completion-skip-late` | Skip 1 July 2027 resolves 15 January 2027; pending 15 January 2028; last done unchanged |
| `completion-two-skips` | Skips on 1 July 2027 and 1 February 2028; pending 15 January 2029 |
| `completion-done-after-skips` | A later done discards those skips and re-anchors |
| `completion-skip-while-due-soon` | Skip on 5 January 2027 resolves 15 January 2027 |
| `completion-two-skips-same-day` | Two skips on 1 July 2027 advance two occurrences |
| `completion-skip-after-neglect` | One skip on 1 July 2029 resolves 15 January 2029 and passes over 2027 and 2028 |
| `completion-skip-before-anchor`, `completion-skip-on-anchor-day` | A skip on or before the anchor is ignored |
| `completion-year-only-skip`, `completion-month-only-skip` | `2027` and `2027-07` are used as their first day and resolve 15 January 2027 |
| `completion-year-only-skip-in-anchor-year` | `2026` is not after the anchor |
| `completion-unrecognised` | An unknown kind resolves like a skip and is not evidence |
| `completion-backfilled-done` | A done on 1 March 2027 entered beside an existing skip of 1 July 2027 moves the anchor; the skip then resolves 1 March 2028 |

With no completion, `start` 1 March 2027, 24 months:

| Vector | What it fixes |
| --- | --- |
| `completion-no-done-nothing` | Pending is the start; last done is empty |
| `completion-skip-before-first-done` | The skip resolves 1 March 2027; pending is 1 March 2029; last done stays empty |
| `completion-done-after-start-skip` | The later done re-anchors to 5 May 2029; pending is 5 May 2031 |
| `completion-no-start` | A skip with no start and no done stays `notScheduled` |
| `completion-done-without-start` | A done is enough to anchor when `start` is absent |
| `completion-partial-done-month`, `completion-partial-done-year` | A partial done anchors at the first day of its period, and `lastDone` keeps the recorded text |

`currentOccurrenceIsDone` is true only on the anchor's own day, and only when that completion is still the last resolved occurrence. Vector: `completion-anchor-day-is-done`. A later skip leaves it false.

## Calendar-anchored intervals and seasonal windows

Occurrences are fixed. Grid date `k` of a calendar schedule, starting at 0, is `start` plus `k` intervals. A seasonal occurrence is one window a year. The window may wrap the year end: `from` after `to` opens in the previous year and closes in `to`'s year. The first occurrence is the first window that closes on or after `start`.

Each occurrence accepts resolutions from `opens − early_days` until the day before the next occurrence starts accepting. A date before the first acceptance resolves nothing. The pending occurrence is the one after the latest resolved occurrence, or the first if none is resolved. Several resolutions on one occurrence yield `done` if any is `done`, otherwise `skipped` if any is `skipped`, otherwise `unrecognised`.

A calendar occurrence is a single day, so `opens = closes`. A seasonal occurrence uses the window.

Worked example, annual, `start` 15 January 2026, `early_days` 36. The early window opens on 10 December.

| Vector | What it fixes |
| --- | --- |
| `calendar-on-time` | 15 January 2027 resolves 2027; pending 15 January 2028 |
| `calendar-late`, `calendar-very-late` | 2 March 2027 and 1 October 2027 still resolve 2027 |
| `calendar-day-before-early-window` | 9 December 2027 resolves 2027 |
| `calendar-first-day-of-early-window` | 10 December 2027 resolves 2028; pending 15 January 2029 |
| `calendar-slightly-early` | 3 January 2028 resolves 2028 |
| `calendar-extra-mid-cycle` | A second service on 1 July 2027 does not move the pending date |
| `calendar-never-resolved` | On 1 June 2029 the pending occurrence is still 15 January 2026, overdue, once |
| `calendar-long-neglect` | Done 1 June 2029 resolves 2029; pending 15 January 2030 |
| `calendar-before-first` | Done in June 2025 resolves nothing; pending stays 15 January 2026; `lastDone` is `2025-06` |
| `calendar-skipped` | A skip resolves 2027 and leaves `lastDone` empty |
| `calendar-skipped-then-done` | Skip then done in the same occurrence has outcome `done` |
| `calendar-year-only`, `calendar-month-only` | `2027` and `2027-12` resolve 2027 |
| `calendar-unrecognised` | An unknown kind resolves the occurrence and is not evidence |
| `calendar-early-days-zero-day-before`, `calendar-early-days-zero-on-day` | With `early_days` 0, 14 January still belongs to the previous occurrence and 15 January belongs to the new one |

Seasonal window 1 October–15 November, `early_days` 36. The next acceptance opens on 26 August.

| Vector | What it fixes |
| --- | --- |
| `seasonal-december-resolves-2026` | 5 December 2026 resolves the 2026 window |
| `seasonal-august-25-still-2026` | 25 August 2027 still belongs to 2026 |
| `seasonal-august-26-resolves-2027` | 26 August 2027 resolves 2027 |
| `seasonal-after-close-still-done` | After the window has closed, that season stays done until the next early window |
| `seasonal-skipped-not-done` | A skip clears the pending season and does not count as done |
| `seasonal-in-season-unresolved` | Inside an unresolved window the phase is `due` |
| `seasonal-wrap-inside`, `seasonal-wrap-before-acceptance` | A window from 1 November to 15 February |
| `seasonal-start-inside-window` | A `start` inside a window uses that window |

`currentOccurrenceIsDone` is true only when the occurrence whose acceptance period contains `today` was resolved with outcome `done`. A skip never makes it true.

## Evidence

An event resolves an occurrence only when it is linked to the rule. Its outcome is `done` for a work kind (`serviced`, `inspected`, `replaced`, `repaired`, `refinished`, `modified`, `other`), `skipped` for `skipped`, and not a resolution for `installed`, `removed`, `warranty_claim`, or `observation`. Any other kind is `unrecognised`. Vector: `outcomes.json`.

Phase, the pending occurrence, Now, and reminders read every resolution. `lastDone` and any statement about the property read `done` only. The anchor reads `done` only.

## Editor preset

The preset is not stored. It is one tenth of the cycle, rounded down: a week is 7 days, a month is 30, and a year is 365. A seasonal rule uses a one-year cycle, 36 days, reduced when that would not fit the window's gap. Vector: `presets.json`. The stored value is the only one evaluation reads.

## Reminders

A pure plan turns evaluated statuses into reminders: one on the day the rule enters `dueSoon` (`opens − lead`), and one on the day it becomes `due` (`opens`). A transition on or before `today` is not included. A lead of zero produces no separate due-soon reminder. Vectors: `completion-nothing-since`, `completion-zero-lead`, `completion-phase-overdue`.

The plan keeps the 48 soonest, ordered by date and then by identifier. Each identifier begins with the record identifier. The caller passes editable records only. Vector: `notifications.json`.

## Now

Needs attention is phase `due` or `overdue`. Coming up is phase `dueSoon`, plus phase `upcoming` whose pending occurrence opens within 90 days of `today`. A warranty is listed when it ends on `today` or on one of the next 60 days. All clear requires all three lists to be empty and no rule in phase `unsupported`. A held record is not evaluated: it shows the notice and never all clear, including when the record it replaced had overdue work. Vector: `now.json`.

The held notice is: "This record was written by a newer version of AsKept. Some maintenance information may not be understood by this version. Update AsKept to restore maintenance guidance."
