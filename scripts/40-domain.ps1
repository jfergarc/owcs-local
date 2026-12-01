$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')
# Fuente: doc oficial "Create WebCenter Sites domain" (Domain on PV) + scripts de fmw-kubernetes (R-06, R-08).
try {
    $v = Read-VersionsEnv -Require @('WCS_IMAGE', 'WCS_IMAGE_TAG', 'WCSITES_NS', 'DOMAIN_UID', 'DB_NS')
    $ns = $v['WCSITES_NS']; $uid = $v['DOMAIN_UID']
    Initialize-WorkDir | Out-Null

    & (Join-Path $PSScriptRoot 'verify\check-database.ps1') -SkipRcuValidation
    if ($LASTEXITCODE -ne 0) { throw "Precondición: check database en FAIL." }

    # Coherencia entre versions.env e inputs (la imagen no puede divergir)
    $repo = Get-RepoRoot
    $domInputs = Join-Path $repo 'config\wcsites\create-domain-inputs.yaml'
    $expectedImage = "$($v['WCS_IMAGE']):$($v['WCS_IMAGE_TAG'])"
    if ((Get-Content $domInputs -Raw) -notmatch ("(?m)^image:\s*" + [regex]::Escape($expectedImage) + "\s*$")) {
        throw "create-domain-inputs.yaml: 'image' debe ser $expectedImage (versions.env)."
    }

    # Los scripts oficiales parsean las claves del YAML de forma literal: un comentario en la misma
    # linea que un valor pasa a formar parte del valor (p. ej. 'HOST_PATH  # [PoC]' no es valido).
    foreach ($name in 'create-wcsites-pv-pvc-inputs.yaml', 'create-domain-inputs.yaml') {
        $bad = Select-String -Path (Join-Path $repo ('config\wcsites\' + $name)) -Pattern '^\s*[A-Za-z0-9_]+:\s*\S.*\s#' |
            ForEach-Object { "$($name):$($_.LineNumber)" }
        if ($bad) { throw "Comentario en la misma linea que un valor (los scripts oficiales lo leen como parte del valor): $($bad -join ', ')" }
    }

    # (1) Secretos: pull-secret y RCU de 30-database.ps1 (se crean si faltan)
    if (-not (Invoke-Quiet kubectl -n $ns get secret ocr-pull-secret) -or -not (Invoke-Quiet kubectl -n $ns get secret "$uid-rcu-credentials")) {
        throw "Faltan ocr-pull-secret o $uid-rcu-credentials en $ns. Ejecute scripts\30-database.ps1."
    }

    # (2) Secreto de WebLogic con el script oficial
    $wl = Read-SecretFile 'weblogic-credentials'
    $wlScript = Find-WcsScript 'create-weblogic-credentials.sh'
    # Idempotencia: el script oficial falla si el secret ya existe; se recrea con secrets/weblogic-credentials.
    Invoke-Quiet kubectl -n $ns delete secret "$uid-weblogic-credentials" --ignore-not-found | Out-Null
    Invoke-Wsl ("'{0}' -u {1} -p {2} -n {3} -d {4}" -f $wlScript,
        (ConvertTo-ShSingle (Get-SecretValue $wl 'username' 'weblogic-credentials')),
        (ConvertTo-ShSingle (Get-SecretValue $wl 'password' 'weblogic-credentials')),
        $ns, $uid) -Sensitive

    # Inputs del repo -> WSL
    $wslCfg = ConvertTo-WslPath (Join-Path $repo 'config\wcsites')
    Invoke-Wsl "mkdir -p inputs out && cp -f '$wslCfg/create-wcsites-pv-pvc-inputs.yaml' '$wslCfg/create-domain-inputs.yaml' inputs/"

    # Aviso de claves ausentes respecto a los inputs oficiales del clon (validación [PoC] de nuestros YAML)
    foreach ($name in 'create-wcsites-pv-pvc-inputs.yaml', 'create-domain-inputs.yaml') {
        $official = (& wsl.exe bash -lc "find '$env:WORKDIR/fmw-kubernetes/OracleWebCenterSites/kubernetes' -name '$name' | head -n 1") | Select-Object -First 1
        if ($official) {
            # Solo claves activas del oficial (las comentadas, y las URL de los comentarios, no cuentan).
            $offKeys = (& wsl.exe cat $official) | ForEach-Object { if ($_ -match '^([A-Za-z0-9]+):') { $Matches[1] } } | Sort-Object -Unique
            $ours = Get-Content (Join-Path $repo ('config\wcsites\' + $name)) -Raw
            $missing = $offKeys | Where-Object { $ours -notmatch ('(?m)^[#\s]*' + $_ + ':') }
            if ($missing) { Write-Warning ("$name no define claves del oficial: " + ($missing -join ', ') + " (revisar contra el clon)") }
        }
    }

    # (3) PV/PVC
    $pvScript = Find-WcsScript 'create-pv-pvc.sh'
    Write-PocNote "PV/PVC HOST_PATH en lugar de NFS" 'research.md R-06'
    Invoke-Wsl "'$pvScript' -i inputs/create-wcsites-pv-pvc-inputs.yaml -o out -e"

    # (4) Permisos del volumen para uid 1000 (R-06): pod auxiliar como root hace chown idempotente
    $fix = @"
apiVersion: v1
kind: Pod
metadata:
  name: pv-perms-fix
  namespace: $ns
spec:
  restartPolicy: Never
  imagePullSecrets: [{name: ocr-pull-secret}]
  containers:
    - name: fix
      image: $expectedImage
      securityContext: {runAsUser: 0}
      command: ["/bin/sh", "-c", "chown -R 1000:0 /u01/oracle/user_projects && echo permisos_ok"]
      volumeMounts: [{name: d, mountPath: /u01/oracle/user_projects}]
  volumes:
    - name: d
      persistentVolumeClaim: {claimName: $uid-domain-pvc}
"@
    & kubectl -n $ns delete pod pv-perms-fix --ignore-not-found | Out-Null
    $fix | & kubectl apply -f - | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "No se pudo lanzar pv-perms-fix" }
    $d = (Get-Date).AddMinutes(10); $ph = ''
    while ((Get-Date) -lt $d) {
        $ph = (& kubectl -n $ns get pod pv-perms-fix -o jsonpath='{.status.phase}') -join ''
        if ($ph -in 'Succeeded', 'Failed') { break }
        Start-Sleep -Seconds 5
    }
    & kubectl -n $ns delete pod pv-perms-fix --ignore-not-found | Out-Null
    if ($ph -ne 'Succeeded') { throw "No se pudieron fijar permisos del volumen (pv-perms-fix: $ph)" }

    # (5) Crear dominio (job RCU + domain home en PV)
    $cdScript = Find-WcsScript 'create-domain.sh'
    Invoke-Wsl "'$cdScript' -i inputs/create-domain-inputs.yaml -o out"

    # (6) Aplicar domain.yaml generado y servicios
    $genDir = (& wsl.exe bash -lc "find '$env:WORKDIR/out' -name domain.yaml | head -n 1") | Select-Object -First 1
    if (-not $genDir) { throw "create-domain.sh no generó domain.yaml en $env:WORKDIR/out" }
    $genDir = (& wsl.exe bash -lc "dirname '$genDir'") | Select-Object -First 1
    Invoke-Wsl "kubectl apply -f '$genDir/domain.yaml'"
    $svcYaml = Find-WcsScript 'wcs-services.yaml'
    Invoke-Wsl "kubectl apply -f '$svcYaml'"

    # (6b) initContainer server-config-update. [PoC] create-domain.sh lo inserta con un sed que en la ref
    # clonada no surte efecto: sin el, server-config-update.sh no corre y quedan sin sustituir los
    # marcadores @hostname@/@portnumber@/... de cas.properties y customBeans.xml, ademas de
    # wcs_properties_bootstrap.ini. El asistente sitesconfigsetup falla entonces (HelloCS/Ping DB).
    # El script oficial es idempotente (se salta el trabajo si existe updated.txt); tras el, el propio
    # initContainer fija el CAS interno al propio pod (T049) para que la validacion de tickets no acabe
    # en bucle de redirecciones.
    $patch = Join-Path (Get-RepoRoot) 'out\domain-initcontainer-patch.yaml'
    $domCfg = @{}
    foreach ($line in Get-Content $domInputs) {
        if ($line -match '^([A-Za-z0-9_]+):\s*(\S.*)$') { $domCfg[$Matches[1]] = $Matches[2].Trim() }
    }
    # Get-RenderedYaml sustituye __CLAVE__ por Tokens[CLAVE]: las claves van SIN los guiones bajos.
    $tk = @{
        IMAGE               = $expectedImage
        DOMAIN_UID          = $uid
        ADMIN_NAME          = $domCfg['adminServerName']
        DOMAIN_HOME         = $domCfg['domainHome']
        MANAGED_SERVER_PORT = $domCfg['managedServerPort']
    }
    $rendered = Get-RenderedYaml (Join-Path (Get-RepoRoot) 'config\wcsites\domain-initcontainer-patch.yaml.tmpl') $tk
    # Guarda: un token sin sustituir dejaria el initContainer con una imagen o una ruta invalidas y el pod no arrancaria.
    if ($rendered -match '__[A-Z][A-Z0-9_]*__') { throw "domain-initcontainer-patch.yaml: token sin sustituir ($($Matches[0])); revisar los Tokens de 40-domain.ps1." }
    $rendered | Set-Content -Path $patch -Encoding ASCII
    Write-PocNote 'initContainer server-config-update anadido al Domain (el domain.yaml generado no lo trae)' 'create-domain.sh / R-09'
    Invoke-Wsl "kubectl -n $ns patch domain $uid --type merge --patch-file '$(ConvertTo-WslPath $patch)'"

    # (6c) Liveness probe holgada para wcsites-server2. [PoC] La del operador (failureThreshold=1,
    # timeout=5s) mata al 2.o managed durante el arranque (exit 137, bucle de reinicios). No afecta a N=1.
    $liveness = Join-Path (Get-RepoRoot) 'config\wcsites\domain-server2-liveness-patch.yaml'
    Write-PocNote 'liveness probe ampliada para wcsites-server2 (2.o managed)' 'docs/procedimiento.md (2 managed)'
    Invoke-Wsl "kubectl -n $ns patch domain $uid --type merge --patch-file '$(ConvertTo-WslPath $liveness)'"

    # (7) Esperar Ready
    Write-Host "Esperando Admin y managed Ready (varios minutos)..."
    $deadline = (Get-Date).AddMinutes(60)
    do {
        Start-Sleep -Seconds 30
        $ready = Invoke-Quiet kubectl -n $ns get pods -l "weblogic.domainUID=$uid" --no-headers |
            Where-Object { $_ -match '\s1/1\s+Running' }
    } while (@($ready).Count -lt 2 -and (Get-Date) -lt $deadline)
} catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

& (Join-Path $PSScriptRoot 'verify\check-domain.ps1')
exit $LASTEXITCODE
