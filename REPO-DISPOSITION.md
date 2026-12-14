# REPO-DISPOSITION — SiliconStudio v1.3 (Element Discovery & Synthesis)

**Verified:** 2025-… via GitHub API (`gh api repos/<owner>/<repo>`) and web
search, per-repo license field. Dispositions:

- **Reference** — read for concepts/schemas only; no code, weights, or data
  linked into the app or shipped as a dependency.
- **Sidecar** — external process/binary we may invoke over CLI/local IPC;
  license permits use, but it never links into the Swift binary.
- **Linkable** — code/data may be vendored or linked (none assigned in v1.3;
  every candidate carries model-weight or heavyweight-runtime caveats).

Unverifiable license ⇒ **Reference only** (per spec ground rule 6).

| Repo | Purpose | License (verified) | Disposition | What we adopt | Risks |
|---|---|---|---|---|---|
| `MacAnalog/spicexplorer-release` | Analog-DB: topology + testbench + machine-readable datasheet substrate | `NOASSERTION` (GitHub could not classify; repo ships release artifacts, license text ambiguous) | **Reference** | Schema *shape* for element records (topology graph + testbench + datasheet triple); query-grammar ideas | License unclear → cannot vendor data or code; open question: obtain written clarification before any data reuse |
| `hwlib-data` | Offline component/board/module catalog (SQLite) | **Repo not found** on GitHub; name unverifiable | **Reference** | Concept only: offline-first catalog keyed by MPN with provenance fields | May be private/moved/renamed; re-verify before v1.4 |
| `dz_parts` / `ecadlib` | Parts librarian; provenance, BOM, 3D models | **Not found** (`boringhex-top/OpenECADLib` is an unrelated Chinese ECAD lib; `dz_parts` matches are phone-parts spam) | **Reference** | Concept only: provenance/BOM join model | Identity unverifiable; treat as research pointer, not a dependency |
| `SFgen` / `SFnet` | Image/datasheet → symbol + footprint generation (arXiv 2607.19767; claims 86% symbol / 80% footprint accuracy on 1k-part dataset) | **No public repo found** — paper only | **Reference** | Pipeline pattern for E2: datasheet→image-classify→ICL-template→generate→verify; per-field confidence reporting | No runnable code; accuracy claims unverified; MLLM backend required (online) |
| `xz-group/AnalogGenie` | Generative analog topology discovery | **MIT** (verified) | **Sidecar** | Backend adapter target for E3: spec→topology candidates over local IPC | Model weights availability unverified; PyTorch/GPU runtime heavy; treat as optional upgrade over template backend |
| `ACADLab/RL-AmpSyn` | RL spec→op-amp topology; SpecSet-OpAmp benchmark | **MIT** (verified) | **Sidecar** | SpecSet-OpAmp benchmark cases as E3 acceptance fixtures | 1★ repo, minimal validation; RL training infra heavy — benchmark reuse only |
| `tusharpathaknyu/ARCS` | Autoregressive full-design (topology + values) synthesis | **No license detected** (`license: null`) | **Reference** | Tokenization idea: circuit-as-token-sequence for candidate ranking | No license → cannot sidecar its weights/code; GRPO dependency chain heavy |
| `CjLiu-NJU/DiffCkt` | Diffusion-based circuit structure + parameter generation | **MIT** (verified) | **Sidecar** | Candidate-diversity backend for E3 (diffusion sampling = seeded candidate sets) | Model weights/checkpoints availability unverified; diffusion inference cost vs. template backend |
| `nunocclourenco/pacosyt` (PACOSYT) | Passive (inductor/transformer) synthesis → S-parameters | **MIT** (verified) | **Sidecar** | E4 inductor/transformer path: geometry→S-param surrogate pattern | Surrogate models are EM-fitted; without EM oracle (E6) outputs are unverified — gated behind oracle |
| `UMN-EDA/COmPOSER` | RF/mmWave design automation incl. inverse-designed passives | **BSD-3-Clause** (verified) | **Sidecar** | E4 RF structure patterns: k-NN inverse search over geometry manifolds, dataset column conventions (`spiral_ind_data.csv` etc.) | EM model artifacts (`.pkl`) not committed — must be retrained locally; Python ML stack heavy; mmWave scope exceeds SiliconStudio's board-level needs |
| `danieleschmidt/genRF-circuit-diffuser` | Diffusion + SPICE for RF topologies/params | **No license detected** | **Reference** | Concept: diffusion prior + SPICE oracle loop | Unlicensed → reference only |
| Princeton inverse-design pipeline | Surrogate-assisted RFIC passive inverse design (IHP SG13G2) | **No public repo found** (publication/pipeline description only) | **Reference** | Methodology: surrogate-assisted inverse design → geometry proposals | IHP SG13G2 PDK is restricted; cannot reproduce; methodology reference only |
| `AgenticTCAD` (arXiv 2512.23742, Guangxi Fan et al.) | LLM-driven TCAD codegen + device optimization | **No public repo found**; related `guangxifan/llm4tcad_flow` is **MIT** | **Reference** (AgenticTCAD) / **Reference** (llm4tcad_flow — MIT but TCAD-scope only) | E5 concept only: NL→SDE/SDevice→sim→optimize loop; llm4tcad_flow baselines as future test fixtures | Requires commercial TCAD (Sentaurus) — cannot be offline-first in v1.3; E5 stays roadmap |
| `PKP` (GAA compact models + PDK) | Device-level reasoning for new transistor tech | **Not found** on GitHub under this name | **Reference** | Concept: compact-model-backed device element class | Unverifiable identity/license |
| `vlsi-nanocomputing/The-OpenSource-MolPDK` | Open PDK for molecular field-coupled nanocomputing | **MIT** (verified) | **Reference** | Existence proof that non-silicon device PDKs can be open | Device physics domain mismatch with silicon PCB scope; roadmap relevance only |
| C-PIC Open Platform (`cornerstone-uos/cornerstone-pdk`, `gdsfactory/cspdk`) | Silicon-photonics PDKs/components | `cornerstone-pdk`: **no license**; `cspdk`: **MIT** (verified) | **Reference** | Photonic element class schema ideas (S-parameter component libraries, PDK versioning) | Photonics ≠ electronics; requires EM/photonic oracle — roadmap v1.4+ only |
| `TACS-RF` | LLM coding agent driving commercial EDA (Virtuoso/Spectre/EMX/HFSS) | **Not found** on GitHub | **Reference** | Pattern: pluggable oracle driver behind user-supplied licenses | Commercial-tool dependency; cannot be specified as a dependency — oracle-driver *interface* only |

## Summary

| Disposition | Count | Repos |
|---|---|---|
| Sidecar | 5 | AnalogGenie, RL-AmpSyn, DiffCkt, PACOSYT, COmPOSER |
| Reference | 13 | everything else (incl. all unverifiable) |
| Linkable | 0 | — |

**License-boundary rules for v1.3 implementation:**

1. Sidecar repos are invoked only as optional local processes; absence degrades
   to the offline template backend — never a hard dependency.
2. No copyleft/unlicensed code, weights, datasets, or PDK files are vendored
   into the app bundle or repository.
3. Any repo marked Reference contributes *concepts and schemas* to the spec
   text only; implementers must not copy code or data from them.
4. Open questions carried forward: spicexplorer-release license clarity;
   hwlib-data / dz_parts / ecadlib / PKP / TACS-RF / Princeton pipeline
   identities — re-verify at v1.4 planning if any become load-bearing.
