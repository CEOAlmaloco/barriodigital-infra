# Genera create-users.local.sql con las contrasenas de SSM (/barriodigital/ORACLE_*). No imprime valores.
# Ejecutar el resultado como ADMIN en Database Actions (Run Script). El archivo queda ignorado por git: borrarlo despues.
param([string]$Out = (Join-Path (Get-Location) 'create-users.local.sql'), [string]$Region = 'us-east-1')
$ErrorActionPreference = 'Stop'
$template = Join-Path $PSScriptRoot '..\db\create-users.sql'
$map = @{}
foreach ($s in 'REQUESTS','CATALOG','REPORT','AUDIT') {
  $map["pw_own_$($s.ToLower())"] = "ORACLE_${s}_OWNER_PASSWORD"
  $map["pw_app_$($s.ToLower())"] = "ORACLE_${s}_PASSWORD"
}
$defs = foreach ($k in ($map.Keys | Sort-Object)) {
  $v = aws ssm get-parameter --region $Region --name "/barriodigital/$($map[$k])" --with-decryption --query Parameter.Value --output text
  if ($LASTEXITCODE -ne 0 -or -not $v) { throw "Falta /barriodigital/$($map[$k]) en SSM (correr secrets/bootstrap-secrets.sh)" }
  "DEFINE $k = $v"
}
$body = [IO.File]::ReadAllText($template)
[IO.File]::WriteAllText($Out, (($defs -join "`n") + "`n" + $body), (New-Object Text.UTF8Encoding($false)))
Write-Host "Generado: $Out"