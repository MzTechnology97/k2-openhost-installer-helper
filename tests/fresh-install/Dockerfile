# A clean Debian with systemd, for run.sh.
ARG BASE=debian:trixie
FROM ${BASE}
ENV container=docker
RUN apt-get update -qq \
 && apt-get install -y -qq systemd systemd-sysv dbus udev sudo git curl kmod procps iproute2 >/dev/null \
 && rm -f /usr/sbin/policy-rc.d \
 && useradd -m -s /bin/bash pi && echo 'pi ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/pi \
 # The container shares the host's kernel: no usbserial module to load.
 && printf '#!/bin/sh\nexit 0\n' > /usr/local/sbin/modprobe && chmod +x /usr/local/sbin/modprobe
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
