#!/bin/bash

# Exit immediately if a command exits with a non-zero status.
set -e

echo

# Check sudo.
#if [[ "$EUID" -ne 0 ]]; then
#  echo "Please run as root." >&2
#  echo
#  exit 1
#fi

# Check the script is being run from the project root directory (contains the python folder).
if [[ ! -d "python" ]]; then
  echo "This script must be run from the project root directory." >&2
  echo
  exit 1
fi

# Colours.

ERROR_COLOUR='\033[0;31m' # Red.
SUCCESS_COLOUR='\033[0;32m' # Green.
#WARNING_COLOUR='\033[0;33m' # Yellow.
SUB_HEADING_COLOUR='\033[0;34m' # Blue.
#DEBUG_COLOUR='\033[0;35m' # Magenta.
HEADING_COLOUR='\033[0;36m' # Cyan. 
RESET_COLOUR='\033[0m'

# Directories and files.

SCRIPT_NAME=$(basename "$0")

PROJECT_NAME=$(basename "$PWD")

CONFIG_DIR="out"
CONFIG_FILE="$CONFIG_DIR/arduino.cfg"

SSH_DIR="$HOME/.ssh" # /home/<username>/.ssh OR ~/.ssh
DEFAULT_KEY="$SSH_DIR/arduino_key"

PYTHON_REQUIREMENTS="requirements.txt"
PYTHON_DIR="python"
SKETCH_DIR="sketch"
BUILD_DIR="build"

# File listing the arduino boards (in the form of FQBN). Cores will be extracted from the FQBN.
BOARDS_FILE="arduino-boards.txt"

# File listing the arduino libraries (in the form of "library_name@version_number").
LIBRARIES_FILE="arduino-libs.txt"

# /home/arduino is the default home directory on the Arduino host.
# This value will be updated dynamically based on the config file created during setup.
HOST_APP_DIR="/home/arduino/ArduinoApps"
HOST_PROJECT_DIR="$HOST_APP_DIR/${PROJECT_NAME,,}" # "$HOST_APP_DIR/$(printf '%s' "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]')"
HOST_PROJECT_PYTHON_DIR="$HOST_PROJECT_DIR/$PYTHON_DIR"
HOST_PROJECT_SKETCH_DIR="$HOST_PROJECT_DIR/$SKETCH_DIR"

# Command-line parameters.

CMD_SETUP="-setup"
INPUT_USERNAME="<username>"
INPUT_HOST="<host IP address or name>"
CMD_BUILD="-build"
CMD_RUN="-run"
ARG_LOGS="--logs"
ARG_MONITOR="--monitor"
CMD_STOP="-stop"
CMD_STATUS="-status"
CMD_LOGS="-logs"
CMD_MONITOR="-monitor"
CMD_CLEAR="-clear"
CMD_CLI="-cli"
CMD_HELP="-help"

# Functions.

start_setup() {
  local username="${1-}"
  local host_id="${2-}"

  if [[ -z "$username" || -z "$host_id" ]]; then
    echo -e "${ERROR_COLOUR}Error: Missing mandatory inputs.${RESET_COLOUR}"
    echo
    show_help
    exit 1
  fi

  echo -e "${HEADING_COLOUR}...Setting up SSH connection to the Arduino...${RESET_COLOUR}"
  echo

  if [[ ! -f "$DEFAULT_KEY" ]]; then
    mkdir -p "$SSH_DIR"

    echo "...Generating SSH key $DEFAULT_KEY..."
    echo

    ssh-keygen -t ed25519 -N "" -f "$DEFAULT_KEY"
    echo
  fi

  echo "...Copying SSH key to the host..."
  echo

  ssh-copy-id -i "${DEFAULT_KEY}.pub" "$username@$host_id"

  if ! ssh -i "$DEFAULT_KEY" "$username@$host_id" true; then
    echo -e "${ERROR_COLOUR}Error: SSH key authentication failed.${RESET_COLOUR}"
    echo
    exit 1
  fi

  mkdir -p "$CONFIG_DIR"

  cat > "$CONFIG_FILE" <<EOF
USERNAME=$username
HOST=$host_id
KEY=$DEFAULT_KEY
EOF

  echo -e "${SUCCESS_COLOUR}...Setup successful...${RESET_COLOUR}"
  echo
}

get_config() {
  if [[ ! -f "$CONFIG_FILE" ]]; then
    echo -e "${ERROR_COLOUR}Error: Setup has not been run.${RESET_COLOUR}"
    echo
    show_help
    exit 1
  fi

  source "$CONFIG_FILE"
}

update_host_app_dirs() {
  get_config

  HOST_APP_DIR="/home/${USERNAME}/ArduinoApps"
  HOST_PROJECT_DIR="$HOST_APP_DIR/${PROJECT_NAME,,}" # "$HOST_APP_DIR/$(printf '%s' "$PROJECT_NAME" | tr '[:upper:]' '[:lower:]')"
  HOST_PROJECT_PYTHON_DIR="$HOST_PROJECT_DIR/$PYTHON_DIR"
  HOST_PROJECT_SKETCH_DIR="$HOST_PROJECT_DIR/$SKETCH_DIR"
}

invoke_app_cli() {
  local host_command=("$@") # Here for readability (Redundant as "$@" can be used directly in the function).

  get_config

  ssh -i "$KEY" "${USERNAME}@${HOST}" "arduino-app-cli ${host_command[@]}" # "${host_command[@]} equivalent to "$@"
}

send_project() {
  local upload_only="${1:-false}"
  local release_label="${2:-}"

  get_config
  update_host_app_dirs

  echo -e "${HEADING_COLOUR}...Uploading project to the Arduino...${RESET_COLOUR}"
  echo

  echo "...Creating project directories..."
  echo

  ssh -i $KEY "${USERNAME}@${HOST}" \
    "([[ ! -d "$HOST_PROJECT_DIR" ]] || (arduino-app-cli app destroy "$HOST_PROJECT_DIR" && rm -rf "$HOST_PROJECT_DIR")) && arduino-app-cli app new "$PROJECT_NAME""
  echo

  echo "...Copying Python files..."
  echo

  # Create array of Python files to be sent.
  python_files=("$PYTHON_DIR"/*)

  if [[ -f "$PYTHON_REQUIREMENTS" ]]; then
    python_files+=("$PYTHON_REQUIREMENTS")
  fi

  scp -r -i "$KEY" "${python_files[@]}" "$USERNAME@$HOST:$HOST_PROJECT_PYTHON_DIR"
  echo

  echo "...Copying Sketch files..."
  echo

  sketch_files=("$SKETCH_DIR"/*)

  scp -r -i "$KEY" "${sketch_files[@]}" "$USERNAME@$HOST:$HOST_PROJECT_SKETCH_DIR"
  echo

  [[ -f "$LIBRARIES_FILE" ]] || return

  echo "...Adding Arduino libraries..."
  echo

  # Get all lines except blank lines, removing Windows carriage returns.
  mapfile -t libraries < <(tr -d '\r' < "$LIBRARIES_FILE" | grep -v '^[[:space:]]*$')

  # Escape each library name so it remains a single argument remotely.
  lib_args=()
  for library in "${libraries[@]}"; do
      printf -v quoted '%q' "$library"
      lib_args+=("$quoted")
  done

  ssh -i "$KEY" "$USERNAME@$HOST" \
    "arduino-cli profile lib add ${lib_args[*]} --sketch-path '$HOST_PROJECT_SKETCH_DIR'"
  echo

  [[ "$upload_only" == "true" ]] && return

  echo "...Building the project..."
  echo

  board="$(grep -m 1 '[^[:space:]]' "$BOARDS_FILE" | tr -d '\r')"

  build_args="app build $HOST_PROJECT_DIR --overwrite --output $HOST_APP_DIR"
  host_project_build_archive=""

  if [[ -n "$release_label" ]]; then
      build_args+=" --release-label $release_label"
      sanitised_label="${release_label//./-}"
      host_project_build_archive="$HOST_PROJECT_DIR-$sanitised_label-$board.ard"
  else
      host_project_build_archive="$HOST_PROJECT_DIR-$board.ard"
  fi

  invoke_app_cli "$build_args"
  echo

  echo "...Downloading build archive..."
  echo

  mkdir -p "$BUILD_DIR"

  scp -i "$KEY" "$USERNAME@$HOST:$host_project_build_archive" "$BUILD_DIR"  
  echo
}

start_app() {
  update_host_app_dirs
  invoke_app_cli "app restart $HOST_PROJECT_DIR"
  echo
}

start_run() {
  local show_logs="${1:-false}"
  local show_monitor="${2:-false}"

  send_project "true" # Upload only, no build.
  start_app

  if [[ "$show_logs" == "true" ]]; then
    show_logs
  elif [[ "$show_monitor" == "true" ]]; then
    show_monitor
  fi
}

stop_app() {
  update_host_app_dirs
  invoke_app_cli "app stop $HOST_PROJECT_DIR"
  echo
}

show_status() {
  update_host_app_dirs
  #invoke_app_cli "app list"
  #invoke_app_cli "app ps"
  invoke_app_cli "app details $HOST_PROJECT_DIR"
  echo
}

show_logs() {
  update_host_app_dirs
  invoke_app_cli "app logs --follow $HOST_PROJECT_DIR"
  echo
}

show_monitor() {
  update_host_app_dirs
  invoke_app_cli "monitor"
  echo
}

clear_setup() {
  rm -f "$CONFIG_FILE"
  read -p "Delete SSH key pair (y/n): " answer
  if [[ "$answer" = "y" ]]; then
    rm -f "$DefaultKey"*
  fi

  echo
}

show_help() {
  echo -e \
  "${HEADING_COLOUR}...Help...${RESET_COLOUR}

  ${SUB_HEADING_COLOUR}Available commands are:${RESET_COLOUR}
  $CMD_SETUP   Setup SSH connection to the Arduino using an SSH key. Add mandatory inputs: $INPUT_USERNAME $INPUT_HOST.
  $CMD_BUILD   Upload and build the project on the Arduino. Add optional release label input, e.g., v1.0.0. The build is exported to this projects build folder.
  $CMD_RUN     Upload, build, and run the project on the Arduino. Add optional flag $ARG_LOGS or $ARG_MONITOR to view the Python logs or Sketch logs/Serial monitor respectively.
  $CMD_STOP    Stop the project on the Arduino.
  $CMD_STATUS  Show the status of the project on the Arduino.
  $CMD_LOGS    Show the python logs of the running application on the Arduino.
  $CMD_MONITOR Show the sketch/serial logs of the running application on the Arduino.
  $CMD_CLEAR   Delete the config file in the out folder, and delete SSH keys.
  $CMD_CLI     Invoke arduino-app-cli on the Arduino. Add arduino-app-cli flags (e.g., to perform a system update, etc.).
  $CMD_HELP    Show available commands.

  ${SUB_HEADING_COLOUR}Usage:${RESET_COLOUR}
  $SCRIPT_NAME <command>
  $SCRIPT_NAME $CMD_SETUP $INPUT_USERNAME $INPUT_HOST
  $SCRIPT_NAME $CMD_BUILD [optional release label]
  $SCRIPT_NAME $CMD_RUN [optional flag: $ARG_LOGS or $ARG_MONITOR]
  $SCRIPT_NAME $CMD_STOP
  $SCRIPT_NAME $CMD_STATUS
  $SCRIPT_NAME $CMD_LOGS
  $SCRIPT_NAME $CMD_MONITOR
  $SCRIPT_NAME $CMD_CLEAR
  $SCRIPT_NAME $CMD_CLI [optional arduino-app-cli flags]
  $SCRIPT_NAME $CMD_HELP

  ${SUB_HEADING_COLOUR}Examples:${RESET_COLOUR}
  $SCRIPT_NAME $CMD_SETUP arduino 192.168.0.1
  $SCRIPT_NAME $CMD_BUILD
  $SCRIPT_NAME $CMD_BUILD v1.0.0-rc1
  $SCRIPT_NAME $CMD_RUN
  $SCRIPT_NAME $CMD_RUN $ARG_LOGS
  $SCRIPT_NAME $CMD_RUN $ARG_MONITOR
  $SCRIPT_NAME $CMD_CLI app list
  $SCRIPT_NAME $CMD_CLI app ps
  $SCRIPT_NAME $CMD_CLI system update
  "
}

# Script.

case "$1" in
  "$CMD_SETUP") start_setup "$2" "$3" ;;
  "$CMD_BUILD")
    if [[ "$#" -gt 1 ]]; then
      label="$2"
    else
      label=""
    fi

    send_project "false" "$label"
    ;;
  "$CMD_RUN")
    if [[ "$#" -gt 1 ]]; then
      if [[ "$2" == "$ARG_LOGS" ]]; then
        start_run "true" "false"
      elif [[ "$2" == "$ARG_MONITOR" ]]; then
        start_run "false" "true"
      fi
    else
      start_run "false" "false"
    fi
    ;;
  "$CMD_STOP") stop_app ;;
  "$CMD_STATUS") show_status ;;
  "$CMD_LOGS") show_logs ;;
  "$CMD_MONITOR") show_monitor ;;
  "$CMD_CLEAR") clear_setup ;;
  "$CMD_CLI") invoke_app_cli "${@:2}" ;;
  "$CMD_HELP") show_help ;;
  *)
    echo -e "${ERROR_COLOUR}Error: Invalid command.${RESET_COLOUR}"
    echo
    show_help
    exit 1
    ;;
esac

echo -e "${HEADING_COLOUR}...End...${RESET_COLOUR}"
echo