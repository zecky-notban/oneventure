"""Vehicle reference data — the Traveler's Select Vehicle list, maintained by
the Admin (thesis Table 5: Manage Vehicle Reference Data)."""

from __future__ import annotations

from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from src.database import get_conn
from src.security import require_admin

router = APIRouter(prefix="/vehicles", tags=["vehicles"])

_COLS = (
    "vehicle_id, vehicle_type, fuel_type, rated_efficiency, vehicle_name, "
    "make, model, model_year, engine_displacement_cc, transmission"
)


class VehicleBody(BaseModel):
    vehicle_type: Literal["motorcycle", "sedan", "suv", "mpv", "van", "pickup"]
    fuel_type: Literal["gasoline", "diesel"]
    # Mandatory, no default: a vehicle without a fuel efficiency cannot be
    # created. `rated_efficiency` is also NOT NULL CHECK (> 0) in the schema.
    rated_efficiency: float = Field(gt=0, le=100, description="km per litre")
    vehicle_name: str | None = Field(default=None, max_length=160)
    make: str | None = Field(default=None, max_length=80)
    model: str | None = Field(default=None, max_length=80)
    model_year: int | None = Field(default=None, ge=1950, le=2100)
    engine_displacement_cc: int | None = Field(default=None, ge=50, le=20000)
    transmission: Literal["manual", "automatic", "cvt", "dct", "other", "unknown"] | None = None


def _vehicle_dict(row) -> dict:
    return {
        "vehicle_id": row[0],
        "vehicle_type": row[1],
        "fuel_type": row[2],
        "rated_efficiency": float(row[3]),
        "vehicle_name": row[4],
        "make": row[5],
        "model": row[6],
        "model_year": row[7],
        "engine_displacement_cc": row[8],
        "transmission": row[9],
    }


@router.get("")
def list_vehicles(conn=Depends(get_conn)) -> list[dict]:
    cur = conn.cursor()
    cur.execute(f"SELECT {_COLS} FROM vehicles ORDER BY vehicle_type, fuel_type")
    return [_vehicle_dict(row) for row in cur.fetchall()]


@router.post("", status_code=status.HTTP_201_CREATED)
def create_vehicle(
    body: VehicleBody,
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    cur.execute(
        """
        SELECT 1 FROM vehicles
        WHERE lower(vehicle_name) = lower(%s) AND fuel_type = %s
          AND vehicle_type = %s
        """,
        (body.vehicle_name or body.vehicle_type, body.fuel_type, body.vehicle_type),
    )
    if cur.fetchone():
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "A vehicle with that name and fuel already exists.",
        )
    cur.execute(
        f"""
        INSERT INTO vehicles
            (vehicle_type, fuel_type, rated_efficiency, vehicle_name,
             make, model, model_year, engine_displacement_cc, transmission)
        VALUES (%s, %s, %s, %s, %s, %s, %s, %s, %s)
        RETURNING {_COLS}
        """,
        (
            body.vehicle_type, body.fuel_type, body.rated_efficiency, body.vehicle_name,
            body.make, body.model, body.model_year,
            body.engine_displacement_cc, body.transmission,
        ),
    )
    return _vehicle_dict(cur.fetchone())


@router.put("/{vehicle_id}")
def update_vehicle(
    vehicle_id: int,
    body: VehicleBody,
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> dict:
    cur = conn.cursor()
    cur.execute(f"SELECT {_COLS} FROM vehicles WHERE vehicle_id = %s", (vehicle_id,))
    row = cur.fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Vehicle not found.")
    cur.execute(
        """
        SELECT 1 FROM vehicles
        WHERE lower(vehicle_name) = lower(%s) AND fuel_type = %s
          AND vehicle_type = %s AND vehicle_id <> %s
        """,
        (body.vehicle_name or body.vehicle_type, body.fuel_type, body.vehicle_type, vehicle_id),
    )
    if cur.fetchone():
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "A vehicle with that name and fuel already exists.",
        )
    cur.execute(
        f"""
        UPDATE vehicles SET vehicle_type = %s, fuel_type = %s,
               rated_efficiency = %s, vehicle_name = %s, make = %s, model = %s,
               model_year = %s, engine_displacement_cc = %s, transmission = %s
        WHERE vehicle_id = %s
        RETURNING {_COLS}
        """,
        (
            body.vehicle_type, body.fuel_type, body.rated_efficiency, body.vehicle_name,
            body.make, body.model, body.model_year,
            body.engine_displacement_cc, body.transmission, vehicle_id,
        ),
    )
    return _vehicle_dict(cur.fetchone())


@router.delete("/{vehicle_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_vehicle(
    vehicle_id: int,
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> None:
    cur = conn.cursor()
    cur.execute("SELECT 1 FROM vehicles WHERE vehicle_id = %s", (vehicle_id,))
    if cur.fetchone() is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Vehicle not found.")
    try:
        cur.execute("DELETE FROM vehicles WHERE vehicle_id = %s", (vehicle_id,))
    except Exception as error:
        conn.rollback()
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "Vehicle is referenced by saved trips or records and cannot be deleted.",
        ) from error
