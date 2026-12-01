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
        # PASS = respuesta de la aplicacion. /console responde 307 hacia /console/welcome (redireccion de WLS),
        # asi que valen 2xx y 3xx. 404 = Traefik sin ruta; 000 = conexion rechazada; 5xx = error de la app.
        if ($code -notmatch '^[23]') { $bad += "$path=$code" }
    }
    if ($bad.Count -gt 0) {
        Write-CheckResult $phase FAIL ("respuesta inesperada: " + ($bad -join ', ') + " (404=ruta Traefik ausente, 000=conexion rechazada, 5xx=error de la app)")
    }
    Write-CheckResult $phase PASS ("localhost:$Port " + ($codes -join ' '))
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}
