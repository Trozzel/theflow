# TheFlow

## Flutter Inbox

The Flutter workspace is in `client/`. On Mac, use **+** beside Projects to
create a project. Capture a task in Inbox or directly in a project. Open the
task’s **…** menu to move it to a project, or drag its handle to reorder it
within the current list. The Rust library persists each change in SQLite. Each
installation uses a database named `tasks.sqlite` in its application support
directory. This prototype has its own app identity and database.

With Flutter 3.50 and rustup installed, run:

    cd client
    flutter pub get
    flutter run -d macos

For Android, install the Flutter Android toolchain and NDK, start an emulator
or connect a device, then run `flutter devices` and `flutter run -d DEVICE_ID`.
Flutter's build hook compiles and bundles the Rust library for the target.

From `client/`, run `flutter test` for the headless Inbox workflow.
Run `flutter test integration_test/inbox_test.dart -d macos` for the same
workflow on desktop, or substitute the Android device ID. The test uses a
temporary database and opens a fresh Inbox view and store between capture
and completion.

## SwiftUI prototype and Apple Watch

Build the local Mac app with `apple/build-macos.sh`, then open
`target/TheFlow.app`. The Inbox supports capture, completion, undo, timezone
selection, and manual sync. Its SQLite database lives in the user's Application
Support/TheFlow directory. Each install starts with Inbox and can work offline.

Run `cargo test --locked` for the core, database migrations, and sync protocol.
Run `cargo run --bin tf-scratch -- /path/to/database.sqlite` to initialize a
fresh database or inspect its timezone. Versioned databases upgrade on open.
Unversioned scratch databases with existing tables are rejected.

For iPhone, iPad, and Watch development, install Xcode, rustup, and XcodeGen.
Run `apple/build-ios.sh` to build the Rust XCFramework and generate
`apple/TheFlow.xcodeproj`. Choose a signing team for both targets before
installing the phone app with its embedded watchOS companion. On Watch,
captures and completions stay queued on disk until the phone acknowledges
their IDs. The phone refreshes its Inbox after it acknowledges a Watch edit.

See [self-hosted sync](docs/sync.md) and the [versioned HTTP API](docs/openapi.yaml).
Settings and credentials are per device. Enter the server URL and token in
the app's sync controls. Data transfer runs when you choose Sync now.

## Verification

The macOS bridge smoke test creates a task from Swift, reopens the database,
and checks the same due time in New York and Berlin:

    apple/build-macos.sh
    swiftc -I apple/include apple/RoundTrip.swift target/release/libtf_scratch.a -o target/round-trip
    target/round-trip

For device acceptance, pair an iPhone and Watch and install the app. Open the
phone Inbox once to populate the Watch cache. Disconnect the phone, capture
a task and complete a cached task on Watch, then reopen the Watch app to
check that the pending actions survived. Reconnect, wait for acknowledgements,
sync the phone and Mac to the same service, and verify each change appears
once. This step requires actual paired hardware.

The journal currently compares before/after snapshots of the six synced
tables per write. That keeps the undo and sync changes in the same SQLite
transaction. Profile large databases before distributing a production build.
