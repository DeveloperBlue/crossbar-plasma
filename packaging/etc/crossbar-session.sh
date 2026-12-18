# Installed to /etc/xdg/plasma-workspace/env/crossbar-session.sh.
# Sourced by startplasma at every Plasma login; does nothing unless the user
# chose "Plasma CrossBar (Wayland)" (crossbar-session sets CROSSBAR_SESSION=1).
if [ "${CROSSBAR_SESSION:-}" = "1" ]; then
  _cb_prefix="${CROSSBAR_PREFIX:-/opt/crossbar}"
  _cb_lib="$_cb_prefix/lib/$(uname -m)-linux-gnu"
  [ -d "$_cb_lib" ] || _cb_lib="$_cb_prefix/lib"
  export PATH="$_cb_prefix/bin:$PATH"
  export LD_LIBRARY_PATH="$_cb_lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
  export QT_PLUGIN_PATH="$_cb_lib/plugins${QT_PLUGIN_PATH:+:$QT_PLUGIN_PATH}"
  export QML_IMPORT_PATH="$_cb_lib/qml${QML_IMPORT_PATH:+:$QML_IMPORT_PATH}"
  export QML2_IMPORT_PATH="$_cb_lib/qml${QML2_IMPORT_PATH:+:$QML2_IMPORT_PATH}"
  export XDG_DATA_DIRS="$_cb_prefix/share:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
  unset _cb_prefix _cb_lib
fi
