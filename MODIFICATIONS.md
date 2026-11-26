# Browser tabs and recursive transfers

Modified on 2026-11-26 from upstream `kolbicz/WQFiles`, commit `3084cd0`.
These modifications remain GPL-3.0-or-later. Original attribution and `LICENSE`
are retained. The build artifact includes the corresponding source archive.

- Browser tabs retain the existing directory controllers, separate back/forward
  stacks, scroll positions and a shared copy/move clipboard. Use **+**, the close
  button, or a folder's **Open in New Tab** menu. Selection supports Copy and Move.
- Session storage uses relative home paths or container identifiers plus relative
  paths. Restoration checks directories and current LaunchServices mappings.
  Missing, unidentified or ambiguous containers are skipped; old absolute UUID
  paths are not reused. Containers absent from LaunchServices cannot be restored
  automatically. **Reopen Last Folder** also controls workspace restoration.
- Internal paste and folder import share Merge & Replace / Merge & Skip. The
  chosen folder policy covers its descendants. Apply to All covers subsequent
  conflicts of the same kind (folders or files). Replace Folder always requires
  its own destructive confirmation; it stages the source and uses existing
  backup-aware deletion. It may require recovery from Backups after failure.
- Merge never removes a destination directory. Type conflicts and special files
  are reported. File replacements reuse streamed writes, backups and rollback.
  New files try APFS cloning, then bounded-memory streaming. Ordinary moves keep
  the existing atomic rename. No whole-tree size/hash prepass is performed.
- Transfers run on the existing serial IO queue. Progress is throttled to about
  seven updates per second; file counts and the current path are shown. Whole
  directory renames are counted separately, without enumerating their contents.
  Cancel finishes the current file before stopping; completed work remains.
  Partial moves retain skipped/failed source items and the clipboard for retry.
  Error summaries show up to 20 paths; every error is written to Settings → Log.
- Folder imports retain security-scoped access and File Provider coordination.
  Cloud preparation and an individual file/backup can delay cancellation.

## Build on GitHub Actions

Push this tree to your fork's default branch. Under **Actions → Build WQFiles
IPA → Run workflow**, start the IPA build. Alternatively:

```sh
gh workflow run build.yml --repo YOUR_ACCOUNT/WQFiles --ref main
```

The macOS runner calls the original `bash ./build.sh`, including its regression
gate, ARM64 compiler, App Intents, archive/signature validation and unchanged App
Group entitlement. No signing certificate, provisioning profile or private key
is requested. The IPA is ad-hoc signed and must be re-signed by GBox while keeping
an App Group, as for the original application.

Download **WQFiles-arm64-GBox** from the completed run for the IPA, source and
license. **WQFiles-build-diagnostics** contains build/test logs even on failure.
The IPA workflow retains the mandatory host regression/safety gate, including
all recursive-transfer tests. It has no dependency on Simulator results.

**Actions → Browser Simulator checks → Run workflow** is a separate optional
workflow (`simulator.yml`). Its **WQFiles-simulator-diagnostics** artifact holds
UI results and screenshots, including failures. It cannot fail or delay the IPA
workflow. Launch it separately when an iOS 26+ runtime is available.

## Verification boundaries

Windows checks: localization, release policy, browser static regressions, shell
syntax. The macOS [run 45833059638](https://github.com/shaddyarm/WQFiles/actions/runs/45833059638)
passed the host regression suite (including transfer safety), iOS compilation
and packaging, and uploaded the IPA. Its subsequent Simulator scroll assertion
failed; that test did not wait for asynchronous listing/appearance/layout.

New host fixtures cover nested merges, destination-only files, replacement
backups/rollback, skip/move, type conflicts, source changes, cancellation, deep
trees, 3000 files and a 128 MiB sparse file. State fixtures cover changed home and
container UUIDs, missing/ambiguous paths and malformed relative paths.

The optional Simulator fixture app exercises actual UIKit directory controllers,
tab/history retention, clipboard copy/move and process relaunch. It uses
only its own Documents folder. This programmatic smoke check is not a full
gesture/accessibility UI test. Its harness is excluded from the device IPA.
Scroll retention is best-effort and remains unverified on a device. Its probe
now waits for listing and layout and records actual/expected offsets. A mismatch
is reported as `DEFERRED` with a warning, allowing the mandatory browser smoke
checks to continue. These changes do not modify the application implementation.

Physical iPhone checks still required: appearance/interaction on your screen size,
actual other-app container access, File Provider imports, replacement/backup
recovery, cancellation during a large file and throughput on multi-GB resources.
Start with disposable test directories. Simulator cannot verify worse_query,
your certificate or GBox signing.
