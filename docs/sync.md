# Self-hosted sync log

Run `cargo run --release --bin theflow-sync -- /absolute/path/sync.db` with a random
secret in the `THEFLOW_SYNC_TOKEN` environment variable. The process listens on
127.0.0.1:8732. Put an HTTPS reverse proxy on the same host before exposing it.
This service uses its own database file. The service validates actions against its own task tables before writing its ordered log.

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
