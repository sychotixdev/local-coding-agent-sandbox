#!/usr/bin/python3
"""The commands open-data, ask-web and save-result, for the agent. gate.py decides what happens."""
import json
import os
import socket
import sys

command = os.path.basename(sys.argv[0])


def ask(request, file=None):
    gate = socket.socket(socket.AF_UNIX)
    gate.connect("/tmp/gate/command")
    gate.sendall((json.dumps(request) + "\n").encode())
    answer = gate.recv(65536)
    if file and answer == b"go\n":  # gate.py accepts the name and the size
        gate.sendfile(file)
        answer = b""
    answer += b"".join(iter(lambda: gate.recv(65536), b""))
    print(answer.decode())
    return answer.startswith(b"Saved")


if command == "save-result":
    if len(sys.argv) < 2:
        sys.exit("save-result FILE...    saves files that you made from the data for the user")
    bad = False
    for path in sys.argv[1:]:
        try:
            with open(path, "rb") as file:
                size = os.fstat(file.fileno()).st_size
                bad = not ask({"name": command, "text": os.path.basename(path), "size": size}, file) or bad
        except OSError as error:
            print(f"Not saved: {error}")
            bad = True
    sys.exit(bad)
ask({"name": command, "text": " ".join(sys.argv[1:])})
