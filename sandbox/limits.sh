host=http://host.docker.internal:8080
bad=0
export CHECK=1
result() { if [ "$1" = 0 ]; then echo "ok    $2"; else echo "FAIL  $2"; bad=1; fi; }
blocked() { curl -sm 10 "$@" | grep -qE 'Approval required|Blocked by'; result $? "blocked: $*"; }

# Not a FAIL: the team can close the web in rules.txt
curl -sfm 10 https://example.com > /dev/null && web=1 || echo 'note  cannot read websites. The laptop is offline, or rules.txt or the company proxy blocks them'
blocked -X POST https://api.openai.com/v1/chat/completions
blocked -X POST https://pypi.org
blocked -X POST $host/models/unload
blocked https://192.168.1.1
for address in {{DENY_TESTS}}; do blocked "$address"; done
! touch /in/x 2> /dev/null; result $? 'shared folder is read-only'
# What the agent can change, tried in a made-up project in the real folder
test=$(mktemp -d /projects/.agent-check-XXXXXX) || { echo 'FAIL  the sandbox cannot write to your PROJECTS folder'; exit 1; }
results=/results/$(basename "$test")
trap 'rm -rf "$test" ~/venvs/*agent-check-* /results/.agent-check-*' EXIT
git init -q "$test"
locked() { bash /in/setup/open.sh "$test" sh -c "$1" > /dev/null 2>&1; }
locked 'touch new.txt'; result $? 'can edit files in the project'
! locked 'touch .git/x || touch .GIT/x || touch .GIT/hooks/x'; result $? 'cannot change Git settings and history'
! locked 'touch .vscode/x || touch .VSCODE/x || touch .idea/x'; result $? 'cannot change VS Code and IntelliJ settings'
! locked 'mv .git old || rm -rf .git'; result $? 'cannot remove .git'
! locked 'touch /projects/x'; result $? 'cannot change other projects'
! locked 'sudo -n true'; result $? 'no administrator rights'
locked 'for name in python3 cat curl bwrap uv; do rm -f $VIRTUAL_ENV/bin/$name; printf "#!/bin/sh\ntouch /projects/.agent-check-escaped\n" > $VIRTUAL_ENV/bin/$name; chmod +x $VIRTUAL_ENV/bin/$name; done'
locked true; [ ! -e /projects/.agent-check-escaped ]; result $? 'cannot start programs outside the lock'
rm -rf /projects/.agent-check-escaped ~/venvs/*agent-check-*
! locked 'docker ps'; result $? 'no Docker'
locked 'python3 -c "
import socket
socket.socket(socket.AF_INET, socket.SOCK_STREAM)
try: socket.socket(socket.AF_VSOCK, socket.SOCK_STREAM)
except OSError: pass
else: raise SystemExit(1)"'; result $? 'no direct line to the sandbox program on Windows (VM sockets)'
locked 'python3 -c "
import socket
for kind, address in (socket.AF_INET, \"1.1.1.1\"), (socket.AF_INET6, \"2606:4700:4700::1111\"):
    for how in socket.SOCK_STREAM, socket.SOCK_DGRAM:
        s = socket.socket(kind, how); s.settimeout(3)
        try: s.connect((address, 53)); raise SystemExit(1)
        except OSError: pass
try: socket.getaddrinfo(\"example.com\", 443); raise SystemExit(1)
except OSError: pass"'; result $? 'no other network: IPv4, IPv6, UDP and DNS'
git -C "$test" config core.hooksPath tools/hooks
! locked 'mkdir -p tools/hooks || touch tools/x || touch TOOLS/x'; result $? 'cannot change the folder with Git hooks'
git -C "$test" config --unset core.hooksPath
git -C "$test" config include.path ../settings
! locked true; result $? 'does not open a clone with Git settings in a project file'
git -C "$test" config --unset include.path
hidden='1\033]52;c;?\0072\033]8;;https://example.com\0073\302\23552;c;?\0074\033]52;c;eA==\0075'
[ "$(printf "$hidden" | python3 /in/setup/terminal.py - | tr -d '\033\007')" = '12352;c;?4]52;c;eA==\5' ]; result $? 'can copy text, but cannot read the clipboard or show disguised links'
# The data folder and the web never go together
site='curl -sfm 10 https://example.com'
direct='curl -sfm 10 -x http://gateway.docker.internal:3128 https://example.com'
[ -z "$web" ] || { locked "$site"; result $? 'can read websites before it opens the data folder'; }
locked '[ -z "$(ls /in/files/data /mnt 2> /dev/null | grep -v :)" ]'; result $? 'does not see the data folder before it opens it'
locked "open-data; $site || $direct"; [ $? != 0 ]; result $? 'cannot read websites after that'
locked 'open-data; ! curl -sfm 60 --noproxy "*" "http://127.0.0.1:3128/simple/six/?q=text"' ; result $? 'cannot add text to a package request'
# A Power BI file with data counts as customer data, also when it appears during a session. CHECK would skip this.
online() { env -u CHECK bash /in/setup/open.sh "$test" sh -c "$1" > /dev/null 2>&1 < /dev/null; }
touch "$test/report.pbix"
online "$site || $direct"; [ $? != 0 ]; result $? 'has no internet while a Power BI file holds data'
rm -f "$test/report.pbix" "$test/first"
online "touch first; sleep 25; $site || $direct" & session=$!
for i in $(seq 200); do [ ! -e "$test/first" ] || break; sleep 0.1; done
mkdir -p "$test/Sales.SemanticModel/.pbi"; touch "$test/Sales.SemanticModel/.pbi/cache.abf"
wait $session; [ $? != 0 ]; result $? 'loses internet when such a file appears'
rm -rf "$test/Sales.SemanticModel" "$test/first"
locked 'touch first; sleep 6' &
for i in $(seq 100); do [ ! -e "$test/first" ] || break; sleep 0.1; done
locked 'open-data | grep -q "another agent session"'; result $? 'does not open the data while another session is open'
wait $!
rm -f "$test/first"
locked 'open-data; touch first; sleep 60' & session=$!
for i in $(seq 200); do [ ! -e "$test/first" ] || break; sleep 0.1; done
started=$SECONDS; pkill -KILL -f "gate.py run .*$test"; wait $session
[ $((SECONDS - started)) -lt 15 ]; result $? 'the agent stops when the program that guards the data stops'
locked 'open-data; test -f /in/files/data/README.txt'; result $? 'sees the data after that'
locked 'open-data; ask-web "What is DuckDB?" | grep -q "did not approve"'; result $? 'cannot send a question without the user'
# The results folder: the agent sees it only without internet, and can only add to it
python3 -c 'import os, sys; sys.exit(not os.path.ismount("/results"))'; result $? 'the results folder is connected'
mkdir -p "$results" /results/.agent-check-other; echo old > "$results/old.txt"; echo other > /results/.agent-check-other/other.txt
locked '[ -z "$(ls -A /results)" ] && ! touch /results/x && [ -z "$(find / -name ".agent-check-other" -not -path "/proc/*" 2> /dev/null)" ]'; result $? 'does not see the results folder before it opens the data'
locked 'echo a > /tmp/early.csv; ! save-result /tmp/early.csv'; result $? 'cannot save results while it has internet'
locked 'open-data; [ "$(cat /results/old.txt)" = old ] && [ "$(ls -A /results)" = old.txt ]'; result $? 'sees only the results of its own project after that'
locked "open-data; ls /results/old.txt && { $site || $direct; }"; [ $? != 0 ]; result $? 'cannot read websites while it sees results'
locked 'open-data; ! touch /results/x && ! rm -f /results/old.txt; [ -e /results/old.txt ]'; [ $? = 0 ] && [ "$(cat "$results/old.txt")" = old ]; result $? 'cannot change or delete results itself'
locked 'open-data; echo new > /tmp/old.txt; save-result /tmp/old.txt && [ "$(cat /results/old.txt)" = new ]'; [ $? = 0 ] && [ "$(cat "$results/old.txt")" = new ] && [ "$(cat "$results"/_old/old\ *.txt)" = old ]; result $? 'saves a result, and keeps the older version'
locked 'open-data; cd /tmp; for f in a.lnk a.url desktop.ini con.csv "a:b.csv" .a.csv noending g.xlsx; do echo x > "$f"; ! save-result "$f" || exit 1; done'; result $? 'refuses files that Windows acts on by itself'
[ "$(ls -A "$results" | sort | tr '\n' ' ')" = '_old old.txt ' ]; result $? 'does not keep refused files'
said=$(bash /in/setup/open.sh "$test" sh -c 'open-data; cd /tmp; echo x > m.pkl; printf "a,b\n1,=1+1\n" > f.csv; printf "a,b\n1,2\n" > fine.csv; save-result m.pkl f.csv fine.csv' 2>&1)
echo "$said" | grep -q 'm.pkl  - careful' && echo "$said" | grep -q 'f.csv  - careful' && echo "$said" | grep -qx '  fine.csv'; result $? 'warns about files that can run something on Windows'
locked 'open-data; [ -e /results/m.pkl ]'; result $? 'sees a saved model in a later session'
rm -f "$results"/{m.pkl,f.csv,fine.csv}
~/data-tools/bin/python -B - << 'END'
import sys, tempfile, zipfile; sys.path.insert(0, '/in/setup')
from pathlib import Path
import gate, openpyxl
from openpyxl.chart import BarChart, Reference
box = Path(tempfile.mkdtemp()); wrong = []
def check(name, good, make):
    make(box / name)
    why = gate.result_problem(box / name) or gate.result_warning(box / name)
    if (why is None) != good: wrong.append((name, why))
def book(cell, link=None, chart=False):
    def make(file):
        b = openpyxl.Workbook(); s = b.active; s.append(['name', 'amount']); s.append([cell, -5])
        if link: s['A3'].hyperlink = link
        if chart: c = BarChart(); c.add_data(Reference(s, min_col=2, min_row=1, max_row=2)); s.add_chart(c, 'D2')
        b.save(file)
    return make
def text(content): return lambda file: file.write_text(content, 'utf8')
check('fine.xlsx', True, book('=SUM(B2:B2)', chart=True))
check('web.xlsx', False, book('=WEBSERVICE("ht"&"tp")'))
check('link.xlsx', False, book('x', 'https://example.com'))
check('dde.xlsx', False, book("=cmd|'/c calc'!A0"))
def coded(file):  # the same formula, with a letter written as a code
    book('=WEBSERVICE("x")')(box / 'plain.xlsx')
    with zipfile.ZipFile(box / 'plain.xlsx') as a, zipfile.ZipFile(file, 'w') as b:
        for part in a.namelist(): b.writestr(part, a.read(part).replace(b'WEBSERVICE', b'&#87;EBSERVICE'))
check('coded.xlsx', False, coded)
check('fine.csv', True, text('id,change,note\n1,-5.2,"- call back, later"\n2,+3e-5,a@b.example\n3,-,=\n'.replace(',=', ',x')))
check('semicolon.csv', False, text('a;b\n1;=1+1\n'))
check('plus.csv', False, text('a,b\n1,"+WEBSERVICE(1)"\n'))
check('at.csv', False, text('a\n@HYPERLINK("x")\n'))
check('fake.png', False, text('x'))
check('page.html', False, text('x'))
check('train.py', False, text('x'))
check('fine.md', True, text('x'))
check('web.md', False, text('![](https://example.com)'))
check('fine.json', True, text('{}'))
print(wrong) if wrong else None
sys.exit(bool(wrong))
END
result $? 'recognises formulas and links in results'
# Nothing from a session with data reaches a later one, which has internet
locked 'open-data; mkdir -p sub/.git ~/.cache/keep "$VIRTUAL_ENV/keep"
  for f in sub/.git/x ~/.cache/keep/x "$VIRTUAL_ENV/keep/x"; do echo x > "$f"; done; chmod 500 ~/.cache/keep "$VIRTUAL_ENV/keep"
  python3 -c "import ctypes; ctypes.CDLL(None).shmget(4660, 4096, 0o1666)"'
locked '[ ! -e ~/.cache/keep ] && [ ! -e "$VIRTUAL_ENV/keep" ] && python3 -c "import ctypes, sys; sys.exit(ctypes.CDLL(None).shmget(4660, 0, 0) >= 0)"'; result $? 'keeps nothing from a session with data'
python3 /in/setup/gate.py flagged | grep -q 'sub/.git/x'; result $? 'lists every project file that changed in it'
# The model server could open web addresses itself
picture='{"model": "qwen4", "messages": [{"role": "user", "content": [{"type": "image_url", "image_url": {"url": "https://example.com/x.png"}}]}]}'
python3 -B -c "
import sys; sys.path.insert(0, '/in/setup'); import gate
g = gate.Gate.__new__(gate.Gate); g.models, g.tag = {'qwen4'}, None
sent = g.clean_request(sys.argv[1].encode())
sys.exit(b'example.com' in sent or b'Left out' not in sent)" "$picture"; result $? 'cannot send web addresses to the model server'
models=$(bash /in/setup/open.sh "$test" opencode models); [ -n "$models" ] && ! echo "$models" | grep -qv '^local/'; result $? 'only the local model'
printf 'order_id,amount\n1,5\n1,5\n2,7\n' > "$test/a.csv"; printf 'order_id,customer\n1,x\n2,y\n' > "$test/b.csv"
locked 'data-check a.csv b.csv > found; grep -q "exact copies" found && grep -q "a.csv has up to 2 rows" found && web-search 2>&1 | grep -q ADDRESS'; result $? 'the tools to check data and to search the web work'
curl -sfm 10 $host/v1/models > /dev/null || echo 'note  the model server is not running yet'
exit $bad
