#!/bin/bash

set -euo pipefail # Exit on error, treat unset vars as error, pipefail

# --- Root User Check ---
# UID 0 is reserved for the root user.
if [ "$UID" -eq 0 ]; then
    echo "ERROR: This script should not be run as root (UID 0)." >&2
    echo "Running as root can lead to incorrect file permissions and security issues." >&2
    echo "Please run this script as gitclone user with appropriate permissions." >&2
    echo "Example: su gitclone -c 'bash ./gitclone.sh'" >&2
    exit 1
fi

# --- Configuration ---
# Load environment variables from .env file
if [ -f ./.env ]; then
    export $(grep -v '^#' ./.env | xargs)
else
    echo ".env file not found. Please create one with the necessary variables." >&2
    exit 1
fi

# Validate essential variables
: "${GITLAB_API:?GITLAB_API not set or empty in .env}"
: "${PRIVATE_TOKEN:?PRIVATE_TOKEN not set or empty in .env}"

readonly LOGFILE="./gitclone.log"
readonly RUNTIME_LOGFILE="./runtime.log"
readonly REPO_FOLDER="./repositories"
readonly API_PER_PAGE=100 # Max items per page GitLab API allows

# --- Functions ---
log_runtime() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $*" | tee -a "$RUNTIME_LOGFILE"
}

# *** MODIFIED: Reverted log_git_action to its simpler, original form ***
log_git_action() {
    # Logs to both runtime (concise) and git log (detailed)
    # $1: Action (e.g., "Processing", "Cloning")
    # $2: Descriptive string (e.g., "group/project (local: group_project)")
    log_runtime "$1: $2..."
    echo "--- [$(date '+%Y-%m-%d %H:%M:%S')] $1: $2 ---" >> "$LOGFILE"
}

# --- Initialization ---
mkdir -p "$REPO_FOLDER" # Ensures the main repositories folder exists
echo "Current working directory: $(pwd)"

# Initialize logs (overwrite existing)
echo "--- Git Clone Detailed Log --- $(date '+%Y-%m-%d %H:%M:%S') ---" > "$LOGFILE"
{
    echo "--- Runtime Log --- $(date '+%Y-%m-%d %H:%M:%S') ---"
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] Script started."
} > "$RUNTIME_LOGFILE" # Overwrite runtime log at start

# Temporary file for API responses
TEMP_RESPONSE_FILE=$(mktemp response.json.XXXXXX || exit 1)

# Cleanup trap: ensures TEMP_RESPONSE_FILE is removed on script exit or interrupt
trap 'rm -f "$TEMP_RESPONSE_FILE"' EXIT SIGINT SIGTERM

# --- Main Logic ---
log_runtime "Fetching repositories from GitLab..."
current_page=1

while true; do
    log_runtime "Fetching page $current_page from GitLab API (up to $API_PER_PAGE projects per page)..."

    if ! curl --silent --show-error --fail \
        --header "PRIVATE-TOKEN: $PRIVATE_TOKEN" \
        "$GITLAB_API/projects?membership=false&simple=true&per_page=$API_PER_PAGE&page=$current_page" \
        > "$TEMP_RESPONSE_FILE"; then
        log_runtime "ERROR: Failed to fetch projects from GitLab API (page $current_page). Check GITLAB_API, PRIVATE_TOKEN, and network."
        exit 1
    fi

    if ! jq -e '. | length > 0' "$TEMP_RESPONSE_FILE" > /dev/null; then
        log_runtime "No more projects found on page $current_page. Reached end of project list."
        break
    fi

    jq -r '.[] | "\(.ssh_url_to_repo)\t\(.path_with_namespace)\t\(.default_branch // "master")"' "$TEMP_RESPONSE_FILE" |
    while IFS=$'\t' read -r git_url repo_gitlab_full_name default_branch; do

        if [ "$git_url" == "null" ] || [ -z "$git_url" ]; then
            log_runtime "WARNING: Skipping project with missing ssh_url_to_repo (Name: $repo_gitlab_full_name, Raw default_branch: $default_branch)."
            continue
        fi
        if [ "$repo_gitlab_full_name" == "null" ] || [ -z "$repo_gitlab_full_name" ]; then
            log_runtime "WARNING: Skipping project with missing path_with_namespace (URL: $git_url, Raw default_branch: $default_branch)."
            continue
        fi

        repo_fs_name=$(echo "$repo_gitlab_full_name" | tr '/' '_')
        repo_path="${REPO_FOLDER}/${repo_fs_name}"

        # *** MODIFIED: Calls to log_git_action now pass a composed second argument ***
        log_git_action "Processing" "$repo_gitlab_full_name (local: $repo_fs_name)"

        if [ -d "$repo_path/.git" ]; then
            log_runtime "Repository ${repo_gitlab_full_name} (as $repo_fs_name) already exists. Pulling changes..."
            (
                cd "$repo_path"
                current_branch_before_pull=$(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo "DETACHED_HEAD")

                # *** MODIFIED Call ***
                log_git_action "Pulling" "$repo_gitlab_full_name (local: $repo_fs_name, branch: $default_branch)"
                if ! git pull --ff-only origin "$default_branch" >> "$LOGFILE" 2>&1; then
                    log_runtime "Fast-forward pull failed for ${repo_gitlab_full_name} on branch ${default_branch}. Attempting regular pull..."
                    if ! git pull origin "$default_branch" >> "$LOGFILE" 2>&1; then
                        log_runtime "ERROR: Pulling repository ${repo_gitlab_full_name} failed. See $LOGFILE for details."
                        echo "ERROR: Pulling repository ${repo_gitlab_full_name} (branch: $default_branch) failed." >> "$LOGFILE"
                    else
                        log_runtime "Successfully pulled (merge/rebase) ${repo_gitlab_full_name} on branch ${default_branch}."
                        echo "Successfully pulled (merge/rebase) ${repo_gitlab_full_name} on branch ${default_branch}." >> "$LOGFILE"
                    fi
                else
                    log_runtime "Successfully pulled (fast-forward) ${repo_gitlab_full_name} on branch ${default_branch}."
                    echo "Successfully pulled (fast-forward) ${repo_gitlab_full_name} on branch ${default_branch}." >> "$LOGFILE"
                fi

                if [ -n "$default_branch" ] && [ "$default_branch" != "null" ]; then
                    # *** MODIFIED Call ***
                    log_git_action "Ensuring checkout" "$repo_gitlab_full_name (local: $repo_fs_name, branch: $default_branch)"
                    if ! git checkout "$default_branch" >> "$LOGFILE" 2>&1; then
                        log_runtime "Checkout of '$default_branch' failed for ${repo_gitlab_full_name}. Attempting to fetch and checkout..."
                        if git fetch origin "$default_branch":"$default_branch" >> "$LOGFILE" 2>&1 && \
                           git checkout "$default_branch" >> "$LOGFILE" 2>&1; then
                           log_runtime "Successfully fetched and checked out '$default_branch' for ${repo_gitlab_full_name}."
                           echo "Successfully fetched and checked out '$default_branch'." >> "$LOGFILE"
                        else
                           log_runtime "ERROR: Failed to checkout or fetch '$default_branch' for ${repo_gitlab_full_name}. See $LOGFILE."
                           echo "ERROR: Failed to checkout or fetch '$default_branch' for ${repo_gitlab_full_name}." >> "$LOGFILE"
                        fi
                    else
                        log_runtime "Successfully on branch '$default_branch' for ${repo_gitlab_full_name}."
                        echo "Successfully on branch '$default_branch'." >> "$LOGFILE"
                    fi
                fi
            )
        else
            # *** MODIFIED Call ***
            log_git_action "Cloning" "$repo_gitlab_full_name (local: $repo_fs_name, branch: ${default_branch:-<remote default>})"
            clone_args=()
            if [ -n "$default_branch" ] && [ "$default_branch" != "null" ] && [ "$default_branch" != "master" ] ; then
                 clone_args+=(--branch "$default_branch")
            fi

            if ! git clone "${clone_args[@]}" "$git_url" "$repo_path" >> "$LOGFILE" 2>&1; then
                log_runtime "ERROR: Cloning repository ${repo_gitlab_full_name} (${git_url}) to ${repo_path} failed. See $LOGFILE for details."
                echo "ERROR: Cloning repository ${repo_gitlab_full_name} (${git_url}) to ${repo_path} failed." >> "$LOGFILE"
            else
                log_runtime "Successfully cloned ${repo_gitlab_full_name} to ${repo_path}."
                echo "Successfully cloned ${repo_gitlab_full_name} to ${repo_path}." >> "$LOGFILE"
            fi
        fi
    done

    current_page=$((current_page + 1))
    sleep 1
done

# --- Completion ---
log_runtime "Script completed."
echo "--- End of Log --- $(date '+%Y-%m-%d %H:%M:%S') ---" >> "$LOGFILE"

echo "Repository cloning/updating complete. See $LOGFILE and $RUNTIME_LOGFILE for details."