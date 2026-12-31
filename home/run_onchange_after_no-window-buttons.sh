#!/bin/sh
# No minimize / maximize / close buttons on windows: the desktop's keys and gestures do that. GTK programs, Firefox and
# others read this setting; gtk-3.0 and gtk-4.0/settings.ini say the same for programs that don't.
# Buttons back:  gsettings set org.gnome.desktop.wm.preferences button-layout 'icon:minimize,maximize,close'
# On a new system the installer sets the same default (no session to talk to yet).
command -v gsettings >/dev/null && [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || exit 0
gsettings set org.gnome.desktop.wm.preferences button-layout ':' || true
