#!/usr/bin/env bash
set -e

ensure_freepbx_cli_links() {
  local cli_name target_path

  for cli_name in fwconsole amportal; do
    target_path="/var/lib/asterisk/bin/${cli_name}"
    if [[ -e "$target_path" ]]; then
      ln -sfn "$target_path" "/usr/sbin/${cli_name}"
    fi
  done
}

wait_for_freepbx() {
  local deadline=$((SECONDS + 120)) output

  # fwconsole bootstraps FreePBX and connects with its configured credentials.
  echo "Waiting for the FreePBX database..."
  until output="$(timeout 5 /usr/sbin/fwconsole --version 2>&1)"; do
    if (( SECONDS >= deadline )); then
      printf 'FreePBX database did not become ready: %s\n' "$output" >&2
      return 1
    fi
    sleep 2
  done
}

start_pbx() {
  if [[ -x /usr/sbin/fwconsole ]]; then
    wait_for_freepbx
    /usr/sbin/fwconsole start
  else
    echo "FreePBX not detected, running Asterisk only."
    /usr/local/src/freepbx/start_asterisk start
  fi

  if ! /usr/sbin/asterisk -rx "core show uptime"; then
    echo "Asterisk is not responding after startup." >&2
    return 1
  fi
}

ensure_freepbx_cli_links

# A stopped container can leave a PID file that points to an unrelated process after restart.
(
  . "${APACHE_ENVVARS:-${APACHE_CONFDIR:-/etc/apache2}/envvars}"
  rm -f -- "$APACHE_PID_FILE"
)

# Restoring backup of Opus and third-party documentation
if [[ -d /image_backup/asterisk_documentation_thirdparty ]]; then
  echo "Restoring backup of Opus and third-party documentation..."
  install -d -o asterisk -g asterisk /var/lib/asterisk/documentation/thirdparty
  cp -r /image_backup/asterisk_documentation_thirdparty/. /var/lib/asterisk/documentation/thirdparty/
fi

# Start cron
/usr/sbin/cron &

# Start postfix email service
service postfix start

# Start Asterisk & FreePBX service
start_pbx

exec apache2ctl -D FOREGROUND
