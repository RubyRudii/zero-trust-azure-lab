#!/usr/bin/env bash
# Deploys the whole lab. It opens the web app and SQL server to your IP address
# only, installs the app, checks it, and then closes them again.
set -euo pipefail
cd "$(dirname "$0")/.."

for tool in az curl npm sqlcmd terraform zip; do
  command -v "$tool" >/dev/null || { echo "Please install $tool first." >&2; exit 1; }
done
: "${ARM_SUBSCRIPTION_ID:?Set this to your personal subscription ID (see README)}"

tf() { terraform -chdir=infra "$@"; }

retry() { # retry <attempts> <command...>, 20 seconds apart
  local attempts=$1
  shift
  for ((i = 1; i <= attempts; i++)); do
    "$@" && return 0
    ((i < attempts)) && echo "Not ready yet (attempt $i of $attempts). Waiting 20 seconds..." >&2 && sleep 20
  done
  return 1
}

close_access() {
  echo "Closing public access..."
  if ! tf apply -input=false -auto-approve; then
    echo "WARNING: public access may still be open to your IP." >&2
    echo "Fix the error above, then run: terraform -chdir=infra apply" >&2
    echo "Or remove the whole lab: terraform -chdir=infra destroy" >&2
    exit 1
  fi
}

package=$(mktemp -d)
trap 'rm -rf "$package"' EXIT
cp -R app "$package/app"
(cd "$package/app" && rm -rf node_modules test && npm ci --omit=dev && zip -qr ../app.zip .)

my_ip=$(curl -4fsS https://api.ipify.org)
echo "Terraform will open access to $my_ip only. Review the plan before approving."
tf init -input=false
tf plan -input=false -var "setup_ip=$my_ip" -out "$package/lab.tfplan"

read -rp "Type yes to deploy this plan: " answer
if [[ $answer != yes ]]; then
  echo "Nothing was deployed."
  exit 0
fi

# Set before anything opens, so a deployment that stops partway is closed too.
trap 'rm -rf "$package"; close_access' EXIT
tf apply -input=false "$package/lab.tfplan"

echo "Giving the app read access to one table..."
retry 6 sqlcmd -b \
  -S "$(tf output -raw sql_server_fqdn)" \
  -d "$(tf output -raw sql_database_name)" \
  --authentication-method ActiveDirectoryDefault \
  -v "AppIdentity=$(tf output -raw app_identity_name)" \
  -i scripts/grant-app-access.sql

echo "Deploying the app..."
az webapp deploy \
  --subscription "$ARM_SUBSCRIPTION_ID" \
  --resource-group "$(tf output -raw resource_group_name)" \
  --name "$(tf output -raw app_name)" \
  --src-path "$package/app.zip" \
  --type zip \
  --output none

echo "Checking that the app can reach the database and vault..."
retry 30 curl -fsS "$(tf output -raw app_url)/checks"
echo
echo "Both private connections work."
