# The sandbox image for teams that cannot download from Docker Hub. image\build.ps1 builds it.
# The official Debian image, from Amazon's public registry
FROM public.ecr.aws/docker/library/debian:trixie-slim
RUN apt-get update && apt-get upgrade -y && apt-get install -y --no-install-recommends \
      bash bubblewrap ca-certificates curl git jq procps python3 python3-pip python3-venv ripgrep socat sudo util-linux \
 && pip install --break-system-packages --no-cache-dir uv && rm -rf /var/lib/apt/lists/*
# Docker Sandboxes expects this user, and writes its certificate and settings to these places
RUN useradd --uid 1000 --create-home --shell /bin/bash agent \
 && echo 'agent ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/agent && chmod 440 /etc/sudoers.d/agent \
 && install -d -o agent -g agent /home/agent/workspace /home/agent/.local /home/agent/.local/bin \
 && mkdir -p /usr/local/share/ca-certificates \
 && install -o agent -g agent -m 644 /dev/null /etc/sandbox-persistent.sh
ENV BASH_ENV=/etc/sandbox-persistent.sh LANG=C.UTF-8 \
    PATH=/home/agent/.local/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
USER agent
WORKDIR /home/agent/workspace
# The sandbox stops when this ends
CMD ["sleep", "infinity"]
