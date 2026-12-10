"""Fuel prices — Admin-maintained PHP per litre for gasoline and diesel
(thesis Table 5: Update Fuel Prices; Table 13)."""

from __future__ import annotations

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from src.database import get_conn
from src.security import require_admin

router = APIRouter(prefix="/fuel-prices", tags=["fuel-prices"])


class FuelPriceBody(BaseModel):
    price_per_liter: float = Field(ge=0, description="PHP per litre")


@router.get("")
def list_fuel_prices(conn=Depends(get_conn)) -> list[dict]:
    cur = conn.cursor()
    cur.execute(
        """
        SELECT fuel_type, price_per_liter, updated_at
        FROM fuel_prices ORDER BY fuel_type
        """
    )
    return [
        {"fuel_type": row[0], "price_per_liter": float(row[1]), "updated_at": row[2].isoformat()}
        for row in cur.fetchall()
    ]


@router.put("/{fuel_type}")
def update_fuel_price(
    fuel_type: str,
    body: FuelPriceBody,
    _admin: dict = Depends(require_admin),
    conn=Depends(get_conn),
) -> dict:
    if fuel_type not in ("gasoline", "diesel"):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown fuel type.")
    cur = conn.cursor()
    cur.execute(
        """
        UPDATE fuel_prices
        SET price_per_liter = %s, updated_at = now()
        WHERE fuel_type = %s
        RETURNING fuel_type, price_per_liter, updated_at
        """,
        (body.price_per_liter, fuel_type),
    )
    row = cur.fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown fuel type.")
    return {"fuel_type": row[0], "price_per_liter": float(row[1]), "updated_at": row[2].isoformat()}
