$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')
# Fuente: doc oficial "Install the WebLogic Kubernetes Operator" (R-04).
try {
    $v = Read-VersionsEnv -Require @('OPERATOR_VERSION', 'OPERATOR_NS', 'WCSITES_NS')
    $opNs = $v['OPERATOR_NS']; $wcNs = $v['WCSITES_NS']; $ver = $v['OPERATOR_VERSION']

    & (Join-Path $PSScriptRoot 'verify\check-cluster.ps1')
    if ($LASTEXITCODE -ne 0) { throw "Precondición: check cluster en FAIL." }

    foreach ($ns in $opNs, $wcNs) {
        if (-not (Invoke-Quiet kubectl get ns $ns)) { Invoke-Kubectl create namespace $ns | Out-Null }
    }
    Invoke-Kubectl label ns $wcNs weblogic-operator=enabled --overwrite | Out-Null

    if (-not (Invoke-Quiet kubectl -n $opNs get sa operator-sa)) { Invoke-Kubectl -n $opNs create serviceaccount operator-sa | Out-Null }

    & helm repo add weblogic-operator https://oracle.github.io/weblogic-kubernetes-operator/charts --force-update | Out-Null
    & helm repo update | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "helm repo update falló (¿proxy?)" }

    & helm upgrade --install weblogic-operator weblogic-operator/weblogic-operator `
        --version $ver -n $opNs `
        --set serviceAccount=operator-sa `
        --set "domainNamespaces={$wcNs}" `
        --wait --timeout 5m
    if ($LASTEXITCODE -ne 0) { throw "helm install del operador $ver falló" }
} catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

& (Join-Path $PSScriptRoot 'verify\check-operator.ps1')
exit $LASTEXITCODE
