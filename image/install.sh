# Turns the plain Debian image into the sandbox image. Setup runs this as root in a temporary sandbox, see New-Image.
set -e
export DEBIAN_FRONTEND=noninteractive
# Debian has no certificates yet, so use the one of Docker Sandboxes. Debian's signature on the packages is checked too.
echo 'Acquire::https::CAInfo "/usr/local/share/ca-certificates/proxy-ca.crt";' > /etc/apt/apt.conf.d/99build
sed -i 's|http://deb|https://deb|' /etc/apt/sources.list.d/debian.sources
apt-get update -q
apt-get upgrade -qy
apt-get install -qy --no-install-recommends bash bubblewrap ca-certificates curl git jq procps python3 python3-pip \
  python3-venv ripgrep socat sudo util-linux > /tmp/apt.log || { tail -n 20 /tmp/apt.log; exit 1; }
update-ca-certificates > /dev/null
pip install -q --break-system-packages --no-cache-dir --root-user-action ignore uv
# Docker Sandboxes expects this user and this file
useradd --uid 1000 --create-home --shell /bin/bash agent
echo 'agent ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/agent
chmod 440 /etc/sudoers.d/agent
install -d -o agent -g agent /home/agent/workspace /home/agent/.local /home/agent/.local/bin
install -o agent -g agent -m 644 /dev/null /etc/sandbox-persistent.sh
# Every sandbox gets a certificate of its own, so the one of this sandbox may not stay
rm -rf /var/lib/apt/lists/* /var/cache/apt/*.bin /etc/apt/apt.conf.d/99build /tmp/* /usr/local/share/ca-certificates/proxy-ca.crt
update-ca-certificates --fresh > /dev/null 2>&1
