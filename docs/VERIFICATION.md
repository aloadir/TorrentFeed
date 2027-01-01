# Release verification and known limits

## Evidence by version

- **1.2.7** was installed and tested by the owner on iPad 2, iOS 9.3.5. The owner confirmed backup export, Filza preview, cancel, merge, replace, safety copy, watch progress, settings and Run all. The supplied log was a playback log. It showed two verified startup pieces, three MKV index hits, a 2.58-second player startup and 35.1 MiB resident at readiness. These are one warm-cache observation, not a guaranteed target. UDP timeouts and an unsupported HTTPS tracker were present. This log cannot establish current source availability.
- **1.3.0 — stable**. The owner confirmed all ten Stage 25 checklist items on a jailbroken iPad 2 running iOS 9.3.5 after upgrading from 1.2.7. These covered version and launch, data preservation, consecutive searches, theme changes during a search, season packs and progress, playback, seeking, subtitles, JSON export and restore, Run all and report delivery.

### Device report · January 1, 2027 at 18:35:58 UTC

All nine providers returned HTTP 200 and passed. No partial, empty, failed or skipped sources were recorded. The batch merged 376 releases into 369 unique results, removing seven duplicates. Grouping preserved all 369 results in 222 groups. All 316 numbered checks passed, including Backup 23/23, Multi-file tracking 16/16 and Home 20/20. The catalog passed for 461 entries across seven languages.

A separate cold-start log recorded 55.12 seconds to player readiness, 32.27 seconds fetching metadata, and 50.7 MiB resident at readiness. No startup pieces were cached. This was a different video from the previous warm-start observation. These timings are examples, not a controlled comparison. Device acceptance does not establish future provider uptime, leak-free operation or an independent translation review.

Tested source commit: b3dee99288e824d7ccf9097c8adc5c4f62c19e6f

Debian package SHA-256: 36bf07122ffd8dabb7915255eeb369ce49fba8a561769c05f9ffbdfa01121a7f

## Stage 25 changes and how to verify them

| Area | Risk addressed | Verification |
|---|---|---|
| History | A short position array could be indexed beyond its end. Malformed sidecar types could reach the UI. | Multi-file fixtures read good, short and mistyped records together. Valid sibling progress survives. |
| Backup | Repeated file indexes, invalid peak fractions and repeated scans of history during merge | Duplicate and malformed imports fail validation. Merge combines progress once per hash and preserves local precedence. Home round-trips a saved search, two watched files and one resume position. |
| Memory and lifecycle | Cached search results accumulated across Following entries. In-flight work could retain a discarded Search controller. | Low-memory notifications initiate eviction after queued writes. Only unchanged cache entries are evicted. Search uses a weak owner and cancels on teardown. Exercise repeated theme switches and searches on device. |
| Localization | Missing literal keys and malformed format strings | Catalog checks all 461 entries in seven columns, including whitespace, literal percent signs, format order, damaged characters and duplicate keys. Check actual layout separately. |
| Build | Wrong identity, version, SDK symbols, architecture, deployment target or resources | tools/verify_release.py checks the repository, optionally the extracted .deb and optionally the iOS 9.3 symbol lists. Its code-signature check detects a load command, not installation trust. |

## Offline reference results

Run from the project root with the dependencies in HANDOFF.md. These are the expected counters for 1.3.0. Fixture totals can change when new tests are added.

| Suite | Checks |
|---|---:|
| Advanced filters, subtitles, intelligent search | 38 + 21 + 21 |
| Player controls, release grouping | 43 + 13 |
| Episode tracking, multi-file tracking | 15 + 16 |
| Following, Home, backup | 20 + 20 + 23 |
| Index cache, startup, buffering, piece cache | 15 + 24 + 24 + 23 |
| Total numbered offline checks | 316 |

Additional coverage includes simulated provider failures, late responses, cancellation, filtering, DNS/TCP loopback, damaged MP4 indexes and 32/64-bit offsets. Tests/pieces.sh exercises 4 MiB and 32 MiB pieces using the native dependency sources, including corruption, clearing and reopen. The two commands have different dependencies. Tests/run.sh does not require an iOS SDK.

The GNUstep harness can print a regular-expression implementation warning and a warning when deliberately reading an invalid history file. Check exit status and PASS/FAIL lines. AddressSanitizer and UndefinedBehaviorSanitizer covered the cache and MP4 resume executables. LeakSanitizer could not run under the host process tracer. There is no claim of leak-free UIKit or AVFoundation behavior. The cross-linker warns about mixed-architecture iOS 9 C++ stubs. LIEF may print an indirect-symbol index warning. Compare the import count to the toolchain nm -u count and investigate discrepancies. A clean scan does not replace launching on hardware.

## Device acceptance for 1.3.0

1. On 1.2.7, export a private JSON file and copy it off the iPad. Note the current language, theme, one saved search and a partially watched file. Install the 1.3.0 package over the existing app in Filza. Confirm version, six tabs and preserved data.
2. Run Settings → Source diagnostics → Run all and export. Check the local results individually, especially Backup 23/23, Multi-file tracking 16/16 and Home 20/20. Provider totals are separate. Retry failed sources once. Compare DNS, TLS and HTTP details without changing trust settings.
3. Start two searches in quick succession and change theme during another search. Confirm no stale results or crash. Open several followed searches, rotate and return to Home. Check light popovers and a long translation.
4. With authorized H.264 media, resume a saved episode in a pack, seek, change subtitle settings, switch files, stop and reopen. Check History, the 90% mark, countdown cancellation and native controls. If available, repeat with large pieces. Inspect the playback log for memory warnings over multiple cycles.
5. Export a new JSON and inspect its preview via Filza. Cancel and verify no state changes. Merge a trusted copy and verify no duplicated items. Use a disposable test profile to check Replace and rollback. Never simulate disk failure on a user's sole library.

For a failed build, record the commit, toolchain, SDK versions and first compiler error. For a device regression, include build, OS, exact steps, expected/actual, whether cache was warm, and a redacted log. Source diagnostics and playback logs answer different questions. Do not upload a backup to report a bug.
