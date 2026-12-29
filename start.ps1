<#
  Starts the legacy lab: a pretend on-prem server on this computer for building agents.
  The first time, it asks you to accept the SQL Server Developer license and makes passwords
  (kept in legacy-lab\.env, which git ignores).

    powershell -ExecutionPolicy Bypass -File legacy-lab\start.ps1

  At the end it prints what to enter in Point (Bridge > Connections > Connect a system).
#>
param([switch]$ConfigureBridge)
$ErrorActionPreference = "Stop"
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $here

if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
  throw "Docker isn't installed. Install Docker Desktop, start it once, then run this again."
}
docker info --format "{{.ServerVersion}}" *> $null
if ($LASTEXITCODE -ne 0) { throw "Docker Desktop isn't running. Start it from the Start menu, wait until it says it's running, then try again." }

function New-LabPassword {
  $sets = "ABCDEFGHJKLMNPQRSTUVWXYZ", "abcdefghijkmnpqrstuvwxyz", "23456789", "-_!"
  $rng = [Security.Cryptography.RandomNumberGenerator]::Create()
  $pick = { param($s) $b = New-Object byte[] 1; $rng.GetBytes($b); $s[$b[0] % $s.Length] }
  $chars = @($sets | ForEach-Object { & $pick $_ })
  $all = -join $sets
  1..20 | ForEach-Object { $chars += & $pick $all }
  -join ($chars | Sort-Object { Get-Random })
}

$envFile = Join-Path $here ".env"
if (-not (Test-Path $envFile)) {
  Write-Host ""
  Write-Host "The lab runs Microsoft SQL Server 2022 Developer edition: free, for development and testing only."
  Write-Host "Its license terms are linked from https://hub.docker.com/r/microsoft/mssql-server"
  $answer = Read-Host "Type YES to accept the SQL Server license terms"
  if ($answer -cne "YES") { throw "The license wasn't accepted, so the lab wasn't started." }
  @("MSSQL_ACCEPT_EULA=Y", "SA_PASSWORD=$(New-LabPassword)", "READER_PASSWORD=$(New-LabPassword)", "ORDERS_PASSWORD=$(New-LabPassword)") | Set-Content -Encoding ascii $envFile
  Write-Host "Made passwords in legacy-lab\.env (git ignores it)."
}
# Labs made before the order intake have no password for its login yet.
if (-not (Select-String -Path $envFile -Pattern '^ORDERS_PASSWORD=' -Quiet)) {
  Add-Content -Encoding ascii $envFile "ORDERS_PASSWORD=$(New-LabPassword)"
  Write-Host "Added a password for the order intake login to legacy-lab\.env."
}

docker compose up -d --build
if ($LASTEXITCODE -ne 0) { throw "Docker couldn't start the lab." }

Write-Host "Setting up the legacy systems (the first time takes a few minutes)..."
$deadline = (Get-Date).AddMinutes(10)
do {
  Start-Sleep -Seconds 5
  docker compose exec -T lab test -f /tmp/ready *> $null
  $ready = $LASTEXITCODE -eq 0
} until ($ready -or (Get-Date) -gt $deadline)
if (-not $ready) { docker compose logs --tail 30 lab; throw "The lab didn't get ready. The log above says why." }

if ($ConfigureBridge) {
  Write-Host "-ConfigureBridge is no longer needed: Bridge connects to the lab itself. Use the details below in Point."
}

Write-Host ""
Write-Host "The legacy lab is running."
Write-Host "  SQL Server:  localhost,14333  (databases Fabrix, Ledger, People, Sales, StockLevel; read-only login point_reader)"
Write-Host "  Exports:     legacy-lab\exports\Fabrix, Ledger, People (new files each night after 2am)"
Write-Host ""
Write-Host "To connect it, open Point: Bridge > Connections > Connect a system > A database."
Write-Host "  Server:      localhost,14333, and tick ""Trust the server's own certificate"""
Write-Host "  Database:    Fabrix, Sales, Ledger, People or StockLevel (one connection each)"
Write-Host "  Login:       point_reader, with READER_PASSWORD from legacy-lab\.env"
Write-Host "  Orders:      to let Bridge add accepted orders to Sales, use login point_orders with ORDERS_PASSWORD,"
Write-Host "               procedure intake.usp_AddOrder (it can run that procedure and nothing else)."
Write-Host "For the export files, choose ""Report files a system exports"": Bridge sets up a relay for them."
