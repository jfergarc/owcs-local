param(
    [Parameter(Mandatory)][int]$Port,
    [string]$ExtraSourceRange,
    [switch]$SkipOriginFilter
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')
# Fuente: specs/002-weblogic-remote-console (contracts/scripts-cli.md, manifests.md, research.md R-02..R-04).
# Doc oficial: Traefik 2.11 "IPAllowList" (traefik.io/v1alpha1) y "Kubernetes Ingress" (router.middlewares).
# Ningun paso imprime credenciales: esta fase no necesita autenticarse.
try {
    $v = Read-VersionsEnv -Require @('WCSITES_NS', 'DOMAIN_UID')
    $ns = $v['WCSITES_NS']; $uid = $v['DOMAIN_UID']

    # Precondicion: ruta publica del chart en PASS (si no, el middleware custom-header no esta garantizado).
    & (Join-Path $PSScriptRoot 'verify\check-ingress.ps1') -Port $Port
    if ($LASTEXITCODE -ne 0) { throw "Precondicion: check-ingress en FAIL (ejecute 50-ingress.ps1 primero)." }

    # El middleware del chart es traefik.io/v1alpha1. OJO: 'kubectl get middleware' resuelve al grupo traefik.containo.us
    # (CRD antiguo, vacio), por eso se pide el grupo explicito.
    if (-not (Invoke-Quiet kubectl -n $ns get middlewares.traefik.io custom-header --no-headers)) {
        throw "No existe el Middleware 'custom-header' (traefik.io) en $ns; lo crea el chart ingress-per-domain. No se inventa el nombre."
    }

    # Origenes admitidos (R-03). El Traefik de k3s publica el hostPort con el svclb (klipper): para clientes locales
    # (localhost, WSL2) Traefik ve como origen la IP del pod svclb-traefik, no 127.0.0.1 ni la IP del enlace WSL2.
    # [PoC] Medida en esta maquina (ver docs/procedimiento.md): origen observado = IP del pod svclb-traefik.
    $sources = [System.Collections.Generic.List[string]]::new()
    $sources.Add('127.0.0.1/32')
    if ($SkipOriginFilter) {
        Write-PocNote 'Sin filtro de origen (-SkipOriginFilter): la ruta /management queda accesible desde la red. Solo diagnostico.'
    } else {
        $svcIps = (Invoke-Kubectl -n kube-system get pods -l 'svccontroller.k3s.cattle.io/svcname=traefik' -o 'jsonpath={.items[*].status.podIP}').Trim()
        if ($svcIps) {
            foreach ($ip in ($svcIps -split '\s+' | Where-Object { $_ })) { $sources.Add("$ip/32") }
        } else {
            Write-Host 'Aviso: no se encontro el pod svclb-traefik; solo se admite 127.0.0.1/32. Si el acceso desde Windows da 403, revisar la medida (docs/procedimiento.md).'
        }
    }
    if ($ExtraSourceRange) {
        # Solo direcciones /32: nunca rangos de red (FR-004, R-03).
        $extra = $ExtraSourceRange.Trim()
        if ($extra -notmatch '/32$') { $extra = "$extra/32" }
        if ($extra -notmatch '^\d{1,3}(\.\d{1,3}){3}/32$') { throw "ExtraSourceRange '$ExtraSourceRange' no es una IPv4 /32." }
        $sources.Add($extra)
    }
    $allowed = @($sources | Select-Object -Unique)

    $adminName = $null; $adminPort = $null
    foreach ($line in Get-Content (Join-Path (Get-RepoRoot) 'config\wcsites\ingress-values.yaml')) {
        if ($line -match '^\s*adminServerName:\s*(\S+)') { $adminName = $Matches[1] }
        if ($line -match '^\s*adminServerPort:\s*(\d+)') { $adminPort = $Matches[1] }
    }
    if (-not $adminName -or -not $adminPort) { throw 'No se pudo leer adminServerName/adminServerPort de config\wcsites\ingress-values.yaml.' }

    # Get-RenderedYaml sustituye __CLAVE__ por Tokens[CLAVE] (claves SIN guiones bajos).
    $tk = @{
        WCSITES_NS        = $ns
        DOMAIN_UID        = $uid
        ADMIN_SERVER_NAME = $adminName
        ADMIN_PORT        = $adminPort
        ALLOWED_SOURCES   = ($allowed -join ', ')
    }
    $rendered = Get-RenderedYaml (Join-Path (Get-RepoRoot) 'config\wcsites\remote-console.yaml') $tk
    # Guarda: un token sin sustituir dejaria la ruta invalida; no se aplica nada a medias.
    if ($rendered -match '__[A-Z][A-Z0-9_]*__') { throw "remote-console.yaml: token sin sustituir ($($Matches[0]))." }

    $docs = $rendered -split '(?m)^---\s*$'
    $mw = $docs | Where-Object { $_ -match '(?m)^kind: Middleware' } | Select-Object -First 1
    $ing = $docs | Where-Object { $_ -match '(?m)^kind: Ingress' } | Select-Object -First 1
    if (-not $ing) { throw 'Plantilla remote-console.yaml sin objeto Ingress.' }

    if ($SkipOriginFilter) {
        # Sin filtro: el Ingress no referencia el middleware y este se borra si existia.
        $ing = $ing.Replace("$ns-$uid-remote-console-allow-local@kubernetescrd,", '')
        $toApply = $ing
    } else {
        $toApply = "$mw`n---`n$ing"
    }

    $tmp = Join-Path $env:TEMP 'owcs-remote-console.yaml'
    Set-Content -Path $tmp -Value $toApply -Encoding ASCII
    Write-Host (Invoke-Kubectl apply -f $tmp)
    Remove-Item $tmp -ErrorAction SilentlyContinue
    # Orden: primero el Ingress deja de referenciar el middleware y luego se borra (si no, Traefik deja el router en error).
    if ($SkipOriginFilter) {
        Invoke-Quiet kubectl -n $ns delete middlewares.traefik.io "$uid-remote-console-allow-local" --ignore-not-found | Out-Null
    }

    Write-Host ("Origenes admitidos por el filtro: " + ($allowed -join ', '))
    Write-PocNote 'Ruta /management publicada por el Ingress propio (no por el chart) en HTTP sin TLS' 'Traefik IPAllowList; FR-003/FR-004'
    Write-Host "Ruta aplicada en ${ns}: $uid-remote-console -> ${uid}-${adminName}:$adminPort (/management)."
    Write-Host 'Recordatorio: el check de la fase valida la ruta; aplicar dos veces deja el mismo estado.'
} catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

$check = Join-Path $PSScriptRoot 'verify\check-remote-console.ps1'
if (Test-Path $check) {
    $chkArgs = @{ Port = $Port }
    if ($SkipOriginFilter) { $chkArgs['SkipOriginFilter'] = $true }
    & $check @chkArgs
    exit $LASTEXITCODE
}
Write-Host 'Aviso: verify\check-remote-console.ps1 aun no existe; no se ha comprobado la ruta.'
exit 0
