
- KPI template registry (name, unit, bounds, description)
- Organization registry and profiles
- Periodic KPI measurements submission by organizations
- Optional third-party attestations by approved verifiers
- Read-only analytics: sums, averages, min/max, counts by KPI/org/period
- Simple governance by contract owner (manage KPI templates and verifiers)

Goals
- Standardization: canonical KPI templates to keep semantics consistent
- Transparency: public, immutable records of reported measurements
- Simplicity: single-contract, no cross-contract calls or traits

Core Concepts
- KPI Template: canonical definition with id, name, unit, bounds, and description
- Organization: entity permitted to submit KPI measurements
- Measurement: numeric value for a KPI in a period (e.g., 2025-Q3), stored per org and KPI
- Attestation: verifier’s confirmation attached to a measurement instance

Data Model
- data-var owner: principal
- data-var kpi-seq: uint (monotonic KPI id generator)
- map kpis: {id} => {name, unit, min, max, description, active}
- map orgs: {org} => {name, meta, active}
- map measurements: {org, kpi-id, period} => {value, notes, ts, submitted-by}
- map attestations: {org, kpi-id, period, verifier} => {ok, notes, ts}
- map aggregates: {kpi-id} => {count, sum, min, max}
- map aggregates-by-org: {org, kpi-id} => {count, sum, min, max}
- map verifiers: {principal} => {active}

Access Rules
- Owner: set owner, add/activate/deactivate KPI templates, manage verifiers
- Anyone: read-only queries
- Organization principals: self-register and submit measurements for themselves
- Verifiers: attest submitted measurements if active

Versioning and Compatibility
- Single Clarity contract, no traits or cross-contract calls

Development
- clarinet new ImpactFi
- clarinet contract new green-impact-protocol
- clarinet check

License
- MIT
