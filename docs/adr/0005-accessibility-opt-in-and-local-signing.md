# Accessibility is opt-in, and builds are signed with a local certificate

**Superseded 2026-11-15:** "Read selected text" was removed. ⌥Space didn't get the selection in some apps, and the permission had to be granted again too often. ⌥Space uses the clipboard only and Kotonoha needs no Accessibility permission. The local signing certificate stays: a stable signature keeps macOS's login item and other per-app records stable across rebuilds.

"Read selected text" lets ⌥Space use the highlighted text instead of the clipboard. It needs macOS Accessibility permission: Kotonoha reads the focused element's selected text, or, where an app doesn't expose it, presses ⌘C and then restores the user's clipboard exactly. The original plan avoided Accessibility because of possible MDM/TCC trouble on a managed Mac, so this is opt-in (off by default). Without it, everything works as before from the clipboard.

macOS ties the permission to the app's code signature. Ad-hoc signatures change with every build, so each `scripts/install.sh` would silently drop the permission. `scripts/signing-identity.sh` therefore creates a self-signed "Kotonoha Local" code-signing certificate in the login keychain once, and `scripts/bundle.sh` signs with it. The designated requirement becomes "identifier dev.kotonoha.Kotonoha and this certificate", which is stable across rebuilds.

## Consequences

- The private key exists only in the user's login keychain. The temporary key files are deleted, and nothing is committed.
- The certificate is untrusted (self-signed). That is enough for codesign and for the permission to stick. It would not pass Gatekeeper on another Mac, which doesn't matter because every Mac builds its own.
- Whether device management or the security agent blocks Accessibility or the synthetic ⌘C is unverified until the user grants the permission. If it's blocked, the setting simply stays off.
