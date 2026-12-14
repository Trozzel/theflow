# Sync Mac, iPhone, and iPad

Each device keeps a local SQLite workspace. TheFlow can exchange tasks, projects, tags, repeats, and review schedules through a sync service you run. Set up [the server](#run-the-sync-service) once, then connect each device to it.

## What stays on each device

- **[Document attachments](notes/README.md)** stay beside the local database. Include the `tasks.sqlite.documents` folder when backing up `tasks.sqlite`. Sync does not back up those files.
- **[Reminder preferences](dates/README.md#get-reminders)** are set separately on each device. If you complete a task on your Mac, your iPhone needs to sync before it can cancel its pending reminder.
- **Note links** travel with the note. To open an Obsidian link on another device, install Obsidian and make the same vault available there.

## Connect your devices

1. On the Mac, open **Settings → Sync**. For a new server, start with the device that holds your existing workspace.
2. Under **HTTPS server address**, enter your TheFlow URL, for example `https://sync.example.com`. Under **Access token**, enter the secret configured as `THEFLOW_SYNC_TOKEN` on the server. Click **Sync now**.
3. On iPhone or iPad, tap the Settings gear in the navigation rail and open **Sync**. If the rail is hidden, tap **Navigation** first. Enter the same server address and access token, then tap **Sync now**. Check for a task you recognize from the Mac.

<img src="images/mac-sync.png" alt="TheFlow Mac Sync dialog with an example HTTPS address, a masked token, and Sync now" width="790">

*Enter the same server address and token on each device.*

## Automatic sync and offline edits

Turn on **Automatic sync** in the Sync dialog on each device. TheFlow syncs when the app opens or returns to the foreground, shortly after a local edit, and about once a minute while the app is active. You can also use **Sync now** at any time. After a successful sync, the app saves the access token in the device’s Keychain.

<img src="images/iphone-sync.png" alt="TheFlow iPhone Sync dialog showing Automatic sync, saved credentials, last successful sync, and pending changes" width="290">

*The iPhone layout with sample sync settings.*

- **Offline** — Keep editing in your local workspace. The Sync dialog shows pending changes and the last successful sync. The active app retries after a failed connection.
- **Conflicting edits** — Open **Sync** and review the local edit. Choose **Keep synced changes** or **Apply local edit**, then sync again to send a reapplied edit.

## Run the sync service

1. On a machine reachable by each device, build the service from the repository root with `cargo build --release --locked --bin theflow-sync`.
2. Generate a random token with `openssl rand -hex 32` and save it privately. Set `THEFLOW_SYNC_TOKEN` to that value and start `./target/release/theflow-sync /absolute/path/sync.db`. Pick a writable path for the server’s database.
3. Give the service an HTTPS address with a certificate trusted by each device. Point your chosen subdomain at the host, then configure a reverse proxy to forward `/v1/actions` to `http://127.0.0.1:8732/v1/actions`. For example, use a separate Apache site if that server already hosts Nextcloud. [Apache reverse proxy guide](https://httpd.apache.org/docs/2.4/howto/reverse_proxy.html)
4. Open `https://sync.example.com/v1/actions?after=0` with your hostname substituted. A `401` response with `invalid bearer token` confirms the HTTPS route reaches TheFlow. Use the base URL in the app.

For a long-running setup, run the service under a process manager such as systemd with the same database and token. A `503` from the proxy is a reason to check that the service is running and listening on `127.0.0.1:8732`.

## HTTP API and backups

Send an Authorization header containing Bearer followed by the secret. POST
/v1/actions accepts an action UUID and an array of entity changes. Each change
has an entity UUID, base_revision (0 for creation), and value (null for a
deletion). The server atomically checks all revisions and returns a numeric
cursor. Retrying the same action returns its original cursor. A 409 means the
client must pull and reconcile before submitting another action.

GET /v1/actions?after=0 returns up to 100 entries, each containing cursor and
action. Continue from the last cursor until the response is empty. Save the
cursor only after applying its changes locally.

Use the SQLite shell's online backup command to copy the service database:

    sqlite3 sync.db ".backup 'sync-backup.db'"
    sqlite3 sync-backup.db "PRAGMA integrity_check"

For restoration, stop the service and start it with the verified backup at a
fresh path. Keep the existing database until clients have verified their history.
