#!/bin/bash
# cron job amz-hunter: runs amz-step.sh as this role (see the role list at the top of amz-step.sh)
export AMZ_ROLE=hunter
exec bash "$HOME/.hermes/profiles/amzhunter/scripts/amz-step.sh" "$@"
