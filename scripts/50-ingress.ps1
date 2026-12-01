param(
    [Parameter(Mandatory)][int]$Port,
    [switch]$UseK3sTraefik
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')
# Fuente: doc oficial "Configure an Ingress (Traefik)" + chart ingress-per-domain de fmw-kubernetes (R-07).
try {
    $v = Read-VersionsEnv -Require @('WCSITES_NS', 'DOMAIN_UID')
    $ns = $v['WCSITES_NS']
    Initialize-WorkDir | Out-Null

    & (Join-Path $PSScriptRoot 'verify\check-domain.ps1')
    if ($LASTEXITCODE -ne 0) { throw "Precondición: check domain en FAIL." }

    # [PoC] Rancher Desktop puede traer Traefik (k3s) con CRDs propios: evitar duplicar.
    $k3sTraefik = Invoke-Quiet kubectl -n kube-system get deploy traefik --no-headers
    if ($k3sTraefik -and -not $UseK3sTraefik) {
        throw ("Traefik de k3s activo en kube-system. Opciones: (a) desactivarlo en Rancher Desktop (Preferences > Kubernetes > Enable Traefik) " +
               "y relanzar; (b) relanzar con -UseK3sTraefik (el puerto de acceso será el de su Service). Ver research.md R-07 / tarea T035.")
    }

    $wslCfg = ConvertTo-WslPath (Join-Path (Get-RepoRoot) 'config\wcsites')
    Invoke-Wsl "mkdir -p inputs && cp -f '$wslCfg/ingress-values.yaml' inputs/"

    # Helm dentro de WSL2 necesita KUBECONFIG explicito (kubectl es 'k3s kubectl' y usa /etc/rancher/k3s/k3s.yaml).
    $kcfg = Get-WslKubeConfig

    if (-not $UseK3sTraefik) {
        $v2 = Read-VersionsEnv -Require @('TRAEFIK_CHART_VERSION')
        Write-PocNote "Traefik instalado por Helm con Service NodePort $Port" 'doc oficial, Traefik >= 2.2.1; research.md R-07'
        Invoke-Wsl "export KUBECONFIG='$kcfg'; helm repo add traefik https://traefik.github.io/charts --force-update && helm repo update"
        $helmCmd = ("export KUBECONFIG='$kcfg'; helm upgrade --install traefik traefik/traefik --version '{0}' --namespace traefik --create-namespace " +
            "--set service.type=NodePort --set ports.web.nodePort={1} --set ports.web.exposedPort={1} --wait --timeout 5m") -f $v2['TRAEFIK_CHART_VERSION'], $Port
        Invoke-Wsl $helmCmd
    }

    $chart = (& wsl.exe bash -lc "find '$env:WORKDIR/fmw-kubernetes/OracleWebCenterSites/kubernetes/charts' -type d -name ingress-per-domain | head -n 1") | Select-Object -First 1
    if (-not $chart) { throw "No se encontró el chart ingress-per-domain en el clon de fmw-kubernetes." }
    Invoke-Wsl "export KUBECONFIG='$kcfg'; helm upgrade --install $($v['DOMAIN_UID'])-ingress '$($chart.Trim())' --namespace $ns -f inputs/ingress-values.yaml"
} catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

& (Join-Path $PSScriptRoot 'verify\check-ingress.ps1') -Port $Port
exit $LASTEXITCODE

