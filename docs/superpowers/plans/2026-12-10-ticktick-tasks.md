# TickTick Tasks in the TickTick Card Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show today's and overdue TickTick tasks in the TickTick card's mini window, tick them off there, and count them on the card.

**Architecture:** A new `TickTickTasks` model sits beside `Habits` in `Cards.shared`. It uses the same Keychain token and the same refresh schedule. Parsing is a pure static function, so a small harness can test it. The views reuse the Reminders row style.

**Tech Stack:** Swift 5.9, SwiftUI, URLSession, TickTick Open API v1. The package has no XCTest target, so tests are a `swiftc` harness in the scratchpad.

**Spec:** `docs/superpowers/specs/2026-12-10-ticktick-tasks-design.md`

## Global Constraints

- No new sign-in or scope: use `Keychain.get(.ticktick)` (token scope `tasks:read tasks:write`).
- Fetch: `POST https://api.ticktick.com/open/v1/task/undone`, body `{"startDate": <today−13 days, 00:00>, "endDate": <today, 23:59:59>}` as `yyyy-MM-dd'T'HH:mm:ssZ`. Omit `projectIds`, so it covers every project.
- Complete: `POST https://api.ticktick.com/open/v1/project/{projectId}/task/{taskId}/complete`. Success is 200 or 201.
- Mini window: up to 6 rows, then "+N more". Overdue first, then by due time. All-day tasks show no time.
- Never print the token. `--demo` shows made-up tasks only.

## Review Focus

- A task with no `dueDate` but a `startDate`: use `startDate`. If it has neither, leave it out.
- An all-day task due today: it isn't overdue, and it shows "Today" with no time.
- `dueDate` in another time zone (`+0000`): a task due at 23:30 UTC belongs to the local day it falls on.
- Completing a task while offline: the row comes back, and a 4-second error shows under the list.
- No token, or TickTick offline: the habits behave exactly as now, and the Tasks section shows nothing new or breaks nothing.

---

### Task 1: Tasks model (fetch, parse, complete)

**Files:**
- Create: `Sources/Dockyard/Cards/TickTickTasks.swift`
- Modify: `Sources/Dockyard/Cards/Cards.swift`: add `let tasks = TickTickTasks()`, tick it beside `habits.tick()`, and refresh it beside `habits.refresh()`.
- Test: `$SCRATCH/tt/main.swift`, compiled with `TickTickTasks.swift`'s parse code

**Interfaces:**
- Produces: `TickTickTasks: ObservableObject` with `@Published items: [Item]`, `@Published saveError: String?`, `func tick()`, `func refresh()`, `func complete(_ item: Item)`, `func loadDemo(_ items: [Item])`.
  `Item` has `id: String`, `projectId: String`, `title: String`, `due: Date?`, `allDay: Bool`, and a computed `overdue: Bool`.
  `static func parse(_ json: Any, now: Date) -> [Item]` returns items sorted overdue first, then by due date.

- [ ] Test: `parse` of three tasks covers a timed task due today, an all-day task due today, and a task due 3 days ago. Expect three items: the overdue one first, the all-day one with `overdue == false`. A task with `status == 2` or no dates is dropped.
- [ ] Run the harness and confirm it fails: `parse` isn't defined yet.
- [ ] Implement the model: refresh every 5 minutes, back off on failures as `Habits` does, and complete optimistically with a 4-second `saveError` on failure.
- [ ] Run the harness and confirm it passes. Run `swift build` with no errors.

### Task 2: Show tasks in the mini window and on the card

**Files:**
- Modify: `Sources/Dockyard/Cards/Habits.swift`: `HabitsDetail` takes `tasks: TickTickTasks`. It adds a "Tasks" section above the habit stats: rows with a circle button, the title, and "Overdue · d MMM", the time, or "Today". Up to 6 rows, then "+N more".
- Modify: `Sources/Dockyard/Cards/Cards.swift`: pass `cards.tasks` to `HabitsDetail`. `HabitsCard` shows a `checklist` badge with the count when the count is above 0.

- [ ] Build, and render the card and mini window with `--demo --open-card habits --card-snapshot`. Check the rows and the badge.

### Task 3: Demo data, README and the debug check

**Files:**
- Modify: `Sources/Dockyard/Support/Demo.swift`: three made-up tasks (one overdue, one timed today, one all-day today).
- Modify: `Sources/Dockyard/App/AppDelegate.swift`: `--ticktick-check` also prints the status of `/task/undone`.
- Modify: `README.md`: the TickTick row in the Cards table mentions today's and overdue tasks you can tick off.

- [ ] Run `--ticktick-check` with the real token. Expect `/task/undone 200`, with no task contents or token printed.
- [ ] Install, then snapshot the real mini window and check that real tasks show.
