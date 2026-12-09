# Database operation checklist

The public Rust operations commit their domain changes and journal entries together. Integration tests exercise replay, undo, recurrence, nested sequencing, and rollback.

- [x] **Reorder or move a task:** `move_task.sql` now performs the validated
  move as one atomic SQLite statement. The Rust wrapper consumes its returned rows before committing.
- [x] **Create a repeating task or project:** Create the item, create one
  shared repeat schedule, and link the item to it in one transaction.
- [x] **Complete or drop a repeating item:** Change its status and, when the
  rule calls for it, create the next item and link it to the same schedule.
  A trigger reduces `remainingCompletions` on a transition into Completed;
  Dropped does not reduce it.
- [x] **Remove a populated project:** Choose MoveTasksToInbox or DeleteTasks explicitly. Moving appends the root tasks to Inbox and retains their child lists.
- [x] **Undo a committed action:** Apply its reversal as one new transaction.
- [x] **Create a sidebar folder or project:** Shift the destination siblings if
  needed, create the owner row, then create its sidebar item. Inbox is the only
  project without a sidebar item.
- [x] **Reorder or move a sidebar item:** Plan and validate the destination,
  adjust the source and destination sibling positions, then place the item.
  Folder descendants keep their own positions and parent relationships.
- [x] **Delete an empty sidebar folder or project:** Read its sidebar position,
  delete the owner (which cascades to its sidebar item), then close the gap.
- [x] **Delete a folder and all contents:** After the UI confirms the choice,
  delete its tasks, projects, and nested folders in one transaction, then close
  the removed folder's gap in its surviving parent list.

Existing operations that also require a transaction:

- Inserting a task into the middle of a sibling list: shift positions, then
  create the task.
- Hard-deleting a leaf task: delete it, then close the sibling-order gap.

## Task move statement

Bind `:task_id`, `:target_project_id`, `:target_parent_id` (nullable), and
`:target_sort_order` to `move_task.sql`. The target position is the final
zero-based position after removing the task from its old sibling list. The
statement validates the destination project, parent, cycle, and position;
updates affected siblings; places the task; and reprojects its descendants
when necessary. No rows means the move is invalid. A valid move returns all
affected rows and exactly one row marked `movedTask = 1`. Consume all
`RETURNING` rows before treating the statement as finished.

This is one atomic SQLite `UPDATE`, so a standalone move needs no multi-step
Rust transaction. Wrap it in a larger transaction only when the user action
also writes other data, such as an undo record. The `MATERIALIZED` CTEs
snapshot the old values and require SQLite 3.35.0 or later. The SQL assumes
each sibling list starts with contiguous positions `0..n-1`; all task
inserts, deletes, and moves must maintain that rule. The earlier multi-step
queries are kept in `db/archive/task_move_steps/` for comparison, not for
new callers.

## Sidebar item transactions

`sidebar_items` is the single source of sidebar parentage and order. Each
folder and each project except Inbox (project 1) needs exactly one sidebar
item. `parentFolderId = NULL` means the Projects root. Positions are contiguous
`0..n-1` among both folders and projects under the same parent. Enable
`PRAGMA foreign_keys = ON` on every connection so owner deletes cascade and
folders with children cannot be deleted.

To create at position `k`, begin an immediate transaction, run
`shift_sidebar_for_insert.sql` for the target parent, create the folder or
project owner, then run `create_sidebar_item.sql` with that owner's ID. For an
append, the shift is a no-op. Require one returned sidebar row and commit.

To move or reorder, begin an immediate transaction and run
`plan_sidebar_move.sql`. No row rejects a missing item, missing parent folder,
folder cycle, or out-of-range target position. The target position is measured
after removing the moving item from its old sibling list. For the same parent,
run `shift_sidebar_siblings_for_move.sql`; for different parents, run
`close_sidebar_gap.sql` on the source and `shift_sidebar_for_insert.sql` on
the destination. Then run `place_sidebar_item.sql`, require one returned row,
and commit. Roll back all steps on any failure. Moving a folder does not
renumber or rewrite its descendants.

To delete an empty owner, read its sidebar position using
`get_sidebar_item.sql`, then run `delete_empty_folder.sql` or
`delete_empty_project.sql`. Require one returned row. The owner deletion
cascades to its sidebar item. Run `close_sidebar_gap.sql` using the saved
parent and position, then commit. A populated project must first have its
tasks moved or deleted through the separate project removal flow.

For the UI's confirmed **Delete all items** action on a folder, begin an
immediate transaction and first read the target folder's sidebar item to save
its parent and position. Reject a missing folder/sidebar item. Run
`detach_folder_tree_tasks.sql`, `delete_folder_tree_tasks.sql`, and
`delete_folder_tree_projects.sql` in that order. Task parent links use
`ON DELETE RESTRICT`, so detaching selected tasks before their deletion avoids
depending on SQLite's row deletion order. Then run
`delete_folder_tree_leaf_folders.sql` repeatedly until the target folder is
gone; each call must delete at least one folder or the transaction fails.
Nested folders are deleted from the leaves upward, satisfying the sidebar
parent's `ON DELETE RESTRICT` rule. Finally run `close_sidebar_gap.sql` with
the saved parent and position, then commit. Roll back on any failure. This
action hard-deletes the contained tasks and projects. A repeat schedule is
deleted only when its last linked occurrence is removed, so a series also
used outside the folder survives. Contexts and outside items remain.
`Db::delete_folder_tree` implements this SQLite transaction. The UI still
needs to present the confirmation and call it only for that choice.

The SQL uses an ordinary index, not a UNIQUE index on sibling positions:
shifting dense integer positions creates temporary duplicates within a
transaction. The transaction wrappers must use these operations exclusively
to maintain the contiguous-order invariant.

## Shared repeat schedules (v6)

Each task or project occurrence has a nullable `repeatScheduleId`. All
occurrences in one series reference one `repeat_schedules` row. The row stores
the complete RFC 5545 `RRuleSet` as `rruleSet`; Rust parses and validates it.
`scheduleMode`, `basedOnDate`, and `remainingCompletions` are application
behavior and remain separate. `remainingCompletions` counts completions still
required, not calendar dates: decrement it only for a successful transition
to Completed, not for Dropped. RFC `COUNT` is excluded because it consumes
scheduled occurrences. Zero means the series is finished.

To start a series, begin a transaction, create the task or project, run
`create_repeat_schedule.sql`, then run `link_task_repeat_schedule.sql` or
`link_project_repeat_schedule.sql`. Require a returned row from each step and
commit. Roll back on any failure so a schedule is never committed orphaned.
The link queries reject a finished series. Schema triggers reject an owner
without the selected Due/Deferred date or a schedule linked to both task and
project occurrences.

To create the next occurrence, use the current item's `repeatScheduleId`.
Update its status to Completed or Dropped in the same transaction. A schema
trigger reduces the balance on a transition into Completed. Read the
new balance; do not create another item when it is zero. A transition to
Dropped leaves the balance unchanged. If the RRuleSet has no next date,
do not create another item. For `Regularly`, keep the RRuleSet's DTSTART; for
`FromCompletion`, update its DTSTART using `update_repeat_rule_set.sql` when
calculating from the completion time. Create the next item and link it to the
same schedule before committing. A FromCompletion drop uses its action timestamp.

Hard-deleting or detaching an occurrence removes its schedule only after the
last task/project reference disappears. `delete_repeat_schedule.sql` instead
stops the entire series and clears every occurrence's `repeatScheduleId` via
`ON DELETE SET NULL`; the task/project history remains. Updating a shared
RRuleSet changes the schedule shown by older occurrences too. Their own
Due/Deferred values remain unchanged; preserving historical rule versions
would require a later versioning design.
