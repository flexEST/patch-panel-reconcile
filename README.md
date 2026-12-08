# Patch Panel Reconcile

Audit patch-panel handover records against a walk-through of physical cable labels, before anyone touches a cable. This offline tool groups independently observed cable ends, checks endpoint ownership, and explains when a mismatch looks like a reciprocal label swap rather than a one-sided discrepancy.

## Run

Requires Perl 5.26+ (core modules only).

```sh
perl reconcile.pl examples/plan.tsv examples/observed.tsv
prove -v t
```

The synthetic example deliberately exits 1: A and B appear at each other's complete planned pairs; C was only seen at one port despite two duplicate scans; D was not seen; E matches; F and G both claim the same port and are ambiguous. The JSON records observed and planned endpoints separately.

## Prepare your inputs

Both UTF-8/ASCII TSV files have a literal `cable<TAB>endpoint` header. Record one independently identified end per row. A cable label is an ASCII identifier (letters, numbers, underscore, dot, hyphen). Endpoint IDs are case-sensitive and use `DEVICE:PORT` (for example, `PP1:04` and `SW1:Gi1/4`; a port may also contain slashes). Include rack identity in the device identifier if needed to make it unique. Keep leading zeros consistent. The plan must contain exactly two distinct endpoints per cable, and each endpoint can belong to only one planned cable. Blank rows are ignored.

```text
cable   endpoint
X12     PP-West:04
X12     SW-West:Gi1/4
```

Replace spaces with literal tabs (or copy one of the examples).
Build the observation sheet independently, not by copying the expected far end from the plan. It is okay to record one end or an unfamiliar label. Unlike the plan, conflicting observations are retained and reported.

| Finding | Meaning |
| --- | --- |
| `matches_plan` | Two distinct, uncontested observed endpoints match the planned pair. |
| `missing_cable` / `dangling_cable` | No sightings / only one uncontested endpoint. |
| `duplicate_sighting` | The same cable and endpoint appeared more than once; it doesn't count as an extra endpoint. |
| `port_collision` / `ambiguous_cable` | Two labels claim one port, or a label spans more than two ports. Those endpoints are not used to infer a swap. |
| `endpoint_mismatch` | Complete pair differs from the plan; the report identifies any other planned cable with this pair. |
| `reciprocal_label_swap` | Two uncontested observations match each other's complete planned pairs. Inspect before relabeling or moving anything. |
| `unplanned_label` | The label isn't in the plan; may also produce a separate ambiguity or dangling finding. |

Exit codes: 0 clean (including a header-only plan and survey), 1 findings, 2 invalid input/usage. JSON is deterministic. `problem_findings` counts observations about problems, not distinct cables or repairs. A port left out of a partial survey hasn't necessarily gone missing. This compares records only, not link status, continuity, intermediate paths or actual conductor wiring. It doesn't connect to any network or change your files.
