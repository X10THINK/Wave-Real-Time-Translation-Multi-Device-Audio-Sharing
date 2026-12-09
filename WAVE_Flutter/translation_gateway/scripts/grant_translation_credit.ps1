param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[0-9a-fA-F-]{36}$')]
    [string]$UserId,

    [Parameter(Mandatory = $false)]
    [ValidateRange(1, 10080)]
    [int]$Minutes = 60
)

$ErrorActionPreference = 'Stop'

$supabaseUrl = [Environment]::GetEnvironmentVariable('SUPABASE_URL', 'User')
$serviceKey = [Environment]::GetEnvironmentVariable('SUPABASE_SERVICE_ROLE_KEY', 'User')

if ([string]::IsNullOrWhiteSpace($supabaseUrl) -or
    [string]::IsNullOrWhiteSpace($serviceKey)) {
    throw 'SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY must be set in the Windows user environment.'
}

$milliseconds = [int64]$Minutes * 60 * 1000
$headers = @{
    apikey = $serviceKey
    'User-Agent' = 'WAVE-Server-Admin/1.0'
    Prefer = 'resolution=merge-duplicates,return=representation'
}

$endpoint = $supabaseUrl.TrimEnd('/') + '/rest/v1/wave_translation_wallets?on_conflict=user_id'
$existing = Invoke-RestMethod `
    -Uri ($supabaseUrl.TrimEnd('/') + "/rest/v1/wave_translation_wallets?user_id=eq.$UserId&select=remaining_ms") `
    -Headers @{ apikey = $serviceKey; 'User-Agent' = 'WAVE-Server-Admin/1.0' } `
    -Method Get `
    -TimeoutSec 30

$currentMilliseconds = if (@($existing).Count -gt 0) {
    [int64]$existing[0].remaining_ms
} else {
    0
}

$body = @{
    user_id = $UserId
    remaining_ms = $currentMilliseconds + $milliseconds
    updated_at = [DateTime]::UtcNow.ToString('o')
} | ConvertTo-Json

$result = Invoke-RestMethod `
    -Uri $endpoint `
    -Headers $headers `
    -Method Post `
    -ContentType 'application/json' `
    -Body $body `
    -TimeoutSec 30

$remaining = [int64]$result[0].remaining_ms
Write-Output "Translation credit granted. Remaining minutes: $([Math]::Round($remaining / 60000, 2))"

