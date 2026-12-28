# Stops the legacy lab. Its data is kept for next time.
Set-Location (Split-Path -Parent $MyInvocation.MyCommand.Path)
docker compose stop
