param(
    [Parameter(Mandatory)][ValidateSet('Partial', 'Total')][string]$Level,
    [switch]$Force
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'lib\common.ps1')
# Partial: elimina dominio/pods/ingress; conserva BD y PV/PVC. Total: elimina todo, incl. volúmenes y datos (R-11).
# NOTA (R-11/T039): la semántica de RE-CREAR el dominio tras Partial (esquemas RCU y domainHome existentes) queda
# pendiente de decisión; Partial NO garantiza que 40-domain.ps1 pueda ejecutarse de inmediato sobre los restos.
try {
    $v = Read-VersionsEnv -Require @('WCSITES_NS', 'OPERATOR_NS', 'DB_NS', 'DOMAIN_UID')
    $ns = $v['WCSITES_NS']; $uid = $v['DOMAIN_UID']

    if ($Level -eq 'Total' -and -not $Force) {
        Write-Host "Limpieza TOTAL: borra dominio, BD, volúmenes y datos locales. Irreversible." -ForegroundColor Yellow
        $a = Read-Host "Escriba 'BORRAR TODO' para continuar"
        if ($a -ne 'BORRAR TODO') { Write-Host 'Cancelado.'; exit 1 }
    }

    $nsExists = [bool](Invoke-Quiet kubectl get ns $ns --no-headers)

    # --- Común: dominio, jobs, ingress ---
    if ($nsExists) {
        Write-Host "Eliminando Domain/Cluster y jobs de $ns..."
        Invoke-Quiet kubectl -n $ns delete domain --all --ignore-not-found --wait=true --timeout=10m | Out-Null
        Invoke-Quiet kubectl -n $ns delete cluster --all --ignore-not-found | Out-Null
        Invoke-Quiet kubectl -n $ns delete job --all --ignore-not-found | Out-Null
        Invoke-Quiet kubectl -n $ns delete pod pv-perms-fix rcu-validate --ignore-not-found | Out-Null
    }
    # [PoC] feature 002: la ruta /management (Ingress + Middleware propios) referencia un middleware que crea el chart;
    # se borra ANTES de desinstalar el chart para no dejar el router de Traefik en error (FR-011).
    if ($nsExists) {
        Invoke-Quiet kubectl -n $ns delete ingress "$uid-remote-console" --ignore-not-found | Out-Null
        Invoke-Quiet kubectl -n $ns delete middlewares.traefik.io "$uid-remote-console-allow-local" --ignore-not-found | Out-Null
    }
    if (Get-Command helm -ErrorAction SilentlyContinue) {
        foreach ($rel in @(@("$uid-ingress", $ns), @('traefik', 'traefik'))) {
            if (Invoke-Quiet helm list -n $rel[1] -q | Where-Object { $_ -eq $rel[0] }) {
                Write-Host "helm uninstall $($rel[0]) (-n $($rel[1]))"
                & helm uninstall $rel[0] -n $rel[1] | Out-Null
            }
        }
    }
    Invoke-Quiet kubectl delete ns traefik --ignore-not-found --wait=true --timeout=5m | Out-Null

    if ($Level -eq 'Total') {
        Initialize-WorkDir | Out-Null
        # Borrar datos hostPath del dominio antes de eliminar PVC/PV (pod root; necesita ocr-pull-secret)
        if ($nsExists -and (Invoke-Quiet kubectl get pv "$uid-domain-pv" --no-headers)) {
            $hp = (& kubectl get pv "$uid-domain-pv" -o jsonpath='{.spec.hostPath.path}') -join ''
            if ($hp) {
                $img = "$((Read-VersionsEnv -Require @('WCS_IMAGE','WCS_IMAGE_TAG'))['WCS_IMAGE']):$((Read-VersionsEnv)['WCS_IMAGE_TAG'])"
                $y = @"
apiVersion: v1
kind: Pod
metadata: {name: hostpath-wipe, namespace: $ns}
spec:
  restartPolicy: Never
  imagePullSecrets: [{name: ocr-pull-secret}]
  containers:
    - name: w
      image: $img
      securityContext: {runAsUser: 0}
      command: ["/bin/sh", "-c", "rm -rf /wipe/* /wipe/.[!.]* 2>/dev/null; echo wiped"]
      volumeMounts: [{name: h, mountPath: /wipe}]
  volumes:
    - name: h
      hostPath: {path: $hp, type: DirectoryOrCreate}
"@
                $y | & kubectl apply -f - | Out-Null
                $d = (Get-Date).AddMinutes(5)
                do { Start-Sleep -Seconds 3; $ph = (& kubectl -n $ns get pod hostpath-wipe -o jsonpath='{.status.phase}') -join '' } while ($ph -notin 'Succeeded', 'Failed' -and (Get-Date) -lt $d)
                & kubectl -n $ns delete pod hostpath-wipe --ignore-not-found | Out-Null
                if ($ph -ne 'Succeeded') { Write-Warning "No se pudo vaciar $hp (fase $ph); revisar datos residuales del nodo." }
            }
        }
        Invoke-Quiet kubectl -n $ns delete pvc --all --ignore-not-found --wait=false | Out-Null
        Invoke-Quiet kubectl delete pv "$uid-domain-pv" --ignore-not-found | Out-Null
        if (Get-Command helm -ErrorAction SilentlyContinue) {
            if (Invoke-Quiet helm list -n $v['OPERATOR_NS'] -q | Where-Object { $_ -eq 'weblogic-operator' }) {
                & helm uninstall weblogic-operator -n $v['OPERATOR_NS'] | Out-Null
            }
        }
        foreach ($n in $ns, $v['OPERATOR_NS'], $v['DB_NS']) {
            Write-Host "Eliminando namespace $n..."
            Invoke-Quiet kubectl delete ns $n --ignore-not-found --wait=true --timeout=10m | Out-Null
        }
    }
} catch {
    Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

& (Join-Path $PSScriptRoot 'verify\check-clean.ps1') -Level $Level
exit $LASTEXITCODE
