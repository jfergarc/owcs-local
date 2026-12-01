# Validación fail-fast de RCU contra Oracle DB 23ai (fallback FR-005, R-05). Crea y borra esquemas con prefijo temporal.
# Lanza un pod auxiliar con la imagen de WCS. Contraseñas vía secretKeyRef (no pasan por argumentos).
# [PoC] La doc oficial ejecuta RCU dentro del job de create-domain.sh; este paso previo es adición propia.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

$tmpPrefix = 'TMPVAL'
$podName = 'rcu-validate'

function Add-CompatRecord {
    param([string]$Status, [string]$Detail)
    $doc = Join-Path (Get-RepoRoot) 'docs\procedimiento.md'
    $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm'
    $entry = "`r`n- **$stamp** — validación RCU en DB 23ai: **$Status**. $Detail"
    $text = [System.IO.File]::ReadAllText($doc, (New-Object System.Text.UTF8Encoding($false)))
    $text = [regex]::Replace($text, '(### Registro de compatibilidad DB 23ai\r?\n)', { param($m) $m.Groups[1].Value + $entry + "`r`n" }, 1)
    [System.IO.File]::WriteAllText($doc, $text, (New-Object System.Text.UTF8Encoding($false)))
}

try {
    $v = Read-VersionsEnv -Require @('WCS_IMAGE', 'WCS_IMAGE_TAG', 'WCSITES_NS', 'DB_NS', 'DB_SERVICE', 'DOMAIN_UID')
    $ns = $v['WCSITES_NS']
    $conn = "oracle-db.$($v['DB_NS']).svc.cluster.local:1521/$($v['DB_SERVICE'])"
    $rcuSecret = "$($v['DOMAIN_UID'])-rcu-credentials"
    $image = "$($v['WCS_IMAGE']):$($v['WCS_IMAGE_TAG'])"

    # [PoC] Componentes según data-model.md (esquemas del dominio WCS); confirmar contra la imagen.
    $components = 'STB', 'OPSS', 'IAU', 'IAU_APPEND', 'IAU_VIEWER', 'WLS', 'WCSITES'
    $compArgs = ($components | ForEach-Object { "-component $_" }) -join ' '
    $rcuBin = '/u01/oracle/oracle_common/bin/rcu'   # [PoC] ruta típica en imágenes FMW; confirmar

    $script = @"
rc=0
echo "=== CREATE start"
printf '%s\n%s\n' "`$SYS_PWD" "`$SCHEMA_PWD" | $rcuBin -silent -createRepository -databaseType ORACLE -connectString $conn -dbUser sys -dbRole SYSDBA -schemaPrefix $tmpPrefix -useSamePasswordForAllSchemaUsers true -selectDependentsForComponents true $compArgs || rc=`$?
echo "=== CREATE rc=`$rc"
if [ `$rc -eq 0 ]; then
  printf '%s\n' "`$SYS_PWD" | $rcuBin -silent -dropRepository -databaseType ORACLE -connectString $conn -dbUser sys -dbRole SYSDBA -schemaPrefix $tmpPrefix $compArgs
  echo "=== DROP rc=`$?"
fi
exit `$rc
"@

    $yaml = @"
apiVersion: v1
kind: Pod
metadata:
  name: $podName
  namespace: $ns
spec:
  restartPolicy: Never
  imagePullSecrets:
    - name: ocr-pull-secret
  containers:
    - name: rcu
      image: $image
      command: ["/bin/sh", "-c"]
      args:
        - |
$(($script -split "`n" | ForEach-Object { '          ' + $_.TrimEnd("`r") }) -join "`n")
      env:
        - name: SYS_PWD
          valueFrom: { secretKeyRef: { name: $rcuSecret, key: sys_password } }
        - name: SCHEMA_PWD
          valueFrom: { secretKeyRef: { name: $rcuSecret, key: password } }
"@

    & kubectl -n $ns delete pod $podName --ignore-not-found | Out-Null
    $tmp = Join-Path (Get-RepoRoot) 'out'
    New-Item -ItemType Directory -Force $tmp | Out-Null
    $file = Join-Path $tmp 'rcu-validate-pod.yaml'
    Set-Content -Path $file -Value $yaml -Encoding ASCII
    Invoke-Kubectl apply -f $file | Out-Null

    # Espera a que termine (Succeeded/Failed)
    $deadline = (Get-Date).AddMinutes(20)
    $phase = ''
    while ((Get-Date) -lt $deadline) {
        $phase = (& kubectl -n $ns get pod $podName -o jsonpath='{.status.phase}') -join ''
        if ($phase -in 'Succeeded', 'Failed') { break }
        Start-Sleep -Seconds 10
    }
    $logs = (& kubectl -n $ns logs $podName 2>&1) -join "`n"
    $logFile = Join-Path $tmp 'rcu-validate.log'
    Set-Content -Path $logFile -Value $logs -Encoding UTF8
    # Resumen limpio: marcadores de fase y lineas de error RCU, sin espacios repetidos.
    $key = $logs -split "`n" | ForEach-Object { ($_ -replace '\s+', ' ').Trim() } |
        Where-Object { $_ -match '^===|RCU-\d+|^ERROR|Exception|not found|No such' } | Select-Object -First 8
    $tail = ($key -join ' | ')
    if (-not $tail) { $tail = '(sin lineas de error reconocibles; ver log completo)' }
    & kubectl -n $ns delete pod $podName --ignore-not-found | Out-Null

    if ($phase -eq 'Succeeded') {
        Add-CompatRecord 'PASS' "Esquemas con prefijo temporal $tmpPrefix creados y borrados sin error."
        Write-Host "OK RCU de validación en DB 23ai"
        exit 0
    }
    Write-PocNote "RCU falló contra DB 23ai (fase del pod: '$phase')" 'FR-005; doc oficial: RCU dentro del job de create-domain.sh'
    Add-CompatRecord 'FAIL' "Fase del pod: '$phase'. Resumen del log: $tail. Log completo: out/rcu-validate.log (no versionado). Fallback: DB 19c o 23ai Free, previa enmienda de la constitución."
    Write-Host "FAIL RCU: $tail" -ForegroundColor Red
    exit 2
} catch {
    Write-Host "ERROR rcu-validate: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
