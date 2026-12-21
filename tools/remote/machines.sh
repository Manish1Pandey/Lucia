# Loads tools/remote/machines.env (your machines; not in git). Sourced by
# every script that reaches the bench Mac.
: "${LUCIA_ROOT:=$HOME/Desktop/Lucia}"
if [ -f "$LUCIA_ROOT/tools/remote/machines.env" ]; then
  . "$LUCIA_ROOT/tools/remote/machines.env"
else
  echo "tools/remote/machines.env is missing: copy machines.env.example and fill it in" >&2
fi
