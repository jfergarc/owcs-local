$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\lib\common.ps1')
$phase = 'domain'
try {
    $v = Read-VersionsEnv -Require @('WCSITES_NS', 'DB_NS', 'DOMAIN_UID', 'RCU_SCHEMA_PREFIX')
    $ns = $v['WCSITES_NS']

    $dom = Invoke-Kubectl -n $ns get domain $v['DOMAIN_UID'] -o json | ConvertFrom-Json
    if ($dom.spec.domainHomeSourceType -ne 'PersistentVolume') {
        Write-CheckResult $phase FAIL "domainHomeSourceType=$($dom.spec.domainHomeSourceType); se exige PersistentVolume (FR-007)"
    }
    $avail = $dom.status.conditions | Where-Object { $_.type -eq 'Available' -and $_.status -eq 'True' }
    if (-not $avail) { Write-CheckResult $phase FAIL 'Domain sin condición Available=True' }

    $clusters = Invoke-Kubectl -n $ns get cluster --no-headers
    if ($clusters -notmatch 'wcsites-cluster') { Write-CheckResult $phase FAIL 'no existe el recurso Cluster wcsites-cluster' }

    $pods = (Invoke-Kubectl -n $ns get pods -o json | ConvertFrom-Json).items |
        Where-Object { $_.metadata.labels.'weblogic.domainUID' -eq $v['DOMAIN_UID'] -and $_.metadata.labels.'weblogic.serverName' }
    $admin = $pods | Where-Object { $_.metadata.name -like '*adminserver' }
    $managed = $pods | Where-Object { $_.metadata.name -like '*wcsites-server*' }
    foreach ($grp in @(@('Admin', $admin), @('Managed', $managed))) {
        if (-not $grp[1]) { Write-CheckResult $phase FAIL "no hay pod $($grp[0])" }
        foreach ($p in $grp[1]) {
            $notReady = ($p.status.containerStatuses | Where-Object { -not $_.ready }).Count
            if ($p.status.phase -ne 'Running' -or $notReady -gt 0) { Write-CheckResult $phase FAIL "pod $($p.metadata.name) no Running 1/1" }
        }
    }

    # Cluster configurado, no dinámico (constitución IV). [PoC] ruta de config.xml derivada de domainHome.
    $adminPod = $admin[0].metadata.name
    $dyn = & kubectl -n $ns exec $adminPod -- sh -c "grep -c '<dynamic-servers>' /u01/oracle/user_projects/domains/$($v['DOMAIN_UID'])/config/config.xml; true"
    if ([int](($dyn | Select-Object -Last 1)) -gt 0) { Write-CheckResult $phase FAIL 'el dominio tiene cluster dinámico; se exige configurado' }

    # Esquemas RCU con prefijo presentes (la contraseña se lee dentro del pod de la BD)
    $px = $v['RCU_SCHEMA_PREFIX']
    $sql = "select count(*) as n from dba_users where username like '$px\_%' escape '\'"
    $out = Invoke-DbSql -Sql $sql
    $m = [regex]::Match($out, '(?m)^\s*(\d+)\s*$')
    if (-not $m.Success) { Write-CheckResult $phase FAIL "no se pudo consultar los esquemas $px (salida: $out)" }
    $n = [int]$m.Groups[1].Value
    if ($n -lt 7) { Write-CheckResult $phase FAIL "solo $n esquemas con prefijo $px (se esperan >= 7: STB, OPSS, IAU, IAU_APPEND, IAU_VIEWER, WLS, WCSITES)" }

    Write-CheckResult $phase PASS "Admin y $(@($managed).Count) managed 1/1, Domain Available, cluster configurado, $n esquemas $px"
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}
