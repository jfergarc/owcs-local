param(
    [Parameter(Mandatory)][int]$Port,
    [switch]$SkipOriginFilter
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\lib\common.ps1')
# Contrato: specs/002-weblogic-remote-console/contracts/phase-checks.md. Una sola linea PASS|FAIL, sin credenciales.
$phase = 'remote-console'
$base = "http://localhost:$Port"
$path = '/management/weblogic/latest/domainRuntime'
function Get-HttpCode([string]$url) {
    return ((& curl.exe -s -o NUL -w '%{http_code}' --max-time 30 $url) -join '')
}
try {
    $bad = @()
    $notes = @()

    # Bloque 1: ruta viva y que exige autenticacion (FR-007). Sonda anonima: nunca se envian credenciales.
    $c1 = Get-HttpCode "$base$path"
    $notes += "anonimo localhost:$Port$path=$c1"
    switch -Regex ($c1) {
        '^401$'         { }
        '^404$'         {
            # [PoC] Medido: con el dominio parado Traefik retira las rutas cuyo servicio no tiene endpoints y responde 404
            # (tambien en /console). Se distingue de una ruta ausente mirando los endpoints del AdminServer.
            $v = Read-VersionsEnv -Require @('WCSITES_NS', 'DOMAIN_UID')
            $ep = (Invoke-Quiet kubectl -n $v['WCSITES_NS'] get endpoints "$($v['DOMAIN_UID'])-adminserver" -o 'jsonpath={.subsets[*].addresses[*].ip}') -join ''
            if ($ep.Trim()) { $bad += 'ruta ausente (404: Ingress/Traefik sin ruta /management)' }
            else { $bad += 'dominio detenido: el AdminServer no tiene endpoints (Traefik responde 404)' }
        }
        '^000$'         { $bad += 'sin conexion (000: Traefik/Rancher Desktop caidos)' }
        '^50[234]$'     { $bad += "dominio detenido o admin no disponible ($c1)" }
        '^403$'         { $bad += 'el filtro de origen rechaza al usuario local (403)' }
        default         { $bad += "respuesta inesperada ($c1; se esperaba 401)" }
    }

    # Bloque 2: filtro de origen (FR-004). Origen no loopback = IPv4 del propio Windows en la LAN:
    # Traefik la ve distinta de la admitida (ver docs/procedimiento.md, medida T051). Debe dar 403.
    if ($SkipOriginFilter) {
        Write-PocNote 'bloque de filtro de origen omitido (-SkipOriginFilter): la exposicion no se ha comprobado' 'diagnostico manual'
        $notes += 'origen no loopback=no comprobado (-SkipOriginFilter)'
    } else {
        $lan = (Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
                Sort-Object RouteMetric | ForEach-Object { Get-NetIPAddress -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue } |
                Where-Object { $_.IPAddress -notmatch '^(127\.|169\.254\.)' } | Select-Object -First 1).IPAddress
        if (-not $lan) {
            $bad += 'filtro de origen no comprobable (no se encontro IPv4 LAN del anfitrion); comprobar a mano desde otro equipo'
        } else {
            $c2 = Get-HttpCode "http://${lan}:$Port$path"
            $notes += "origen no loopback http://${lan}:$Port$path=$c2"
            switch -Regex ($c2) {
                '^403$' { }
                '^(401|2\d\d|3\d\d)$' { $bad += "el filtro de origen no surte efecto ($c2 desde origen no admitido)" }
                '^404$' { $bad += 'no comprobable: la ruta no llega a ese punto de entrada (404)' }
                '^000$' { $bad += 'no comprobable: sin conexion al punto de entrada desde la IP LAN (000)' }
                default { $bad += "respuesta inesperada desde origen no admitido ($c2; se esperaba 403)" }
            }
        }
    }

    # Bloque 3: no regresion de las rutas publicas existentes (FR-008).
    foreach ($p in '/console', '/sites/sitesconfigsetup') {
        $c = Get-HttpCode "$base$p"
        $notes += "$p=$c"
        if ($c -notmatch '^[23]') { $bad += "ruta publica afectada: $p=$c" }
    }

    if ($bad.Count -gt 0) {
        Write-CheckResult $phase FAIL (($bad -join '; ') + ' | ' + ($notes -join ' '))
    }
    Write-CheckResult $phase PASS ("punto de entrada localhost:$Port " + ($notes -join ' '))
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}
