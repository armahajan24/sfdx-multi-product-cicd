#!/usr/bin/env bash
#
# shared-functions.sh — the single shared library behind every dev-tools script.
#
# Sourced, never executed. Every script in dev-tools/ starts with:
#
#     source "$(dirname "$0")/lib/shared-functions.sh"
#
# Design rules this file follows, learned the hard way:
#
#   1. Commands are built as ARRAYS and executed directly — never as a string
#      passed to eval or exec. String commands break on any path containing a
#      space and are a shell-injection vector when any part is user-supplied.
#   2. Nothing here calls `exit` on the caller's behalf except where documented.
#      A library that exits is impossible to compose.
#   3. Credentials are read from the environment and never logged, never
#      written to disk unprotected, and never interpolated into a printed
#      command.
#   4. Every `sf` invocation that matters is checked. Salesforce commands can
#      exit 0 while reporting failure inside their JSON.
#
# shellcheck shell=bash

# Idempotent: safe to source more than once.
if [ -n "${DEVTOOLS_LIB_LOADED:-}" ]; then
  return 0
fi
DEVTOOLS_LIB_LOADED=1

# ---------------------------------------------------------------------------
# Bootstrap
# ---------------------------------------------------------------------------

# Resolve the project root from this file's location, so scripts work no matter
# where they are invoked from.
DEVTOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_ROOT="$(cd "${DEVTOOLS_DIR}/.." && pwd)"
export DEVTOOLS_DIR PROJECT_ROOT

# ---------------------------------------------------------------------------
# Logging
#
# Colour only when attached to a terminal. CI logs get plain text, which keeps
# them greppable and free of escape-sequence noise.
# ---------------------------------------------------------------------------

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  readonly C_RESET=$'\033[0m'
  readonly C_BOLD=$'\033[1m'
  readonly C_DIM=$'\033[2m'
  readonly C_RED=$'\033[31m'
  readonly C_GREEN=$'\033[32m'
  readonly C_YELLOW=$'\033[33m'
  readonly C_BLUE=$'\033[34m'
else
  readonly C_RESET="" C_BOLD="" C_DIM="" C_RED="" C_GREEN="" C_YELLOW="" C_BLUE=""
fi

_STEP_NUMBER=0
_STEP_TOTAL=0

# setStepCount <n> — declare how many steps this script has, for "Step 3 of 9".
setStepCount() {
  _STEP_TOTAL="$1"
  _STEP_NUMBER=0
}

logStep() {
  _STEP_NUMBER=$((_STEP_NUMBER + 1))
  echo ""
  if [ "${_STEP_TOTAL}" -gt 0 ]; then
    echo "${C_BOLD}${C_BLUE}==> Step ${_STEP_NUMBER} of ${_STEP_TOTAL}: $*${C_RESET}"
  else
    echo "${C_BOLD}${C_BLUE}==> $*${C_RESET}"
  fi
}

logInfo()    { echo "    $*"; }
logSuccess() { echo "${C_GREEN}    OK: $*${C_RESET}"; }
logWarning() { echo "${C_YELLOW}    WARNING: $*${C_RESET}" >&2; }
logError()   { echo "${C_RED}${C_BOLD}    ERROR: $*${C_RESET}" >&2; }

# logCommand <cmd...> — print a command before running it.
# Everything here is safe to print; secrets are passed via the environment and
# never appear as arguments.
logCommand() { echo "${C_DIM}    \$ $*${C_RESET}"; }

# die <message...> — log and exit non-zero. Callers use this; the library does not.
die() {
  logError "$@"
  exit 1
}

# ---------------------------------------------------------------------------
# Preconditions
# ---------------------------------------------------------------------------

requireCommands() {
  local missing=()
  local cmd
  for cmd in "$@"; do
    command -v "${cmd}" >/dev/null 2>&1 || missing+=("${cmd}")
  done
  if [ ${#missing[@]} -gt 0 ]; then
    logError "Missing required command(s): ${missing[*]}"
    logInfo "See SETUP.md for the prerequisite list."
    return 1
  fi
  return 0
}

isCI() { [ -n "${CI:-}" ] || [ -n "${GITHUB_ACTIONS:-}" ]; }

# confirmOrAbort <prompt> — interactive guard. Auto-approves in CI, because a
# prompt in a runner is a 6-hour timeout waiting to happen.
confirmOrAbort() {
  local prompt="$1"
  if isCI || [ -n "${DEVTOOLS_ASSUME_YES:-}" ]; then
    logInfo "Non-interactive: proceeding with '${prompt}'"
    return 0
  fi
  local reply
  read -r -p "${prompt} [y/N] " reply
  case "${reply}" in
    [yY] | [yY][eE][sS]) return 0 ;;
    *) die "Aborted." ;;
  esac
}

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------

# loadLocalConfig — developer-local settings. Optional in CI, required locally.
loadLocalConfig() {
  local config="${DEVTOOLS_DIR}/lib/local-config.sh"
  if [ -r "${config}" ]; then
    # shellcheck source=/dev/null
    source "${config}"
    return 0
  fi
  if isCI; then
    # CI gets its org from the auth step, not from local config.
    DEV_HUB_ALIAS="${DEV_HUB_ALIAS:-devhub}"
    SCRATCH_ORG_ALIAS="${SCRATCH_ORG_ALIAS:-scratch}"
    return 0
  fi
  logError "Missing ${config}"
  logInfo "Create it once with:"
  logInfo "  cp dev-tools/lib/local-config.template.sh dev-tools/lib/local-config.sh"
  return 1
}

# loadEnvironment <env> — read dev-tools/environments/<env>.env and validate it.
#
# This is the whole environment matrix. Adding a tier is adding a file here;
# it must never mean adding a script.
loadEnvironment() {
  local env_name="${1:-}"
  [ -n "${env_name}" ] || { logError "loadEnvironment: no environment given"; return 1; }

  local env_file="${DEVTOOLS_DIR}/environments/${env_name}.env"
  if [ ! -r "${env_file}" ]; then
    logError "Unknown environment '${env_name}' (no ${env_file})"
    logInfo "Available: $(cd "${DEVTOOLS_DIR}/environments" && ls -1 ./*.env 2>/dev/null | sed 's|^\./||; s|\.env$||' | tr '\n' ' ')"
    return 1
  fi

  # shellcheck source=/dev/null
  source "${env_file}"
  ENVIRONMENT_NAME="${env_name}"

  local required=(ORG_ALIAS TEST_LEVEL SHARED_DIRS OVERLAY_DIR)
  local var
  for var in "${required[@]}"; do
    if [ -z "${!var:-}" ]; then
      logError "${env_file} does not set required variable ${var}"
      return 1
    fi
  done

  logInfo "Environment: ${ENVIRONMENT_NAME}  org=${ORG_ALIAS}  testLevel=${TEST_LEVEL}"
  return 0
}

# ---------------------------------------------------------------------------
# Deployment target resolution
#
# The single place that decides which directories a given (environment, product)
# pair deploys. Both `deploy` and `validate` call this, so a check-only run can
# never diverge from the real one — which is the entire point of validating.
#
# Sets the global array DEPLOY_TARGETS.
# ---------------------------------------------------------------------------

buildDeployTargets() {
  local product="${1:-}"
  [ -n "${product}" ] || { logError "buildDeployTargets: no product given"; return 1; }

  DEPLOY_TARGETS=()

  # 1. Shared packages — deploy with every product.
  local dir
  for dir in ${SHARED_DIRS}; do
    [ -d "${PROJECT_ROOT}/${dir}" ] || { logError "SHARED_DIRS references missing directory '${dir}'"; return 1; }
    DEPLOY_TARGETS+=(--source-dir "${dir}")
  done

  # 2. The product's own packages. Resolved from a per-product variable so
  #    adding product-c is a config line, not a code branch.
  local product_var product_dirs
  product_var="$(echo "${product}" | tr '[:lower:]-' '[:upper:]_')_DIRS"   # product-a -> PRODUCT_A_DIRS
  product_dirs="${!product_var:-}"
  if [ -z "${product_dirs}" ]; then
    logError "Environment '${ENVIRONMENT_NAME}' does not define ${product_var}"
    logInfo "Add it to dev-tools/environments/${ENVIRONMENT_NAME}.env"
    return 1
  fi
  for dir in ${product_dirs}; do
    [ -d "${PROJECT_ROOT}/${dir}" ] || { logError "${product_var} references missing directory '${dir}'"; return 1; }
    DEPLOY_TARGETS+=(--source-dir "${dir}")
  done

  # 3. The environment config overlay — shared subdirectories.
  #    Enumerated rather than deploying OVERLAY_DIR wholesale, because the
  #    experience-site subdirectory is per-product (step 4).
  local sub
  for sub in ${OVERLAY_SHARED_SUBDIRS:-}; do
    local path="${OVERLAY_DIR}/${sub}"
    if [ -d "${PROJECT_ROOT}/${path}" ]; then
      DEPLOY_TARGETS+=(--source-dir "${path}")
    else
      # A missing overlay subdirectory in ONE environment is the classic
      # cause of "works in QA, missing in production". Warn loudly.
      logWarning "Overlay subdirectory '${path}' not found — every environment should have a counterpart. See docs/06."
    fi
  done

  # 4. The product's Experience Cloud site definition, if this product has one.
  local site
  site="$(resolveSiteName "${product}")"
  if [ -n "${site}" ]; then
    local site_dir="${OVERLAY_DIR}/experiences/${site}"
    local site_meta="${OVERLAY_DIR}/experiences/${site}.site-meta.xml"
    [ -d "${PROJECT_ROOT}/${site_dir}" ] && DEPLOY_TARGETS+=(--source-dir "${site_dir}")
    [ -f "${PROJECT_ROOT}/${site_meta}" ] && DEPLOY_TARGETS+=(--source-dir "${site_meta}")
  fi

  if [ ${#DEPLOY_TARGETS[@]} -eq 0 ]; then
    logError "Resolved zero deployment targets for ${product} in ${ENVIRONMENT_NAME}"
    return 1
  fi
  return 0
}

# resolveSiteName <product> — echoes the Experience Cloud site name, or nothing.
resolveSiteName() {
  local product="$1" site_var
  site_var="$(echo "${product}" | tr '[:lower:]-' '[:upper:]_')_SITE"
  echo "${!site_var:-}"
}

# ---------------------------------------------------------------------------
# Test class discovery
#
# Production deploys run RunSpecifiedTests with an explicit list rather than
# RunLocalTests. Rationale and tradeoffs: docs/05-deployment-and-test-strategy.md
#
# Sets the global array TEST_CLASS_FLAGS.
# ---------------------------------------------------------------------------

discoverTestClasses() {
  TEST_CLASS_FLAGS=()
  local count=0 file class

  # -l for filename-only, -i because @isTest casing is inconsistent in the wild.
  while IFS= read -r file; do
    class="$(basename "${file}" .cls)"
    TEST_CLASS_FLAGS+=(--tests "${class}")
    count=$((count + 1))
  done < <(grep -rl --include='*.cls' -i -E '@istest' "${PROJECT_ROOT}" 2>/dev/null | sort)

  if [ "${count}" -eq 0 ]; then
    logError "No test classes found. Refusing to deploy with an empty RunSpecifiedTests list."
    logInfo "An empty list silently deploys with no test coverage verification."
    return 1
  fi

  logInfo "Discovered ${count} test class(es)."

  # Written out purely for debugging a failed run — the list is long and the
  # command line in the log is hard to read.
  mkdir -p "${DEVTOOLS_DIR}/temp"
  printf '%s\n' "${TEST_CLASS_FLAGS[@]}" | paste -d' ' - - > "${DEVTOOLS_DIR}/temp/test-classes.txt"
  return 0
}

# ---------------------------------------------------------------------------
# Org operations
# ---------------------------------------------------------------------------

# createScratchOrg <alias> <durationDays>
createScratchOrg() {
  local alias="${1:-${SCRATCH_ORG_ALIAS}}"
  local days="${2:-7}"
  local def="${PROJECT_ROOT}/config/project-scratch-def.json"

  [ -r "${def}" ] || { logError "Scratch definition not found: ${def}"; return 1; }

  local cmd=(sf org create scratch
    --definition-file "${def}"
    --alias "${alias}"
    --target-dev-hub "${DEV_HUB_ALIAS}"
    --duration-days "${days}"
    --set-default
    --wait 30
    --json)

  logCommand "${cmd[@]}"
  local output
  output="$(cd "${PROJECT_ROOT}" && "${cmd[@]}")" || true

  # sf can exit non-zero AND emit useful JSON, so parse before deciding.
  local status
  status="$(echo "${output}" | jq -r '.status // 1')"
  if [ "${status}" != "0" ]; then
    logError "Scratch org creation failed."
    echo "${output}" | jq -r '.message // .name // .' >&2
    return 1
  fi

  logSuccess "Created scratch org '${alias}' ($(echo "${output}" | jq -r '.result.orgId')), expires in ${days} day(s)."
  return 0
}

deleteScratchOrg() {
  local alias="${1:-${SCRATCH_ORG_ALIAS}}"
  logCommand sf org delete scratch --target-org "${alias}" --no-prompt
  if (cd "${PROJECT_ROOT}" && sf org delete scratch --target-org "${alias}" --no-prompt >/dev/null 2>&1); then
    logSuccess "Deleted scratch org '${alias}'."
  else
    # Never fatal. A leaked scratch org costs a Dev Hub slot; a failed pipeline
    # on cleanup costs a debugging session.
    logWarning "Could not delete scratch org '${alias}'. It will expire on its own."
  fi
  return 0
}

# printOrgLoginUrl <alias> — for triage. Prints a one-click login to a failed org.
printOrgLoginUrl() {
  local alias="$1"
  logInfo "Log in to inspect the failed org:"
  (cd "${PROJECT_ROOT}" && sf org open --target-org "${alias}" --url-only 2>/dev/null) || true
}

resetSourceTracking() {
  local alias="$1"
  logCommand sf project reset tracking --target-org "${alias}" --no-prompt
  (cd "${PROJECT_ROOT}" && sf project reset tracking --target-org "${alias}" --no-prompt >/dev/null) \
    || logWarning "Could not reset source tracking."
  return 0
}

# ---------------------------------------------------------------------------
# Apex
# ---------------------------------------------------------------------------

# executeApexFile <alias> <path> — run an anonymous Apex file and fail on error.
#
# `sf apex run` exits 0 for Apex that compiled but threw. The JSON must be
# checked; this is the single most common silent failure in Salesforce CI.
executeApexFile() {
  local alias="$1" file="$2"

  if [ ! -r "${PROJECT_ROOT}/${file}" ]; then
    logError "Apex file not found: ${file}"
    return 1
  fi

  logCommand sf apex run --file "${file}" --target-org "${alias}" --json
  local output
  output="$(cd "${PROJECT_ROOT}" && sf apex run --file "${file}" --target-org "${alias}" --json)" || true

  local compiled success
  compiled="$(echo "${output}" | jq -r '.result.compiled // false')"
  success="$(echo "${output}" | jq -r '.result.success // false')"

  if [ "${compiled}" != "true" ]; then
    logError "Apex failed to compile: ${file}"
    echo "${output}" | jq -r '.result.compileProblem // "unknown compile error"' >&2
    return 1
  fi
  if [ "${success}" != "true" ]; then
    logError "Apex threw at runtime: ${file}"
    echo "${output}" | jq -r '.result.exceptionMessage // "unknown runtime error"' >&2
    echo "${output}" | jq -r '.result.exceptionStackTrace // ""' >&2
    return 1
  fi

  logSuccess "Ran ${file}"
  return 0
}

# assignPermissionSets <alias> <name...>
#
# Deliberately non-fatal: a permission set that is already assigned reports an
# error, and failing an org build over that helps nobody.
assignPermissionSets() {
  local alias="$1"; shift
  local name
  for name in "$@"; do
    logCommand sf org assign permset --name "${name}" --target-org "${alias}"
    if (cd "${PROJECT_ROOT}" && sf org assign permset --name "${name}" --target-org "${alias}" >/dev/null 2>&1); then
      logSuccess "Assigned permission set '${name}'."
    else
      logWarning "Could not assign permission set '${name}' (may already be assigned)."
    fi
  done
  return 0
}

# ---------------------------------------------------------------------------
# Experience Cloud
# ---------------------------------------------------------------------------

# publishSite <alias> <siteName>
#
# Publishing is asynchronous. `sf community publish` returns as soon as the job
# is queued, so a deploy that "succeeded" can leave the site serving the old
# build. This polls until the background operation actually finishes.
publishSite() {
  local alias="$1" site="$2"
  local max_wait="${SITE_PUBLISH_TIMEOUT_SECONDS:-600}"
  local waited=0 interval=10

  logCommand sf community publish --name "${site}" --target-org "${alias}"
  local output
  output="$(cd "${PROJECT_ROOT}" && sf community publish --name "${site}" --target-org "${alias}" --json)" || true

  if [ "$(echo "${output}" | jq -r '.status // 1')" != "0" ]; then
    logWarning "Publish request for site '${site}' was rejected."
    echo "${output}" | jq -r '.message // .' >&2
    return 1
  fi

  logInfo "Publish queued for '${site}'; waiting for the background operation to complete..."
  while [ "${waited}" -lt "${max_wait}" ]; do
    local pending
    pending="$(cd "${PROJECT_ROOT}" && sf data query \
      --query "SELECT Status FROM BackgroundOperation WHERE Status IN ('New','Queued','Running') AND Type = 'CommunityPublish'" \
      --target-org "${alias}" --json 2>/dev/null | jq -r '.result.totalSize // 0')"

    if [ "${pending}" = "0" ]; then
      logSuccess "Site '${site}' published."
      return 0
    fi
    sleep "${interval}"
    waited=$((waited + interval))
  done

  # Bounded, unlike the version this replaced — an unbounded poll turns a stuck
  # publish into a job that burns its entire timeout.
  logWarning "Site '${site}' publish did not complete within ${max_wait}s. Check the org."
  return 1
}

# ---------------------------------------------------------------------------
# Notifications
#
# Reads the webhook from the environment. Never hard-code a webhook URL in a
# tracked file — it is a credential, and a committed one is a public one.
# ---------------------------------------------------------------------------

notify() {
  local level="$1"; shift
  local message="$*"
  local run_ref="${CI_RUN_URL:-}"

  case "${level}" in
    success) logSuccess "${message}" ;;
    failure) logError   "${message}" ;;
    *)       logInfo    "${message}" ;;
  esac

  [ -n "${NOTIFY_WEBHOOK_URL:-}" ] || return 0
  requireCommands curl >/dev/null 2>&1 || return 0

  local icon="information_source"
  [ "${level}" = "success" ] && icon="white_check_mark"
  [ "${level}" = "failure" ] && icon="rotating_light"

  local text=":${icon}: ${message}"
  [ -n "${run_ref}" ] && text="${text}\n<${run_ref}|View run>"

  local payload
  payload="$(jq -nc --arg t "${text}" '{text: $t}')"

  # A failed notification must never fail a deployment.
  curl --silent --show-error --max-time 15 \
    -X POST -H 'Content-Type: application/json' \
    --data "${payload}" "${NOTIFY_WEBHOOK_URL}" >/dev/null 2>&1 \
    || logWarning "Notification delivery failed (ignored)."
  return 0
}
