#!/usr/bin/python3
"""The commands open-data and ask-web, for the agent. gate.py decides what happens."""
import json
import os
import socket
import sys

gate = socket.socket(socket.AF_UNIX)
gate.connect("/tmp/gate/command")
request = {"name": os.path.basename(sys.argv[0]), "text": " ".join(sys.argv[1:])}
gate.sendall((json.dumps(request) + "\n").encode())
print(b"".join(iter(lambda: gate.recv(65536), b"")).decode())
