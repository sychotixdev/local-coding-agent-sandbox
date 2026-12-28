# Connects the approval window on Windows (agent.ps1) to gate.py of the same session.
user=~/gate/$1/user
for i in $(seq 60); do [ ! -S "$user" ] || exec socat - "UNIX-CONNECT:$user"; sleep 1; done
