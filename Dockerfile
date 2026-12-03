FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        cron \
        iproute2 \
        iputils-ping \
        openssh-client \
        openssh-server \
        passwd \
        procps \
        rsync \
        util-linux \
    && rm -rf /var/lib/apt/lists/* \
    && (id backup >/dev/null 2>&1 || useradd --create-home --shell /bin/bash backup) \
    && usermod --home /home/backup --shell /bin/bash backup \
    && mkdir -p /home/backup \
    && echo 'backup:This-is-a-lab-only-password' | chpasswd \
    && mkdir -p /run/sshd /srv/company-data /srv/backups /var/log/backup \
    && chown -R backup:backup /home/backup /srv/company-data /srv/backups /var/log/backup

# SSH använder nycklar. Lösenordsinloggning och root-inloggning är avstängda.
RUN printf '%s\n' \
    'PubkeyAuthentication yes' \
    'PasswordAuthentication no' \
    'KbdInteractiveAuthentication no' \
    'PermitRootLogin no' \
    'AllowUsers backup' \
    > /etc/ssh/sshd_config.d/00-backup-lab.conf

COPY docker/start-services.sh /usr/local/sbin/start-services.sh
COPY scripts/send-to-fileserver.sh /usr/local/bin/send-to-fileserver.sh
COPY scripts/backup-to-server.sh /usr/local/bin/backup-to-server.sh

RUN chmod 0755 \
      /usr/local/sbin/start-services.sh \
      /usr/local/bin/send-to-fileserver.sh \
      /usr/local/bin/backup-to-server.sh

EXPOSE 22

ENTRYPOINT ["/usr/local/sbin/start-services.sh"]
