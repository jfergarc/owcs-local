param([switch]$SkipRcuValidation)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\lib\common.ps1')
$phase = 'database'
try {
    $v = Read-VersionsEnv -Require @('DB_IMAGE_TAG', 'DB_NS', 'DB_SERVICE')
    $ns = $v['DB_NS']

    $pod = Invoke-Kubectl -n $ns get pod oracle-db-0 -o json | ConvertFrom-Json
    $ready = ($pod.status.containerStatuses | Where-Object { -not $_.ready }).Count -eq 0
    if ($pod.status.phase -ne 'Running' -or -not $ready) { Write-CheckResult $phase FAIL 'pod oracle-db-0 no Running/Ready' }

    if ($pod.spec.containers[0].image -notmatch ":$([regex]::Escape($v['DB_IMAGE_TAG']))$") {
        Write-CheckResult $phase FAIL "imagen $($pod.spec.containers[0].image) no usa DB_IMAGE_TAG=$($v['DB_IMAGE_TAG'])"
    }

    $phasePvc = Invoke-Kubectl -n $ns get pvc oracle-db-pvc -o jsonpath='{.status.phase}'
    if ($phasePvc -ne 'Bound') { Write-CheckResult $phase FAIL "PVC oracle-db-pvc en estado $phasePvc (se esperaba Bound)" }

    # La contraseña se lee dentro del pod ($ORACLE_PWD); no pasa por esta sesión.
    # Sin comillas dobles: PS 5.1 las elimina al pasar argumentos a ejecutables nativos.
    $sql = 'echo select\ 424242\ from\ dual\; | sqlplus -s -L sys/$ORACLE_PWD@//localhost:1521/{0}\ as\ sysdba' -f $v['DB_SERVICE']
    $out = & kubectl -n $ns exec oracle-db-0 -c oracle-db -- sh -c $sql
    if (($out -join "`n") -notmatch '424242') { Write-CheckResult $phase FAIL "sin conexión SQL al servicio $($v['DB_SERVICE'])" }

    if (-not $SkipRcuValidation) {
        & (Join-Path $PSScriptRoot '..\lib\rcu-validate.ps1')
        if ($LASTEXITCODE -ne 0) {
            Write-CheckResult $phase FAIL 'validación RCU falló: ver docs\procedimiento.md (Registro de compatibilidad DB 23ai) y activar fallback FR-005'
        }
        Write-CheckResult $phase PASS 'BD Ready, PVC Bound, SQL OK, RCU de validación OK'
    }
    Write-CheckResult $phase PASS 'BD Ready, PVC Bound, SQL OK (RCU omitida)'
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}
