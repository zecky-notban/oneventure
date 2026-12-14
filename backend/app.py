"""oneVenture API — travel planning and fuel estimation for the First
Congressional District of Ilocos Sur.

Run from ``backend/``::

    .venv/bin/python -m uvicorn app:app --reload
    # interactive docs: http://localhost:8000/docs
"""

from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from src.database import close_pool
from src.routers import (
    admin,
    auth,
    destinations,
    fuel,
    itinerary,
    media,
    notifications,
    osm,
    places_owner,
    prediction,
    segments,
    stations,
    submissions,
    trips,
    vehicles,
)


@asynccontextmanager
async def lifespan(_app: FastAPI):
    yield
    close_pool()


app = FastAPI(
    title="oneVenture API",
    description=(
        "Travel planning, auto-itinerary recommendation and Decision Tree "
        "fuel estimation for the First Congressional District of Ilocos Sur. "
        "Until the trained model artifact exists, estimates use a clearly "
        "labelled formula fallback."
    ),
    version="2.0.0",
    lifespan=lifespan,
)

# Browsers send an OPTIONS preflight before cross-origin requests (Flutter
# web, admin tools). Without this the preflight 405s and the app falls back
# to its offline mode. allow_credentials stays off because the API uses a
# bearer header, not cookies.
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=False,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["*"],
)

app.include_router(auth.router)
app.include_router(admin.router)
app.include_router(destinations.router)
app.include_router(osm.router)
app.include_router(vehicles.router)
app.include_router(fuel.router)
app.include_router(stations.router)
app.include_router(places_owner.router)
app.include_router(media.router)
app.include_router(submissions.router)
app.include_router(notifications.router)
app.include_router(prediction.router)
app.include_router(itinerary.router)
app.include_router(trips.router)
app.include_router(segments.router)


@app.get("/health", tags=["health"])
def health() -> dict:
    from src.services.ml_prediction import model_info

    return {
        "status": "ok",
        "service": "oneventure-api",
        "fuel_model": "decision-tree regressor with labelled formula fallback",
        "model": model_info(),
    }
