# TheFlow

**A local-first task planner for Mac.** Capture commitments in Inbox, choose a concrete next action, and keep your projects current through regular review. TheFlow is inspired by David Allen’s [Getting Things Done® (GTD)](https://gettingthingsdone.com/what-is-gtd/).

![TheFlow Mac app with the perspective rail, project browser, and Kitchen garden task outline](docs/images/mac-workspace.png)

## From capture to next action

| GTD step | In TheFlow |
| --- | --- |
| **Capture** | Click **New Task** in the title bar or press **⌘N** to get a thought into Inbox. |
| **Clarify** | Rewrite each actionable item as a concrete next action, such as “Measure the sunny corner.” Give outcomes that take several actions a project. |
| **Organize** | Group projects in folders and tag actions with the context where you can do them. Use sequential order when one action depends on another. |
| **Reflect** | Open **Review** during your Weekly Review and check that each active project has a clear next action. |
| **Engage** | Open **Available** to see what you can work on now. Use **Tags** to choose an action that fits your context. |

### Schedule when timing matters

Use **Due** for a real deadline and **Deferred** for an action that becomes available later. **Forecast** brings overdue tasks and the next seven days of due and deferred dates into one view. Open the task’s details to pick a date and time.

![Forecast grouping overdue tasks, today's deadline, and upcoming due and deferred actions by date](docs/images/mac-forecast.png)

### Review one project at a time

The middle pane shows projects ready for review. Select one to see its task outline, review interval, and last review date. When the project reflects what you intend to do next, click **Mark Reviewed** to advance to the next project.

![Review with the project queue on the left, the Seed swap outline on the right, and a Mark Reviewed button](docs/images/mac-review.png)

### Repeat commitments that come back

Set a **Regularly** repeat for a fixed rhythm, such as checking seed trays on Tuesdays and Fridays. Use **From Completion** when the next interval should start from the work you just finished. The editor previews the next occurrence so you can check the schedule before saving.

<img src="docs/images/mac-repeat.png" width="510" alt="Task details for Check the seed trays with a weekly Tuesday and Friday repeat and a preview of its next due date">

### Work quickly on Mac

- Type `Buy stamps #errands @Personal` in Quick Entry to assign a tag and project as you capture. Use **Tab** to apply a suggestion and **Return** to save.
- Click a task name to rename it in place. Right-click a row for its actions or press **⌘I** to toggle details.
- Drag the divider beside the project, tag, or review list to resize it. Press **⌘F** to search or use **Appearance** in the title bar to choose a theme.
- **Undo** and **Redo** are available across app restarts.

## Run on macOS

Install Xcode, Flutter with macOS desktop support, and Rust through rustup. From the repository root:

```sh
cd client
flutter pub get
flutter run -d macos
```

For a release build, run `flutter build macos --release` from the same directory. Flutter bundles the Rust library through the build hook. On first launch TheFlow creates `tasks.sqlite` in its application support directory. Subsequent launches upgrade that database in place.

## Inside the repository

| Location | What lives there |
| --- | --- |
| [client](client/) | Flutter workspace, Mac runner, and UI tests |
| [src/db](src/db/) | Rust commands, recurrence, migrations, undo journal, and sync |
| [db](db/) | SQLite schema migrations and standalone SQL queries |
| [apple](apple/) | Separate SwiftUI prototype and companion Watch app |
| [Sync guide](docs/sync.md) · [HTTP API](docs/openapi.yaml) | Running the optional self-hosted sync service |

### Verify a checkout

```sh
cargo test --locked
cd client
flutter pub get
flutter analyze
flutter test
```

For the desktop integration test, run `flutter test integration_test/inbox_test.dart -d macos` from `client/`. It uses a temporary database.

<details>
<summary><strong>iPhone, iPad, and Apple Watch development</strong></summary>

The SwiftUI targets are a separate prototype with their own app identity and storage. With XcodeGen installed, run `apple/build-ios.sh`, open `apple/TheFlow.xcodeproj`, and select a signing team for the phone and Watch targets. The Watch app can capture and complete cached tasks while disconnected and queue those changes for the phone.

To exercise the Swift bridge on Mac, run `apple/build-macos.sh`. Its output is `target/TheFlow.app`. Use the Flutter instructions above for the full planning workspace.

</details>
