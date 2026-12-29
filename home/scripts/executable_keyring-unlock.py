#!/usr/bin/env python3
"""Unlock the RUNNING GNOME Keyring's login collection with a password read from stdin.

Used by the quickshell lock screen: with SDDM autologin nothing unlocks the keyring at login,
so the first correct lock-screen password is handed over here.

`gnome-keyring-daemon --unlock` can't do this on gnome-keyring 51: it starts a second daemon
("another secret service is running"), unlocks nothing in the real one, and apps then pop up
"unlock your login keyring". This uses the call Seahorse uses instead
(org.gnome.keyring.InternalUnsupportedGuiltRiddenInterface.UnlockWithMasterPassword), over a
proper Secret Service session (bare busctl calls crash gnome-keyring 51, so no busctl here).

Exit: 0 unlocked (or already unlocked), 1 wrong password / failed, 2 no keyring running.
"""
import sys

try:
    import secretstorage
    from secretstorage.util import DBusAddressWrapper, open_session, format_secret
    from secretstorage.exceptions import SecretServiceNotAvailableException
except ImportError:
    sys.exit(2)

COLLECTION = "/org/freedesktop/secrets/collection/login"
IFACE = "org.gnome.keyring.InternalUnsupportedGuiltRiddenInterface"

password = sys.stdin.buffer.read()
if password.endswith(b"\n"):
    password = password[:-1]
if not password:
    sys.exit(1)

try:
    conn = secretstorage.dbus_init()
except SecretServiceNotAvailableException:
    sys.exit(2)

try:
    login = secretstorage.Collection(conn, COLLECTION)
    if not login.is_locked():
        sys.exit(0)
    session = open_session(conn)
    secret = format_secret(session, password, "text/plain")
    DBusAddressWrapper("/org/freedesktop/secrets", IFACE, conn).call(
        "UnlockWithMasterPassword", "o(oayays)", COLLECTION, secret)
    sys.exit(0 if not login.is_locked() else 1)
except Exception as e:  # wrong password -> DBus error from the daemon
    print(f"keyring-unlock: {e}", file=sys.stderr)
    sys.exit(1)
