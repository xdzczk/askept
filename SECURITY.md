# Security

The notes below are what this version does and does not protect, so the claims stay accurate.

## Reporting

Report a vulnerability privately through [GitHub security advisories](https://github.com/xdzczk/askept/security/advisories/new) for this repository. Please do not open an issue for an unfixed vulnerability.

## What the device protects

The record is ordinary files in the application's local storage. On iOS that storage is covered by the default Data Protection class, which protects it until the first unlock after boot. On a Mac it is protected if FileVault is on. The macOS build is sandboxed and has no outgoing-network entitlement. A person who has the unlocked device can read the record.

## What this project does not do

- There is no application-level database encryption and no app lock in the first version.
- There is no account and no server. This version makes no network connection, and nothing is sent anywhere.
- An exported copy can be left as a ZIP, which is not encrypted, or wrapped in an age v1 passphrase file. The passphrase is not stored. A forgotten passphrase cannot be recovered, and the export screen says so. An unencrypted copy is as private as the place it is stored.
- If the device is backed up to iCloud without Advanced Data Protection, Apple can technically read that backup, and the record is part of the backup. That is a property of the device backup.
- Two devices do not share one record. A file carried to a second device is a separate copy, and editing one does not change the other.

Record contents are not written to logs. A failure is recorded as the operation name and an error code, without names, notes, document text, or passphrases.
