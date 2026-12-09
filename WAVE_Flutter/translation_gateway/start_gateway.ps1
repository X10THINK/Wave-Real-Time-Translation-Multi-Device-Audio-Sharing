[CmdletBinding()]
param(
    [ValidateRange(1024, 65535)][int]$Port = 8098,
    [string]$HostAddress = "0.0.0.0"
)

$ErrorActionPreference = "Stop"
$gatewayRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Push-Location -LiteralPath $gatewayRoot
try {
    Write-Host "Checking WAVE gateway configuration..."
    & python -m gateway.config_check
    if ($LASTEXITCODE -ne 0) {
        throw "Gateway configuration is incomplete. Set server environment variables, then retry."
    }
    Write-Host "Starting WAVE gateway on ${HostAddress}:$Port"
    & python -m uvicorn gateway.app:app --host $HostAddress --port $Port
    if ($LASTEXITCODE -ne 0) { throw "Gateway exited with code $LASTEXITCODE" }
} finally {
    Pop-Location
}
