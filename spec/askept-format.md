# As-Kept Record Specification

**Draft 1.x.** The version inside a draft archive identifies its layout. The
compatibility commitment below takes effect when the format is published as
stable. This specification, its JSON Schemas, example archives, and vectors are
dedicated to the public domain under [CC0 1.0](LICENSE). The independent
[reference validator](tools/validate_askept.py) uses the repository's code
licence.

## Container

An unencrypted `.askept` file is a single-volume ZIP or ZIP64 archive with these
regular file entries.

| Path | Contents |
| --- | --- |
| `mimetype` | The first local entry, at byte zero. Exactly the ASCII bytes `application/vnd.askept.record+zip`, without a newline. |
| `README.txt` | A UTF-8 description for a reader opening the archive without AsKept. |
| `manifest.json` | One UTF-8 JSON object describing this export. |
| `record.json` | One UTF-8 JSON object describing one property's record. |
| `blobs/sha256/ab/abcdef…` | A blob's original bytes. The basename is its complete lowercase SHA-256, and the preceding segment is its first two characters. |

All entries use ZIP method 0 (stored). Local headers give the CRC and sizes,
with ZIP64 extra fields where needed. ZIP encryption, data descriptors,
directory entries, symbolic links, duplicate paths, path traversal, leading
data, gaps or overlaps between local entries, and entries outside this layout
are forbidden. Local and central entry names and metadata must agree. Readers
verify the CRC of each entry as well as the record and blob SHA-256 values.
ZIP64 must be used whenever a standard ZIP field cannot represent a size, an
offset, or the number of entries. Use the fixed-size ZIP64 end record directly
before its locator. The reference readers reject ambiguous end records.

Writers should place metadata entries in the order shown and then blobs in
ascending hash order. Readers identify entries by exact path after checking the
position of `mimetype`. The reference reader limits each JSON member and the ZIP
central directory to 64 MiB, the README to 1 MiB, and the directory to 100,000
entries. Before parsing JSON, the reference implementations bound nesting to 64
levels and count up to two million openings, separators, and quoted strings.
These are reference implementation limits. Blob sizes are independent of them.
The Swift app checks available space before copying an input, extracting blobs,
and staging a record or export. Large copies can require room for several
simultaneous stages. Short writes and a volume filling during an operation can
still cause it to fail. A reader must refuse a file it cannot process within its
resource limits.

## Manifest

The [manifest schema](schemas/manifest.schema.json) defines the JSON types. JSON documents use UTF-8 without a byte-order mark.
Names and values in JSON strings must be Unicode scalar sequences. A UTF-16 surrogate escape requires a valid pair.
An object must not contain duplicate member names. Compare scalar sequences after decoding JSON escapes, without normalizing them.
This applies to both documents, including nested objects and unknown extensions. Separate objects may use the same name.
These fields are required.

| Field | Meaning |
| --- | --- |
| `format` | The literal `askept-record`. |
| `format_version` | Two canonical unsigned decimal integers separated by one period, with a positive major and no leading zeroes. Each part fits in 32 bits. |
| `record_id` | The canonical UUID of `record.json`'s property. |
| `purpose` | `backup` for an ordinary copy. `transfer` is reserved for prepared handovers. |
| `exported_at` | UTC instant with millisecond precision, in `YYYY-MM-DDTHH:MM:SS.sssZ` form. |
| `generator` | An object with nonempty `name` and `version` strings describing the writer. |
| `record` | An object with `path` equal to `record.json`, `sha256`, and `bytes` for that entry. |
| `blobs` | An array of objects containing `sha256` and `bytes`. Exactly one row per distinct blob. |

Hashes consist of 64 lowercase ASCII hexadecimal characters. Byte counts are
JSON integers in the range 0 through 2⁶³−1. They count the uncompressed bytes.
Readers must compare each ZIP member size to its declaration and verify all
payload hashes. A missing declared blob, undeclared blob, duplicate declaration,
unused blob, or attachment size that disagrees with the blob declaration makes
the archive invalid. Several attachments can refer to the same blob. Hashes and
CRCs detect accidental corruption. The age wrapper supplies authentication under
the shared passphrase.

Data that must survive editing and re-export belongs in `record.json`. A
manifest describes the specific export. A held record also retains its original
manifest as described below.

## Record document

The [record schema](schemas/record.schema.json) defines the property and the
eight top-level collections: `spaces`, `systems`, `components`, `contacts`,
`maintenance_rules`, `events`, `warranties`, and `attachments`. Writers
include every collection, including empty ones. Where allowed by the schema,
readers interpret an absent collection or membership list as empty. An absent
`sort_order` or `lead_days` means zero, absent `is_active` means true, and
absent `origin` means `manual`. Writers omit optional fields without values.
A JSON null is invalid for a known field.

- The property UUID is the record UUID. Writers generate UUIDv7 for new logical
  entities. UUIDs use lowercase canonical text. A logical entity keeps its
  identifier across edits and exports. All entity identifiers are unique across
  the complete document, including nested specs and links.
- Instants use the UTC syntax of `exported_at`. A civil date is proleptic
  Gregorian `YYYY-MM-DD`. A partial date is `YYYY`, `YYYY-MM`, or `YYYY-MM-DD`.
  Store its recorded precision. The property's `time_zone` is an IANA time-zone
  identifier and determines the local date used for maintenance.
- References use identifiers and must resolve to the correct collection.
  Parent and replacement relationships must be acyclic. Components link to
  systems and spaces through `system_ids` and `space_ids`, and contain their
  ordered `specs`. Attachment targets are nested under `links`. An attachment
  without links belongs to the property. The original filename is display
  metadata and never a ZIP entry path.
- Each rule and event has one `subject`. A property subject is
  `{"type":"property"}`. Space, system, and component subjects add `id`. An
  attachment target can also be an event. Money uses integer `minor_units` and
  a three-letter uppercase ISO 4217 currency code.
- Schedules are JSON objects. The forms, date arithmetic, and interpretation
  of linked events are defined in [Maintenance schedules](maintenance-schedules.md).
  Vocabulary strings such as event kinds and schedule types are open. Preserve
  unfamiliar values. An unsupported schedule provides no status or evidence.

Writers use indented UTF-8 JSON, sort object keys and entity arrays by identifier,
and order specs by `sort_order` then identifier. Include all known values and
preserve the precision and spelling of persisted values. A valid logical
document may have a different presentation, such as whitespace or key order.

## Versioning and held records

Minor versions add members, collections, vocabulary values, or schedule types
without changing existing meanings. A breaking change requires a new major
version. A reader must reject a newer major version. For an understood older
version, apply a defined format upgrade before creating a live database.

Within a supported major version, determine understanding by comparing the
parsed incoming record document with the document the reader would write.
Preserving an unfamiliar vocabulary value or schedule object keeps it
understood. A field or collection that would be lost makes the archive held.
This also applies to extensions at the reader's own version.

Verify the entire archive before installing a held record. Store the
`record.json` and `manifest.json` bytes unchanged, together with the original
blobs. A held copy permits reading understood fields (including documents,
timeline, and search) and re-exporting those retained bytes. Edits, garbage
collection, maintenance evaluation, derived property condition, and maintenance
notifications are prohibited. Replacing an editable record with a held record
cancels its pending maintenance notifications. At launch an upgraded reader
revalidates the retained documents and blobs and rebuilds through staged
installation when it understands the document. The original hold remains if
that operation fails.

## Import and Keep Both

Archive import adds or replaces one complete property record. A collision with
the record UUID requires an explicit choice to replace, clone, or cancel. Show
the local modification time and incoming export time and warn about an older
incoming file. Publish a replacement only after rebuilding and verifying it.
There is no merge.

Keep Both creates a distinct record. Assign a new identifier to its property,
every entity and nested entity, and rewrite every internal reference. Assign
new identifiers in the order of the old ones to retain identifier tie breaks.
The clone preserves all other values, attachment hashes, and attachment bytes.
Each record owns its own blobs. Unknown structure prevents a complete clone,
so a held incoming record cannot be kept alongside its original using Keep Both.

## Encrypted wrapper

An encrypted `.askept` is the complete ZIP byte stream inside binary
[age v1](https://age-encryption.org/v1), with one scrypt recipient. Detect the
exact leading line `age-encryption.org/v1` followed by LF. The passphrase is
encoded as UTF-8. The standard age CLI can decrypt an AsKept export, and the
resulting ZIP follows every rule above.

The reference reader accepts scrypt work-factor logarithms 1 through 18 and
writes 18, the reference CLI default. Factor 18 requires about 256 MiB with
age's fixed parameters. This is a client resource limit. A file with a larger
factor can be decrypted by a compatible age client on a machine with sufficient
memory and then imported as a ZIP. A forgotten passphrase is unrecoverable.

## Compatibility commitment for the stable release

Once stable, later AsKept readers must import the golden archives for released
versions and reproduce their understood logical content and original blob
bytes. A reader that can only hold a record must preserve both retained JSON
documents and every verified blob byte. Internal SQLite databases, search
indexes, migrations, and view state are outside this exchange format. Readers
may reproduce an equivalent ZIP container with different ZIP metadata.
