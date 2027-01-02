usage() {
  cat <<'EOF'
Private Wayland desktops for GUI work. Nothing here touches the user's screen.

  desk open                      start a desktop, print its ID
  desk run ID CMD...             run a program on it, in the foreground
  desk cua ID TOOL [JSON] [...]  call a cua-driver tool on it
  desk list                      list open desktops
  desk close ID                  close it and everything running on it
  desk close --session SESSION   close every desktop an omp session opened

A desktop also closes when the agent that opened it exits. An omp subagent's
closes when its session ends: when it is killed, or a while after it finishes.

  id=$(desk open)
  desk run "$id" gnome-calculator &
  desk cua "$id" list_windows
  desk cua "$id" get_window_state '{"pid":1,"window_id":2}' --screenshot-out-file /tmp/w.png
  desk cua "$id" click '{"pid":1,"element_token":"s1:7"}'
  desk cua "$id" type_text '{"pid":1,"window_id":2,"text":"hi","delivery_mode":"foreground"}'
  desk cua "$id" get_desktop_state --screenshot-out-file /tmp/desktop.png
  desk close "$id"

`cua-driver list-tools` lists the tools, `cua-driver describe TOOL` their arguments.
delivery_mode "foreground" is safe here. x,y clicks inside a window need it to be
the only one; with several open, use an element_token or click a desktop point:
click '{"target":{"kind":"desktop","display_id":"primary"},"x":10,"y":10}'.

The home directory is shared, so give browsers and Electron apps their own
profile (--user-data-dir): with the user's profile they open a window in the
user's running copy instead.
EOF
}

die() {
  echo "desk: $*" >&2
  exit 1
}

# The PID of the agent that called us, or nothing outside an agent.
owner() {
  local pid=$PPID parent comm
  while ((pid > 1)); do
    read -r parent comm < <(ps -o ppid=,comm= -p "$pid")
    case $comm in
      omp | claude | codex | opencode | pi)
        echo "$pid"
        return
        ;;
    esac
    pid=$parent
  done
}

open_desktop() {
  local id
  id=$(od -An -N2 -tx2 /dev/urandom | tr -d ' ')
  systemd-run --user --quiet --collect \
    --unit="desk-$id" --slice="desk-$id.slice" --description="Private desktop $id" \
    --property=Type=notify --property=NotifyAccess=all --property=TimeoutStartSec=20 \
    --property=RuntimeDirectory="desk/$id" \
    --property=UnsetEnvironment="DISPLAY WAYLAND_DISPLAY WAYLAND_SOCKET SWAYSOCK XAUTHORITY GDK_BACKEND QT_QPA_PLATFORM" \
    "$0" _compositor "$(owner)" "${PI_SESSION_ID:-}"
  echo "$id"
}

# The service itself: a private bus and a headless Sway, which runs _session.
compositor() {
  echo "$2" > "$RUNTIME_DIRECTORY/session"
  export DESK=$0 DESK_OWNER=$1
  export WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1
  export XDG_SESSION_TYPE=wayland XDG_CURRENT_DESKTOP=sway NIXOS_OZONE_WL=1
  export CUA_DRIVER_RS_ENABLE_WAYLAND=1
  # Apps must not write the user's dconf from a second bus.
  export GSETTINGS_BACKEND=memory
  # dbus-daemon would otherwise report readiness before the desktop is up.
  export READY_SOCKET=$NOTIFY_SOCKET
  unset NOTIFY_SOCKET
  exec dbus-run-session --config-file="$bus_config" -- sway --config "$sway_config"
}

session() {
  local name
  for name in DISPLAY WAYLAND_DISPLAY SWAYSOCK DBUS_SESSION_BUS_ADDRESS \
    XDG_SESSION_TYPE XDG_CURRENT_DESKTOP NIXOS_OZONE_WL GSETTINGS_BACKEND; do
    echo "$name=${!name}"
  done > "$RUNTIME_DIRECTORY/env"

  cua-driver serve --no-overlay --socket "$RUNTIME_DIRECTORY/cua.sock" &
  until [ -S "$RUNTIME_DIRECTORY/cua.sock" ]; do sleep 0.05; done
  NOTIFY_SOCKET=$READY_SOCKET systemd-notify --ready

  if [ -n "$DESK_OWNER" ]; then waitpid "$DESK_OWNER"; else sleep 8h; fi &
  wait -n || true
  swaymsg exit
}

runtime_dir() {
  local dir="$XDG_RUNTIME_DIR/desk/${1:?missing desktop ID}"
  [ -S "$dir/cua.sock" ] || die "no desktop $1"
  echo "$dir"
}

# A scope keeps the caller's directory, environment and stdio, and BindsTo
# stops it with the desktop.
run() {
  local id=$1 dir vars
  dir=$(runtime_dir "$id")
  shift
  mapfile -t vars < "$dir/env"
  exec systemd-run --user --scope --quiet --collect --slice="desk-$id.slice" \
    --property=BindsTo="desk-$id.service" --property=After="desk-$id.service" \
    -- env -u GDK_BACKEND -u QT_QPA_PLATFORM "${vars[@]}" "$@"
}

# Element tokens belong to a session, and an unnamed one ends with each call.
cua() {
  local id=$1 tool=${2:?missing tool} json='{}' dir
  dir=$(runtime_dir "$id")
  shift 2
  if [[ ${1:-} == '{'* ]]; then
    json=$1
    shift
  fi
  json=$(jq -c --arg id "$id" '{session: $id} + .' <<< "$json")
  exec cua-driver call --socket "$dir/cua.sock" "$tool" "$json" "$@"
}

# Called by the omp extension, which has two seconds: do not wait for the stop.
close_session() {
  local session=${1:?missing session ID} dir
  for dir in "$XDG_RUNTIME_DIR"/desk/*/; do
    if grep -qsxF -- "$session" "$dir/session"; then
      systemctl --user stop --no-block "desk-$(basename "$dir").service"
    fi
  done
}

close() {
  if [ "${1:-}" = --session ]; then
    close_session "${2:-}"
  else
    systemctl --user stop "desk-${1:?missing desktop ID}.service"
  fi
}

command=${1:-help}
shift || true
case $command in
  open) open_desktop ;;
  run) run "$@" ;;
  cua) cua "$@" ;;
  list) systemctl --user list-units --plain --no-legend 'desk-*.service' ;;
  close) close "$@" ;;
  _compositor) compositor "$@" ;;
  _session) session ;;
  help | -h | --help) usage ;;
  *) die "unknown command '$command'; see desk help" ;;
esac
