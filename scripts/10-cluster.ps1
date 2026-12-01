$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')
# Fase cluster: Rancher Desktop aporta K8s; aquí solo se verifica contra versions.env.
try {
    $v = Read-VersionsEnv -Require @('K3S_VERSION')
} catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Cierre antes la tarea T010 (fijar K3S_VERSION)." -ForegroundColor Yellow
    exit 1
}
Write-PocNote "Oracle no documenta k3s/Rancher Desktop; se acepta K8s 1.25-1.29" 'doc oficial, requisitos de Kubernetes'

& (Join-Path $PSScriptRoot 'verify\check-cluster.ps1')
if ($LASTEXITCODE -ne 0) {
    Write-Host "El clúster no coincide con versions.env. Guía: config\rancher-desktop.md" -ForegroundColor Yellow
    exit 1
}
exit 0
