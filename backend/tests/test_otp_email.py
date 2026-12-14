"""Email sender tests. No database and no real network call."""

import smtplib

import pytest

from config import settings
from src.services import otp


class _FakeSmtp:
    """Just enough of smtplib.SMTP to inspect what the sender did."""

    instances: list["_FakeSmtp"] = []

    def __init__(self, host, port, timeout=None):
        self.host = host
        self.port = port
        self.timeout = timeout
        self.started_tls = False
        self.credentials: tuple[str, str] | None = None
        self.message = None
        _FakeSmtp.instances.append(self)

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False

    def ehlo(self):
        return None

    def starttls(self):
        self.started_tls = True

    def login(self, user, password):
        self.credentials = (user, password)

    def send_message(self, message):
        self.message = message


@pytest.fixture(autouse=True)
def _clean(monkeypatch):
    _FakeSmtp.instances.clear()
    monkeypatch.setattr(settings, "smtp_host", "smtp.test.ph")
    monkeypatch.setattr(settings, "smtp_port", 587)
    monkeypatch.setattr(settings, "smtp_user", "mailer@test.ph")
    monkeypatch.setattr(settings, "smtp_password", "app-password")
    monkeypatch.setattr(settings, "smtp_from", "oneVenture <no-reply@test.ph>")
    monkeypatch.setattr(settings, "smtp_starttls", True)
    monkeypatch.setattr(settings, "otp_dev_console", False)


def test_smtp_sends_the_code(monkeypatch):
    monkeypatch.setattr(smtplib, "SMTP", _FakeSmtp)
    otp.send_otp_email("traveler@test.ph", "123456", otp.PURPOSE_SIGNUP)

    server = _FakeSmtp.instances[0]
    assert (server.host, server.port) == ("smtp.test.ph", 587)
    assert server.started_tls is True
    assert server.credentials == ("mailer@test.ph", "app-password")
    assert server.message["To"] == "traveler@test.ph"
    assert server.message["From"] == "oneVenture <no-reply@test.ph>"
    assert "123456" in server.message.get_content()
    assert "10 minutes" in server.message.get_content()


def test_smtp_login_failure_explains_itself(monkeypatch):
    """Bad credentials are the common SMTP setup mistake; say what to fix."""

    class _RejectingSmtp(_FakeSmtp):
        def login(self, user, password):
            raise smtplib.SMTPAuthenticationError(535, b"5.7.8 Bad credentials")

    monkeypatch.setattr(smtplib, "SMTP", _RejectingSmtp)
    with pytest.raises(otp.EmailDeliveryFailed) as error:
        otp.send_otp_email("traveler@test.ph", "123456", otp.PURPOSE_SIGNUP)
    message = str(error.value)
    assert "SMTP_USER" in message
    assert "App Password" in message


def test_smtp_connection_failure_is_reported(monkeypatch):
    def _unreachable(*args, **kwargs):
        raise OSError("connection refused")

    monkeypatch.setattr(smtplib, "SMTP", _unreachable)
    with pytest.raises(otp.EmailDeliveryFailed) as error:
        otp.send_otp_email("traveler@test.ph", "123456", otp.PURPOSE_RESET)
    message = str(error.value)
    assert "smtp.test.ph:587" in message
    assert "connection refused" in message


def test_dev_console_mode_logs_instead_of_sending(monkeypatch, caplog):
    """OTP_DEV_CONSOLE prints the code so the flow works without a mail server."""
    monkeypatch.setattr(settings, "otp_dev_console", True)

    def should_not_send(*args, **kwargs):  # pragma: no cover - must not run
        raise AssertionError("OTP_DEV_CONSOLE must not open an SMTP connection")

    monkeypatch.setattr(smtplib, "SMTP", should_not_send)
    with caplog.at_level("WARNING", logger="src.services.otp"):
        otp.send_otp_email("traveler@test.ph", "654321", otp.PURPOSE_SIGNUP)

    assert "654321" in caplog.text
    assert "traveler@test.ph" in caplog.text


def test_missing_email_provider_is_clear(monkeypatch):
    monkeypatch.setattr(settings, "smtp_host", "")
    with pytest.raises(otp.EmailNotConfigured) as error:
        otp.send_otp_email("traveler@test.ph", "123456", otp.PURPOSE_SIGNUP)
    assert "SMTP_HOST" in str(error.value)


def test_lgu_invitation_goes_through_the_same_sender(monkeypatch):
    monkeypatch.setattr(smtplib, "SMTP", _FakeSmtp)
    otp.send_lgu_account_email(
        "lgu@test.ph", "LGU Admin", "Vigan City", "temp-pass-123"
    )

    message = _FakeSmtp.instances[0].message
    assert message["To"] == "lgu@test.ph"
    body = message.get_content()
    assert "lgu@test.ph" in body
    assert "temp-pass-123" in body
    assert "Vigan City" in body
