# EP3.5-07: conecta el API Gateway con el borde TLS (Caddy) de la EC2 de apps.
#   - Cada integracion pasa a https://<EdgeHost> y sobrescribe X-Gateway-Secret (el BFF exige ese header).
#   - CORS expone Retry-After para que el navegador lea el 429.
#   - Throttling del stage como tope grueso; el limite fino por IP lo aplica el BFF.
# El secreto sale de SSM (/barriodigital/GATEWAY_SECRET) y no se imprime. Requiere AWS CLI con sesion vigente.
# Uso: .\apps\scripts\ep35-07-edge.ps1 -EdgeHost 54-1-2-3.sslip.io [-DryRun] [-RatePerSecond 100 -Burst 200]
#      -GatewaySecret solo si se quiere forzar un valor (p. ej. "nuevo,viejo" no aplica: el Gateway envia uno solo)

param(
  [Parameter(Mandatory)][string]$EdgeHost,
  [string]$ApiName = "barriodigital-http",
  [string]$Region = "us-east-1",
  [string]$GatewaySecret = "",
  [int]$RatePerSecond = 100,
  [int]$Burst = 200,
  [switch]$DryRun
)

$ErrorActionPreference = "Stop"

function Invoke-AwsJson {
  param([Parameter(ValueFromRemainingArguments = $true)][string[]]$AwsArgs)
  $raw = & aws @AwsArgs --region $Region --output json 2>&1
  if ($LASTEXITCODE -ne 0) { throw "aws $($AwsArgs[0..2] -join ' '): $raw" }
  if ([string]::IsNullOrWhiteSpace("$raw")) { return $null }
  return ("$raw" | ConvertFrom-Json)
}

$api = (Invoke-AwsJson apigatewayv2 get-apis).Items | Where-Object { $_.Name -eq $ApiName } | Select-Object -First 1
if (-not $api) { throw "API '$ApiName' no encontrada" }
$ApiId = $api.ApiId
Write-Host "API: $ApiName ($ApiId) -> https://$EdgeHost"

if (-not $GatewaySecret) {
  $GatewaySecret = (& aws ssm get-parameter --region $Region --name /barriodigital/GATEWAY_SECRET --with-decryption --query Parameter.Value --output text)
  if ($LASTEXITCODE -ne 0 -or -not $GatewaySecret) { throw "No se pudo leer /barriodigital/GATEWAY_SECRET" }
}

$tmp = Join-Path ([IO.Path]::GetTempPath()) ("edge07-" + [guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
  foreach ($i in (Invoke-AwsJson apigatewayv2 get-integrations --api-id $ApiId).Items) {
    $uri = $i.IntegrationUri -replace '^https?://[^/]+', "https://$EdgeHost"
    $params = @{}
    if ($i.RequestParameters) { $i.RequestParameters.PSObject.Properties | ForEach-Object { $params[$_.Name] = $_.Value } }
    $params['overwrite:header.X-Gateway-Secret'] = $GatewaySecret
    Write-Host "integ $($i.IntegrationId): $($i.IntegrationUri) -> $uri"
    if ($DryRun) { continue }
    $file = Join-Path $tmp "$($i.IntegrationId).json"
    @{ ApiId = $ApiId; IntegrationId = $i.IntegrationId; IntegrationUri = $uri; RequestParameters = $params } |
      ConvertTo-Json -Depth 5 | Set-Content -Path $file -Encoding ascii
    Invoke-AwsJson apigatewayv2 update-integration --cli-input-json "file://$file" | Out-Null
  }

  $cors = $api.CorsConfiguration
  $expose = @($cors.ExposeHeaders) + @('retry-after') | Where-Object { $_ } | Select-Object -Unique
  $corsBody = @{
    AllowHeaders = @($cors.AllowHeaders); AllowMethods = @($cors.AllowMethods); AllowOrigins = @($cors.AllowOrigins)
    ExposeHeaders = @($expose); MaxAge = [int]$cors.MaxAge
  }
  Write-Host "CORS expone: $($expose -join ', ')"
  if (-not $DryRun) {
    $file = Join-Path $tmp "cors.json"
    @{ ApiId = $ApiId; CorsConfiguration = $corsBody } | ConvertTo-Json -Depth 5 | Set-Content -Path $file -Encoding ascii
    Invoke-AwsJson apigatewayv2 update-api --cli-input-json "file://$file" | Out-Null

    Invoke-AwsJson apigatewayv2 update-stage --api-id $ApiId --stage-name '$default' `
      --default-route-settings "ThrottlingRateLimit=$RatePerSecond,ThrottlingBurstLimit=$Burst" | Out-Null
    Write-Host "Throttling del stage: $RatePerSecond req/s, burst $Burst"
  }
}
finally {
  Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
}
Write-Host "Listo."