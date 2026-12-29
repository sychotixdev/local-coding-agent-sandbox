# Turns a plain Debian or Azure Linux image into the sandbox image. Setup runs this as root in a temporary sandbox, see New-Image.
set -e
proxy=/usr/local/share/ca-certificates/proxy-ca.crt
quiet() { "$@" > /tmp/install.log 2>&1 || { tail -n 20 /tmp/install.log; exit 1; }; }

if command -v tdnf > /dev/null; then
  # Azure Linux. Microsoft's signature on the packages is checked.
  quiet tdnf -qy upgrade
  quiet tdnf -qy install azurelinux-repos-extended
  quiet tdnf -qy install bash bubblewrap ca-certificates curl diffutils findutils gawk git grep gzip jq procps-ng python3 python3-pip \
    ripgrep sed shadow-utils socat sudo tar util-linux which
  export REQUESTS_CA_BUNDLE=$proxy  # for pip: the update of ca-certificates removed it from the list
else
  export DEBIAN_FRONTEND=noninteractive
  # Debian has no certificates yet, so use the one of Docker Sandboxes. Debian's signature on the packages is checked too.
  echo "Acquire::https::CAInfo \"$proxy\";" > /etc/apt/apt.conf.d/99build
  sed -i 's|http://deb|https://deb|' /etc/apt/sources.list.d/debian.sources
  apt-get update -q
  apt-get upgrade -qy
  quiet apt-get install -qy --no-install-recommends bash bubblewrap ca-certificates curl git jq procps python3 python3-pip \
    python3-venv ripgrep socat sudo util-linux
  update-ca-certificates > /dev/null
fi
pip3 install -q --break-system-packages --no-cache-dir --root-user-action ignore uv
# Docker Sandboxes expects this user and this file
useradd --uid 1000 --create-home --shell /bin/bash agent
echo 'agent ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/agent
chmod 440 /etc/sudoers.d/agent
install -d -o agent -g agent /home/agent/workspace /home/agent/.local /home/agent/.local/bin
install -o agent -g agent -m 644 /dev/null /etc/sandbox-persistent.sh
# Every sandbox gets a certificate of its own, so the one of this sandbox may not stay
if command -v tdnf > /dev/null; then
  tdnf -q clean all > /dev/null
  find /etc/pki/tls/certs -lname $proxy -delete
  rm -rf /tmp/* $proxy
  update-ca-trust
else
  rm -rf /var/lib/apt/lists/* /var/cache/apt/*.bin /etc/apt/apt.conf.d/99build /tmp/* $proxy
  update-ca-certificates --fresh > /dev/null 2>&1
fi
