# Kotonoha's deck is customizable; changing it moves only Kotonoha's cards

Kotonoha's deck (default `Japanese::Kotonoha`) can be changed in Settings → Kotonoha deck: pick a group (any existing deck, or top level) and type a name. Changing it moves Kotonoha's existing cards there, so Anki reflects the setting. The user's other decks are never modified.

## Rules

- Only cards of Kotonoha's note type (`Kotoba (JP⇄EN)`) held directly in the old deck move (`changeDeck`, which keeps review history). Cards of other note types, and cards in the old deck's subdecks, stay where they are.
- A target that exists and holds other cards needs a confirmation that names the deck and its card count. Kotonoha only adds its cards there and never edits, moves or deletes the deck's other cards or the deck itself.
- The old deck is deleted only if Kotonoha created it (or it's the default deck), it's completely empty after the move (re-checked right before deleting), it has no subdecks, and it isn't Anki's Default deck. Parent decks are never deleted. Decks the user made are never deleted, even when empty.
- Deck names are case-insensitive in Anki: an existing deck with other casing is reused, not duplicated. Names can't be empty or contain `::` (use the group picker) or `"`.
- Checked decks and Known-word choices follow the move.
- Users still on the default from before the rename get their Kotonoha cards moved once from `Japanese::Kotoba` to `Japanese::Kotonoha`, under the same rules.

## Consequences

- AnkiConnect has no deck rename, so a "rename" is create + move + delete-if-empty. Deck options of a new deck are Anki's defaults.
- Unit tests use a fake AnkiConnect, and their settings point at a closed port so they can't touch the user's Anki. The E2E run uses throwaway `Kotonoha E2E …` decks and separate settings.
