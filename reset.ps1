# Deletes the legacy lab's databases and exports so the next start builds them afresh.
Set-Location (Split-Path -Parent $MyInvocation.MyCommand.Path)
$answer = Read-Host "This deletes the lab's databases and exports. Type RESET to go ahead"
if ($answer -cne "RESET") { Write-Host "Nothing was deleted."; exit }
docker compose down -v
Remove-Item -Recurse -Force exports -ErrorAction SilentlyContinue
Write-Host "Done. Run start.ps1 to build the lab again."
