# TheFlow

**A local-first task planner for Mac.** TheFlow’s philosophy is based on David Allen’s [Getting Things Done® (GTD)](https://gettingthingsdone.com/what-is-gtd/). Capture what’s on your mind in Inbox, decide the next action for each project, and review your projects regularly. The Flutter workspace runs against a Rust library and a SQLite database on your device.

![TheFlow workspace showing a kitchen garden project with nested tasks and a folder sidebar](docs/images/mac-workspace.png)

## A day in TheFlow

| When you want to… | Open |
| --- | --- |
| Capture something without leaving your current project | **Quick Entry** · Press **⌘N**. Add a name, choose a project or keep it in Inbox, and optionally set dates and tags. |
| Find your next action | **Available** · Sequential projects and task groups expose the next eligible task. |
| See what’s coming up | **Forecast** · Browse due and deferred dates. Use **Flagged** to keep your own shortlist. |
| Group work across projects | **Tags** · Nest tags, move them between groups, or select **Untagged**. |
| Revisit a project | **Review** · Open its outline, adjust its review interval, and mark it reviewed. |

Click a task name to rename it in place. Right-click a row to organize it. Tasks and projects support repeating schedules, and **Undo** and **Redo** are available across app restarts.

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
