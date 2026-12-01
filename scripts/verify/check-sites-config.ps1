param([Parameter(Mandatory)][int]$Port, [int]$MaxMinutes = 10)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\lib\common.ps1')
# Check 6 (manual guiado): confirmación interactiva + curl a /sites/ + tiempo hasta el contenido de prueba (SC-004).
$phase = 'sites-config'
try {
    $steps = @(
        'sitesconfigsetup completado (sin cambiar sites-config)',
        'managed reiniciado y 1/1 Running',
        'cookieserver.validnames=JSESSIONID,sticky configurado',
        'login de administración correcto',
        'contenido de prueba creado y visible'
    )
    foreach ($s in $steps) {
        $a = Read-Host "¿$s? (s/n)"
        if ($a -notmatch '^[sSyY]') { Write-CheckResult $phase FAIL "paso no confirmado: $s" }
    }

    $code = (& curl.exe -s -o NUL -w '%{http_code}' --max-time 30 "http://localhost:$Port/sites/") -join ''
    if ($code -notin '200', '302') { Write-CheckResult $phase FAIL "/sites/ respondió $code tras el reinicio del managed" }

    # Tiempo: minutos desde dominio Ready hasta contenido de prueba (informativo, no bloquea)
    $t = Read-Host "Minutos transcurridos desde dominio Ready hasta contenido de prueba (número)"
    $mins = 0
    if ([int]::TryParse($t, [ref]$mins)) {
        $timing = if ($mins -lt $MaxMinutes) { "SC-004 OK ($mins min < $MaxMinutes)" } else { "SC-004 FUERA de objetivo ($mins min >= $MaxMinutes)" }
    } else { $timing = 'SC-004 sin dato' }

    Write-CheckResult $phase PASS "confirmaciones OK, /sites/=$code; $timing"
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}
