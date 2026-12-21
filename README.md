## Introduction

This is MVP [Docker Compose](https://docs.docker.com/compose/) application for having [FreePBX](https://www.freepbx.org) - A Voice over IP manager for [Asterisk](https://www.asterisk.org), running in containers.

Upon starting this multi-container application, it will give you a turnkey PBX system for SIP calling.

* FreePBX 17.0.35 (framework)
* PHP 8.2 with Debian security updates; optional PHP 8.3 for open-source modules
* Asterisk 22.12.0 LTS
* Opus 1.6.1
* Opusfile 0.12 (latest upstream release)
* MariaDB 11.8 LTS
* Fail2ban 1.1.0, pre-configured with restrictive enforcement rules
* Email notifications
* Logrotate configured also for Asterisk and Freepbx
* Supports data persistence
* Debian 12 (Bookworm) slim, with Apache 2.4 and system packages from Debian
* Node.js 22 LTS
* DAHDI channel not supported

### Ports
The following ports are exposed via Docker.

| Port              | Description |
| ----------------- | ----------- |
| `80/tcp`          | HTTP        |
| `443/tcp`         | HTTPS       |
| `5060/udp`        | PJSIP       |

RTP ports e.g. `16384-32767/udp` require a particular configuration in order to be
properly exposed.\
There's a [known issue](https://github.com/moby/moby/issues/11185) about Docker and its way to expose a large range of ports, since each port exposed loads another process into memory and you may be experiencing a low memory condition.\
As a trade-off, those ports are going to be exposed via Docker host `iptables` manually.\
So [run.sh](run.sh) will take care of iptables configuration, besides building and running the image.

### Host requirements
- `ip`, `iptables` and `awk` commands
- iptables rules inside the Docker chains will bypass any firewall rule on the system
- Iptables rules are temporary, unless you make them persistent in this way (Debian-like):
```bash
sudo apt-get update
sudo apt-get install -y iptables-persistent
sudo systemctl enable netfilter-persistent
sudo systemctl restart netfilter-persistent
sudo systemctl status netfilter-persistent

# Everytime you make a change to iptables, remember to save to disk
sudo sh -c 'iptables-save > /etc/iptables/rules.v4'
```
- Customize Fail2ban preferences by editing the file `fail2ban/jail.local`. Currently it bans 2 consecutive failed SIP registration attempts within 30 seconds for 1 week.

- Make sure you have a valid DNS server for Docker containers by adding the following to `/etc/docker/daemon.json` (restart Docker after saving the file):
  ```json
  {
    "dns": ["1.1.1.1"]
  }
  ```

## Usage
1. Create required passwords:
```bash
# for MySQL root user
printf "your-mysql-root-password" > mysql_root_password.txt
printf "yourstrongmysqlfreepbxuserpassword" > freepbxuser_password.txt

# for Postfix
# run this command even if you don't need email notifications
printf "[smtp-server-fqdn]:port your-email@gmail.com:your-app-password" > sasl_passwd.txt

# Set proper file permissions
chmod 600 mysql_root_password.txt freepbxuser_password.txt sasl_passwd.txt
```

2. To complete postfix configuration, set the `relayhost` in [postfix/main.cf](source/postfix/main.cf) to match your SMTP server defined in `sasl_passwd.txt`. 

3. OPTION A: build the image from scratch:
```bash
docker build --pull -t freepbx-local:php82 source
export FREEPBX_IMAGE=freepbx-local:php82
```
Set `FREEPBX_IMAGE` in `.env` to persist the image choice, including when running `sudo bash run.sh`.

3. OPTION B: use the image published by GitHub Actions. The Compose file defaults to `ghcr.io/badaimweeb/freepbx-docker:latest`.

4. Configure RTP ports on the host and build + run the Compose project:
```bash
sudo bash run.sh
# If you want to override the default RTP port range (16384-32767):
sudo bash run.sh --rtp 10000-20000
# NOTE
# If you run the script with the default RTP range 16384-32767 and later rerun it with a different range, the iptables rules from the previous range remain in place and you have to delete those rules manually before or after applying the new range.

# Install Freepbx
sudo bash run.sh --install-freepbx
# Update the bundled FreePBX modules before exposing the web UI.
sudo docker compose exec freepbx fwconsole ma upgradeall
sudo docker compose exec freepbx fwconsole reload

# Optional, clean up containers, network and volumes
sudo bash run.sh --clean-all
```

5. TLS support using Let's Encrypt DNS challenge
```bash
# Make sure to have both 80 and 443 TCP ports allowed by the firewall and a valid DNS record A
sudo docker compose exec -it freepbx certbot --apache -d your.domain.com --email your-email@email.com --agree-tos --redirect -n
```

Login to the web server's admin URL and start configuring the system!

## PHP 8.3 (Open-Source Modules Only)

[Sangoma supports only PHP 8.2 with FreePBX 17](https://sangomakb.atlassian.net/wiki/spaces/FP/pages/279052296/Version+17+FAQ). Debian continues shipping security fixes for its PHP packages [under Bookworm LTS](https://wiki.debian.org/LTS/Bookworm). Use the default image for deployments that require Sangoma support or commercial modules. The [official PHP 8.4 upgrade path](https://community.freepbx.org/t/php-8-2-is-scheduled-to-reach-end-of-life-on-2026-12-31-can-we-update-freepbx-17-to-8-3/110601/13) is FreePBX 18 on Debian 13, not FreePBX 17.

For an open-source-only deployment with fresh volumes, build PHP 8.3 from the [DEB.SURY.ORG package repository](https://deb.sury.org/) and set `FREEPBX_IMAGE=freepbx-local:php83` in `.env`:

```bash
docker build --pull --build-arg PHP_VERSION=8.3 -t freepbx-local:php83 source
```

## Upgrading an Existing Deployment

1. Before recreating any containers, take a FreePBX backup and copy it off the container. Take a MariaDB dump, stop the stack, and snapshot the `mysql_data`, `etc_data`, and `var_data` volumes for rollback. Keep the old image tags and configuration.
2. For a PHP branch change, use a fresh Compose deployment and restore the FreePBX backup. A reused `etc_data` volume masks the new image's Apache and PHP configuration. Do not delete the old volumes to make the new image boot.
3. To retain PHP 8.2 and upgrade the existing database in place, start `db` with the new Compose file once backed up. The [MariaDB image](https://mariadb.com/docs/server/server-management/automated-mariadb-deployment-and-administration/docker-and-mariadb/mariadb-server-docker-official-image-environment-variables) upgrades the data directory automatically. Check that `db` is healthy before starting FreePBX. To roll back MariaDB, restore the snapshot before starting the old image; do not reuse the upgraded data directory.
4. Update installed FreePBX modules with `docker compose exec freepbx fwconsole ma upgradeall`, then apply configuration with `docker compose exec freepbx fwconsole reload`. Replacing the image alone does not upgrade modules stored in `var_data`. Check the web UI and place a test call before returning the PBX to service.

When reusing `var_data` from Asterisk 21, the container replaces the old `core-en_US.xml` with the image's matching copy before Asterisk starts. No manual documentation reset is needed.


**If you find this project useful or inspiring**

<a href="https://www.buymeacoffee.com/emilianospada">
  <img src="https://i.postimg.cc/W1qS7R25/bmc-button-counter.jpg" alt="Buy me a coffee" width="320">
</a>

