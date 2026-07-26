#!/usr/bin/env bash
# Push SnapLayerVideoEditor to harpreetsingh309 on GitHub.
set -euo pipefail
cd "$(dirname "$0")"

echo "Logging into GitHub (browser device flow)…"
gh auth login -h github.com -p https -w

LOGIN="$(gh api user --jq .login)"
echo "Authenticated as: ${LOGIN}"

REPO_NAME="SnapLayerVideoEditor"
FULL="${LOGIN}/${REPO_NAME}"

if gh repo view "${FULL}" >/dev/null 2>&1; then
  echo "Repo exists. Pushing main…"
  git remote remove origin 2>/dev/null || true
  git remote add origin "https://github.com/${FULL}.git"
  git push -u origin main
else
  echo "Creating public repo and pushing…"
  gh repo create "${REPO_NAME}" --public --source=. --remote=origin --push
fi

echo ""
echo "Done: https://github.com/${FULL}"
