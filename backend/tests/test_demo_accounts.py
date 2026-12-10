"""Demo-account reconciliation for retired Station Owner logins.

Runs inside a rolled-back transaction like ``test_api.py``: the helper is called
directly, so no HTTP client or committed state is involved.
"""

from __future__ import annotations

from pathlib import Path

import pytest

from db.connection import connect
from db.manage import _reconcile_lgu_accounts
from src.security import hash_password


def _load_env() -> None:
    env_path = Path(__file__).resolve().parent.parent / ".env"
    if env_path.exists():
        from dotenv import load_dotenv

        load_dotenv(env_path, override=True)


_load_env()


@pytest.fixture()
def db_conn():
    _load_env()
    conn = connect()
    try:
        yield conn
    finally:
        conn.rollback()
        conn.close()


def _make_user(cur, email: str, role: str, municipality: str | None = None) -> int:
    cur.execute(
        """
        INSERT INTO users (name, email, password_hash, role, municipality)
        VALUES (%s, %s, %s, %s, %s)
        RETURNING user_id
        """,
        (email.split("@")[0], email, hash_password("secret1"), role, municipality),
    )
    return int(cur.fetchone()[0])


def test_reconcile_moves_stations_and_retires_legacy_account(db_conn):
    cur = db_conn.cursor()
    target = "lgu-reconcile@test.ph"
    legacy = ("station-reconcile@test.ph",)
    cur.execute(
        "DELETE FROM users WHERE lower(email) = ANY(%s)",
        ([target, *legacy],),
    )
    target_id = _make_user(cur, target, "LGU Admin", "Vigan City")
    legacy_id = _make_user(cur, legacy[0], "LGU Admin")

    cur.execute(
        """
        INSERT INTO destinations
            (name, category, latitude, longitude, town, owner_user_id,
             verification_status)
        VALUES ('Reconcile Station', 'Gas Station', 17.5752, 120.3871,
                'Vigan City', %s, 'approved')
        RETURNING destination_id
        """,
        (legacy_id,),
    )
    destination_id = int(cur.fetchone()[0])

    reassigned, removed = _reconcile_lgu_accounts(
        cur, target_email=target, legacy_emails=legacy
    )

    assert (reassigned, removed) == (1, 1)
    cur.execute(
        "SELECT owner_user_id FROM destinations WHERE destination_id = %s",
        (destination_id,),
    )
    assert cur.fetchone()[0] == target_id
    cur.execute(
        "SELECT 1 FROM users WHERE lower(email) = ANY(%s)", (list(legacy),)
    )
    assert cur.fetchone() is None


def test_reconcile_is_a_no_op_without_the_lgu_account(db_conn):
    cur = db_conn.cursor()
    assert _reconcile_lgu_accounts(
        cur,
        target_email="missing-lgu@test.ph",
        legacy_emails=("station-missing@test.ph",),
    ) == (0, 0)
