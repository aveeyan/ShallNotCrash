# ShallNotCrash — Repository Restructure Plan (2026-12-08)

Status: **proposed, not started.** No files have been moved.
Inputs: `docs/revamp_2026DEC08.md` (audit), `README.md`, `Dockerfile`, `compose.yaml`, `.env.example`, `pyproject.toml`, `requirements*.txt`, and the existing graphify output in `graphify-out/`.

> Note: the audit predates the current README/Docker/env work. Its "no README / no Docker / no env sample" findings are already superseded; the code and safety findings are not.

---

## 1. Verdict

**Do not rewrite from scratch. Restructure the repository in place, delete the dead subsystems, and fix behaviour behind tests.**

Reasons:

- The graph shows **no import cycles** (0 detected), so the code can be moved incrementally in dependency order. A big-bang rewrite would discard a working — if flawed — structure and re-create the same boundary bugs.
- The audit's severe findings are logic defects (altitude dropped at the API, terrain sentinel handling, site width widening, unit confusion, broken imports), not consequences of folder names. They need tests, not greenfield code.
- There is no test net to prove a rewrite equivalent. The one asset worth preserving is the domain logic and the data pipeline.
- What *should* be rebuilt from scratch: repo hygiene, packaging, configuration, contracts, tests, docs, and the dead parallel stacks.

One decision dominates the plan: **keep or drop the ML emergency classifier.** If it is not a real product requirement, deleting it removes `scipy`, `scikit-learn`, `joblib`, the 17 MB artifact, the synthetic-data pipeline, and roughly half of the emergency module's complexity. That is the largest available simplification.

---

## 2. What graphify says about the current tree

Source: `graphify-out/GRAPH_REPORT.md` and `graphify-out/graph.json`, built 2026-12-08.

- Corpus: **140 files, ~68,782 words**.
- Graph: **1,269 nodes, 2,888 edges, 67 communities** (40 shown, 27 thin).
- Extraction: 90% EXTRACTED, 10% INFERRED, 0% AMBIGUOUS.
- **Import cycles: none.**
- God nodes (most connected): `AircraftState` (45), `LandingSiteFinder` (34), `FGProps` (31), `FGConnection` (30), `PathPlanner` (29), `C172PConstants` (28), `Waypoint` (28), `LandingSite` (27), `TelnetProtocol` (24), `TerrainAnalyzer` (23).
- Cross-community bridges: `TelnetProtocol`, `TerrainAnalyzer`, `CorrelationAnalyzer`.
- Weak/fragmented communities: `Flask App Routes` (cohesion 0.056), `Leaflet JS Vendor` (0.054), plus many thin pattern-recognition communities.
- Duplicate/dead clusters visible in the graph: multiple `PatternRecognizer`/`PatternResult` communities, `Autopilot Coordinates` alongside path-planner coordinates, `Legacy HUD Copy`, `Legacy Map Dashboard`, `Mission Map HTML`, `Pattern Recognition Utils/Extras/Factory/Alt`.

Implications:

1. **Consolidate the god nodes first.** `AircraftState`, `Waypoint`, `LandingSite`, `C172PConstants`, `FGProps` and `FGConnection` are the contracts everything depends on. One definition each, one unit convention each.
2. **Move leaves before hubs.** Because there are no cycles, move `constants`/`units`/`domain` first, then boundaries (`telemetry`, `aircraft`), then services (`planning`, `emergency`), then `web`.
3. **67 communities for 140 files is fragmentation, not architecture.** The target is roughly one community per package (6–8), not 67.
4. **The graph confirms the duplicate implementations** the audit found: pattern recognition exists in several near-identical clusters, and coordinate math exists twice. These are deletions, not merges.

---

## 3. Target structure

Keep the import package name `shallnotcrash`; reorganise inside it. Six domain packages plus tests.

```text
shallnotcrash/
  __init__.py
  config.py                 # env vars, paths, data dir, one aircraft profile
  domain/
    __init__.py
    models.py               # Waypoint, FlightPath, AircraftState, LandingSite, SearchResult, Runway
    units.py                # ft/m/NM/kts/GPH/psi/degF conversions; one convention
    limits.py               # single source of C172P limits and emergency thresholds
    health.py               # SensorReading, SensorHealth, fault-vs-failure states
  telemetry/
    __init__.py
    fg_client.py            # one FlightGear client: connect, get, set, close
    protocol.py             # telnet framing/parsing, ack handling
    loop.py                 # poller + snapshot fan-out; no Flask globals
    packet.py               # canonical telemetry packet schema
  aircraft/
    __init__.py
    c172p.py                # aircraft facade
    systems/
      engine.py
      fuel.py
      flight.py
  emergency/
    __init__.py
    anomalies.py            # phase-aware anomaly detection
    patterns.py             # pattern recognition / rules / optional ML
    service.py              # coordinator, per-flight state, no singletons
    ml/                     # optional; training code kept out of runtime import path
  planning/
    __init__.py
    sites/
      __init__.py
      search.py             # LandingSiteFinder
      apt.py                # apt.dat loader
      osm.py                # Overpass/OSM ingestion
      terrain.py            # DEM + obstacle/civilian indexes
      scoring.py            # one scoring implementation
    path.py                 # path generation, descent profile, touchdown
    guidance.py             # guidance + autopilot, one coordinates module
    coordinates.py          # the only coordinate math module
  web/
    __init__.py
    app.py                  # create_app(), wiring, startup/shutdown
    api.py                  # /position /guidance /plan_path /sites /launch_fg
    templates/
    static/
  cli.py                    # run-hud, search-sites, build-cache, train
tests/
  unit/
  integration/
  fixtures/
docs/
scripts/
  download_data.py          # PBF/DEM/model fetch + checksums
examples/                   # 5-6 runnable tutorials, not 30 scripts
data/                       # gitignored runtime data
models/                     # gitignored release artifact
```

Repo root stays small:

```text
app.py                      # 5-line launcher: from shallnotcrash.web.app import main
pyproject.toml
README.md
LICENSE
CHANGELOG.md
CONTRIBUTING.md
SECURITY.md
.env.example
Dockerfile
compose.yaml
.gitignore
.dockerignore
```

Removed top-level packages: `helpers/`, `autopilot/`, `random_flight/`, `constants/`, `notebook/` (training moves to `emergency/ml/` or is deleted), `emergency/utilities/`.

---

## 4. Module mapping

| Current | Target | Action |
| --- | --- | --- |
| `app.py` routes | `web/app.py`, `web/api.py` | Split; app factory; services injected; locks and snapshot fan-out |
| `templates/`, `static/` | `web/templates/`, `web/static/` | Move; delete `hud copy.html`, `map.html` |
| `helpers/flightgear.py` | `telemetry/loop.py` + `telemetry/fg_client.py` | Merge; remove double model load; add sensor health |
| `helpers/map_helpers.py` | `planning/sites/osm.py` or `web/` | Move only if used; otherwise delete |
| `fg_interface/core.py`, `protocols/telnet.py` | `telemetry/fg_client.py`, `protocol.py` | Merge into one abstraction; delete unused `FGConnection` path |
| `constants/connection.py`, `constants/flightgear.py` | `config.py`, `telemetry/fg_client.py`, `domain/limits.py` | Split by purpose; one source of truth |
| `airplane/core.py`, `systems/*`, `constants.py` | `aircraft/c172p.py`, `aircraft/systems/*`, `domain/limits.py` | Move; unify error contracts and limits |
| `emergency/analyzers/*` | `emergency/anomalies.py`, `patterns.py` | Move; fix imports/enums; per-flight state |
| `emergency/core.py` | `emergency/service.py` | Rewrite the wiring; delete global singletons |
| `emergency/synthetic_data.py`, `training*.py`, `evaluate_model.py` | `emergency/ml/` | Keep only if ML stays; otherwise delete |
| `emergency/utilities/**` | — | **Delete** (parallel dead stack) |
| `landing_site/core.py` | `planning/sites/search.py` | Move; return a single result object, not a tuple |
| `landing_site/{apt_dat_loader,osm_data_handler,terrain_analyzer}.py` | `planning/sites/{apt,osm,terrain}.py` | Move; fix safety bugs |
| `landing_site/utils/calculations.py` | `planning/sites/scoring.py` | Move; one scoring implementation |
| `landing_site/utils/constants.py` | `domain/limits.py` / `planning/sites/scoring.py` | Delete unused constants |
| `landing_site/data_models.py` | `domain/models.py` | Merge with the other models |
| `path_planner/core.py` | `planning/path.py` | Move; fix fallback/safety report |
| `path_planner/utils/{calculations,coordinates,smoothing,touchdown}.py` | `planning/{path,coordinates}.py` | Consolidate; one coordinate module |
| `path_planner/utils/cost_functions.py` | — | **Delete** (undefined constants, no A*) |
| `path_planner/visualization/*` | `scripts/` or delete | Keep only if used; remove stubs |
| `autopilot/{core,guidance,data_models}.py` | `planning/guidance.py` | Merge; one model set; actual actuation or label experimental |
| `autopilot/utils/coordinates.py`, `visualization/panel.py` | `planning/coordinates.py`, `scripts/` | Delete duplicate; keep debug tool only if used |
| `random_flight/**` | `tests/fixtures/` or delete | Keep only if used by tests/examples |
| `notebook/**` | `emergency/ml/` or delete | Remove outputs/checkpoints from git |
| `examples/E*.py` | `examples/` | Reduce to 5–6 runnable tutorials |
| root `test_*.py` | `tests/integration/` | Rewrite as pytest tests or delete |
| `generate_sites_cache.py`, `run_search.py` | `shallnotcrash/cli.py` | Convert to CLI subcommands |

---

## 5. Refactor rules

1. **One concern per commit.** Structural commits are pure moves (`git mv`); behaviour fixes get separate commits.
2. **No big-bang.** New package alongside old, subsystem by subsystem; delete the old tree only when the smoke/contract tests are green.
3. **Temporary shims are allowed, permanent re-exports are not.** Add a shim only to keep an in-progress branch importable; delete it when the last caller moves.
4. **Keep git history.** Branch `restructure`, tag `pre-restructure` before starting. No orphan history.
5. **Delete rather than preserve "for later".** The graph already identifies the dead clusters.
6. **No new frameworks.** No DI container, no microservices, no plugin system, no async rewrite. Plain packages, one process, one Flask app.
7. **Units are explicit.** Every public field/function carries its unit (`_ft`, `_m`, `_nm`, `_kts`, `_gph`, `_psi`, `_degf`) or converts at the boundary.
8. **No behaviour change in Phase 3–4.** Safety fixes belong to Phase 5.

---

## 6. Phases

Estimates assume one developer, part-time; structural work is cheap, semantics and tests are expensive.

### Phase 0 — Baseline and freeze (0.5 day)

Tasks:

- Commit or stash the current dirty tree (7 modified, 8 untracked, including this plan and the audit).
- Create branch `restructure`; tag `pre-restructure`.
- Record the current endpoint contract (`/position`, `/guidance`, `/plan_path`, `/sites`, `/launch_fg`) and one captured telemetry packet.
- Add a smoke test that imports `app`, every package, and starts the Flask test client.
- Fix only the four blockers: `alt_ft=0` in `/plan_path`, `PATTERN_RECOGNIZER` import, `UNKNOWN_EMERGENCY`, `find_sites` unpacking.

Exit criteria: clean tree, app starts, smoke test green, blockers closed.

### Phase 1 — Purge (0.5 day)

Tasks:

- `git rm` generated/tracked artefacts: `__pycache__`, `.pyc`, `.cache.sqlite`, all `osm_cache.sqlite`, `sites_cache*.json`, PBF/rasters/tarballs, `models/*.joblib`, notebook outputs/checkpoints, `confusion_matrix.png`, generated mission maps, `graphify-out/`, `* copy*.py`, `hud copy.html`.
- Replace `.gitignore` with coverage for `.venv/`, `__pycache__/`, `*.py[cod]`, `.pytest_cache/`, `.ruff_cache/`, `data/`, `models/*.joblib`, `cache/`, `*.sqlite`, `graphify-out/`, `.env`, `.ipynb_checkpoints/`.
- Add `scripts/download_data.py` with URLs + SHA-256 for the PBF, DEM and model.
- Move the existing graphify run out of version control or ignore it deliberately.

Exit criteria: tracked repo under ~5 MB; `git status` clean; app still runs with downloaded data.

### Phase 2 — Packaging and gates (0.5–1 day)

Tasks:

- Fix `pyproject.toml`: runtime dependencies, dev extras, `requires-python`, explicit `[tool.setuptools.packages.find] include = ["shallnotcrash*"]`, package-data for templates/static, CLI entry points.
- Keep `requirements.txt` pinned; move pandas/seaborn/pytest to dev extras.
- Add `ruff` and minimal pytest configuration.
- Add CI: install, import smoke, pytest, ruff.
- Add `LICENSE`, `CONTRIBUTING.md`, `SECURITY.md`, `CHANGELOG.md`.
- Update README with architecture, quickstart, data setup, and a clear **not flight-certified** disclaimer.

Exit criteria: `pip install -e .` in a clean venv; `pytest` runs; CI green.

### Phase 3 — Consolidate contracts (1–2 days)

Behaviour-preserving, following the graph's god nodes:

- `domain/models.py`: one `Waypoint`, `FlightPath`, `AircraftState`, `LandingSite`, `SearchResult`, `Runway`; delete both `data_models.py`.
- `domain/units.py`: one conversion module; remove the metres-vs-NM duplicate; add tests for every conversion.
- `domain/limits.py`: one C172P profile; delete the three conflicting threshold sets; make `EmergencyThresholds` reference it.
- `telemetry/fg_client.py`: one client; delete unused `FGConnection`; add framing fallback and sensor-health status.
- `planning/coordinates.py`: one coordinate implementation; fix unit signatures and docstrings.

Exit criteria: no duplicated model/coordinate/limit definitions; conversion and limit tests exist.

### Phase 4 — Strangler move (2–3 days)

Move in dependency order, one subsystem per commit:

1. `domain/` → `config.py`
2. `telemetry/` (from `fg_interface`, `helpers`, `constants/connection.py`)
3. `aircraft/` (from `airplane`)
4. `planning/sites/` (from `landing_site`)
5. `planning/{path,guidance}.py` (from `path_planner`, `autopilot`)
6. `emergency/` (from `emergency`, minus `utilities`)
7. `web/` (from `app.py`, templates, static)
8. `cli.py` (from `run_search.py`, `generate_sites_cache.py`)

Web layer becomes `create_app()` with services passed in. Telemetry becomes a snapshot or per-client queues; no module-level thread or global mutable dict. Add graceful shutdown.

Exit criteria: app runs from the new layout; old directories deleted; endpoint contract tests green; no import cycles.

### Phase 5 — Behaviour and safety (1–2 weeks)

Only now change semantics. Close every A-item with a regression test:

- altitude propagation and guidance pitch;
- emergency import/enum and error handling;
- unknown-terrain scoring and DEM nodata;
- polygon/corridor obstacle checks, tag values not keys;
- reject narrow features instead of widening;
- honest fallback safety report;
- elevation `None` handling;
- sensor-health/fault-vs-failure;
- path terrain/obstacle validation;
- runway length/slope/surface/stopping-distance checks.

Decide the ML fork. If kept: retrain on real or physically simulated data, add a model card, checksum, class-order test, and a safe loader. If dropped: ship rules-only and label the feature experimental.

Exit criteria: every A-item has a regression test; replay test passes; docs state limitations.

### Phase 6 — Docs and examples (2–3 days)

Tasks:

- Replace 30 drifting examples with 5–6 runnable tutorials: connect, monitor, find site, plan, guide, train.
- Add architecture/data-flow diagrams.
- Add `docs/ARCHITECTURE.md`, `docs/DATA.md`, `docs/SAFETY.md`.
- Link the audit and this plan from README.
- Record a short "known limitations" section in the README.

Exit criteria: every example runs in CI (or is explicitly marked manual); docs match the tree.

---

## 7. First commits

```text
chore: commit current WIP and tag pre-restructure
chore: remove generated artefacts and add data downloader
build: fix packaging, pin runtime deps, add ruff/pytest/CI
test: add import smoke test and API contract tests
refactor(domain): unify models, units and limits
refactor(telemetry): one FlightGear client with sensor health
refactor(web): app factory and telemetry fan-out
refactor(planning): merge path/guidance/coordinates
refactor(emergency): remove utilities, fix imports and per-flight state
docs: rewrite README and examples
```

Behaviour fixes follow as separate commits, one A-item each.

---

## 8. Delete list

Delete outright; do not port:

- `shallnotcrash/emergency/utilities/**` — parallel pattern-recognition stack, broken imports.
- `shallnotcrash/emergency/analyzers/pattern_recognizer copy*.py` — stale duplicates.
- `shallnotcrash/path_planner/utils/cost_functions.py` — references undefined constants, no A*.
- `shallnotcrash/path_planner/visualization/flightgear.py` — stubs.
- `shallnotcrash/autopilot/utils/coordinates.py` — duplicate with conflicting units.
- `SiteConstants`, `AutopilotConstants`, `Runway` if unused after the move.
- `templates/hud copy.html`, `templates/map.html`.
- `confusion_matrix.png`, generated mission maps, notebook checkpoints, all `* copy*` files.
- `random_flight/` unless a test needs it.
- `notebook/` unless training stays.

---

## 9. Metrics and definition of done

Track before/after:

| Metric | Now | Target |
| --- | --- | --- |
| Tracked repo size | ~198 MB | < 5 MB |
| Top-level Python packages | 9 | 6 |
| Duplicate `Waypoint`/`AircraftState` definitions | 2 each | 1 each |
| Duplicate coordinate modules | 2 | 1 |
| Import cycles | 0 | 0 |
| Communities in graphify | 67 | ~6–10 |
| Tests covering app/planning/guidance | 0 | core paths + A-regressions |
| A-items open | 21 | 0 |
| README/docs | minimal | install, architecture, data, safety, limitations |

Done when: install is reproducible, CI green, app runs from the new tree, A-items are covered by tests, dead subsystems are gone, and the README honestly states what the system is and is not.

---

## 10. Risks and mitigations

| Risk | Mitigation |
| --- | --- |
| No test net; refactor breaks behaviour | Phase 0 smoke/contract tests; replay captured telemetry; one subsystem per commit |
| Uncommitted user work is lost during moves | Commit/tag before Phase 1; use a branch |
| Hidden dynamic imports/paths (e.g. `E073`) | Grep every old path before deletion; keep `examples/` out of CI until fixed |
| Model class-order mismatch survives the move | Decide ML fork in Phase 3; add class-order test if kept |
| Scope creep into an algorithm rewrite | Behaviour changes only in Phase 5; structural commits are pure moves |
| Data licensing/redistribution (OSM ODbL, DEM) | Document licences and attribution; keep data out of git |
| Total effort balloons | Stop after Phase 2 with a usable repo; phases 3–5 can ship independently |

---

## 11. Non-goals

- No microservices, message broker or async rewrite.
- No UI redesign in this plan; only split templates into `web/`.
- No algorithm rewrite in Phases 3–4.
- No git history rewrite.
- No new dependency unless it replaces an existing one.

---

## 12. Immediate next actions

1. Commit the current dirty tree and tag `pre-restructure`.
2. Run Phase 0 smoke test and close the four blockers.
3. Execute Phase 1 (purge + `.gitignore` + data downloader).
4. Decide the ML keep/drop question before Phase 3.
5. Start Phase 2 packaging, then move `domain/` first.

