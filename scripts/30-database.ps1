param([switch]$SkipRcuValidation)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')
# Crea secretos (sin mostrarlos), despliega Oracle DB 23ai Free (fallback FR-005) [PoC] y valida RCU.
try {
    $v = Read-VersionsEnv -Require @('DB_IMAGE', 'DB_IMAGE_TAG', 'DB_NS', 'WCSITES_NS', 'DOMAIN_UID')
    $dbNs = $v['DB_NS']; $wcNs = $v['WCSITES_NS']
    Initialize-WorkDir | Out-Null

    & (Join-Path $PSScriptRoot 'verify\check-operator.ps1')
    if ($LASTEXITCODE -ne 0) { throw "Precondición: check operator en FAIL." }

    'db-sys', 'rcu-credentials', 'registry-credentials' | ForEach-Object { Assert-Secret -Name $_ }
    $dbSys = Read-SecretFile 'db-sys'
    $rcu = Read-SecretFile 'rcu-credentials'
    $reg = Read-SecretFile 'registry-credentials'

    Write-PocNote "Oracle DB 23ai Free ($($v['DB_IMAGE_TAG'])) desplegada como StatefulSet con PVC local-path; fallback FR-005" 'research.md R-03/R-05; doc oficial asume BD externa'

    # Namespace de BD
    Invoke-Kubectl apply -f (Join-Path (Get-RepoRoot) 'config\db\00-namespace.yaml') | Out-Null

    # Pull-secret del registro Oracle en db-ns y wcsites-ns (reutilizado por T022/T028)
    foreach ($ns in $dbNs, $wcNs) {
        $y = & kubectl -n $ns create secret docker-registry ocr-pull-secret `
            --docker-server=container-registry.oracle.com `
            "--docker-username=$(Get-SecretValue $reg 'username' 'registry-credentials')" `
            "--docker-password=$(Get-SecretValue $reg 'password' 'registry-credentials')" `
            "--docker-email=$(Get-SecretValue $reg 'email' 'registry-credentials')" `
            --dry-run=client -o yaml
        if ($LASTEXITCODE -ne 0) { throw "No se pudo generar ocr-pull-secret en $ns" }
        $y | & kubectl apply -f - | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "No se pudo aplicar ocr-pull-secret en $ns" }
    }

    # Secret de SYS para la BD
    $y = & kubectl -n $dbNs create secret generic db-sys-credentials `
        "--from-literal=password=$(Get-SecretValue $dbSys 'sys_password' 'db-sys')" --dry-run=client -o yaml
    $y | & kubectl apply -f - | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "No se pudo crear db-sys-credentials" }

    # Secret RCU en wcsites-ns con el script oficial (genera <domainUID>-rcu-credentials)
    $rcuScript = Find-WcsScript 'create-rcu-credentials.sh'
    # Idempotencia: el script oficial falla si el secret ya existe; se recrea con los valores actuales de secrets/rcu-credentials.
    Invoke-Quiet kubectl -n $wcNs delete secret "$($v['DOMAIN_UID'])-rcu-credentials" --ignore-not-found | Out-Null
    $cmd = "'{0}' -u {1} -p {2} -a {3} -q {4} -d {5} -n {6}" -f $rcuScript,
        (ConvertTo-ShSingle (Get-SecretValue $rcu 'username' 'rcu-credentials')),
        (ConvertTo-ShSingle (Get-SecretValue $rcu 'password' 'rcu-credentials')),
        (ConvertTo-ShSingle (Get-SecretValue $rcu 'sys_username' 'rcu-credentials')),
        (ConvertTo-ShSingle (Get-SecretValue $rcu 'sys_password' 'rcu-credentials')),
        $v['DOMAIN_UID'], $wcNs
    Invoke-Wsl $cmd -Sensitive

    # Manifiestos de BD (imagen sustituida desde versions.env)
    $dbDir = Join-Path (Get-RepoRoot) 'config\db'
    foreach ($f in '10-pvc.yaml', '20-service.yaml') { Invoke-Kubectl apply -f (Join-Path $dbDir $f) | Out-Null }
    $sts = Get-RenderedYaml (Join-Path $dbDir '30-statefulset.yaml') @{ DB_IMAGE = $v['DB_IMAGE']; DB_IMAGE_TAG = $v['DB_IMAGE_TAG'] }
    $sts | & kubectl apply -f - | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "No se pudo aplicar el StatefulSet de la BD" }

    Write-Host "Esperando a que la BD esté Ready (el primer arranque crea la BD; puede tardar varios minutos)..."
    & kubectl -n $dbNs rollout status statefulset/oracle-db --timeout=30m
    if ($LASTEXITCODE -ne 0) { throw "La BD no llegó a Ready (kubectl -n $dbNs logs oracle-db-0)" }
} catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

$checkArgs = @()
if ($SkipRcuValidation) { $checkArgs += '-SkipRcuValidation' }
& (Join-Path $PSScriptRoot 'verify\check-database.ps1') @checkArgs
exit $LASTEXITCODE
