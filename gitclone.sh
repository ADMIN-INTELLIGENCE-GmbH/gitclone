#!/bin/bash

#
#
# WE DO NOT CHANGE CODE HERE
#
# WE CHECK OUT THE PROJECT
#
# WE MAKE CHANGES
#
# WE PUSH AND PULL FROM GIT
#
#

# Load environment variables from .env file
if [ -f /home/gitclone/gitclone_script/.env ]; then
    export $(grep -v '^#' /home/gitclone/gitclone_script/.env | xargs)
else
    echo ".env file not found. Please create one with the necessary variables." >&2
    exit 1
fi

GITLAB_API="$GITLAB_API"    # From .env
PRIVATE_TOKEN="$PRIVATE_TOKEN"  # From .env
PER_PAGE=100
PAGE=1
LOGFILE="/home/gitclone/gitclone_script/gitclone.log"       # Existing Git clone log
RUNTIME_LOGFILE="/home/gitclone/gitclone_script/runtime.log" # New runtime log
REPO_FOLDER="/home/gitclone/gitclone_script/repositories"

# Create the repositories folder if it doesn't exist
mkdir -p "$REPO_FOLDER"

# Initialize logs
echo "--- Git Clone Log ---" > "$LOGFILE"
echo "[$(date)] Script started." > "$RUNTIME_LOGFILE"

echo "Fetching repositories from GitLab..." >> "$LOGFILE"
echo "[$(date)] Fetching repositories from GitLab..." >> "$RUNTIME_LOGFILE"

while true; do
    # Get the list of all accessible projects and save to a file
    curl -s --header "PRIVATE-TOKEN: $PRIVATE_TOKEN" \
         "$GITLAB_API/projects?membership=false&simple=true&per_page=$PER_PAGE&page=$PAGE" \
         > response.json

    # Check if the response is empty (this means we've reached the last page)
    if [ "$(cat response.json)" == "[]" ]; then
        break
    fi

    # Iterate over each project in the response
    cat response.json | jq -c '.[]' | while read project; do
        # Extract the git URL
        git_url=$(echo "${project}" | jq -r '.ssh_url_to_repo')

        # Extract the name of the repository
        repo_name=$(echo "${project}" | jq -r '.path')

        echo "Processing repository: ${repo_name}" >> "$LOGFILE"
        echo "[$(date)] Processing repository: ${repo_name}" >> "$RUNTIME_LOGFILE"

        repo_path="${REPO_FOLDER}/${repo_name}"

        if [ -d "$repo_path" ]; then
            echo "Repository ${repo_name} already exists, pulling..." >> "$LOGFILE"
            echo "[$(date)] Pulling ${repo_name}..." >> "$RUNTIME_LOGFILE"

            cd "$repo_path" || {
                echo "Failed to enter ${repo_path}" >> "$LOGFILE"
                echo "[$(date)] Failed to enter ${repo_path}" >> "$RUNTIME_LOGFILE"
                continue
            }

            if ! git pull >> "$LOGFILE" 2>&1; then
                echo "Error pulling repository ${repo_name}" >> "$LOGFILE"
                echo "[$(date)] Error pulling repository ${repo_name}" >> "$RUNTIME_LOGFILE"
            fi
            cd - > /dev/null
        else
            echo "Cloning repository ${repo_name}..." >> "$LOGFILE"
            echo "[$(date)] Cloning repository ${repo_name}..." >> "$RUNTIME_LOGFILE"

            if ! git clone "$git_url" "$repo_path" >> "$LOGFILE" 2>&1; then
                echo "Error cloning repository ${repo_name}" >> "$LOGFILE"
                echo "[$(date)] Error cloning repository ${repo_name}" >> "$RUNTIME_LOGFILE"
            fi
        fi
    done

    PAGE=$((PAGE + 1))
done

# Clean up the response file
rm response.json

echo "--- End of Log ---" >> "$LOGFILE"
echo "[$(date)] Script completed." >> "$RUNTIME_LOGFILE"

# Notify user of completion
echo "Repository cloning complete. See $LOGFILE and $RUNTIME_LOGFILE for details."
