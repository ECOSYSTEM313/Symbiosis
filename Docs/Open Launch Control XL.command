#!/bin/sh
set -eu
cd "$(dirname "$0")"
exec "./Open Controllers.command" --xl
