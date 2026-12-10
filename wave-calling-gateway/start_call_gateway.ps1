[CmdletBinding()]
param(
    [ValidateRange(1024, 65535)][int]$Port = 8011,
    [string]$HostAddress = "0.0.0.0"
)

$ErrorActionPreference = "Stop"
$gatewayRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
Push-Location -LiteralPath $gatewayRoot
try {
    Write-Host "Checking WAVE Calls gateway configuration..."
    & python -m gateway.config_check
    if ($LASTEXITCODE -ne 0) {
        throw "WAVE Calls gateway configuration is incomplete. Set server environment variables, then retry."
    }
    Write-Host "Starting dedicated WAVE Calls gateway on ${HostAddress}:$Port"
    & python -m uvicorn gateway.call_translate_app:app --host $HostAddress --port $Port --workers 1
    if ($LASTEXITCODE -ne 0) { throw "WAVE Calls gateway exited with code $LASTEXITCODE" }
} finally {
    Pop-Location
}
