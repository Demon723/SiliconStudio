# RESEARCH-DISPOSITION — SiliconStudio v1.4 (Evidence-Gated Intelligence & Element Engineering)

**Verified:** via GitHub API (`gh api repos/<owner>/<repo>` / `search/repositories`)
and web search, per-source license field. Dispositions:

- **Reference** — concepts/schemas/benchmarks read only; no code, weights, or
  data linked into the app or shipped as a dependency.
- **Sidecar** — external process/binary invoked over CLI or local IPC;
  license permits use, but it never links into the Swift binary.
- **Linkable** — code/data/schema may be vendored or adapted (schema-only
  adaptations still recorded here).

Unverifiable license ⇒ **Reference only**. Carried forward from
`REPO-DISPOSITION.md` (v1.3, already verified) — re-verified rows marked †.

---

## Part A — Intelligence architecture sources (new in v1.4)

| Source | Mechanism adopted | License (verified) | Disposition | What we adopt | Offline feasibility | Risks |
|---|---|---|---|---|---|---|
| AnalogAgent — `TheWind-upBird/Analogagent` †new | Training-free agentic analog design: LLM multi-agent loop over simulator calls | **MIT** (17★) | **Sidecar** | A2 supervisor/worker pattern for analog blocks; per-agent budget discipline | Partial — needs LLM; degrades to template path | 17★, minimal validation; weights/prompts unverified |
| StateTune (paper; `stateTune` repos are unrelated name collisions) | Typed, evidence-gated persistent optimization memory; memory-poisoning tests | **No repo found** — paper only | **Reference** | A1 memory schema: typed entries + provenance + poisoning/quarantine tests | Full (schema is offline) | Claims unverified; no runnable code |
| Self-Improvement Memory (research pattern) | Record why/expected/actual; retain failures as references | **No repo found** — pattern only | **Reference** | A1 `failure` kind + recorded-outcome fields | Full | Pattern-level only |
| DRCY (paper; no repo under this name) | Multi-agent pin-by-pin datasheet verification with consensus | **No repo found** — paper only | **Reference** | A4 semantic verifier: per-pin checklist + multi-run consensus mode | Offline mode is deterministic subgraph match (ours); LLM consensus is online-augment | Consensus thresholds unvalidated |
| PCBSchemaGen — `Sthyao/PCBSchemaGen`, `HZou9/PCBSchemaGen_v2` †new | Datasheet-derived knowledge graph + subgraph isomorphism | `Sthyao`: **no license**; `HZou9`: **NOASSERTION** | **Reference** | A3 graph schema (pin roles, limits, motifs, isolation) + isomorphism query pattern | Full (our graph is local SQLite/JSON) | License unclear → schema concepts only, no code/data |
| PCBgen (paper; `amartyatatspandey/Open_Forge` is the closest repo †new) | PCB knowledge graph + unified intermediate representation | `Open_Forge`: **NOASSERTION**; PCBgen paper: no repo | **Reference** | A3 unified IR idea: one graph serves verifier, exporter, and element library | Full | Open_Forge license ambiguous — provenance-GK concept only |
| IC-SELECT (paper; no repo found) | Categorized vector retrieval with query categorization | **No repo found** — paper only | **Reference** | A1/A3 retrieval: query → category → ranked facts with citations | Full (local embedding optional; keyword fallback) | Embedding model adds dependency; keyword path must meet floor |
| OmniSch / ElecThinker (papers; `Veatz/Final-Project-Submissions-ElecThinker` is unrelated †new) | Multimodal schematic understanding | **No usable repo** — course project only | **Reference** | `ingest schematic` confidence-threshold pattern (§3.2-adjacent) | Partial — vision model online; offline = heuristic parser | Accuracy claims unverified |
| AaLLM (paper; no repo found) | Tri-agent Designer/Critic/Evaluator loop with simulation-call budget | **No repo found** — paper only | **Reference** | A5 loop: critic = verifier+DRC+SI+mechanical; evaluator budgets sim calls | Full (budget logic is deterministic) | Budget defaults need fixture tuning |
| Knowledge-augmented PVT sizing (paper; `AnalogGym-Opt` repo is adjacent †new) | Retrieval proposes; simulator decides | `Computing-Intelligent-Decision-Team/AnalogGym-Opt`: **MIT** (6★); paper itself: no repo | **Reference** (paper) / **Sidecar** (AnalogGym-Opt, benchmark only) | A5 "engines decide" boundary; AnalogGym-Opt as sizing-fixture source | Full for the boundary rule; benchmark reuse offline | 6★ repo, GRPO infra heavy — fixtures only |
| HPE/NC State SI/PI flow (industrial flow description; no repo) | Light-coupled supervisor + specialists | **N/A — not open source** | **Reference** | A2 light-coupling rule: supervisor→workers only, never worker→worker | Full (architectural rule) | Proprietary flow; adopt pattern only |
| Siemens Fuse EDA (commercial product; no repo) | Hierarchical planning; context-saturation mitigation | **N/A — commercial** | **Reference** | A2 context-budget ceilings + handoff/compaction recovery | Full (rule is offline) | Vendor claims unverified |
| Synopsys AgentEngineer (commercial product; no repo) | Long-horizon domain agents on shared memory | **N/A — commercial** | **Reference** | A1/A2 shared-memory + long-horizon task pattern | Full | Vendor claims unverified |
| Werkon (paper; `bhaskar-mohan-dev/werkon` unrelated †new) | Contract-based stages; invalidation propagation | **No usable repo** | **Reference** | T2 invalidation: upstream-evidence-change → dependent-approval staleness | Full | Invalidation semantics must be defined by us |
| `asaradev/icarus-memory-infra` †new (found during verification) | Agent memory infra: provenance, rollback, lifecycle/supersession | **MIT** (289★) | **Linkable** (schema only) | A1 persistence schema: provenance fields, supersession, lifecycle states | Full | Infra code not adopted — schema concepts only |
| `joshuaswarren/remnic` †new | Scoped memory, provenance-aware context | **MIT** (251★) | **Reference** | A1 scope axis (project/class/user) validation | Full | Concept only |
| `eelab-dev/EEschematic` †new | Multimodal-LLM agent for analog schematic generation | **MIT** (39★) | **Sidecar** | E2-adjacent: schematic→netlist ingestion backend option | Partial — needs VLM; offline = heuristic parser | 39★, accuracy unverified |
| `atopile/atopile` †new | Circuit-board-as-code language + compiler → KiCad | **MIT** (4.2k★) | **Sidecar** | Element export path: generated element → .ato/KiCad symbol+footprint | Full (compiler is local, open) | Large dependency; adopt only if E8 export gap demands it |
| `Shaurya-Sethi/circuitron` †new | Agentic PCB design accelerator | **MIT** (132★) | **Sidecar** | A2 worker-pipeline reference implementation | Partial | 132★, early-stage; pattern reference more than dependency |
| `mfranzon/circuitiny` †new | Local-first AI-assisted circuit design | **MIT** (56★) | **Sidecar** | Local-first UX patterns for element review | Full | Small project; pattern only |
| `amartyatatspandey/Open_Forge` †new | Provenance-grounded PCB knowledge graph | **NOASSERTION** | **Reference** | A3 provenance-per-fact schema validation | Full | License ambiguous — concept only |
| `cascode-ai/analog-canvas` †new | Circuit design assets, SPICE fixtures, auditable agent workflow | **AGPL-3.0** | **Reference** | SPICE fixture formats; audit-trail pattern | Full | AGPL copyleft — no code/data vendored |
| `LAD021/ci2n_datasets` †new | Image2Net schematic-image→netlist datasets | **Apache-2.0** (11★) | **Linkable** (fixtures only) | A4/E2 fixture set for semantic-verifier + ingestion tests | Full | Dataset size; subset vendored as test fixtures |
| `Computing-Intelligent-Decision-Team/AnalogGym-Opt` †new | GRPO multi-objective analog sizing on ngspice benchmarks | **MIT** (6★) | **Sidecar** (benchmarks only) | Sizing fixture decks for A5 loop tests | Full | Training infra out of scope |

## Part B — Element-synthesis sources (carried from v1.3, unchanged)

Full verification in `REPO-DISPOSITION.md`. Summary: **5 Sidecar**
(AnalogGenie MIT, RL-AmpSyn MIT, DiffCkt MIT, PACOSYT MIT, COmPOSER BSD-3),
**13 Reference**, **0 Linkable** (code). v1.4 adds no new element backend
dependencies; element classes, contracts, and trust ladder are unchanged
from v1.3 §E1–E8 and are cross-referenced, not re-specified.

## Summary

| Disposition | Count (v1.4 sources) | Items |
|---|---|---|
| Sidecar | 7 | AnalogAgent, EEschematic, atopile, circuitron, circuitiny, AnalogGym-Opt, +5 carried (AnalogGenie, RL-AmpSyn, DiffCkt, PACOSYT, COmPOSER) |
| Linkable | 2 | icarus-memory-infra (schema), ci2n_datasets (fixtures) |
| Reference | 19 | all papers without repos, all unverifiable/unlicensed, all commercial |

**License-boundary rules (v1.4, extends v1.3):**

1. Sidecars are optional local processes; absence degrades to the offline
   path — never a hard dependency.
2. No copyleft (AGPL/GPL) or unlicensed code, weights, datasets, or PDK
   files are vendored into the app bundle or repository.
3. Reference sources contribute concepts/schemas to spec text only.
4. Linkable items are schema/fixture adaptations only — no runtime code
   linking for `icarus-memory-infra`; `ci2n_datasets` subsets vendored
   solely as test fixtures with attribution.
5. Open questions: AnalogAgent/AnalogGym-Opt weight+fixture availability;
   EEschematic accuracy; `Open_Forge`/`PCBSchemaGen` license clarity —
   re-verify before any v1.5 dependency.
