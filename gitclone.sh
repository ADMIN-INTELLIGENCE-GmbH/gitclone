#!/bin/bash

GITLAB_API="https://git.admin-box.de/api/v4/"
PRIVATE_TOKEN="" # git clone user impersonation token
PER_PAGE=100
PAGE=1

while true; do
    # Get the list of all accessible projects and save to a file
    curl -s --header "PRIVATE-TOKEN: $PRIVATE_TOKEN" "$GITLAB_API/projects?membership=false&simple=true&per_page=$PER_PAGE&page=$PAGE" > response.json

    # Check if the response is empty (this means we've reached the last page)
    if [ "$(cat response.json)" == "[]" ]; then
        break
    fi

    # Iterate over each line in the file
    cat response.json | jq -c '.[]' | while read project; do
        # Extract the git URL
        git_url=$(echo "${project}" | jq -r '.ssh_url_to_repo')

        # Extract the name of the repository
        repo_name=$(echo "${project}" | jq -r '.path')

        echo "Repository name: ${repo_name}"
        echo "Git URL: ${git_url}"

        if [ -d "${repo_name}" ]; then
            echo "Repository ${repo_name} already exists, pulling..."
            cd "${repo_name}"
            git pull
            cd ..
        else
            echo "Cloning repository ${repo_name}..."
            git clone "${git_url}"
        fi
    done

    PAGE=$((PAGE + 1))
done

# Clean up the response file
rm response.json