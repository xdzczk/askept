# AsKept documentation

The implementation plan is the source of decisions. A change that contradicts it should change the plan in the same work. The notes below point at that plan, the decisions already taken, and the specification. They do not replace it.

| Document | Description |
| --- | --- |
| [IMPLEMENTATION_PLAN.md](IMPLEMENTATION_PLAN.md) | Scope, milestones, and the decisions the code follows. |
| [adr/](adr/) | Architecture decisions, numbered. The titles are listed below. |
| [schema/schema.sql](schema/schema.sql) | The SQLite schema for one property. |
| [../spec/askept-format.md](../spec/askept-format.md) | The `.askept` archive. Draft until version 1.0. |
| [../spec/maintenance-schedules.md](../spec/maintenance-schedules.md) | How a schedule becomes a date. |
| [../spec/test-vectors/](../spec/test-vectors/) | Expected dates and outcomes. Tests read these files. |
| [../spec/examples/](../spec/examples/) | Example archives, including files a newer client would write. |
| [../spec/tools/validate_askept.py](../spec/tools/validate_askept.py) | Checks an `.askept` file. The tool is Unlicense; the specification text is CC0. |
| [../SECURITY.md](../SECURITY.md) | What this version protects, and how to report a vulnerability. |
| [../CONTRIBUTING.md](../CONTRIBUTING.md) | Licence of contributions, and the checks to run. |
| [../TRADEMARKS.md](../TRADEMARKS.md) | What a fork may call itself. |
| [../CHANGELOG.md](../CHANGELOG.md) | Notable changes. |

## Architecture decisions

| ADR | Decision |
| --- | --- |
| [0001](adr/0001.md) | One database per property. |
| [0002](adr/0002.md) | `.askept` is an exchange archive, not the live document. |
| [0003](adr/0003.md) | The portable format is independent of the database schema. |
| [0004](adr/0004.md) | Portability is a specification and test vectors, not a shared core. |
| [0005](adr/0005.md) | The timeline is stored; next-due dates are computed. |
| [0006](adr/0006.md) | Two designed layouts in the first version. |
| [0007](adr/0007.md) | No weather in the first version. |
| [0008](adr/0008.md) | No database encryption in the first version; encrypted export uses age. |
| [0009](adr/0009.md) | No sync machinery in the first version. |
| [0010](adr/0010.md) | Unlicense for the code, CC0 for the specification, brand assets reserved. |
| [0011](adr/0011.md) | No multi-device claim before sync. |
| [0012](adr/0012.md) | Calendar occurrences use an explicit early window. |
| [0013](adr/0013.md) | Resolving a schedule is not evidence that the work was done. |
| [0014](adr/0014.md) | An older client never overwrites a newer record with loss. |
| [0015](adr/0015.md) | One subject per event; grouped work is reserved and not built yet. |

[V1 completion and validation](V1_STATUS.md) records the milestone audit, performance bounds, and release gates.
