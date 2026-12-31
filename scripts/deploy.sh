#!/bin/bash
# Replace the running app container with a new image, and put the old one back if
# the new one is unhealthy.
#
# Usage: deploy.sh IMAGE
# Settings (environment variables):
#   APP_ENV         environment name passed to the app (default: production)
#   LOG_GROUP       CloudWatch log group; empty keeps Docker's local logs
#   ROLLBACK_DRILL  "true" treats the final health check as failed, to test rollback
set -euo pipefail

NAME=${APP_NAME:-pulse-api}
CANDIDATE="$NAME-candidate"
PORT=${APP_PORT:-8080}
TEST_PORT=${TEST_PORT:-8081}
APP_ENV=${APP_ENV:-production}
LOG_GROUP=${LOG_GROUP:-}
ROLLBACK_DRILL=${ROLLBACK_DRILL:-false}

# Settings shared by the test container and the real one.
RUN_OPTIONS=(
    --detach
    --read-only
    --cap-drop ALL
    --security-opt no-new-privileges
    --memory 256m
    --pids-limit 100
    --env "APP_ENV=$APP_ENV"
)

# healthy PORT: wait up to 30 seconds for /health to answer.
healthy() {
    local attempt
    for attempt in $(seq 1 30); do
        if curl -fsS -m 2 "http://127.0.0.1:$1/health" >/dev/null 2>&1; then
            echo "healthy on port $1 (attempt $attempt)"
            return 0
        fi
        sleep 1
    done
    echo "not healthy on port $1 after 30 attempts"
    return 1
}

# start_app IMAGE: run the real container on the public port.
start_app() {
    local options=("${RUN_OPTIONS[@]}" --name "$NAME" --restart unless-stopped --publish "$PORT:8080")
    if [ -n "$LOG_GROUP" ]; then
        options+=(--log-driver awslogs --log-opt "awslogs-group=$LOG_GROUP" --log-opt awslogs-stream=app
            --log-opt "awslogs-region=${AWS_REGION:-ap-southeast-2}")
    fi
    docker run "${options[@]}" "$1" >/dev/null
}

remove() {
    # "stop" sends SIGTERM first, so open requests can finish.
    docker stop --time 15 "$1" >/dev/null 2>&1 || true
    docker rm --force "$1" >/dev/null 2>&1 || true
}

main() {
    local image=${1:?usage: deploy.sh IMAGE}
    local previous=""
    if docker container inspect "$NAME" >/dev/null 2>&1; then
        previous=$(docker container inspect --format '{{.Config.Image}}' "$NAME")
    fi
    echo "new image:      $image"
    echo "running image:  ${previous:-none}"

    # Tags are immutable, so a copy already on the server is the same image.
    docker image inspect "$image" >/dev/null 2>&1 || docker pull --quiet "$image"

    echo "--- step 1: test the new image on port $TEST_PORT, reachable only from this server"
    remove "$CANDIDATE"
    if ! docker run "${RUN_OPTIONS[@]}" --name "$CANDIDATE" --publish "127.0.0.1:$TEST_PORT:8080" "$image" >/dev/null ||
        ! healthy "$TEST_PORT"; then
        docker logs --tail 20 "$CANDIDATE" 2>&1 || true
        remove "$CANDIDATE"
        echo "DEPLOY FAILED: the new image did not pass its test. The running app was not touched."
        return 1
    fi
    remove "$CANDIDATE"

    echo "--- step 2: switch port $PORT to the new image"
    remove "$NAME"
    if start_app "$image" && healthy "$PORT"; then
        if [ "$ROLLBACK_DRILL" = true ]; then
            echo "ROLLBACK DRILL: treating this healthy release as failed"
        else
            echo "DEPLOY OK: $image"
            remove_old_images "$image" "$previous"
            return 0
        fi
    else
        docker logs --tail 20 "$NAME" 2>&1 || true
    fi

    echo "--- step 3: roll back"
    remove "$NAME"
    if [ -z "$previous" ]; then
        echo "DEPLOY FAILED: there is no previous image to roll back to."
    elif start_app "$previous" && healthy "$PORT"; then
        echo "DEPLOY FAILED: rolled back to $previous"
    else
        echo "DEPLOY FAILED: the rollback to $previous is unhealthy too. The app needs attention."
    fi
    return 1
}

# Keep only the current and previous app images, so the disk does not fill up.
remove_old_images() {
    docker images --format '{{.Repository}}:{{.Tag}}' "${1%:*}" |
        { grep -vxF -e "$1" -e "${2:-none}" || true; } |
        xargs -r docker rmi >/dev/null 2>&1 || true
}

# Everything is defined before this line runs, so the script is safe to pipe into bash.
main "$@"
