# syntax=docker/dockerfile:1
FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1

# scikit-learn needs the OpenMP runtime; rasterio/osmium link against expat.
RUN apt-get update \
    && apt-get install -y --no-install-recommends libgomp1 libexpat1 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY requirements.txt .
RUN python -m pip install -r requirements.txt

COPY . .

RUN useradd --create-home --uid 1000 app \
    && chown -R app:app /app
USER app

# FlightGear itself is intentionally not installed: point FG_ROOT / FGFS_BIN
# at a mounted host installation instead.
ENV APP_HOST=0.0.0.0 \
    APP_PORT=5000 \
    FG_ROOT=/usr/share/games/flightgear

EXPOSE 5000

CMD ["python", "app.py"]
