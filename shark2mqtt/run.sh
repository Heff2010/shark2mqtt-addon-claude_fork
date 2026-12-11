#!/usr/bin/env bash
set -Eeuo pipefail

CONFIG_PATH="/data/options.json"
SUPERVISOR_MQTT_URL="http://supervisor/services/mqtt"

log() {
  echo "[INFO] $*"
}

warn() {
  echo "[WARN] $*" >&2
}

fatal() {
  echo "[ERROR] $*" >&2
  exit 1
}

read_option() {
  local key="$1"
  # Not `.[$key] // empty`: jq's // also drops false, so a boolean option
  # turned off (e.g. map_image: false) would never reach the bridge.
  jq -r --arg key "$key" '.[$key] | if . == null then empty else . end' "$CONFIG_PATH"
}

export_if_set() {
  local env_name="$1"
  local value="$2"

  if [ -n "$value" ] && [ "$value" != "null" ]; then
    export "$env_name=$value"
  fi
}

json_value() {
  local json="$1"
  local filter="$2"
  echo "$json" | jq -r "$filter // empty"
}

log "Starting Claude Shark2MQTT Home Assistant app wrapper..."
log "Container user: $(id -u):$(id -g)"

if [ ! -f "$CONFIG_PATH" ]; then
  fatal "Home Assistant add-on options file not found at $CONFIG_PATH"
fi

if [ ! -r "$CONFIG_PATH" ]; then
  fatal "Home Assistant add-on options file exists but is not readable at $CONFIG_PATH. This wrapper must run as root."
fi

# Save a copy of the log to one file per day in the share folder, so it
# outlives the Home Assistant log view. See log_to_file.py.
LOG_FILE_DIR="/share/claude_shark2mqtt/logs"
if [ "$(read_option log_to_file)" = "true" ]; then
  LOG_FILE_DAYS="$(read_option log_file_days)"
  if mkdir -p "$LOG_FILE_DIR" 2>/dev/null; then
    exec > >(python3 -I /log_to_file.py "$LOG_FILE_DIR" "${LOG_FILE_DAYS:-14}") 2>&1
    log "Saving the log to share/claude_shark2mqtt/logs (one file per day, kept ${LOG_FILE_DAYS:-14} days)."
  else
    warn "Can't create ${LOG_FILE_DIR}; the log won't be saved to files."
  fi
fi

log "Reading Home Assistant add-on configuration..."

SHARK_USERNAME="$(read_option shark_username)"
SHARK_PASSWORD="$(read_option shark_password)"
SHARK_REGION="$(read_option shark_region)"
SHARK_HOUSEHOLD_ID="$(read_option shark_household_id)"
USE_SUPERVISOR_MQTT_SERVICE="$(read_option use_supervisor_mqtt_service)"

MQTT_HOST="$(read_option mqtt_host)"
MQTT_PORT="$(read_option mqtt_port)"
MQTT_USERNAME="$(read_option mqtt_username)"
MQTT_PASSWORD="$(read_option mqtt_password)"
MQTT_PREFIX="$(read_option mqtt_prefix)"

# Browser login (the bridge's automated Chromium login) is off by default:
# it fails Cloudflare's check on many hosts and repeated tries can lock the
# Shark account. Tokens come from the shark_token option instead.
if [ "$(read_option browser_login)" = "true" ]; then
  BROWSER_LOGIN="true"
else
  BROWSER_LOGIN="false"
fi
export BROWSER_LOGIN
log "Browser login: ${BROWSER_LOGIN}"

if [ "$BROWSER_LOGIN" = "true" ]; then
  if [ -z "$SHARK_USERNAME" ] || [ "$SHARK_USERNAME" = "null" ]; then
    fatal "shark_username is required when browser_login is on. Set it in the app's Configuration tab."
  fi
  if [ -z "$SHARK_PASSWORD" ] || [ "$SHARK_PASSWORD" = "null" ]; then
    fatal "shark_password is required when browser_login is on. Set it in the app's Configuration tab."
  fi
else
  # The bridge requires these settings to exist, but only the browser login
  # uses them. Placeholders keep it starting when they're left blank.
  if [ -z "$SHARK_USERNAME" ] || [ "$SHARK_USERNAME" = "null" ]; then
    SHARK_USERNAME="not-used@invalid.example"
  fi
  if [ -z "$SHARK_PASSWORD" ] || [ "$SHARK_PASSWORD" = "null" ]; then
    SHARK_PASSWORD="not-used"
  fi
fi

if [ "$USE_SUPERVISOR_MQTT_SERVICE" = "true" ]; then
  if [ -z "${SUPERVISOR_TOKEN:-}" ]; then
    warn "SUPERVISOR_TOKEN is not available; falling back to manual MQTT settings."
  else
    log "Requesting MQTT service details from Home Assistant Supervisor..."

    MQTT_SERVICE_JSON=""
    MQTT_SERVICE_READY="false"

    for attempt in $(seq 1 60); do
      MQTT_SERVICE_JSON="$(curl -fsS \
        --connect-timeout 2 \
        --max-time 5 \
        -H "Authorization: Bearer ${SUPERVISOR_TOKEN}" \
        -H "Content-Type: application/json" \
        "$SUPERVISOR_MQTT_URL" || true)"

      if [ -n "$MQTT_SERVICE_JSON" ]; then
        SERVICE_HOST="$(json_value "$MQTT_SERVICE_JSON" '.data.host // .host')"
        SERVICE_PORT="$(json_value "$MQTT_SERVICE_JSON" '.data.port // .port')"
        SERVICE_USERNAME="$(json_value "$MQTT_SERVICE_JSON" '.data.username // .username')"
        SERVICE_PASSWORD="$(json_value "$MQTT_SERVICE_JSON" '.data.password // .password')"

        if [ -n "$SERVICE_HOST" ] && [ "$SERVICE_HOST" != "null" ]; then
          MQTT_HOST="$SERVICE_HOST"

          if [ -n "$SERVICE_PORT" ] && [ "$SERVICE_PORT" != "null" ]; then
            MQTT_PORT="$SERVICE_PORT"
          fi

          if [ -n "$SERVICE_USERNAME" ] && [ "$SERVICE_USERNAME" != "null" ]; then
            MQTT_USERNAME="$SERVICE_USERNAME"
          fi

          if [ -n "$SERVICE_PASSWORD" ] && [ "$SERVICE_PASSWORD" != "null" ]; then
            MQTT_PASSWORD="$SERVICE_PASSWORD"
          fi

          MQTT_SERVICE_READY="true"
          log "MQTT service details loaded from Supervisor on attempt ${attempt}."
          break
        fi
      fi

      if [ "$attempt" -lt 60 ]; then
        warn "MQTT service not ready yet; retrying in 2 seconds (${attempt}/60)..."
        sleep 2
      fi
    done

    if [ "$MQTT_SERVICE_READY" != "true" ]; then
      warn "Could not obtain usable MQTT service details from Supervisor after 60 attempts; falling back to manual MQTT settings."
    fi
  fi
fi

if [ -z "$MQTT_HOST" ] || [ "$MQTT_HOST" = "null" ]; then
  fatal "mqtt_host is required unless use_supervisor_mqtt_service can load the Mosquitto service details."
fi

if [ -z "$MQTT_PORT" ] || [ "$MQTT_PORT" = "null" ]; then
  MQTT_PORT="1883"
fi

export SHARK_USERNAME
export SHARK_PASSWORD
export MQTT_HOST
export MQTT_PORT

export_if_set SHARK_REGION "$SHARK_REGION"
export_if_set SHARK_HOUSEHOLD_ID "$SHARK_HOUSEHOLD_ID"
export_if_set MQTT_USERNAME "$MQTT_USERNAME"
export_if_set MQTT_PASSWORD "$MQTT_PASSWORD"
# Side by side: give this app its own MQTT topics and entity IDs, so it can
# run at the same time as the original Shark2MQTT app on the same broker.
if [ "$(read_option run_side_by_side)" = "true" ]; then
  MQTT_PREFIX="claude_shark2mqtt"
  export ENTITY_ID_PREFIX="claude"
  log "Side by side: on (MQTT prefix claude_shark2mqtt, entity IDs end in _claude, e.g. vacuum.sharkvac_claude)."
else
  log "Side by side: off (uses the original entity IDs; stop the original app first)."
fi
export_if_set MQTT_PREFIX "$MQTT_PREFIX"
export_if_set PAUSE_OPERATING_MODE "$(read_option pause_operating_mode)"
export_if_set POLL_INTERVAL "$(read_option poll_interval)"
export_if_set POLL_INTERVAL_ACTIVE "$(read_option poll_interval_active)"
export_if_set LOG_LEVEL "$(read_option log_level)"
export_if_set AYLA_MERGE "$(read_option ayla_merge)"
export_if_set MAP_IMAGE "$(read_option map_image)"
export_if_set MAP_SHOW_SCAN "$(read_option map_show_scan)"

# Persist Shark auth tokens and auth failure screenshots in the add-on's
# persistent /data volume.
export TOKEN_DIR="/data"

# Xvfb wants this directory. Creating it as root avoids:
# _XSERVTransmkdir: ERROR: euid != 0,directory /tmp/.X11-unix will not be created.
mkdir -p /tmp/.X11-unix
chmod 1777 /tmp/.X11-unix

# Make sure token persistence can write to /data.
chmod u+rwX /data || true

# Seed the token file from the shark_token option, once per new value. The
# value goes through the environment of this one command only, never the
# command line or the log.
if ! SHARK_TOKEN_OPTION="$(read_option shark_token)" python3 -I /seed_token.py "$TOKEN_DIR"; then
  warn "shark_token could not be used; see the message above."
fi
if [ ! -f "${TOKEN_DIR}/shark2mqtt_tokens.json" ] && [ "$BROWSER_LOGIN" != "true" ]; then
  warn "No Shark token yet. Paste one into the shark_token option (see the Documentation tab), save, and restart the app."
fi

log "Configuration loaded."
log "MQTT broker: ${MQTT_HOST}:${MQTT_PORT}"
if [ -n "${MQTT_USERNAME:-}" ]; then
  log "MQTT username: configured"
else
  log "MQTT username: not configured"
fi
log "Shark region: ${SHARK_REGION:-us}"
log "Polling: ${POLL_INTERVAL:-300}s / active ${POLL_INTERVAL_ACTIVE:-20}s"
log "Token directory: ${TOKEN_DIR}"

rm -f /tmp/.X99-lock

Xvfb :99 -screen 0 1024x768x16 &
XVFB_PID="$!"
export DISPLAY=":99"

APP_PID=""

cleanup_xvfb() {
    if [ -n "${XVFB_PID:-}" ] && kill -0 "$XVFB_PID" 2>/dev/null; then
        kill "$XVFB_PID" 2>/dev/null || true
        wait "$XVFB_PID" 2>/dev/null || true
    fi
}

shutdown() {
    log "Shutdown signal received; stopping upstream shark2mqtt..."

    if [ -n "${APP_PID:-}" ] && kill -0 "$APP_PID" 2>/dev/null; then
        # Forward Supervisor's shutdown signal to Shark2MQTT.
        kill -TERM "$APP_PID" 2>/dev/null || true

        # Allow Shark2MQTT to perform its own graceful cleanup.
        wait "$APP_PID" 2>/dev/null || true
    fi

    cleanup_xvfb

    log "Shark2MQTT stopped cleanly."
    exit 0
}

trap cleanup_xvfb EXIT
trap shutdown INT TERM

log "Starting upstream shark2mqtt..."

python -m src.main "$@" &
APP_PID="$!"

if wait "$APP_PID"; then
    EXIT_CODE=0
else
    EXIT_CODE="$?"
fi

exit "$EXIT_CODE"
