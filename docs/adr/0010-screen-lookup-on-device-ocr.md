# Screen lookup: a frozen screen region, read on the Mac

Words in a meeting, a shared screen or a video can't be selected or copied, so they never reached the panel. ⌥⇧Space now captures the display under the mouse pointer and shows it frozen in a full-screen overlay. The user drags a rectangle around the text; Esc or a right-click cancels. The crop is read on the Mac by Apple's Vision framework (accurate recognition, Japanese and English), its lines are joined, and the text opens in the panel through `AppDelegate.showPanel(text:)`, the same path as Copied text.

The screen is frozen before the selection starts because a video or a shared screen keeps moving: what the user drags around is exactly what is read, and the meeting can go on underneath. The capture uses ScreenCaptureKit and leaves out Kotonoha's own windows, so open panels don't cover the text and the overlay is never in the picture.

The screenshot exists only in memory. It is never written to disk, saved in History or sent anywhere, and Claude never sees it. The recognized text is treated exactly like Copied text, so the existing rules apply unchanged: dictionary first (ADR 0002), sentences split into words on the Mac and never sent (ADR 0004), sentence translation on the Mac only (ADR 0006), and the Words-only rule.

## Considered Options

- **Live selection without freezing** (like ⌘⇧4): moving video or slides change under the drag, so the text read may not be the text selected.
- **Sending the image to Claude:** breaks the Words-only rule. A screen often shows client names and other work details.
- **Capturing every display:** more memory for no gain; the pointer is on the display the user is reading.

## Consequences

- Kotonoha needs the Screen Recording permission (System Settings → Privacy & Security → Screen & System Audio Recording; "Screen Recording" on macOS 14). macOS applies it only after Kotonoha is reopened. Without it, Screen lookup doesn't work and everything else is unaffected.
- macOS ties the permission to the code signature. The stable "Kotonoha Local" signature (ADR 0005) keeps it across `scripts/install.sh`; an ad-hoc signature would drop it on every build.
- **Unverified:** whether macOS 15 and later (including 26) ask again from time to time to confirm Screen Recording for Kotonoha. If it nags the way Accessibility did (the reason "Read selected text" was removed, ADR 0005), revisit this decision, for example by checking whether ScreenCaptureKit's system content picker avoids the permission.
- Only the display under the pointer is captured. To read text on another display, move the pointer there first.
- Vertical text (縦書き) is out of scope.
- Recognition quality is Vision's. Small or low-contrast text in a video can be misread; the panel shows the recognized text in its search field, where it can be corrected.
- Real capture can't be tested automatically: a test calling ScreenCaptureKit would show the permission prompt. Unit tests cover the selection-to-pixel mapping and line joining; capture is checked by hand.
