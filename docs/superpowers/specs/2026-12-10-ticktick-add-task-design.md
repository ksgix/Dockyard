# Adding and deleting TickTick tasks from the TickTick card

## Why

You add tasks to TickTick often and want to do it from the bar, without opening TickTick.
The TickTick mini window already lists and completes tasks (see
`2026-12-10-ticktick-tasks-design.md`).

## Goals

- An **"+ Add a task"** line under the task list. Clicking it opens a text box.
- **Enter** adds the task to the Inbox, undated. It shows in the list at once, and the box clears for the next one.
- **Esc**, or a click outside the mini window, closes the box. The keyboard goes back to the app you were in.
- While the box is open, the mini window stays open: typing doesn't close it, and neither does moving the pointer away.
- If TickTick can't be reached or refuses, the row goes, a short "not added" note shows for 4 s, and the text goes back in the box.
- **Importance on new tasks:** three flags next to the box, TickTick's High (red), Medium (orange) and Low (blue). Click one before Enter; click it again to clear it. The "+" takes the flag's colour.
- **Delete:** hovering a task shows a trash icon. Clicking it removes the row and shows "Deleted "…" · Undo" for 4 s; only then is TickTick told. Deleting another task sends the earlier one straight away. If TickTick refuses, the task comes back with a note.

## Non-goals

- Dates, tags and projects; changing the importance of existing tasks (you chose new tasks only). A task dated tomorrow wouldn't appear in this list (it shows overdue, today's and undated tasks), so it would look lost. "call mom tomorrow" is saved as typed.
- Editing existing tasks.

## Anti-goals

- No new sign-in. The token already allows `tasks:write`.
- The mini window must not take the keyboard at any other time. Ticking a task or a habit must not steal focus from the app you're typing in.

## Approaches

1. **A text box in the mini window** (picked): quickest to use, and stays where the tasks are. The mini window has to be allowed to take the keyboard, but only while the box is open.
2. A button that opens TickTick's own quick-add window: no keyboard work in Dockyard, but TickTick's app has to be running, and there's no API for it.
3. A small separate window for typing: more code for the same result.

## Design

- **API:** `POST /open/v1/task` with `{"title", "projectId"}`. `projectId` is required: the Inbox id from an existing Inbox task (ids start with `inbox`), else the alias `inbox`. The 200 response is the new task; its row replaces the temporary one.
- **Keyboard:** the mini window becomes a panel that can take the keyboard only while the box is open (`canBecomeKey` follows a flag). Opening the box pins the mini window and makes it key, without bringing Dockyard to the front. Closing the box drops the flag and briefly re-orders the panel so the keyboard returns to the app you were in.
- **Typing closes the mini window** stays as it is, except while the box is open and for 2 s after it closes (Esc is itself a key press).
- **Importance:** `priority` in the create body, only for 1, 3 or 5.
- **Delete:** `DELETE /open/v1/project/{projectId}/task/{taskId}`. The docs don't say whether TickTick keeps deleted tasks in its Trash, hence the 4 s Undo before the request. A row added a moment ago can't be deleted until TickTick has given it a real id.
- **Demo mode:** adds and deletes rows locally only.

Calls left to the builder: the look of the line and box, which follows the task rows.
