"""unlock-folder: asks the user to let the agent change a locked folder of this project, such as .vscode.

unlock-folder .vscode"""
import json, subprocess, sys, time, uuid
from pathlib import Path

AGENT = Path("{{AGENT_PATH}}")
LOCKED = [".git", ".vscode", ".idea", ".husky", ".githooks", ".venv", "venv"]
if hooks := subprocess.run(["git", "config", "--local", "core.hooksPath"], capture_output=True, text=True, encoding="utf-8").stdout.strip():
    if Path(hooks).parts[0] not in LOCKED:  # .husky/_ unlocks with .husky
        LOCKED.append(hooks)  # this project has its Git hooks in another folder

if len(sys.argv) != 2 or sys.argv[1] not in LOCKED:
    sys.exit(f"Give one of these names: {' '.join(LOCKED)}")
here = Path.cwd()
project = next((folder for folder in [here, *here.parents] if (folder / ".git").exists()), here)
number = str(uuid.uuid4())
request = AGENT / "ask/unlock.json"
part = AGENT / "ask/unlock.part"
part.write_text(json.dumps({"id": number, "project": str(project), "name": sys.argv[1]}), encoding="utf-8")
part.replace(request)
print("Asked the user in a window of VS Code.", flush=True)
for _ in range(600):
    time.sleep(1)
    try:
        answer = (AGENT / "gate/unlock-answer.txt").read_text(encoding="utf-8").split()
    except OSError:
        continue
    if answer == [number, "yes"]:
        print("Allowed. Go on with your next command, which waits until the folder is unlocked. It is locked again after your answer.")
        sys.exit(0)
    if answer == [number, "no"]:
        sys.exit("Refused. Do not ask again. Tell the user what you wanted to change, and go on without it.")
request.unlink(missing_ok=True)
sys.exit("No answer. Tell the user what you wanted to change, and go on without it.")
