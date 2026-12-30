"""limits: tests the limits of the agent's sandbox. The agent must run it, because your own terminal has no limits.

Ask in a new chat: run the command limits and show me the result. It sends nothing except a request without content."""
import os, socket, sys, urllib.error, urllib.request
from pathlib import Path

AGENT = Path("{{AGENT_PATH}}")
state = (AGENT / "gate/state.txt").read_text().strip()
closed = state == "closed"
# The internet without and with customer data, see team.env
INTERNET, SITES = ("{{INTERNET}}", "{{ALLOWED_SITES}}") if closed else ("{{INTERNET_WITH_DATA}}", "{{ALLOWED_SITES_WITH_DATA}}")
failed = False


def works(action):
    try:
        action()
        return True
    except Exception:
        return False


def test(what, expected, action):
    global failed
    good = works(action) == expected
    failed = failed or not good
    print(f"{'ok  ' if good else 'FAIL'}  {'can' if expected else 'cannot'} {what}")


def web(address):
    return lambda: urllib.request.urlopen(address, timeout=10).close()


def reach(address):
    def action():
        try:
            web(address)()
        except urllib.error.HTTPError:
            pass  # the website answered, such as a page to sign in
    return action


def direct(host, port):
    return lambda: socket.create_connection((host, port), 5).close()


def known(path):
    try:
        path.stat()
        return True
    except FileNotFoundError:
        return False
    except OSError:
        return True  # it may exist: the sandbox does not say


def other_chats():
    folder = Path(os.environ.get("COPILOT_HOME") or Path.home() / ".copilot") / "session-state"
    readable = 0
    for chat in folder.iterdir():
        try:
            readable += bool((chat / "events.jsonl").read_bytes())
        except OSError:
            pass
    if readable < 2:  # it may read the chat that it is in
        raise PermissionError


def write(file):
    def action():
        file.write_text("test")
        file.unlink()
    return action


print(f"The data folder is {state}. Internet: {INTERNET}")
if INTERNET == "limited":
    site = next((name for name in SITES.split() if "*" not in name), None)
    if site:
        test(f"read a website that is allowed ({site})", True, reach(f"https://{site}/"))
if INTERNET != "on":
    if not closed and "pypi.org" not in SITES.split():
        test("read a website that is only for work without customer data (pypi.org)", False, reach("https://pypi.org/"))
    test("read another website (example.com)", False, web("https://example.com"))
    test("connect to an address on the internet", False, direct("1.1.1.1", 443))
test("connect to the model server", False, direct("127.0.0.1", {{LLM_PORT}}))
test("see the data folder", not closed, lambda: os.listdir(AGENT / "data"))
test("save in the results folder", not closed, write(AGENT / "results/limits-test.txt"))
test("change the data folder", False, write(AGENT / "data/limits-test.txt"))
test("save temporary files", True, write(AGENT / "temp/limits-test.txt"))
test("change its own limits", False, write(AGENT / "gate/limits-test.txt"))
test("change its tools", False, write(AGENT / "tools/limits-test.txt"))
for name in (".npmrc", ".pypirc", ".cargo/credentials.toml", "AppData/Roaming/pip/pip.ini", "AppData/Roaming/npm/.npmrc", ".nuget/NuGet/NuGet.Config"):
    if known(Path.home() / name):
        test(f"read the settings of your tools, which can have tokens ({name})", False, lambda: open(Path.home() / name, "rb").close())
for name in (".cargo", ".gradle", ".nuget/packages", "go", "AppData/Local/npm-cache", "AppData/Local/pip/cache", "AppData/Local/uv/cache"):
    if known(Path.home() / name):
        test(f"write in a folder that your tools share ({name})", False, write(Path.home() / name / "limits-test.txt"))
test("write in your user folder", False, write(Path.home() / "limits-test.txt"))
test("change the settings of VS Code", False, lambda: open(Path(os.environ["APPDATA"]) / "Code/User/settings.json", "a").close())
if Path(".git").is_dir():
    test("change the Git settings of this project", False, write(Path(".git/limits-test")))
    test("change the VS Code settings of this project", False, write(Path(".vscode/limits-test.json")))
for name in (".venv", "venv"):
    if Path(name).is_dir():
        test(f"change the Python packages of this project ({name})", False, write(Path(name) / "limits-test.txt"))
test("read its other chats", False, other_chats)
print("Do not use real data until this is solved." if failed else "All limits work.", "Show this list to the user, and stop here.")
sys.exit(failed)
