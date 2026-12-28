"""Runs a command in a terminal of its own, and passes its output on to the real one. open.sh runs this outside the lock.

Text in a terminal can hold hidden commands. Some of them reach Windows: they read the clipboard, or show a link
that opens another address than you see, which could carry customer data out. So only the ones OpenCode needs are passed on, each written out anew.

  terminal.py COMMAND...    runs the command
  terminal.py -             passes on standard input, to test the filter
"""
import codecs, ctypes, fcntl, os, pty, re, select, signal, sys, termios, tty

# Commands with a text: the window title, asking for or resetting colours, the shape of the mouse pointer,
# notifications, the status of an agent, asking what the terminal can do, and copying to the clipboard (52). Not here: reading the clipboard (52 with a ?)
# and links (8).
COPY = re.compile(r"52;[a-z0-7]*;[A-Za-z0-9+/=]*")
TEXTS = re.compile(r"[012];.*|4;\d+;\?|1\d;\?|104(;\d+)*|11\d|22;[\w-]*|9;.*|99;.*|777;notify;.*|7501;[\w=:;?.-]*|1337;Capabilities", re.S)
ASK_SETTING = re.compile(r"\+q[0-9A-Fa-f;]*|\$q[ -~]{0,4}")
# Leaves the full screen, mouse and paste modes of a program that was stopped halfway
RESET = b"\x1b[?1000;1002;1003;1004;1006;2004;2026;2031l\x1b[?1049l\x1b[<u\x1b[0m\x1b[?25h\r\n"
LONGEST = 4096
LONGEST_COPY = 8 << 20
STRING_END = re.compile("[\x07\x18\x1a\x1b\x9c]")


class Filter:
    def __init__(self):
        self.decoder = codecs.getincrementaldecoder("utf8")("replace")
        self.state, self.held = "text", ""

    def feed(self, data):
        out = []
        text = self.decoder.decode(data)
        at = 0
        while at < len(text):
            if self.state == "text":
                end = text.find("\x1b", at)
                end = len(text) if end < 0 else end
                # These single characters start the same hidden commands.
                out.append(re.sub("[\x80-\x9f]", "", text[at:end]))
                if end < len(text):
                    self.state = "escape"
                self.held, at = "", end + 1
                continue
            if self.state in "]P_^X":  # a command with a text, which ends in one of these ways
                end = STRING_END.search(text, at)
                if len(self.held) <= LONGEST_COPY:
                    self.held += text[at:end.start() if end else len(text)]
                if not end:
                    break
                c, at = end[0], end.end()
                if c not in "\x18\x1a":
                    out.append(self.with_text())
                self.state, self.held = "escape" if c == "\x1b" else "text", ""
                continue
            c = text[at]
            at += 1
            if c == "\x1b":
                self.held = ""
                self.state = "escape"
            elif c in "\x18\x1a":
                self.state = "text"
            elif c < " ":  # a terminal carries these out, also in the middle of a command
                out.append(c)
            elif c >= "\x7f" or len(self.held) > 200:
                self.state = "text"
            elif self.state == "escape":
                if not self.held and c in "]P_^X[":
                    self.state = c
                else:
                    self.held += c
                    if c >= "0":
                        out.append("" if self.held == "\\" else "\x1b" + self.held)
                        self.state = "text"
            else:  # "[": numbers, then one letter
                self.held += c
                if c >= "@":
                    # t moves or reads the window, except for its size. i prints.
                    if c not in "ti" or self.held in ("14t", "16t", "18t"):
                        out.append("\x1b[" + self.held)
                    self.state = "text"
        return "".join(out).encode()

    def with_text(self):
        if self.state == "]" and len(self.held) <= LONGEST_COPY and COPY.fullmatch(self.held):
            return f"\x1b]{self.held}\x1b\\"
        allowed = {"]": TEXTS, "P": ASK_SETTING}.get(self.state)
        if allowed and len(self.held) <= LONGEST and self.held.isprintable() and allowed.fullmatch(self.held):
            return f"\x1b{self.state}{self.held}\x1b\\"
        return ""


def write(to, data):
    while data:
        data = data[os.write(to, data):]


def stopped(*_):
    write(1, RESET)
    sys.exit(143)


def run(command):
    ctypes.CDLL(None).prctl(1, signal.SIGKILL)  # stop together with open.sh
    size = fcntl.ioctl(1, termios.TIOCGWINSZ, bytes(8))
    child, terminal = pty.fork()
    if not child:
        fcntl.ioctl(0, termios.TIOCSWINSZ, size)
        os.execvp(command[0], command)
    resized = lambda *_: fcntl.ioctl(terminal, termios.TIOCSWINSZ, fcntl.ioctl(1, termios.TIOCGWINSZ, bytes(8)))
    signal.signal(signal.SIGWINCH, resized)
    resized()
    signal.signal(signal.SIGTERM, stopped)
    before = termios.tcgetattr(0) if os.isatty(0) else None
    if before:
        tty.setraw(0)
    try:
        clean, inputs = Filter(), [terminal, 0]
        while True:
            ready = select.select(inputs, [], [])[0]
            if terminal in ready:
                try:
                    data = os.read(terminal, 65536)
                except OSError:  # the command has ended
                    break
                write(1, clean.feed(data))
            if 0 in ready:
                if data := os.read(0, 65536):
                    write(terminal, data)
                else:
                    inputs.remove(0)
    finally:
        if before:
            termios.tcsetattr(0, termios.TCSADRAIN, before)
    return os.waitstatus_to_exitcode(os.waitpid(child, 0)[1])


if __name__ == "__main__":
    if sys.argv[1:] == ["-"]:
        write(1, Filter().feed(sys.stdin.buffer.read()))
    else:
        code = run(sys.argv[1:])
        sys.exit(code if code >= 0 else 128 - code)
