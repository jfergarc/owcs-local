param(
    [switch]$Seed,
    [switch]$VerifySeed,
    [int]$Port
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\lib\common.ps1')
# Check transversal (SC-003): checks 1-5 en orden. -Seed / -VerifySeed comprueban persistencia de la BD (FR-003).
$phase = 'all'
try {
    $v = Read-VersionsEnv -Require @('DB_NS', 'DB_SERVICE')

    function Invoke-DbSql([string]$Sql) {
        # La contraseña se lee dentro del pod ($ORACLE_PWD); no pasa por esta sesión.
        $cmd = 'printf "%s\n" "{0}" | sqlplus -s -L "sys/$ORACLE_PWD@//localhost:1521/{1} as sysdba"' -f $Sql, $v['DB_SERVICE']
        return (& kubectl -n $v['DB_NS'] exec oracle-db-0 -- sh -c $cmd) -join "`n"
    }

    if ($Seed) {
        $o = Invoke-DbSql "create table system.owcs_seed (v varchar2(40)); insert into system.owcs_seed values ('centinela'); commit; select 'SEED_OK' from dual;"
        if ($o -notmatch 'SEED_OK') { Write-CheckResult $phase FAIL 'no se pudo insertar el registro centinela' }
        Write-CheckResult $phase PASS 'centinela insertado; reinicie el equipo/WSL2 y ejecute -VerifySeed'
    }
    if ($VerifySeed) {
        $o = Invoke-DbSql "select 'SEED_' || v from system.owcs_seed;"
        if ($o -notmatch 'SEED_centinela') { Write-CheckResult $phase FAIL 'el registro centinela no sobrevivió al reinicio (persistencia FR-003)' }
        Write-CheckResult -Phase $phase -Status PASS -Detail 'centinela presente tras reinicio' -NoExit
    }

    $checks = @(
        @('check-cluster.ps1', @()),
        @('check-operator.ps1', @()),
        @('check-database.ps1', @('-SkipRcuValidation')),
        @('check-domain.ps1', @())
    )
    if ($Port) { $checks += , @('check-ingress.ps1', @('-Port', "$Port")) }
    foreach ($c in $checks) {
        $ok = Test-ChildCheck -Script (Join-Path $PSScriptRoot $c[0]) -Arguments $c[1]
        if (-not $ok) { Write-CheckResult $phase FAIL "falló $($c[0])" }
    }
    if (-not $Port) { Write-Host 'Aviso: sin -Port no se comprueba el ingress (check 5).' }
    $tail = if ($Port) { 'checks 1-5 en PASS' } else { 'checks 1-4 en PASS' }
    Write-CheckResult $phase PASS $tail
} catch {
    Write-CheckResult $phase FAIL $_.Exception.Message
}
