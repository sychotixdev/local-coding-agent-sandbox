"""check: tests the project in this folder. Python with ruff, pyright and pytest, changed SQL files
with sql-check, and changed Power BI models with Tabular Editor CLI, if that is installed."""
import shutil, subprocess, sys
from pathlib import Path

TOOLS = Path(__file__).parent
bad = False


def git(*args):
    done = subprocess.run(["git", *args], capture_output=True, text=True, encoding="utf-8")
    return [name for name in done.stdout.split("\0") if name]


def run(title, *command, fine=(0,)):
    global bad
    done = subprocess.run(command, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
    print(f"== {title}")
    print("\n".join(done.stdout.splitlines()[-40:]))
    bad = bad or done.returncode not in fine


if not git("rev-parse", "--git-dir"):
    sys.exit("This folder is not a Git repository, so check cannot see which files changed.")
own = Path(".venv/Scripts/python.exe")
python = str(own.resolve()) if own.exists() else sys.executable
new = git("ls-files", "-oz", "--exclude-standard")
changed = sorted(set(git("diff", "-z", "--name-only", "--diff-filter=d", "--relative", "HEAD") + new))
nothing = True

if any(name.endswith(".py") for name in git("ls-files", "-z") + new):
    nothing = False
    run("ruff", "ruff", "check", "--output-format", "concise", ".")
    if shutil.which("pyright"):
        run("pyright", "pyright", "--pythonpath", python)
    if subprocess.run([python, "-c", "import pytest"], capture_output=True).returncode:
        print("== pytest\nNOT RUN: pytest is not installed in this project's .venv. Tell the user.")
    else:
        run("pytest", python, "-m", "pytest", "-q", "--tb=short", fine=(0, 5))  # 5: there are no tests
if sql := [name for name in changed if name.lower().endswith(".sql")]:
    nothing = False
    run("sql-check", sys.executable, str(TOOLS / "sql-check.py"), *sql)
te = shutil.which("te")
te_works = te and not subprocess.run([te, "--version"], capture_output=True).returncode
for model in sorted({part for name in changed for part in Path(name).parents if part.name.endswith(".SemanticModel")}):
    nothing = False
    if te_works:
        run(f"te validate {model}", te, "validate", "-m", str(model))
        run(f"te bpa run {model}", te, "bpa", "run", "-m", str(model))
    else:
        why = "Tabular Editor CLI does not work" if te else "Tabular Editor CLI is not installed. It is optional: see the README of the kit"
        print(f"NOT CHECKED: {model}. {why}. Tell the user.")
if nothing:
    print("Nothing to check: no Python, changed SQL or changed Power BI model here.")
sys.exit(bad)
