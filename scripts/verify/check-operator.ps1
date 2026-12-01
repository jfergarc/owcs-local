$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\lib\common.ps1')
$phase = 'operator'
try {
    $v = Read-VersionsEnv -Require @('OPERATOR_VERSION', 'OPERATOR_NS', 'WCSITES_NS')
    $ns = $v['OPERATOR_NS']; $ver = $v['OPERATOR_VERSION']

    $helmList = (& helm list -n $ns -o json | ConvertFrom-Json)
    $r = $helmList | Where-Object { $_.name -eq 'weblogic-operator' }
    if (-not $r) { Write-CheckResult $phase FAIL "release 'weblogic-operator' no encontrada en $ns" }
    if ($r.chart -notmatch [regex]::Escape("-$ver") -or $r.status -ne 'deployed') {
        Write-CheckResult $phase FAIL "chart $($r.chart) / estado $($r.status); se esperaba chart $ver deployed"
    }

    $pods = Invoke-Kubectl get pods -n $ns -l app=weblogic-operator -o json | ConvertFrom-Json
    if ($pods.items.Count -lt 1) { Write-CheckResult $phase FAIL "sin pods del operador en $ns" }
    foreach ($p in $pods.items) {
        $ready = ($p.status.containerStatuses | Where-Object { -not $_.ready }).Count -eq 0
        if ($p.status.phase -ne 'Running' -or -not $ready) { Write-CheckResult $phase FAIL "pod $($p.metadata.name) no Running/Ready" }
        foreach ($c in $p.spec.containers) {
            if ($c.image -notmatch ":$([regex]::Escape($ver))$") { Write-CheckResult $phase FAIL "imagen $($c.image) no tiene tag $ver" }
        }
    }

    $label = Invoke-Kubectl get ns $v['WCSITES_NS'] -o jsonpath='{.metadata.labels.weblogic-operator}'
    if ($label -ne 'enabled') { Write-CheckResult $phase FAIL "ns $($v['WCSITES_NS']) sin label weblogic-operator=enabled" }

    Write-CheckResult $phase PASS "operador $ver Running/Ready; $($v['WCSITES_NS']) vigilado"
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}
