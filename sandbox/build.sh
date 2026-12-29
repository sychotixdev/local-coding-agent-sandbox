set -e
version={{OPENCODE_VERSION}}
sum={{OPENCODE_SHA256}}
put() { cp "/in/setup/$1" "$2"; }

if [ "$(opencode --version 2>/dev/null)" != "opencode v$version" ]; then
  cd /tmp
  curl -fsSo cli.tgz https://registry.npmjs.org/@opencode/cli-linux-x64/-/cli-linux-x64-$version.tgz
  echo "$sum  cli.tgz" | sha256sum -c
  tar xzf cli.tgz
  sudo install package/bin/opencode /usr/local/bin/
  rm -rf package cli.tgz
fi

git config --global include.path /in/setup/gitconfig
mkdir -p ~/.local/bin
sudo install -d -o agent /etc/opencode
put opencode.json /etc/opencode/opencode.json
for t in ruff pytest sqlfluff 'pyright[nodejs]'; do uv tool install -q --reinstall --exclude-newer {{TOOLS_DATE}} "$t"; done

# Tools for data work, apart from the projects' own packages. The command is data-python.
uv venv -q --clear ~/data-tools
uv pip install -q --python ~/data-tools --exclude-newer {{TOOLS_DATE}} pandas numpy matplotlib jupyter pandera pyarrow \
  duckdb sqlglot datacompy openpyxl xlrd formualizer 'markitdown[docx,pdf,pptx,xlsx]' {{DATA_PACKAGES}}
cat > ~/.local/bin/data-python <<'END'
#!/bin/sh
export MPLBACKEND=Agg MPLCONFIGDIR=/tmp/matplotlib IPYTHONDIR=/tmp/ipython JUPYTER_RUNTIME_DIR=/tmp/jupyter
exec ~/data-tools/bin/python "$@"
END

# Here, because the helper of ask-web sees an empty home folder
sudo install /in/setup/web-search.py /usr/local/bin/web-search
for name in sql-check data-check; do
  printf '#!/bin/sh\nexec ~/data-tools/bin/python /in/setup/%s.py "$@"\n' $name > ~/.local/bin/$name
  chmod +x ~/.local/bin/$name
done
for name in open-data ask-web save-result; do install /in/setup/gate-client.py ~/.local/bin/$name; done

# Tabular Editor CLI, if the team added it to the kit
te=/in/files/tabular-editor/te-linux-x64.tar.gz
sudo rm -f /usr/local/bin/te
if [ -f $te ]; then
  mkdir -p /tmp/te ~/.config/te
  tar xzf $te -C /tmp/te
  sudo install /tmp/te/te /usr/local/bin/te
  rm -r /tmp/te
  echo '{ "disableTelemetry": true, "hidePreviewNotice": true }' > ~/.config/te/config.json
fi

cat > ~/.local/bin/warm <<'END'
#!/bin/bash
# Loads the model, and lets it read the fixed instructions of OpenCode. One at a time, and never for long.
exec 9> /tmp/warm.lock
flock -n 9 || exit 0
mkdir -p ~/warm
WARM=1 timeout 600 bash -c 'until curl -sf host.docker.internal:8080/v1/models; do sleep 1; done
bash /in/setup/open.sh ~/warm opencode run --standalone hi' 9>&-
END
cat > ~/.local/bin/check <<'END'
#!/bin/bash
# Checks the project: Power BI models with Tabular Editor CLI, Python with ruff, pyright and pytest,
# and the SQL files that were changed since the last commit with sql-check.
[ -x ./check ] && exec ./check
bad=0
mapfile -d '' models < <(find . -name '*.SemanticModel' -type d -print0)
if [ ${#models[@]} -gt 0 ] && ! error=$(te --version 2>&1); then
  # Worth telling only when a model was changed
  if [ -n "$(git status --porcelain -- "${models[@]}")" ]; then
    echo 'NOT CHECKED: the Power BI model you changed. Tell the user.'
    if command -v te > /dev/null; then echo "Tabular Editor CLI is installed but does not work: $error"
    else echo 'Tabular Editor CLI was not added to the setup kit. It is optional: see "Check Power BI models" in its README.'; fi
  fi
  skipped=1 models=()
fi
for model in "${models[@]}"; do
  echo "== $model"
  te validate -m "$model" || bad=1
  te bpa run -m "$model" || bad=1
done
python=$(git ls-files -co --exclude-standard '*.py')
if [ -n "$python" ]; then
  # All three, because older mistakes in one must not hide the others. Short, because the agent reads it all.
  short() { local out code; out=$("$@" 2>&1); code=$?; echo "== $1"; echo "$out" | tail -n 40; return $code; }
  short ruff check --output-format concise --extend-ignore EXE . || bad=1
  short pyright || bad=1
  short pytest -q --tb=short || [ $? = 5 ] || bad=1  # 5: there are no tests
fi
mapfile -d '' sql < <({ git diff -z --name-only --diff-filter=d --relative HEAD; git ls-files -oz --exclude-standard; } 2> /dev/null | grep -zi '\.sql$' | sort -zu)
if [ ${#sql[@]} -gt 0 ]; then sql-check "${sql[@]}" || bad=1; fi
[ ${#models[@]} -gt 0 ] || [ -n "$skipped$python$sql" ] || echo 'Nothing to check: no Power BI model, Python or changed SQL here.'
exit $bad
END
chmod +x ~/.local/bin/warm ~/.local/bin/check ~/.local/bin/data-python
# A background server would run outside the lock that open.sh sets.
opencode service set disabled true > /dev/null
mkdir -p ~/limits && CHECK=1 bash /in/setup/open.sh ~/limits opencode models
