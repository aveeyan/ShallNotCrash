# ShallNotCrash — Codebase Revamp Audit (2026-12-08)

Scope: full static inspection of the tree, excluding binary/large data files. `python -m compileall` passes. The test suite could **not** be executed here: pytest, scipy, joblib and rasterio are not installed, so runtime failures are inferred from imports, grep and code paths.

Severity: **A** = unsafe command, crash, false all-clear, or unusable path. **B** = false alarms, races, broken features, missing foundations. **C** = maintainability and dead weight. **D** = polish and hygiene.

---

## A — Critical (safety, correctness, unusable paths)

1. **Guidance always commands a dive.** `app.py /plan_path` rebuilds waypoints as `Waypoint(lat=p[0], lon=p[1], alt_ft=0, airspeed_kts=0)` — altitude is thrown away. `/guidance` then sees desired altitude `0`, so vertical error = current altitude and `pitch_command` clamps to `-10` (max nose-down). Every planned approach drives the aircraft into the ground.
2. **`shallnotcrash.emergency.core` is unimportable.** It imports `PATTERN_RECOGNIZER`, which exists only in `pattern_recognizer copy 2.py`, not in the live module. The emergency subsystem cannot start; `test_model.py` / `test_emergency.py` inherit this.
3. **Error handler references a deleted enum member.** `core.py` uses `EmergencyPattern.UNKNOWN_EMERGENCY`; the current enum has `LOSS_OF_CONTROL=7`. Any error inside detection raises `AttributeError`, hiding the original fault. It also passes `confidence=0`, not a valid `PatternConfidence`.
4. **Any narrow feature becomes an 8 m runway.** `landing_site/core.py`: `if width_m < min_width: width_m = min_width` silently widens a footpath/track to the minimum strip width instead of rejecting it. Combine with PCA width noise and you can "land" on a hiking trail.
5. **Unknown terrain is scored as the safest terrain.** `TerrainAnalyzer._get_terrain_slope` returns `(score=100, slope=0.0)` when no DEM exists; real read errors return `(0, 99)`. Missing data yields "perfectly flat and safe".
6. **Obstacles are only checked within 200 m of the site centre.** `analyze_site` ignores `polygon_coords`, so a building, tower or tree midway down a 3 km runway is invisible. Nothing checks the approach/departure corridor either.
7. **Obstacle detection checks tag keys, not values.** `_build_spatial_index` does `'tower' in tags`, so only `building=*` elements are indexed. `man_made=tower`, `power=tower`, `natural=tree`, masts and wires are missed.
8. **DEM nodata handling is wrong.** `get_elevation_m` rejects only values `<= -1000`. Common nodata like `-32768`, `9999` and `NaN` pass through as real elevations.
9. **The fallback path lies about safety.** `_generate_fallback_path` builds `SafetyReport(is_safe=True, risk_level="HIGH", safety_score=50, obstacle_count=99, closest_civilian_distance_km=999)` and returns a straight line with no terrain or obstacle check. It reports "safe" with 99 obstacles.
10. **A missing site elevation becomes sea level.** `touchdown.py` does `elevation_m or 0`; a mountain strip with `elevation_m=None` gets a threshold at 0 ft, producing an impossible/threatening approach.
11. **A failed sensor is interpreted as an engine failure.** `helpers/flightgear.py get_prop` returns `fg.get(prop) or 0.0` with no success flag. A dropped read gives RPM 0, fuel flow 0, etc., and the emergency pipeline raises a real-looking alarm. No sensor-health state anywhere.
12. **Unit ambiguity in shared coordinate code.** `autopilot/utils/coordinates.get_destination_point` takes metres; `path_planner/utils/coordinates.get_destination_point` takes nautical miles but its wrapper/docstring claims metres and does no conversion. Same name, silent 1852× error. `calculate_max_turn_rate` also mixes feet and nautical miles; slope distance in `non_runway_finder` treats degrees × 111320 as metres.
13. **Model class order is likely mismatched.** The committed joblib was trained against an enum where index 7 = `UNKNOWN_EMERGENCY`; current code maps 7 = `LOSS_OF_CONTROL`. `EmergencyPattern(specialist_pred)` can throw or silently mislabel.
14. **The emergency model has no learnable signal.** `synthetic_data.py` implements perturbations for only `ENGINE_DEGRADATION` and `FUEL_LEAK` (explicit `# ... add similar logic ...`), gives every other label pure noise, and generates anomaly scores randomly (`gamma`/`normal`) independently of telemetry. It is trained and evaluated on synthetic data from the same generator — circular and invalid.
15. **Correlation thresholds are unreachable.** `correlation_analyzer` multiplies correlations by weights `1.5/1.2/1.0`, so `weighted_corr` can never approach the 0.85 threshold; `max(0, corr)` discards inverse correlations; `pearsonr` on constant series is suppressed. Critical correlations will never fire.
16. **No generated path is validated.** `terrain_analyzer` is passed around but never consulted during planning; no segment is checked for terrain clearance, obstacles, descent gradient or climb performance.
17. **Hard geometry crashes.** `is_point_in_polygon` can use `x_intersection` before assignment (`UnboundLocalError` when `p1_lat==p2_lat` and lons differ). `get_line_intersection` calls `math.acos` on possibly out-of-domain input (`ValueError`) with exact `== 0` float comparisons.
18. **`run_search.py` cannot run.** `find_sites` returns `(SearchResults, TerrainAnalyzer)`, but `run_search.py` does `runway_results = finder.find_sites(...)` then `runway_results.landing_sites` → `AttributeError`. Only `generate_sites_cache.py` unpacks correctly.
19. **Guidance gains are dangerously aggressive.** `calculate_guidance_commands` uses 25°/15° of heading error plus 25° per 0.1 NM cross-track (≈250°/NM) and clamps hard; `find_active_segment` follows the nearest waypoint instead of projecting onto the path, so it can skip a segment. No wind correction, turn anticipation, capture or go-around.
20. **`cost_functions.py` would crash if used.** It references `PlannerConstants.TURN_PENALTY_FACTOR` and `ALTITUDE_DEVIATION_PENALTY`, neither of which exists. There is no A* implementation despite `MAX_ASTAR_ITERATIONS`.
21. **No stopping-distance/runway-suitability check.** Planning chooses an approach heading from runway orientation only; no runway length vs landing roll, slope, surface, displaced threshold, TORA/LDA, wind or crosswind limit.

---

## B — Serious (false alarms, races, broken features, missing foundations)

1. **Unsynchronised shared state.** `app.py`'s global `state` and `last_good_telemetry` are written by the telemetry thread and read by Flask request threads with no locks. Terrain-analyzer lazy init can double-open the DEM.
2. **Destructive telemetry queue.** `/position` pops from a `maxsize=1` queue. Two open HUD tabs steal packets from each other; the 500 ms poll against a 1 s blocking `get` can pile up request threads.
3. **`/plan_path` crashes on non-JSON bodies.** `request.json` may be `None`; `isinstance(site_id, int)` accepts booleans; no schema validation. It also re-plans on every 2.5 s frontend tick with no cancellation or debounce.
4. **FlightGear launch is hardcoded and blind.** `--heading=180 --altitude=5000` ignores current state, no already-running check, stdout/stderr discarded, no timeout, no failure surfaced.
5. **Runtime terrain analyzer has no obstacle data.** `get_or_create_terrain_analyzer` passes `all_nearby_elements=[]`, so the safety indexes used during live planning are empty even when the DEM loads.
6. **DEM handles leak.** `TerrainAnalyzer.close_dem_sources()` is never called by the app.
7. **The 17 MB model is loaded twice.** `helpers/flightgear.py` loads the joblib, then `PatternRecognizer` loads it again. Model loads also repeat on every reconnect, and recognizer/detector state is reset on every disconnect.
8. **Static cruise baselines.** `AnomalyDetector` assumes ~2300 RPM / 60 psi regardless of phase; idle, taxi, descent and ground operations therefore look anomalous. `FlightPhase.CRUISE` is hardcoded.
9. **Wall-clock rate-of-change.** `anomaly_detector` divides deltas by `time.time()` gaps; a reconnect or pause produces enormous spikes and false emergencies. Fuel-flow calculation has the same wall-clock/no-smoothing problem.
10. **Fabricated vibration sensor.** Engine vibration adds unseeded `random.uniform` noise to telemetry; FG has no `VIBRATION` property. Alarms are nondeterministic.
11. **False low-fuel-flow alarm.** `fuel_flow < 2.0` on a C172 at idle/descent triggers `LOW_FUEL_FLOW`.
12. **Three conflicting limit sets.** `airplane/constants.py`, hardcoded numbers in `airplane/systems/engine.py`, and `emergency/constants.py` disagree (RPM min 600 vs 800, oil pressure 10/20 vs 20, CHT 500 vs 450). `emergency/constants.py` is mostly unused.
13. **Score-scale mismatch.** Anomaly z-scores (~2–3) are compared against 5/8/15/20 thresholds and divided by 5 inconsistently; the rule fallback reports NORMAL for genuine anomalies.
14. **Missing declared dependencies.** `flask`, `rasterio`, `osmium`/`pyosmium`, `shapely`, `seaborn` are imported but absent from `requirements.txt`; `openmeteo-requests` and `retry-requests` are declared but unused.
15. **Packaging is broken.** `pyproject.toml` has no dependencies/metadata/package-data/`python_requires`; flat-layout has two top-level packages (`helpers`, `shallnotcrash`), which setuptools auto-discovery rejects. A wheel would omit templates, static, models and data.
16. **No README and no docs.** `README.md` is zero bytes. No install, run, architecture, data-setup, API, troubleshooting, limitations or aviation-safety disclaimer.
17. **No licence/contribution/security/changelog.** Missing `LICENSE`, `CONTRIBUTING.md`, `CHANGELOG.md`, `SECURITY.md`, `.env.example`.
18. **No CI, lint, format or type gate.** No `.github/`, pre-commit, ruff/black/mypy config, coverage config or lockfile.
19. **198 MB of generated artefacts are tracked.** 60 MB PBF, ~14 MB rasters, 17 MB model, four sqlite caches, `.pyc`/`__pycache__`, `confusion_matrix.png`, generated mission maps, notebook checkpoints. `.gitignore` covers only `*/__pycache__` and `snc/`.
20. **Runtime OSM is not offline.** `OSMDataHandler` calls live Overpass despite the offline claim, with a 180 s default timeout, no retry/backoff, no User-Agent/rate limiting and CWD-relative cache paths.
21. **Duplicate `natural` query key.** The literal dict defines `"natural": ["beach","grassland"]` then overwrites it with `["tree","scrub","wood"]`; beaches and grassland are never queried.
22. **apt.dat handling does not scale.** 100 MB gzip decompressed on every call, no cache, hardcoded OS paths, fixed token positions, only codes 100/101, no helipads/water runways, unreliable `__del__` cleanup.
23. **Shared waypoint mutation.** `_apply_descent_profile` and `touchdown.py` mutate input `Waypoint` objects in place. Thresholds are owned by site/options and reused across options, so one plan corrupts the next.
24. **Spline smoothing is in the wrong units.** `splprep` is fed raw lon/lat/alt with `s=len(x)*0.1` in degree² units; it can raise altitude, violate terrain clearance and overshoot the threshold. `_chaikin_pre_smooth` and `_calculate_turn_radius_constraint` are dead.
25. **PID anti-windup divides by `ki`.** `ZeroDivisionError` when `ki=0`; the docstring claims derivative-on-measurement but the code differentiates error; no integral reset or bumpless transfer; integral clamp not dt-scaled.
26. **The autopilot never actuates.** It has no throttle, airspeed or rudder control, cannot hold best-glide speed, and never calls `fg.set`. It is a display-only simulator.
27. **Tests are stale or broken.** `airplane` tests expect `RUNNING/STOPPED/ERROR` while the code returns `NORMAL/ENGINE_FAILURE`; `test_emergency.py` imports the removed `ANOMALY_DETECTOR`; `test_model.py` computes `project_root` one level above the repo; `emergency/tests/test_core.py` is empty; `test_protocols/test_engine_failure.py` imports a non-existent `emergency.protocols`. Name/content mismatch too.
28. **No tests for the safety-critical parts.** Nothing covers `app.py`, `path_planner`, `landing_site`, terrain analysis or guidance — precisely where the A-list bugs live.
29. **HUD reads fields that do not exist.** `telemetry.altitude` and `telemetry.vspeed_fpm` are absent from `raw_telemetry` → always 0. `updateGuidanceFD` reads `raw_telemetry.heading`, also absent → heading flight director uses 0.
30. **Anomaly panels always show zero.** `updateTelemetryDetails` expects `scores[key].normalized_score`, but the backend sends raw numbers.
31. **Stored XSS in the HUD.** OSM site names are injected via `innerHTML`; untrusted names become markup.
32. **HUD lifecycle bugs.** `siteSearchTriggered` never resets after an emergency clears; fetch calls have no error handling/backoff; initial coordinates are hardcoded; the `EmergencyPattern` map is duplicated between Python and JS.
33. **Examples drift from the code.** `E073` imports missing `landing_site.runway_loader` (only a stale `.pyc` exists); `E041/E042/E050` import the non-existent `emergency.protocols`; `E142` imports seaborn; `E080` contains an unresolved `# ... (Connection logic is unchanged) ...` placeholder; hardcoded BIKF/64.05/−22.5, `sys.path` hacks, no CLI args.
34. **Notebook pipeline is dead.** `notebook/run_training.py` uses a top-level relative import (`from ..shallnotcrash...`), imports `PATTERN_RECOGNIZER`, and calls `train_models()/save_models()` that the current class does not have.
35. **Pickle model is unversioned and untrusted.** No checksum, schema, training metadata or safe loader; loading a swapped joblib is arbitrary code execution.
36. **No latency budget.** 0.5 s telemetry, 500 ms UI poll, 250 ms guidance and 2.5 s replanning are independent loops that can overlap; planning/OSM work can exceed the tick.
37. **No input validation at the HTTP boundary.** `/plan_path` and `/launch_fg` accept arbitrary JSON; no auth/CSRF (localhost-bound, but still a boundary), no size limits.
38. **`/guidance` and `/position` read/consume state unlocked** (see B1–B2), so guidance can act on a half-updated packet.
39. **`FGConnection` vs `TelnetProtocol` are two parallel APIs.** `FGConnection` defines exceptions that are never raised, `connect()` returns a dict, and the app bypasses it. `DEFAULT_TELNET_CONFIG` says UDP while the launcher uses TCP.
40. **Telnet parsing has no protocol framing.** One `recv(1024)`, brittle `split(' ')[0]`/apostrophe fallback, float-only returns (booleans/strings impossible), `set()` never checks the ack.

---

## C — Moderate (maintainability, dead weight, correctness smells)

1. **`AutopilotConstants` is entirely unused.** PID gains, bank/pitch limits and capture radius are hardcoded elsewhere; the constant says 0.05 NM while code uses 0.5 NM.
2. **`SiteConstants` is entirely unused.** `SCORING_WEIGHTS`, `SITE_CLASSIFIERS`, `OBSTACLES`, `SURFACE_BONUSES` duplicate scoring logic in `SiteScoring`.
3. **Score saturation.** Runway base score 200 with a 0–100 clamp means most runways score 100 and ranking collapses; no wind/alignment/approach-terrain factors.
4. **Dead `Runway` model.** The apt loader returns dicts; the dataclass is unused. `elevation_m: Optional[int]` is assigned a float.
5. **Dead `emergency/utilities/` parallel stack.** `pr1..pr4` and a 511-line trainer duplicate pattern recognition, use a different enum, and `utilities/__init__` imports a missing `recognize_patterns`; `is_critical_pattern` references `UNKNOWN_EMERGENCY`.
6. **Dead `console_debug_worker`,** `cost_functions.py`, `_chaikin_pre_smooth`, `_calculate_turn_radius_constraint`, `path_planner/visualization/flightgear.py` stubs (`pass`), `Cessna172P` (unused by the app), `FGConnection.set`.
7. **Duplicate data models.** `autopilot/data_models.Waypoint` vs `path_planner/data_models.Waypoint` (different fields), two `AircraftState`, two `FlightPath`.
8. **Duplicate coordinate math.** `autopilot/utils/coordinates.py` and `path_planner/utils/coordinates.py` implement the same functions with different units.
9. **Inconsistent error contracts.** `FuelSystem.update` returns error dicts; engine/flight raise; `Cessna172P.get_telemetry` returns partial dicts and `_check_cross_system_alerts` then KeyErrors on missing keys.
10. **`is_usable` is meaningless.** `current_total <= USABLE_CAPACITY_GAL` is true whenever tanks are not overfilled; no unusable-fuel accounting.
11. **Maintenance hours never change.** `_last_oil_change_hours` is never updated, so maintenance status is always 0.
12. **Stall detection is airspeed-only.** `STALL_WARNING` uses `airspeed < VS0`; no angle of attack, load factor or phase awareness. `SensorException` is unused.
13. **Wall-clock fuel flow.** Delta of tank totals over wall time is noisy, unsmoothed, zero on the first sample, and can clamp negative on refuel.
14. **Edit-narration comments.** `[FIX]`, `[MODIFIED]`, `[NEW]`, "V22/STATE-AWARE", "DEFINITIVE CORE - V5.1", "PROPOSED NEW METHOD", "... remains unchanged". They rot and read like a changelog inside code.
15. **Module versions live in docstrings** instead of a changelog.
16. **Empty package `__init__.py`s** (`airplane`, others) export no public API.
17. **Library modules call `logging.basicConfig`** (`non_runway_finder`) and print debug output (`autopilot` uses `\r` on stdout).
18. **Unused imports** (`math`, `sys`, others) and unused constants across `path_planner` (A*, goal, high-altitude, turn, smoothing, corridor, time delta).
19. **Dead line in `core.py`:** `final_course_bearing = calculate_bearing(faf.lat, faf.lon, faf.lat+1, faf.lon+1)` is immediately overwritten.
20. **Line intersection and polygon code uses exact float equality** and unguarded trig domain checks.
21. **O(n²) geometry.** `find_longest_axis` is O(n²) over vertices; `_is_clear_of_obstacles` is O(features × obstacles) with no spatial index.
22. **Hardcoded CWD-relative caches.** Several `*.sqlite`, `sites_cache.json` and DEM paths resolve against the launch directory; repeated copies in the repo.
23. **Copy/backup files are tracked.** `sites_cache copy.json`, `hud copy.html`, `E040... copy.py`, `pattern_recognizer copy.py`, `pattern_recognizer copy 2.py`.
24. **Notebooks commit outputs and checkpoints** (792 KB + 1.6 MB) with no `nbstrip`.
25. **Legacy templates.** `map.html` and `hud copy.html` are unused next to `hud.html`.
26. **Hardcoded C172P assumptions everywhere.** No aircraft interface/config; glide ratio fixed at 9.0, no weight/wind variation.
27. **`evaluate_model.py`** writes `confusion_matrix.png` to CWD (committed) and imports undeclared seaborn.
28. **Training pipelines duplicated** (`training.py`, `training_v2.py`), heavy `GridSearchCV`, no seed, config, metrics or model card; hardcoded output path.
29. **`AnomalyScore.deviation` actually stores the baseline std,** not a deviation; `_get_value` semantics are fragile.
30. **`detect()` ignores its `flight_phase` argument** — phase awareness is claimed but absent.
31. **`contributing_features` is always empty** — the feature-attribution method was removed, so the emergency UI has no explanation.
32. **Double suppression gate.** 15 s grace plus 10-reading stabilisation means real emergencies can be hidden twice.
33. **No hysteresis/debounce** in anomaly detection; alarms flicker with noise.
34. **Spatial index is coarse.** `int(lat*100)` cells (~1.1 km) with only ±1 neighbours; fine for the 200 m check, but not for corridor work.
35. **`simplify_polygon` tolerance is in degrees** with no documented scale.
36. **`_get_dimensions` may swap length/width** and contains unreachable checks; two-point covariance is degenerate.
37. **`_get_slope_for_geom` uses one point's elevation array** for the whole geometry and a degrees-based distance.
38. **Silent feature loss.** `except Exception: pass` in OSM handlers drops features with no log.
39. **No graceful shutdown.** Telemetry loop and sockets are never joined/closed; old `TelnetProtocol` sockets leak on reconnect.
40. **No sensor-health state** — "missing" and "zero" are indistinguishable (see A11).
41. **`find_fgfs_executable() -> str` returns `None`;** `try_connect_fg` only probes `LATITUDE`, so a partially working connection is accepted.
42. **`if pattern_type == 'UNKNOWN'`** compares an int to a string; the branch is dead.
43. **Emergency singletons hold history across flights** and are never reset; the correlation deque mixes sessions.
44. **`pattern_recognizer` has no `hasattr` guard** on `.normalized_score`; a dict-shaped score raises.
45. **Model load happens on connect,** so first telemetry after a FlightGear restart stalls.
46. **`run_training.py` / notebook dead** (see B34) — no reproducible training entry point.
47. **`examples/` are the only documentation** and half of them no longer import.
48. **No fixture data or deterministic seeds** for tests; no golden path/approach tests.
49. **`random_flight` tests are empty;** `fg_interface` tests patch methods that are not exercised.
50. **Root `test_*.py` files are interactive scripts,** not pytest tests, and pollute discovery.

---

## D — Polish and hygiene

1. **No consistent formatting/lint baseline;** mixed quoting, spacing and import order.
2. **No type hints or unit suffixes** at public interfaces (`alt_ft` is the exception, not the rule). Feet/metres/NM/knots/GPH/psi/°F are implicit.
3. **Magic numbers everywhere** (200 m, 50 m, 0.4 NM, 2.5 s, 500 ms, 180 s, 111320, 6076.12).
4. **Naming drift:** `analzyer` typos, `get_bearing` vs `calculate_bearing`, `thresh1/thresh2`, `pr1..pr4`.
5. **Docstrings are stale or wrong** (units, "derivative on measurement", "this method remains unchanged", version banners).
6. **No `CHANGELOG.md`;** version `0.1.0` vs tag "System pre-release 1" is untraceable.
7. **No `.env.example`, Dockerfile, Makefile or task runner.** Setup is tribal knowledge.
8. **No API documentation** for `/position`, `/guidance`, `/plan_path`, `/sites`, `/launch_fg` (schemas, errors, units).
9. **No telemetry schema contract** shared by backend, HUD, examples and tests.
10. **No model/data versioning or migration notes;** a swapped 17 MB artifact silently changes behaviour.
11. **No licence headers** in source files.
12. **Unused declared packages** (`openmeteo-requests`, `retry-requests`) and undeclared actual ones.
13. **No `python_requires`;** bytecode is 3.10 while the system Python is 3.15.
14. **No coverage configuration or threshold.**
15. **No structured logging** (JSON, correlation IDs, log levels); werkzeug is forced to ERROR.
16. **No legal/regulatory/geofence disclaimer** — important for an emergency-guidance project.
17. **Generated HTML maps and PNGs are committed** next to source.
18. **No contributor onboarding** (architecture diagram, module ownership, data download instructions).
19. **No issue/PR templates or release process.**
20. **No dependency pinning or hash locking,** so builds are not reproducible.

---

## Fix order (shortest path to "top tier")

1. A1, A2, A3, A18 (make the app importable and stop the dive command).
2. A4–A10 (stop certifying unsafe sites/terrain; add path validation and sensor-health state).
3. A12, A13, A14 (one units contract, matching model enum, honest synthetic data).
4. B1–B3, B14–B19 (locks, queue fan-out, validation, packaging, README, CI).
5. B27–B30 (real tests for app/planning/guidance; fix HUD fields).
6. Delete the dead subsystems (C5, C6, `emergency/utilities`) rather than polishing them.
