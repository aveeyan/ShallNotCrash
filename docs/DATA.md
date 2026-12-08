# Data and model files

Large datasets and generated model artefacts are intentionally **not versioned**. Keep them locally at the paths below.

| Path | Purpose | Source |
| --- | --- | --- |
| `shallnotcrash/landing_site/osm/iceland-latest.osm.pbf` | OSM extract used by the landing-site search | [Geofabrik Iceland](https://download.geofabrik.de/europe/iceland-latest.osm.pbf) |
| `shallnotcrash/landing_site/osm/rasters/output.tif` | DEM raster used for terrain/slope checks | Copernicus DEM GLO-90, clipped to the operating area |
| `shallnotcrash/landing_site/osm/viz/slope.tif` | Derived slope raster | Generated from the DEM |
| `shallnotcrash/landing_site/osm/viz/roughness.tif` | Derived roughness raster | Generated from the DEM |
| `models/c172p_emergency_model_improved.joblib` | Optional ML emergency classifier | Produced by the training notebook |

The `.tar.gz` archives under `osm/` are source bundles for the rasters and are not required once the rasters exist.

Without these files the app can still start, but landing-site search, terrain analysis, and the ML classifier cannot produce real results. Caches (`*.sqlite`, `cache/`) and generated maps are recreated at runtime.
