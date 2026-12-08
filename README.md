# ShallNotCrash

Emergency landing-site planner and telemetry HUD for a Cessna 172P, talking to
FlightGear over its telnet property interface.

## Run with Docker or Podman

The image contains every Python dependency but **not** FlightGear. Point it at
the host's FlightGear installation with `FG_ROOT` / `FGFS_BIN`; the app reads
`apt.dat.gz` from `$FG_ROOT/Airports/` and can optionally launch `$FGFS_BIN`.

```bash
cp .env.example .env        # edit FLIGHTGEAR_DIR / FGFS_BIN for your host
podman build -t shallnotcrash .
podman-compose up -d        # or: docker compose up -d
```

Open <http://127.0.0.1:5000>. The compose file uses host networking so the
container can reach an already-running FlightGear on port 5500.

Without compose:

```bash
podman run --rm --network=host \
  -e APP_PORT=5000 \
  -e FG_ROOT=/usr/share/games/flightgear \
  -v /usr/share/games/flightgear:/usr/share/games/flightgear:ro \
  shallnotcrash
```

On a bridge network, set `FG_TELNET_HOST=host.containers.internal` (Podman) or
`host.docker.internal` (Docker) instead of relying on host networking.

## Local development

```bash
python3 -m venv .venv && . .venv/bin/activate
pip install -r requirements-dev.txt
python app.py
```

`APP_HOST` / `APP_PORT` control the bind address (default `127.0.0.1:5000`).

## Configuration

| Variable | Default | Purpose |
| --- | --- | --- |
| `APP_HOST` | `127.0.0.1` | Flask bind address (containers use `0.0.0.0`) |
| `APP_PORT` | `5000` | Flask port |
| `FG_ROOT` | distro paths | FlightGear data root (apt.dat, aircraft) |
| `FGFS_BIN` | distro paths | FlightGear executable |
| `FG_TELNET_HOST` | `localhost` | FlightGear telnet host |
| `FG_TELNET_PORT` | `5500` | FlightGear telnet port |
