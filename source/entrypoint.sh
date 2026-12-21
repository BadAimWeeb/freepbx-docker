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

restore_asterisk_core_documentation() (
  local source_file=/usr/local/share/asterisk/core-en_US.xml
  local destination=/var/lib/asterisk/documentation/core-en_US.xml
  local temporary_file

  # Asterisk 21's XML lacks the taskpool definition Stasis needs in Asterisk 22.
  if cmp -s -- "$source_file" "$destination"; then
    return
  fi

  # Stage the XML beside the destination so a failed copy cannot leave a partial file.
  if ! mkdir -p -- "${destination%/*}" ||
    ! temporary_file=$(mktemp -- "$destination.XXXXXX"); then
    printf 'Failed to prepare Asterisk core documentation at %s\n' "$destination" >&2
    return 1
  fi
  trap 'rm -f -- "$temporary_file"' EXIT

  if ! install -o asterisk -g asterisk -m 0644 -- "$source_file" "$temporary_file" ||
    ! mv -fT -- "$temporary_file" "$destination"; then
    printf 'Failed to restore Asterisk core documentation at %s\n' "$destination" >&2
    return 1
  fi
)

restore_asterisk_core_documentation

# Keep the bundled Opus and third-party documentation visible under /var.
install -d -o asterisk -g asterisk /var/lib/asterisk/documentation/thirdparty
cp -r /image_backup/asterisk_documentation_thirdparty/. /var/lib/asterisk/documentation/thirdparty/

# Start cron
/usr/sbin/cron &

# Start postfix email service
service postfix start

# Start Asterisk & FreePBX service
start_pbx

exec apache2ctl -D FOREGROUND
