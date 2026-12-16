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
if [ ! -d "python" ]; then
  echo "This script must be run from the project root directory." >&2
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

get_config() {
  if [ ! -f "$CONFIG_FILE" ]; then
    echo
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
  local upload_only=${1:-false}
  local release_label=${2:-""}

  # TBD
#  get_config

#  REMOTE_SKETCH="~/ArduinoApps/$PROJECT_NAME/sketch"

#  ssh \
#      -i "$KEY" \
#      "${USERNAME}@${HOST}" \
#      "rm -rf $REMOTE_SKETCH &&
#        mkdir -p $REMOTE_SKETCH"

#  rsync \
#      -av \
#      --exclude src.ino \
#      -e "ssh -i $KEY" \
#      src/ \
#      "${USERNAME}@${HOST}:$REMOTE_SKETCH/"

#  if [ -f src/src.ino ]; then
#      scp \
#          -i "$KEY" \
#          src/src.ino \
#          "${USERNAME}@${HOST}:$REMOTE_SKETCH/sketch.ino"
#  fi
}

start_app() {
  update_host_app_dirs
  invoke_app_cli "app restart $HOST_PROJECT_DIR"
  echo
}

start_run() {
  local show_log=${1:-false}
  local show_monitor=${2:-false}

  send_project true
  start_app

  if $show_log; then
    show_logs
  elif $show_monitor; then
    show_monitor
  fi
}

stop_app() {
  update_host_app_dirs
  invoke_app_cli "app stop $HOST_PROJECT_DIR"
  echo
}

show_help()
{
    echo
    echo "Commands:"
    echo "  -setup <user> <host>"
    echo "  -deploy"
    echo "  -start"
    echo "  -stop"
    echo "  -run [--logs|--monitor]"
    echo "  -status"
    echo "  -logs"
    echo "  -monitor"
    echo "  -clean"
}

case "$1" in

"-setup")

    mkdir -p "$HOME/.ssh"

    if [ ! -f "$DEFAULT_KEY" ]; then
        ssh-keygen \
            -t ed25519 \
            -N "" \
            -f "$DEFAULT_KEY"
    fi

    ssh-copy-id \
        -i "${DEFAULT_KEY}.pub" \
        "$2@$3"

    mkdir -p "$CONFIG_DIR"

    cat > "$CONFIG_FILE" <<EOF
USERNAME=$2
HOST=$3
KEY=$DEFAULT_KEY
EOF
;;

"-deploy")

    deploy_project
;;

"-start")

    start_app
;;

"-stop")

    stop_app
;;

"-run")

    deploy_project
    start_app

    if [ "$2" = "--logs" ]; then
        run_remote \
            "arduino-app-cli app logs ~/ArduinoApps/$PROJECT_NAME"
    fi

    if [ "$2" = "--monitor" ]; then
        run_remote \
            "arduino-app-cli monitor ~/ArduinoApps/$PROJECT_NAME"
    fi
;;

"-status")

    run_remote \
        "arduino-app-cli app list"
;;

"-logs")

    run_remote \
        "arduino-app-cli app logs ~/ArduinoApps/$PROJECT_NAME"
;;

"-monitor")

    run_remote \
        "arduino-app-cli monitor ~/ArduinoApps/$PROJECT_NAME"
;;

"-clean")

    rm -f "$CONFIG_FILE"

    read -p "Delete SSH keys (y/n): " answer

    if [ "$answer" = "y" ]; then
        rm -f "$DEFAULT_KEY"
        rm -f "${DEFAULT_KEY}.pub"
    fi
;;

*)

  show_help

;;

esac