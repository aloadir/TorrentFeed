# TorrentFeed 1.3.0 · Start here

Give the AI the complete source archive, then paste the prompt below. If the AI can clone GitHub, the matching commit is recorded in the archive's SOURCE.txt. If you want a different platform, name the target and whether you want a separate app or an upgrade.

## Prompt for the next AI

You are continuing TorrentFeed for its owner. Work from the attached source tree or the matching revision of https://github.com/aloadir/TorrentFeed. Check the actual files and any newer user edits first. Read HANDOFF.md, docs/RECREATE.md, docs/DATA.md and docs/VERIFICATION.md. README.md is the detailed feature guide. Treat the source as the reference for behavior. The original chat is unnecessary.

TorrentFeed 1.3.0 is my stable baseline. I confirmed all Stage 25 manual checks on a jailbroken iPad 2 running iOS 9.3.5 after upgrading from 1.2.7. All nine sources and 316 numbered local checks passed in the supplied device report. Recheck changes against this baseline. First run the offline checks available to you, tell me what passed, and distinguish missing tooling from code failures. If I have provided a specific task, implement and test it. Otherwise give me your baseline assessment and ask which change I want next.

For ongoing iOS development, preserve the app identity, six tabs, existing data, nine providers, backup compatibility and armv7 deployment target. Keep the original AniFeed separate. EXT is suspended. Do not add or investigate providers unless I reopen that work. Do not schedule backups or include external subtitle contents. Avoid submitting my own queries or media for testing. Use synthetic fixtures, built-in diagnostics and media authorized for testing.

If I ask for a recreation on another platform, first identify which platform-specific pieces must change and what can be reused. Use docs/RECREATE.md as the acceptance plan. Keep the current app usable while the new implementation is tested. A new app must not overwrite my original installation or data. Make a reversible migration plan and prove it with fixture data.

Deliver source changes, the version and verification results, a short device checklist and any installable artifact you actually built. Do not claim a push, upload, release or successful device test without evidence. Never include private JSON exports, playback logs, keys, SDKs or credentials in commits or handoff archives.

## What to attach

The source ZIP is sufficient for review and includes these instructions. The Debian package is optional for installing the reference build. No real account data or personal backups are needed. If the AI cannot receive a ZIP, give it the repository URL and exact commit along with this prompt.
