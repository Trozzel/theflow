# TheFlow

**A local-first task planner for Mac, iPhone, and iPad.** Capture commitments in Inbox, organize projects and subtasks, and use Available to find the work you can do now. Review keeps project plans current, and Forecast brings scheduled work and Mac calendar events into one scrollable agenda.

TheFlow is inspired by David Allen’s [Getting Things Done® (GTD)](https://gettingthingsdone.com/what-is-gtd/).

![TheFlow Mac app with the perspective rail, project browser, and Kitchen garden task outline](docs/images/mac-workspace.png)

[Build for Mac](#run-on-macos) · [Build for iPhone or iPad](#run-on-iphone-or-ipad) · [Workflow guides](#workflow-guides) · [Set up sync](docs/sync.md)

## Try a sequential project

Create a project called **Plant a garden bed**, set **Task order** to **Sequential**, then add these tasks in order.

1. **Measure the bed** — Add a note with the dimensions and attach a PDF of the garden plan in Details.
2. **Buy soil** — Add the tag `#errands`. This task stays dimmed until you finish measuring.
3. **Plant seedlings** — Set a due date and turn on **Settings → Notifications → At due time**.

Use the eye button above the list to hide blocked tasks. Complete **Measure the bed** and **Buy soil** appears automatically. To break a step into smaller actions, drag another task onto its title. Drop it when the row is outlined.

## Videos

| Watch on YouTube | What it covers |
| --- | --- |
| [<img src="docs/images/theflow-overview-thumbnail.jpg" width="240" alt="TheFlow overview showing the Kitchen garden project on Mac and iPhone">](https://www.youtube.com/watch?v=ZMu6cnxMTMg) | [Meet TheFlow](https://www.youtube.com/watch?v=ZMu6cnxMTMg) · 1:08<br>See how Inbox, Projects, Available, Forecast, Review, and sync fit together. |
| [<img src="docs/images/theflow-tutorial-thumbnail.jpg" width="240" alt="TheFlow Mac tutorial showing the Kitchen garden project and its task order">](https://www.youtube.com/watch?v=EjNTqkKKf3A) | [Your first project workflow on Mac](https://www.youtube.com/watch?v=EjNTqkKKf3A) · 4:42<br>Capture a task, set up a sequential project, review it, and connect Mac and iPhone sync. |
| [<img src="docs/images/theflow-iphone-tutorial-thumbnail.jpg" width="240" alt="TheFlow iPhone tutorial showing the Kitchen garden project">](https://www.youtube.com/watch?v=y49G7q-eIi0) | [Capture and sync on iPhone](https://www.youtube.com/watch?v=y49G7q-eIi0) · 1:53<br>Capture a task offline, file it into a project, and sync it back to Mac. |
| [<img src="docs/images/theflow-ipad-tutorial-thumbnail.jpg" width="240" alt="TheFlow on iPad showing the Kitchen garden project">](https://www.youtube.com/watch?v=ORePKKgbpsQ) | [Capture, plan, and sync on iPad](https://www.youtube.com/watch?v=ORePKKgbpsQ) · 2:08<br>Drag a task from Inbox into a project, set a deadline while rotating the iPad, and check Forecast and Review before syncing. |

## Workflow guides

| Guide | What it covers |
| --- | --- |
| [Parallel and sequential work](docs/ordering/README.md) | Nest tasks by dragging, reorder siblings, and show or hide blocked actions. |
| [Project reviews](docs/review/README.md) | Set a review interval for each project and work through the review queue. |
| [Calendars and Forecast](docs/forecast/README.md) | Choose calendars on Mac and see their events alongside your tasks. |
| [Documents, links and email](docs/notes/README.md) | Attach a PDF or Word document and open links to Obsidian, Apple Mail, or the web. |
| [Deferred dates and due dates](docs/dates/README.md) | Set availability and deadlines, use date shortcuts, and schedule repeating work. |
| [Native reminders](docs/dates/README.md#get-reminders) | Choose when each device alerts you about a task or project. |
| [Sync Mac, iPhone, and iPad](docs/sync.md) | Set up a self-hosted sync server, connect your devices, and turn on automatic sync. |

## From capture to next action

| GTD step | In TheFlow |
| --- | --- |
| **Capture** | Click **New Task** in the title bar or press **⌘N** to get a thought into Inbox. |
| **Clarify** | Rewrite each actionable item as a concrete next action, such as “Measure the sunny corner.” Give outcomes that take several actions a project. |
| **Organize** | Group projects in folders and tag actions with the context where you can do them. Use sequential order when one action depends on another. |
| **Reflect** | Open **Review** during your Weekly Review and check that each active project has a clear next action. |
| **Engage** | Open **Available** to see what you can work on now. Use **Tags** to choose an action that fits your context. |

### Work quickly on Mac

- Type `Buy stamps #errands @Personal` in Quick Entry to assign a tag and project as you capture. Use **Tab** to apply a suggestion and **Return** to save.
- Select a task or project and click **Details** in the title bar or press **⌘I**. Double-click a task name to rename it in place. Right-click a row for its actions.
- Choose **Notes and scheduling** beside the new task field to add context and dates before saving.
- Drag a task by its title to nest it under another task or move it to a project in the sidebar. Drag the grip on the right to reorder siblings.
- Drag the dividers to resize navigation, the sidebar, and Details. Leave Details open and select another task to inspect it. Press **⌘F** to search or use **Appearance** in the title bar to choose a theme.
- **Undo** and **Redo** are available across app restarts.

### Work side by side on iPad

Tap a task title to open **Task details** beside the list. Double-tap the title to rename it in place. The layout follows the space available as you rotate the iPad or resize the window.

| Window | What you can do |
| --- | --- |
| Wide | Keep projects, tasks, and details in view together. Use **Hide sidebar** to give the list more room, then **Show sidebar** to bring it back. |
| Portrait | Edit a task while keeping the list visible. When the sidebar folds away, tap **Navigation** to switch projects or views. |
| Narrow | Focus on details in a single pane. Tap **Back to tasks** to return to the list. An edit in progress stays with you when you resize the window. |

To organize Inbox, drag a task onto a project under **File in project**. In Projects, drag a task to another project in the sidebar to move its whole subtree. If the project list is hidden, close details or widen the window. To nest tasks on iPhone or iPad, touch and hold a title, then drag it onto the new parent.

## Sync your Mac, iPhone, and iPad

TheFlow works offline without an account. Sync is optional and uses a server you run. Attached documents stay on the device where you added them, and each device has its own notification settings.

Start on the device that already holds your workspace. Open **Settings → Sync**, enter your TheFlow server’s HTTPS address and access token, then choose **Sync now**. Repeat on each additional device with the same address and token. On iPhone and iPad, look for the Settings gear in the navigation rail. If the rail is hidden, tap **Navigation** first.

Turn on **Automatic sync** on each device to sync when you open the app, after local edits, and periodically while the app is active. The apps keep edits available offline and send them once a sync succeeds. See the [sync guide with screenshots](docs/sync.md) for server setup and troubleshooting.

<img src="docs/images/iphone-project.png" alt="TheFlow iPhone layout with a kitchen garden project and nested tasks" width="230"> <img src="docs/images/iphone-forecast.png" alt="TheFlow iPhone Forecast with upcoming due and deferred tasks" width="230">

*TheFlow on an iPhone-sized screen with sample tasks.*

## Run on macOS

Install Xcode, Flutter with macOS desktop support, and Rust through rustup. From the repository root:

```sh
cd client
flutter pub get
flutter run -d macos
```

For a release build, run `flutter build macos --release` from the same directory. Flutter bundles the Rust library through the build hook. On first launch TheFlow creates `tasks.sqlite` in its application support directory. Subsequent launches upgrade that database in place.

## Run on iPhone or iPad

The Flutter iOS target uses the same Rust/SQLite library as the Mac app. Install the iOS tools in Xcode and enable Developer Mode on your device. From the repository root, run the following commands.

```sh
cd client
rustup target add aarch64-apple-ios
flutter pub get
flutter build ios --config-only --release --no-codesign
open ios/Runner.xcworkspace
```

1. Connect and unlock the iPhone or iPad. Select it as the run destination next to **Runner** in Xcode.
2. Under **Signing & Capabilities**, select the same development team for **Runner** and **RunnerWatch** and enable **Automatically manage signing**. If prompted, register the device with your team.
3. For a build you can launch from the Home Screen, open **Product → Scheme → Edit Scheme → Run** and set **Build Configuration** to **Release**.
4. Press **⌘R** and wait for TheFlow to open on the device.

See [Flutter’s iOS setup guide](https://docs.flutter.dev/platform-integration/ios/setup) for device preparation.

### Apple Watch capture (experimental)

The iOS project includes a **RunnerWatch** companion target. With the watchOS platform installed in Xcode, use a paired Watch to test capturing a task. Enter or dictate a title in **Inbox task**, then tap **Add to Inbox**. The Watch queues the capture until the paired iPhone receives it. Open TheFlow on the phone to check Inbox. This workflow still needs verification on a physical Watch.

## Inside the repository

| Location | What lives there |
| --- | --- |
| [client](client/) | Flutter workspace, Mac and iOS runners, and UI tests |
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
<summary><strong>SwiftUI prototype and Apple Watch development</strong></summary>

The SwiftUI targets are a separate prototype with their own app identity and storage. With XcodeGen installed, run `apple/build-ios.sh`, open `apple/TheFlow.xcodeproj`, and select a signing team for the phone and Watch targets. The Watch app can capture and complete cached tasks while disconnected and queue those changes for the phone.

To exercise the Swift bridge on Mac, run `apple/build-macos.sh`. Its output is `target/TheFlow.app`. Use the Flutter instructions above for the full planning workspace.

</details>
