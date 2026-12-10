# TickTick tasks in the TickTick card

## Why

You keep tasks in TickTick and want to see what's due without opening the app,
and tick tasks off from the bar. The TickTick card shows only habits today.

## Goals

- The TickTick card's mini window lists your open tasks above the habits: overdue, then today's, then undated ones (most of yours have no date).
- Clicking a task's circle completes it in TickTick.
- The card face shows how many tasks are left next to the habit count.

## Non-goals (for now)

- Creating new tasks from the bar.
- Editing tasks, subtasks, priorities or tags.
- Tasks dated after today, and a calendar of future days (the Reminders card has those for Apple Reminders).

## Anti-goals

- No new sign-in or permission. The existing TickTick token already allows `tasks:read tasks:write`.
- The bar mustn't get wider, and the habits must work as they do now.

## Approaches

1. **Inside the TickTick card** (picked): one card for everything TickTick, and the bar keeps its width. The mini window gets taller.
2. A new "TickTick Tasks" card like Reminders: the clearest option, but it adds a card to a bar that's already full.
3. The Reminders card switches to TickTick: you'd lose Apple Reminders in the bar.

You picked 1.

## Design

- **Fetch:** `POST /open/v1/task/filter` with `{"status": [0]}`: every open task across projects, dated or not (up to 200). It runs on the habits card's schedule (every 5 minutes), and right after a task is completed.
  (A first version used `/task/undone`, which only returns dated tasks, so undated ones never showed.)
- **Show:** in the mini window, a **Tasks** section above the habit stats. Each row has a circle in TickTick's priority colour, the title, and the time due or "Overdue · date" (nothing for undated tasks). Overdue first, then today's by time, then undated ones by priority and TickTick's list order. It shows up to 6 rows, plus "+N more". All-day tasks show no time.
- **Complete:** `POST /open/v1/project/{projectId}/task/{taskId}/complete`. The row disappears at once and comes back with a short error if TickTick refuses, the way habit check-ins work now.
- **Card face:** "0/3 today" stays. While tasks are left, a checklist icon and count replace the streak flame (both don't fit), red if any are overdue.
- **Errors and offline:** they're handled the same way as the habits. No token means the existing "Connect TickTick" text is shown.
- **Demo mode:** made-up tasks, so screenshots show no personal data.
- **README:** the TickTick row in the Cards table mentions tasks.

## Left to the builder

The exact spacing and type sizes, matching the Reminders rows. Also the wording of the card face's task line.
