$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\lib\common.ps1')
$phase = 'cluster'
try {
    $v = Read-VersionsEnv -Require @('K3S_VERSION', 'HELM_MIN')

    $nodes = Invoke-Kubectl get nodes --no-headers
    if (-not $nodes) { Write-CheckResult $phase FAIL 'sin nodos' }
    foreach ($n in ($nodes -split "`n")) {
        if ($n -notmatch '\sReady\s') { Write-CheckResult $phase FAIL "nodo no Ready: $n" }
    }

    $ver = (Invoke-Kubectl version -o json | ConvertFrom-Json).serverVersion
    $server = "$($ver.major).$($ver.minor)" -replace '[^\d\.]', ''
    $sv = [version]$server
    if ($sv -lt [version]'1.25' -or $sv -gt [version]'1.29') {
        Write-CheckResult $phase FAIL "K8s $($ver.gitVersion) fuera del rango 1.25-1.29"
    }
    if ($ver.gitVersion -notlike "$($v['K3S_VERSION'])*") {
        Write-CheckResult $phase FAIL "K8s $($ver.gitVersion) distinto de K3S_VERSION=$($v['K3S_VERSION'])"
    }

    $hv = ConvertTo-VersionObject ((& helm version --short) -join ' ')
    if (-not $hv -or $hv -lt [version]$v['HELM_MIN']) { Write-CheckResult $phase FAIL "helm $hv < $($v['HELM_MIN'])" }

    Write-CheckResult $phase PASS "nodo Ready, K8s $($ver.gitVersion), helm $hv"
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}
