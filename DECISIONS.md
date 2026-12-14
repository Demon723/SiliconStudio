# DECISIONS — SiliconStudio

Append-only decision log. Format: context → options → choice → rationale.

---

## D-2025-01 — Spec base for v1.3 (reconstruct, don't patch)

**Context.** The v1.3 prompt assumed a v1.2 spec package
(`SiliconStudio-SPEC.md` v1.2, `CHANGELOG-FEATURES.md`, `DECISIONS.md`,
`TESTPLAN-v1.2.md`). Actual state: repo `SPEC.md` v2.1 (verified against
source), Desktop `SiliconStudio-SPEC.md` v1.1, `WAVE0-*` docs referencing
the missing package.

**Options.** (a) Patch repo `SPEC.md` v2.1 in place; (b) reconstruct a
fresh `SiliconStudio-SPEC.md` v1.3 in repo root treating v1.1+v2.1 as
lineage; (c) write to Desktop.

**Choice.** (b) — user-selected "Reconstruct v1.2 package".

**Rationale.** Keeps `SPEC.md` v2.1 as the verified-source snapshot while
giving v1.3 a clean, self-contained spec that implementing engineers can
read without reconciling three version streams. Changelog explicitly
maps v1.2→v1.3.

## D-2025-02 — Offline synthesizer posture: hybrid per class

**Context.** E3 (analog) and E4 (passive/RF) cannot run research ML
models offline. Prompt forced a choice per class.

**Options.** Template+local-search for all; roadmap-only for all;
hybrid.

**Choice.** Hybrid (user-selected): `analog-block` gets a deterministic
`template-local` backend (5 template families + seeded E-series local
search, ≤200 evals); `passive`/`rf-structure` get contracts + optional
sidecars but **no offline synthesizer** — their outputs cap at
`Generated` because no offline EM oracle exists.

**Rationale.** Analog topology spaces are small and enumerable —
templates cover the common cases honestly. Passive/RF correctness is
EM-dominated; a geometry guess without EM verification would violate
the honesty posture that underlies the whole verification stack. Cap
at `Generated` rather than fake `Verified`.

## D-2025-03 — E5 device-level: flag + roadmap

**Context.** TCAD is heavy, commercial-simulator-dependent, and cannot
be offline-first on Apple Silicon today.

**Choice.** Specification only: `device` class defined, `OracleType.tcad`
reserved, class hidden behind `silli.deviceElements` flag, synthesis
returns roadmap status. Move-in triggers enumerated (§E5): offline TCAD
path + frozen compact-model schema + validated oracle end-to-end.

**Rationale.** Matches ground rule 4 (offline-first) — shipping a
TCAD-dependent class in v1.3 would make the flagship promise
("offline-first") false for that class.

## D-2025-04 — Element taxonomy: string classes, not Swift enums

**Context.** Sidecars may introduce element classes; app releases are
infrequent.

**Choice.** `elementClass: String` with a documented constant set
(`analog-block`, `passive`, `rf-structure`, `device`) rather than a
Swift enum.

**Rationale.** Unknown classes degrade to `Reference`-behavior
(discovery-only, manual acceptance) instead than crashing decode. Same
pattern as v1.2 `CustomPart.kind` free-string (G11).

## D-2025-05 — Trust ladder: monotone status, rejection preserves audit

**Choice.** Status never regresses; `reject` records an
`AcceptanceDecision` but does not lower `status`. Illegal transitions
are typed errors, not silent clamps.

**Rationale.** Auditability — a rejected-then-fixed candidate's history
is evidence; silent demotion would hide failed oracle runs that inform
backend quality.

## D-2025-06 — Auto-accept: opt-in per class, never default

**Choice.** `defaultPolicy: .manual` for every class. Auto-accept
requires explicit per-class user enable, is versioned, and every
auto-decision records `decidedBy: .policy` + policy version.

**Rationale.** Ground rule 2 (proposal-before-commit) — automation may
*propose* acceptance criteria but the acceptance act stays visible.
Silent auto-accept would make the trust ladder decorative.

## D-2025-07 — Sidecar I/O: JSON over stdio, probed at launch

**Choice.** All 5 Sidecar-disposition repos integrate as optional local
processes speaking line-delimited JSON on stdin/stdout; `isAvailable()`
probes binary + weights at launch; unavailability silently selects
`template-local`.

**Rationale.** License boundary (ground rule 5) — sidecars never link
into the binary; absence is a tested first-class state, matching the
ngspice/freerouting/kicad-cli optional-integration pattern already in
the codebase.

## D-2025-08 — S-parameter format: Touchstone 2.0 only

**Choice.** `.s2p`/`.sNp`, 50 Ω reference unless `[Reference]` differs,
port order = `topology.ports` order, grounds implicit.

**Rationale.** Touchstone is the only S-param format with universal
tool support (ngspice, scikit-rf, QUCS). Single-format scope keeps the
parser small and testable; other formats are a v1.4 import concern.

## D-2025-09 — Unverifiable repos default to Reference

**Choice.** hwlib-data, dz_parts/ecadlib, SFgen/SFnet, ARCS,
genRF-circuit-diffuser, Princeton pipeline, AgenticTCAD, PKP, TACS-RF —
all classified **Reference** because identity or license could not be
verified (per ground rule 6).

**Rationale.** Conservative default; open questions logged in
`REPO-DISPOSITION.md` for v1.4 re-verification if any become
load-bearing.
