# AsKept real-device release checks

Run this checklist on a physical iPhone and Mac with a disposable property and independent copies of its source documents. Record the tested commit, device models, OS versions, attachment sizes, and evidence for each result. Keep simulator and package results alongside the device results. Device results are pending.

## Before personal use

- [ ] If the app already contains a test property, export a plain copy from that installation before changing identifiers. Verify it with the fingerprint command below. Keep the previous app and the copy until the new installation has restored the property, exported the same fingerprint, and opened the attachments.
- [ ] Select the permanent bundle identifier and document type using identifiers under a domain you control. Copy `App/Config/Local.xcconfig.example` to `App/Config/Local.xcconfig` on the build Mac. Set `ASKEPT_BUNDLE_IDENTIFIER` and `ASKEPT_DOCUMENT_TYPE`. Sign in to the owner's Apple Developer team in Xcode, fill in `DEVELOPMENT_TEAM`, and enable the example's two `iphoneos` signing settings. Use the same identifiers for both builds. Verify the bundle and document type in each build's `Info.plist`.
- [ ] Open `App/AsKept.xcodeproj` in Xcode, select the shared AsKept scheme, and run it once on a connected physical iPhone and once on My Mac. Record the commit, build number, device models, and OS versions.
- [ ] Create a disposable property with a journal entry, a maintenance rule, and a few files with independent originals. Restart the app and verify the record and attachments.
- [ ] Export plain and encrypted copies. Open and restore both on the second device. On a collision, cancel first, then explicitly choose Replace for the disposable property. Export it again without editing and compare the logical fingerprints and blob hashes using the commands below. Open each restored attachment and compare with its original.
- [ ] Check actual reminder delivery and cancellation using the iPhone checks below. Interrupt an import into the disposable library and verify recovery using the failure checks below. Keep a verified independent copy before entering real data.

## iPhone

- [ ] Launch at the largest Dynamic Type setting and reach all three first-run actions. Create a property and navigate the property dossier, a component, Timeline, Now, and a document with VoiceOver. Confirm that each action is named and the focus order follows the visible grouping.
- [ ] Add a HEIC from Photos and capture a photo from a component or event. Preview both after quitting and reopening. Deny camera permission and then use Photos or Files. Verify that the Photos copy retains its selected byte representation and that the camera file retains the capture output bytes.
- [ ] Save an event with a year-only date and then attach a PDF. Link that PDF to two components. Unlink one component, delete the other disposable component, and confirm the event still opens the same PDF. Use Verify record, then corrupt the blob in a disposable debug record and confirm the report names the document.

- [ ] Create and edit a local property. Add a maintenance rule and an attachment through the Files picker. Quit and reopen the app and check that the edits and original attachment persist.
- [ ] Background and foreground the app while changing a due date or returning from the picker. Check that pending maintenance reminders reflect the current property.
- [ ] Enable notifications and confirm a scheduled maintenance reminder arrives with the app in the background. Log one occurrence and skip another. Use a test build or debugger to confirm the corresponding pending requests are gone and unrelated requests remain.
- [ ] Export an encrypted copy at the default work factor of 18 and restore it. Check the logical record and attachment bytes and check that the passphrase fields clear after submission.
- [ ] On the lowest-memory iPhone supported by the release, repeat encrypted export and import in ordinary use and under memory pressure. Record peak memory, completion time, any controlled error, and any jetsam report. After a failure, relaunch and verify the original record and any existing destination.
- [ ] Attach and export a large multi-gigabyte file if capacity permits. Restore it and compare its SHA-256 with the original. Exercise both the Files import and export pickers, including cancellation.

## Mac

- [ ] Create a property, make child spaces and systems, and attach a component to multiple spaces and systems. Quit and relaunch. Repeat the relaunch and membership check on iPhone.
- [ ] Drag a regular Finder file into Documents, then onto a disposable component. Paste a file and an image through the document paste action. Move the original files out of reach, then open the record-owned copies with Quick Look and check PDF and image thumbnails.
- [ ] Navigate the sidebar with the keyboard. Use Command-F to find a model prefix, open the matching component, and backfill an event with year-only and month-only dates. Confirm that Save and Cancel are reachable with the keyboard and that neither date gains an invented day.
- [ ] With VoiceOver, check property switching, menus, previews, editor errors, and the delete and restore confirmations with a disposable copy.

## iPhone to Mac and back

- [ ] Export a plain `.askept` copy on iPhone and open it from Finder on Mac. Import into an empty library and export again without editing. Compare the verified fingerprints below. Open the source and restored invoice and photo. Record the device models, OS builds, app commit, and both fingerprints.
- [ ] Modify the Mac record and export it. Restore it on iPhone, check that the collision screen shows both copies, and exercise Cancel and the intended explicit Replace or Keep Both action. For Keep Both, verify both records and their linked history.

Fingerprint the two plain archives from the repository root. The validator verifies every byte before emitting the record identifier, snapshot hash, and sorted blob hashes and sizes. Export timestamps are outside the comparison.

```bash
python3 spec/tools/validate_askept.py --fingerprint /path/to/iphone.askept > iphone.json
python3 spec/tools/validate_askept.py --fingerprint /path/to/mac.askept > mac.json
diff -u iphone.json mac.json
```

## Encrypted interoperability

- [ ] Open the iPhone's encrypted export with the reference `age` CLI. Validate the resulting plain archive and compare the snapshot and blobs.
- [ ] Wrap a plain AsKept archive using `age -p` with a supported scrypt work factor. Open it in AsKept and check the snapshot and blobs.

## Failure cases

- [ ] Submit a wrong passphrase, then retry with the correct one. Verify that the failed attempt created no record and that any existing record stayed intact.
- [ ] If practical, reproduce low storage during plain export, encrypted export, decryption, and restore. Verify that a confirmed destination retains its original bytes if writing fails and that no incomplete copy appears.
- [ ] Interrupt a large import before installation, then relaunch. Verify that the original record still opens and that stale staging is reclaimed on startup after its 24-hour grace period. For an interruption after replacement commits, verify that the complete replacement opens before and after cleanup.
- [ ] Import the held forward-compatibility fixture and relaunch. Check that its documents remain available for export and that maintenance guidance and notifications stay silent. Test whole-record deletion on disposable held and newer-schema records, including cancellation of the confirmation.
- [ ] Open a disposable library with one unreadable database and one healthy property. Switch between them, confirm the unavailable record offers Retry and recovery guidance, and verify the healthy record and its reminders still work. Restore the damaged fixture from a known copy and retry. Check that removing an unavailable local record requires confirmation and leaves external copies intact.
- [ ] On Mac, open a restore collision in one window and make a journal edit in another. Choose Replace from the old prompt. Verify that the latest local history is still present and review the refreshed collision before making another choice.

## Before public V1 release

- [ ] Complete the physical-device checks above. Record evidence for large documents, low storage and interruption recovery, work-factor-18 performance and memory pressure on the lowest-memory supported iPhone, and accessibility on both platforms.
- [ ] Verify the compiled Floor Plan app icon and the registered `.askept` document icon in Finder and Files. Check the selected identifiers, signing team, and App Store Connect app record. Archive the shared AsKept scheme in Release for a generic iOS device, validate and distribute the signed build in Xcode Organizer, and confirm the build is available in TestFlight.
- [ ] Enter the actual home, including its history and real documents, and use the signed build for two weeks without a data fix. Record which device held the working record, how early windows fit the work, and where shared invoices called for grouped jobs. Resolve defects found in use and retest the affected checks.
- [ ] Review the TestFlight description against the local-library and manual copy wording in the app and README. Record the signed build number and the results of the checklist before closing the release gate.

## scrypt and temporary files

AsKept writes age v1 with scrypt `logN = 18`, `r = 8`, and `p = 1`. The main scratch allocation is 256 MiB and Swift Crypto receives a 257 MiB memory limit per derivation. One process serializes derivations for both encrypt and decrypt. The archive pipeline streams files, so total process memory includes the app, crypto overhead, and small I/O buffers in addition to scrypt. Passphrases are transient in memory, and the app has no passphrase persistence or logging.

An allocator or memory-budget failure reported by Swift Crypto becomes a recoverable app error. iOS can still terminate the process under memory pressure, so check actual headroom and recovery on the physical device before calling this release gate passed. [Apple jetsam diagnostics](https://developer.apple.com/documentation/xcode/identifying-high-memory-use-with-jetsam-event-reports)

The app owns archive, ciphertext, and decrypted workspaces in the OS temporary directory. It releases them after successful use, cancellation, or failure. File output is first staged in a private sibling directory on the destination volume and published only after the writer finishes and closes. The macOS save panel stages the completed copy on the selected destination volume before its native replacement, and iOS hands the completed file to the Files exporter. The OS can reclaim temporary workspaces left by a terminated app. Property-library staging has its own guarded startup cleanup.
