param([Parameter(Mandatory)][ValidateSet('Partial', 'Total')][string]$Level)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\lib\common.ps1')
$phase = "clean-$($Level.ToLower())"
function Exists([string[]]$k) { return [bool](Invoke-Quiet kubectl @k --no-headers) }
try {
    $v = Read-VersionsEnv -Require @('WCSITES_NS', 'OPERATOR_NS', 'DB_NS', 'DOMAIN_UID')
    $ns = $v['WCSITES_NS']; $uid = $v['DOMAIN_UID']
    $res = @()

    if (Exists @('get', 'ns', $ns)) {
        if (Exists @('-n', $ns, 'get', 'domain')) { $res += 'Domain' }
        if (Exists @('-n', $ns, 'get', 'pods')) { $res += "pods en $ns" }
    }
    if (Exists @('get', 'ns', 'traefik')) { $res += 'ns traefik' }
    if (Get-Command helm -ErrorAction SilentlyContinue) {
        if (Invoke-Quiet helm list -A -q | Where-Object { $_ -eq "$uid-ingress" -or $_ -eq 'traefik' }) { $res += 'releases de ingress/traefik' }
    }

    if ($Level -eq 'Partial') {
        if ($res.Count -gt 0) { Write-CheckResult $phase FAIL ("restos: " + ($res -join ', ')) }
        if (-not (Exists @('-n', $v['DB_NS'], 'get', 'pvc', 'oracle-db-pvc'))) { Write-CheckResult $phase FAIL 'la BD (PVC oracle-db-pvc) no se conservó' }
        if (-not (Exists @('get', 'pv', "$uid-domain-pv"))) { Write-CheckResult $phase FAIL "el PV $uid-domain-pv no se conservó" }
        Write-CheckResult $phase PASS 'sin dominio/pods/ingress; BD y volúmenes conservados'
    }

    foreach ($n in $ns, $v['OPERATOR_NS'], $v['DB_NS']) { if (Exists @('get', 'ns', $n)) { $res += "ns $n" } }
    if (Exists @('get', 'pv', "$uid-domain-pv")) { $res += "PV $uid-domain-pv" }
    if (Get-Command helm -ErrorAction SilentlyContinue) {
        if (Invoke-Quiet helm list -A -q | Where-Object { $_ -eq 'weblogic-operator' }) { $res += 'release weblogic-operator' }
    }
    if ($res.Count -gt 0) { Write-CheckResult $phase FAIL ("restos: " + ($res -join ', ')) }
    Write-CheckResult $phase PASS 'cero recursos del despliegue (namespaces, PV, PVC, releases)'
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}
