# Runs OpenCode, or another command, locked into one project. agent.ps1 calls this.
# The project is the real folder on the laptop. Everything else is read-only, and so are
# the parts of the project that can start programs on the laptop: Git and editor settings.
# The lock has no network. gate.py runs outside it, and passes on the model and the web. It
# closes the web when the agent opens the shared data folder, which is empty until then.
# Outside the lock, never run or read anything that the agent can write.
project=$1; shift
[ $# = 0 ] && set -- opencode --standalone
cd "$project" || exit 1
# As a file, .git could be replaced under another spelling (.GIT). A locked folder cannot.
if [ -e .git ] && [ ! -d .git ]; then echo 'This is a Git worktree or submodule. Open the main clone instead.'; exit 1; fi
# Git on Windows would read these settings too. They must not be in a file that the agent can change.
inside="/${PWD#/projects/}/"
while read -r _ file; do
  file=${file//\\//}
  case "$file" in *"$inside"*) ;; [/~]*|[A-Za-z]:*) continue;; esac
  echo "Git reads settings for this clone from $file, which the agent could change. Copy them to .git/config, and remove include.path there."; exit 1
done < <(git config --local --get-regexp '^include(if)?\..*path$' 2> /dev/null)
# The folder with Git hooks, if it is in the project
hooks=$(git config core.hooksPath); hooks=${hooks//\\//}; hooks=${hooks#*"$inside"}
while [ "${hooks#./}" != "$hooks" ]; do hooks=${hooks#./}; done
case "$hooks" in
  [/~]*|[A-Za-z]:*) hooks=;;
  .|..|../*) echo "Git hooks of this clone are in $hooks, which the agent could change. Change core.hooksPath first."; exit 1;;
esac
hooks=${hooks%%/*}
mkdir -p ~/.config/uv
[ -e ~/.config/uv/uv.toml ] || touch ~/.config/uv/uv.toml
export VIRTUAL_ENV=~/venvs/$(echo "$project" | tr '/ ' '--') UV_LINK_MODE=copy
export UV_PROJECT_ENVIRONMENT=$VIRTUAL_ENV
# Keep Linux files out of the Windows folder.
export PYTHONPYCACHEPREFIX=/tmp/pycache RUFF_CACHE_DIR=/tmp/ruff PYTEST_ADDOPTS='-p no:cacheprovider'
export GIT_OPTIONAL_LOCKS=0 DOTNET_BUNDLE_EXTRACT_BASE_DIR=/tmp/dotnet
# Whether to tell VS Code when the agent is done or has a question. Setup fills this in from .env.
export OPENCODE_CLI_CONFIG_CONTENT='{"attention":{"notifications":{{NOTIFICATIONS}}}}'

mkdir -p -m 700 ~/gate
# Project files that changed while data was open do not go together with internet either. Only a person can say that they are fine.
shown=$(sha256sum ~/gate/flagged.json 2> /dev/null | cut -d' ' -f1)
if [ -t 0 ] && ! python3 /in/setup/gate.py flagged; then
  read -r -p 'Press Enter to work without internet. Or type ok if you checked them, and they hold no customer data: ' answer
  [ "$answer" != ok ] || python3 /in/setup/gate.py fine "$shown"
fi
if [ -t 0 ] && ! python3 /in/setup/gate.py power-bi; then read -r -p 'Press Enter to work without internet: ' answer; fi
if [ -t 0 ] && ! python3 /in/setup/gate.py own-power; then read -r -p 'Press Enter to continue: ' answer; fi
run=~/gate/${SESSION:-$$}
rm -rf "$run"; mkdir "$run" || exit 1
exec 8> ~/gate/lock  # shared with gate.py. Nothing else may keep it open.
python3 /in/setup/gate.py run "$run" "$PWD" "$VIRTUAL_ENV" $$ < /dev/null >&2 & gate=$!
until [ -e "$run/ready" ]; do kill -0 $gate 2> /dev/null || { rm -rf "$run"; exit 1; }; sleep 0.1; done

# /mnt has a second path to the shared folders, and /run the Docker socket.
lock=(--ro-bind / / --dev /dev --proc /proc --unshare-pid --unshare-net --unshare-ipc --die-with-parent)
lock+=(--tmpfs /tmp --tmpfs /mnt --tmpfs /run --tmpfs ~/gate)
for dir in "$VIRTUAL_ENV" ~/.local/share/opencode ~/.local/state/opencode "$PWD"; do
  mkdir -p "$dir"; lock+=(--bind "$dir" "$dir")
done
mkdir -p ~/agent-cache && lock+=(--bind ~/agent-cache ~/.cache)
# Only folders can be locked: a file could be replaced under another spelling, because Windows ignores capitals.
make=(.vscode .idea); [ -z "$hooks" ] || make+=("$hooks")
mkdir -p "${make[@]}" || exit 1  # so that they can be locked
for item in .git "${make[@]}" .husky .githooks .devcontainer .vs .venv venv; do
  [ ! -d "$item" ] || lock+=(--ro-bind "$PWD/$item" "$PWD/$item")
done
echo '127.0.0.1 localhost host.docker.internal' > "$run/hosts"
lock+=(--ro-bind "$run/in" /tmp/gate --ro-bind "$run/in/uv.toml" ~/.config/uv/uv.toml --ro-bind "$run/data" /in/files/data --ro-bind "$run/hosts" /etc/hosts)
# The real results folder is only for gate.py. The agent sees a copy, which is empty until it opens the data.
[ ! -d /results ] || lock+=(--ro-bind "$run/results" /results)
lock+=(--sync-fd 7 --seccomp 9)  # no VM sockets, see gate.py
for name in http_proxy https_proxy HTTP_PROXY HTTPS_PROXY; do lock+=(--setenv $name http://127.0.0.1:3128); done
for name in no_proxy NO_PROXY; do lock+=(--setenv $name localhost,127.0.0.1,host.docker.internal); done

# Closing the terminal window does not stop programs in the sandbox. So stop when the
# laptop no longer changes this file.
if [ -n "$ALIVE" ]; then
  me=$$
  while sleep 20 && kill -0 $me; do
    now=$(cat "$ALIVE"); [ "$now" != "$last" ] || kill $me; last=$now
  done < /dev/null > /dev/null 2>&1 8>&- &
fi
# Without gate.py nothing guards the data, so then the agent stops too.
shell=$$
{ while kill -0 $gate; do sleep 1; done; pkill -TERM -P $shell -f '^(python3 /in/setup/terminal.py|bwrap) '; } < /dev/null > /dev/null 2>&1 8>&- &
guard=$!
# bwrap keeps 7 open until everything in the lock has stopped, and then cat ends.
exec 7> >(exec cat > /dev/null 8>&-); inside_lock=$!
# The agent can write in the project's Python environment. So it comes first in PATH only inside the lock.
show=(); [ ! -t 1 ] || show=(python3 /in/setup/terminal.py)
"${show[@]}" bwrap "${lock[@]}" sh -c '
  socat TCP-LISTEN:8080,bind=127.0.0.1,fork,reuseaddr UNIX-CONNECT:/tmp/gate/model 2> /dev/null &
  socat TCP-LISTEN:3128,bind=127.0.0.1,fork,reuseaddr UNIX-CONNECT:/tmp/gate/web 2> /dev/null &
  until grep -q :0C38 /proc/net/tcp && grep -q :1F90 /proc/net/tcp; do sleep 0.05; done
  if [ ! -e "$VIRTUAL_ENV/bin/python" ]; then
    uv venv -q --clear "$VIRTUAL_ENV" 2> /dev/null || uv venv -q --clear --no-project --python /usr/bin/python3 "$VIRTUAL_ENV"
  fi
  export PATH="$VIRTUAL_ENV/bin:$PATH"
  exec "$@"' sh "$@" 9< "$run/filter" 8>&-
code=$?
exec 7>&-; wait $inside_lock
kill $guard 2> /dev/null
if ! kill -0 $gate 2> /dev/null; then
  echo 'The program that guards your data stopped, so the agent was stopped too. Start it again: that cleans up first.' >&2
  exit 1
fi
touch "$run/done"
wait $gate
exec 8>&-
[ ! -t 1 ] || python3 /in/setup/gate.py own-power
flock ~/gate/door flock -n ~/gate/lock rmdir "${make[@]}" 2> /dev/null  # if they are empty and no other session needs them
exit $code
