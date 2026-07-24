# DE1 App Agent Instructions

## Android tablet update model

The DE1 app is a Tcl application run by AndroWish on Android. It is not an
Android application project and normally does not require rebuilding or
replacing the AndroWish APK.

The installed application tree is normally:

```text
/sdcard/de1plus
```

Treat AndroWish and the Tcl application tree as separate components:

- Update Tcl application files in `/sdcard/de1plus` for ordinary DE1 app
  changes.
- Update AndroWish only when evidence points to a missing or incompatible Tcl/Tk
  runtime, native extension, Android permission, or AndroWish defect.
- Do not propose an AndroWish update merely because a Tcl source update crashes.
  First inspect the Tcl error and the installed source tree.

## Non-negotiable tablet data rules

- Never delete, prune, mirror, or fully replace `/sdcard/de1plus`.
- Never use a synchronization mode that deletes destination-only files.
- Never remove tablet files because they are absent from the checkout.
- Preserve device-only settings, profiles, shot histories, logs, saver images,
  plugin state, and other user-owned data.
- Treat extra files on the tablet as intentional until proven otherwise.
- Install updates from an explicit relative-path allowlist, not by pushing the
  repository or a complete directory wholesale.
- Back up every existing tablet file before overwriting it.
- When a required destination file does not exist, record it as a new file; do
  not delete it during cleanup or rollback without explicit user approval.

These rules apply even if the user says to replace or update the “app folder”
unless they explicitly and unambiguously authorize deletion after being told
what would be removed.

## Do not assume the checkout is a complete package

Before selecting files for installation, inspect:

```sh
git status --short --branch
git rev-parse HEAD
git sparse-checkout list
git submodule status
```

A checkout may be sparse or may contain uninitialized submodules. A Git diff is
therefore not proof that it contains every runtime dependency needed by the
changed files.

When packaged files or submodule contents are absent locally, look for an
extracted DE1 nightly build in the user's Downloads folder. A typical location
is:

```text
/Users/dennis/Downloads/de1nightly
```

Prefer the extracted nightly directory over reading individual files from the
large zip. Inspect `build-info.txt` and the manifest to establish its version.
Use the nightly as the complete packaged baseline for missing-file analysis, not
as permission to replace the tablet tree.

If no extracted directory exists, locate a `decent_source_nightly.zip` or
similarly named nightly archive and ask before extracting it when extraction
would write outside the workspace.

## Build the installation allowlist

Start with the changed runtime Tcl files, then trace their dependencies before
copying anything:

- Follow direct and conditional `source` calls.
- Follow `package require`, `pkgIndex.tcl`, startup, logging, platform, skin,
  plugin, profile, and lazy-loaded page dependencies.
- Check both immediate startup dependencies and paths that are loaded only after
  a later UI action.
- Exclude tests, developer tools, documentation, and desktop-only binaries
  unless the tablet runtime actually uses them.
- Do not install only part of a skin or plugin. If an optional skin or plugin is
  required, source and install its complete directory from the same packaged
  baseline.

A previous partial update demonstrated why this is required: the changed-file
set alone did not include existing-version dependencies such as `ios.tcl`,
`osx.tcl`, `google_play_store.tcl`, and a compatible `logging.tcl`. The update
started only after those dependencies were supplied. Do not hard-code that list
for every update; repeat the dependency trace for the actual revision.

Compare the complete nightly file inventory to the tablet in the safe
direction:

```text
complete packaged files - tablet files = candidates to investigate
```

Do not use:

```text
tablet files - checkout files = files to remove
```

Classify every candidate before installing it:

- Required by the active startup, skin, profile, scale, or plugin path.
- Deferred runtime dependency that a normal later action can load.
- Complete but optional feature that is currently absent and therefore cannot
  be selected.
- Android-irrelevant desktop component.
- Documentation, license, test, or build artifact.
- Intentionally generated or removed at runtime.

Examples from the July 2026 audit:

- `ble/ble.tcl`, `ble/pkgIndex.tcl`, and `ble/bin/ble_helper*` are macOS BLE
  support; AndroWish supplies Android BLE.
- An entirely absent `skins/MiniMetric` directory is an optional missing skin,
  not a startup dependency. If it is requested, install the whole skin, never a
  subset.
- An absent `plugins/ro_filter_monitor` directory is an optional plugin and is
  safely omitted by the plugin loader.
- `skins/DSx2/pages/cafe/graphs.tcl` is intentionally deleted by DSx2 code when
  present and should not be restored blindly.
- `doc/quickstart_one.html` belongs to a disabled offline web-server path and is
  not a current startup requirement.

## Preflight the connected tablet

Use read-only checks first:

```sh
adb devices -l
adb shell pm path tk.tcl.wish
adb shell test -d /sdcard/de1plus
adb shell pidof tk.tcl.wish
```

Require exactly one intended connected device before writing. Do not include the
device serial in chat or durable documentation.

Read only the settings keys needed to establish the active runtime path, such as
the selected skin, screen size, language, scale type, profile, and enabled
plugins. Do not print the entire settings database because it may contain
private values.

## Back up before overwriting

Create a per-update backup directory outside the live app tree, normally named
with the source short commit:

```text
/sdcard/de1plus_codex_backup_<short-head>
```

For every allowlisted destination that already exists:

1. Create the corresponding parent directory inside the backup.
2. Copy the existing file to the same relative path in the backup.
3. Confirm the backup exists and has nonzero size where appropriate.
4. Only then overwrite the live file.

Keep an explicit record of:

- Files backed up and overwritten.
- Files added because they were missing.
- Files deliberately skipped and why.

Do not back up by moving files out of the live tree.

## Transfer and verify

- Create only the parent directories required by allowlisted new files.
- Push files individually or from a reviewed allowlist.
- Do not push the repository root, `de1plus/` wholesale, or a nightly directory
  wholesale.
- After each push, compare the local SHA-256 with `sha256sum` on the tablet.
- Stop at the first failed transfer or checksum mismatch.
- Do not continue with a partially verified batch.

The source and destination for a file must represent the same relative runtime
path. Do not flatten directories.

## Relaunch and runtime audit

After all checksums match:

1. Relaunch the existing AndroWish DE1 script without clearing application data.
2. Confirm `tk.tcl.wish` remains running.
3. Confirm the AndroWish activity is foreground.
4. Inspect the recent Tcl/app log and Android log for:
   - `couldn't read file`
   - `no such file`
   - `can't find package`
   - missing commands or variables
   - uncaught Tcl errors
5. Redact credentials, tokens, personal paths, device identifiers, and unrelated
   log content before reporting.
6. Verify the active skin chain, selected profile, scale integration, and the
   user-visible path affected by the update.

Missing image warnings are not automatically crashes. Trace the image loader:
some callers intentionally accept an empty result and continue. Conversely, a
successful initial screen does not prove that later skin, plugin, profile, or
settings pages have all their dependencies.

If a missing dependency is discovered after launch:

- Stop and identify the exact referenced relative path.
- Source it from the same checkout revision or complete nightly baseline.
- Back up any existing destination first.
- Add only the required file or complete optional component.
- Re-run checksum and launch verification.
- Do not respond by replacing the whole application tree.

## Tests and completion report

Run relevant Tcl tests with Tcl 8.6. The macOS system Tcl 8.5 is not sufficient
for code using Tcl 8.6 constructs such as `try`. Use a failure-propagating test
wrapper because some Tcl test files can print failures without returning a
failing process status.

Do not claim physical BLE delivery, scale behavior, or machine timing was
verified merely because host-side Tcl tests passed.

The final update report must state:

- Source branch and full commit.
- Whether the checkout was sparse or had uninitialized submodules.
- Complete-package baseline and version used for dependency auditing.
- Exact number of files overwritten and added.
- Tablet backup directory.
- Checksum result.
- Relaunch/process/log result.
- Any optional packaged features still absent.
- Any files intentionally left untouched.
- Explicit confirmation that no tablet files were deleted.
