#!/usr/bin/env bash
# Copies the CLI onto the staging box named by the first argument.
set -euo pipefail
host="${1:?usage: deploy-local.sh HOST}"
rsync -a --delete bin lib package.json "deploy@${host}:/opt/pathfinder/"
