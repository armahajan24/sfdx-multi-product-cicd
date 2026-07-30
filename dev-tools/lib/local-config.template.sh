#!/usr/bin/env bash
#
# local-config.template.sh
#
# Copy this once, then edit your copy:
#
#     cp dev-tools/lib/local-config.template.sh dev-tools/lib/local-config.sh
#
# `dev-tools/lib/local-config.sh` is git-ignored. It is per-developer and must
# never be committed — that is the whole reason this file is a template.
#
# CI does not use this file. In a runner, the org comes from the authentication
# step and these values fall back to sensible defaults.
#
# shellcheck shell=bash

# ---------------------------------------------------------------------------
# Required
# ---------------------------------------------------------------------------

# Alias of your Dev Hub. Scratch orgs are created against this org.
#   sf org login web --alias devhub --set-default-dev-hub
DEV_HUB_ALIAS="devhub"

# Alias for the scratch org this project rebuilds. If you keep several scratch
# orgs alive, give each checkout its own alias so `rebuild-scratch-org` in one
# does not destroy the org you are using in another.
SCRATCH_ORG_ALIAS="scratch"

# ---------------------------------------------------------------------------
# Optional
# ---------------------------------------------------------------------------

# How long a locally-built scratch org should live. CI overrides this to 1.
SCRATCH_ORG_DURATION_DAYS="7"

# Skip every confirmation prompt in dev-tools scripts. Convenient; also removes
# the last thing standing between you and deleting the wrong org.
# DEVTOOLS_ASSUME_YES="1"

# Pipeline notifications. Leave empty locally — you do not need to tell the team
# channel that your laptop finished a scratch org build.
#
# NEVER put a real webhook URL in a file that is tracked by git. In CI this comes
# from a repository secret. See docs/10-org-auth-and-secret-rotation.md
NOTIFY_WEBHOOK_URL="${NOTIFY_WEBHOOK_URL:-}"

# Disable coloured output (also honours the standard NO_COLOR).
# NO_COLOR="1"
