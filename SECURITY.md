# Security

AsKept is not an application yet. The notes below are what the project will and will not protect when the application exists, so the claims stay accurate.

## Reporting

Report a vulnerability privately through GitHub's security advisories for this repository. Please do not open a public issue for an unfixed vulnerability.

## What the device protects

The record will be ordinary files in the application's local storage. On iOS that storage is covered by the default Data Protection class, which protects it until the first unlock after boot. On a Mac it is protected if FileVault is on. A person who has the unlocked device can read the record.

## What this project does not do

- There is no application-level database encryption and no app lock in the first version.
- There is no account and no server. The first version makes no network connection, and nothing is sent anywhere.
- An exported copy is as private as the place it is stored. Encrypted export is planned, using the age passphrase format, and is not implemented. A forgotten passphrase will not be recoverable.
- If the device is backed up to iCloud without Advanced Data Protection, Apple can technically read that backup, and the record is part of the backup. That is a property of the device backup.
- Two devices do not share one record. A file carried to a second device is a separate copy, and editing one does not change the other.

Record contents are not written to logs.
