# AsKept real-device release checks

Run this checklist on a physical iPhone and Mac with a disposable property and independent copies of its source documents. Record the tested commit, device models, OS versions, attachment sizes, and evidence for each result. Keep simulator and package results alongside the device results. Device results are pending.

## iPhone

- [ ] Create and edit a local property. Add a maintenance rule and an attachment through the Files picker. Quit and reopen the app and check that the edits and original attachment persist.
- [ ] Background and foreground the app while changing a due date or returning from the picker. Check that pending maintenance reminders reflect the current property.
- [ ] Enable notifications and confirm a scheduled maintenance reminder arrives with the app in the background. Log one occurrence and skip another. Use a test build or debugger to confirm the corresponding pending requests are gone and unrelated requests remain.
- [ ] Export an encrypted copy at the default work factor of 18 and restore it. Check the logical record and attachment bytes and check that the passphrase fields clear after submission.
- [ ] On the lowest-memory iPhone supported by the release, repeat encrypted export and import in ordinary use and under memory pressure. Record peak memory, completion time, any controlled error, and any jetsam report. After a failure, relaunch and verify the original record and any existing destination.
- [ ] Attach and export a large multi-gigabyte file if capacity permits. Restore it and compare its SHA-256 with the original. Exercise both the Files import and export pickers, including cancellation.

## iPhone to Mac and back

- [ ] Export a plain `.askept` copy on iPhone and open it from Finder on Mac. Import, export again, and compare the logical snapshot and each blob hash. The newly generated export timestamp may differ.
- [ ] Modify the Mac record and export it. Restore it on iPhone, check that the collision screen shows both copies, and exercise Cancel and the intended explicit Replace or Keep Both action. For Keep Both, verify both records and their linked history.

## Encrypted interoperability

- [ ] Open the iPhone's encrypted export with the reference `age` CLI. Validate the resulting plain archive and compare the snapshot and blobs.
- [ ] Wrap a plain AsKept archive using `age -p` with a supported scrypt work factor. Open it in AsKept and check the snapshot and blobs.

## Failure cases

- [ ] Submit a wrong passphrase, then retry with the correct one. Verify that the failed attempt created no record and that any existing record stayed intact.
- [ ] If practical, reproduce low storage during plain export, encrypted export, decryption, and restore. Verify that a confirmed destination retains its original bytes if writing fails and that no incomplete copy appears.
- [ ] Interrupt a large import before installation, then relaunch. Verify that the original record still opens and that stale staging is reclaimed on startup after its 24-hour grace period. For an interruption after replacement commits, verify that the complete replacement opens before and after cleanup.
- [ ] Import the held forward-compatibility fixture and relaunch. Check that its documents remain available for export and that maintenance guidance and notifications stay silent. Test whole-record deletion on disposable held and newer-schema records, including cancellation of the confirmation.

## scrypt and temporary files

AsKept writes age v1 with scrypt `logN = 18`, `r = 8`, and `p = 1`. The main scratch allocation is 256 MiB and Swift Crypto receives a 257 MiB memory limit per derivation. One process serializes derivations for both encrypt and decrypt. The archive pipeline streams files, so total process memory includes the app, crypto overhead, and small I/O buffers in addition to scrypt. Passphrases are transient in memory, and the app has no passphrase persistence or logging.

An allocator or memory-budget failure reported by Swift Crypto becomes a recoverable app error. iOS can still terminate the process under memory pressure, so check actual headroom and recovery on the physical device before calling this release gate passed. [Apple jetsam diagnostics](https://developer.apple.com/documentation/xcode/identifying-high-memory-use-with-jetsam-event-reports)

The app owns archive, ciphertext, and decrypted workspaces in the OS temporary directory. It releases them after successful use, cancellation, or failure. File output is first staged in a private sibling directory on the destination volume and published only after the writer finishes and closes. The macOS save panel stages the completed copy on the selected destination volume before its native replacement, and iOS hands the completed file to the Files exporter. The OS can reclaim temporary workspaces left by a terminated app. Property-library staging has its own guarded startup cleanup.
