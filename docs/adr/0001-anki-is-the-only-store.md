# Anki is the only store for words

Kotonoha keeps no local database. The capture panel and the Library read and write notes directly in Anki through AnkiConnect. A local store synced to Anki would have worked offline, but for a single user on one Mac it would bring two copies that drift apart (edits made in Anki's browser vs. in the app), conflict handling, and sync state, for little gain.

## Consequences

- The Library and Add need Anki running; when it isn't, the app says so and does nothing.
- Edits made in Anki's own browser appear in the Library with no extra work.
- Delete has no undo, since there is no copy to restore from.

- History (added 2026-11-15) is a local record of lookups, not of the user's words: Anki stays the only store for study notes. History can be turned off and cleared, and losing it loses nothing in Anki.
