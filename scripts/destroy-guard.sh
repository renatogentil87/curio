#!/bin/bash
echo "Hello, I am the guard"

#stop on any error encountered
set -eu
# read the file passed or else read plan.json
PLAN_FILE="${1:-plan.json}"
# if it is not a file, error out
if [ ! -f "$PLAN_FILE" ]; then
  echo "ERROR: cannot find $PLAN_FILE"
  exit 1
fi
#Grab the items that are meant to be deleted only
FILTER='(.resource_changes // [])[] | select(.type != "aws_ecs_task_definition") | select(.change.actions | index("delete"))'
#count the items to be deleted
DESTROYS=$(jq "[$FILTER] | length" "$PLAN_FILE")
echo "Things that would be destroyed: $DESTROYS"
if [ "$DESTROYS" -eq 0 ]; then
  echo "Nothing to destroy. All clear."
  exit 0
fi
echo "These resources would be DESTROYED:"
jq -r "$FILTER | .address" "$PLAN_FILE"
COMMIT_MESSAGE="${COMMIT_MESSAGE:-}"
if echo "$COMMIT_MESSAGE" | grep -qF '[allow-destroy]'; then
  echo "Found [allow-destroy] in the commit message. Destroy permitted."
  exit 0
fi
echo "BLOCKED: add [allow-destroy] to the commit message to proceed."
exit 1



