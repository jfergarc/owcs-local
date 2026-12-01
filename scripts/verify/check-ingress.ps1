param([Parameter(Mandatory)][int]$Port)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\lib\common.ps1')
$phase = 'ingress'
try {
    $bad = @()
    $codes = @()
    foreach ($path in '/console', '/sites/sitesconfigsetup') {
        $code = (& curl.exe -s -o NUL -w '%{http_code}' --max-time 30 "http://localhost:$Port$path") -join ''
        $codes += "$path=$code"
        # PASS = respuesta de la aplicación (200/302). 404 = Traefik sin ruta; 000 = conexión rechazada.
        if ($code -notin '200', '302') { $bad += "$path=$code" }
    }
    if ($bad.Count -gt 0) {
        Write-CheckResult $phase FAIL ("respuesta inesperada: " + ($bad -join ', ') + " (404=ruta Traefik ausente, 000=conexión rechazada)")
    }
    Write-CheckResult $phase PASS ("localhost:$Port " + ($codes -join ' '))
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}
