# As-Kept record format

Draft. The compatibility promise starts when version 1.0 ships.

An `.askept` file is a ZIP archive. The first entry is `mimetype`, stored uncompressed, containing `application/vnd.askept.record+zip`. The archive also contains `README.txt`, `manifest.json`, `record.json`, and blobs at `blobs/sha256/<two hex characters>/<sha256>`. There is no ZIP encryption. A copy may instead be that ZIP wrapped in an [age](https://age-encryption.org/v1) v1 passphrase file. The wrapper is recognised by the leading text `age-encryption.org/v1`. The passphrase is not stored in the file or by AsKept, and a forgotten passphrase cannot be recovered. An unencrypted copy is still a ZIP, and the export screen says so.

`manifest.json` names the format `askept-record`, a `format_version` of `major.minor`, the record identifier, when the file was exported, and the SHA-256 and size of `record.json` and of every blob.

`record.json` is one JSON object. Its arrays are the property's spaces, systems, components, contacts, maintenance rules, events, warranties, and attachments. Identifiers are lowercase canonical UUIDs. Optional values are omitted rather than written as null. A schedule is an object. A subject is `{"type": "...", "id": "..."}`.

A reader that meets a newer major version refuses the file. A reader that can encode a document again without dropping a JSON value imports it as an ordinary record. A document with a member this reader does not define is held: the original `record.json` and `manifest.json` are kept, the understood part can be viewed, and nothing is written back except an export of those original documents. Vocabulary values and schedule types this reader does not know are not, by themselves, a reason to hold the record.

The code that validates a file, `spec/tools/validate_askept.py`, is under the Unlicense. This text is CC0.
