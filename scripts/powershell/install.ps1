# ==============================================================================
# DEVOPS, GITOPS & OBSERVABILITY LOCAL LAB INSTALLER (ENV-DRIVEN)
#
# Usage:
#   .\scripts\powershell\install.ps1
#   .\scripts\powershell\install.ps1 -SkipMonitoring
#   .\scripts\powershell\install.ps1 -CleanVault
# ==============================================================================
param (
    [switch]$SkipMonitoring,
    [switch]$CleanVault
)

$ErrorActionPreference = "Stop"

function Write-Phase {
    param([string]$Message)
    Write-Host "`n==================================================================" -ForegroundColor Cyan
    Write-Host " $Message" -ForegroundColor Cyan
    Write-Host "==================================================================" -ForegroundColor Cyan
}

function Write-Log {
    param (
        [Parameter(Mandatory=$true)]
        [string]$Message,
        [System.ConsoleColor]$ForegroundColor = [System.ConsoleColor]::White
    )
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    Write-Host "[$timestamp] $Message" -ForegroundColor $ForegroundColor
}

function Get-RequiredEnv {
    param([Parameter(Mandatory=$true)][string]$Key)
    $val = [Environment]::GetEnvironmentVariable($Key, "Process")
    if ([string]::IsNullOrWhiteSpace($val)) {
        Write-Log "❌ Variabel wajib '$Key' tidak ditemukan atau kosong di file .env!" -ForegroundColor Red
        exit 1
    }
    return $val
}

$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $ProjectRoot
$EnvFile = Join-Path $ProjectRoot ".env"

# ==============================================================================
# PHASE 0: LOAD & VALIDATE .ENV CONFIGURATION
# ==============================================================================
Write-Phase "PHASE 0: LOAD & VALIDATE .ENV CONFIGURATION"
if (-not (Test-Path $EnvFile)) {
    Write-Log "❌ File .env tidak ditemukan di $EnvFile. Buat file .env terlebih dahulu!" -ForegroundColor Red
    exit 1
}

Get-Content $EnvFile | ForEach-Object {
    $line = $_.Trim()
    if ($line -and -not $line.StartsWith("#") -and ($line -match '^[A-Za-z_][A-Za-z0-9_]*=(.*)$')) {
        $parts = $line -split "=", 2
        if ($parts.Length -eq 2) {
            $cleanVal = $parts[1].Trim().Trim('"').Trim("'")
            [Environment]::SetEnvironmentVariable($parts[0].Trim(), $cleanVal, "Process")
        }
    }
}
Write-Log "✅ Loaded .env from $EnvFile" -ForegroundColor Green

# Validasi seluruh variabel wajib dari .env (tanpa hardcode di skrip)
$KubeContext      = Get-RequiredEnv "KUBE_CONTEXT"
$MonNs            = Get-RequiredEnv "NAMESPACE"
$HostArgoCD       = Get-RequiredEnv "HOST_ARGOCD"
$HostGrafana      = Get-RequiredEnv "HOST_GRAFANA"
$HostThanos       = Get-RequiredEnv "HOST_THANOS"
$HostMinio        = Get-RequiredEnv "HOST_MINIO"

$JenkinsUser      = Get-RequiredEnv "JENKINS_USER"
$JenkinsPass      = Get-RequiredEnv "JENKINS_PASSWORD"
$NexusUser        = Get-RequiredEnv "NEXUS_USER"
$NexusPass        = Get-RequiredEnv "NEXUS_PASSWORD"
$SonarUser        = Get-RequiredEnv "SONAR_USER"
$SonarPass        = Get-RequiredEnv "SONAR_PASSWORD"
$PgUser           = Get-RequiredEnv "POSTGRES_USER"
$PgPass           = Get-RequiredEnv "POSTGRES_PASSWORD"
$PgDb             = Get-RequiredEnv "POSTGRES_DB"

$ArgoUser         = Get-RequiredEnv "ARGOCD_USER"
$ArgoPass         = Get-RequiredEnv "ARGOCD_PASSWORD"
$PgAdminEmail     = Get-RequiredEnv "PGADMIN_EMAIL"
$PgAdminPass      = Get-RequiredEnv "PGADMIN_PASSWORD"

$MonReleaseMin    = Get-RequiredEnv "RELEASE_MINIO"
$MonReleaseProm   = Get-RequiredEnv "RELEASE_PROM"
$MonReleaseTha    = Get-RequiredEnv "RELEASE_THANOS"
$MonMinioUser     = Get-RequiredEnv "MINIO_ROOT_USER"
$MonMinioPass     = Get-RequiredEnv "MINIO_ROOT_PASSWORD"
$MonMinioBucket   = Get-RequiredEnv "MINIO_BUCKET"
$GrafanaUser      = Get-RequiredEnv "GRAFANA_USER"
$GrafanaPass      = Get-RequiredEnv "GRAFANA_PASSWORD"

$PromReplicas     = Get-RequiredEnv "PROM_REPLICAS"
$PromRetention    = Get-RequiredEnv "PROM_RETENTION"
$PromCpuReq       = Get-RequiredEnv "PROM_CPU_REQ"
$PromMemReq       = Get-RequiredEnv "PROM_MEM_REQ"
$PromCpuLim       = Get-RequiredEnv "PROM_CPU_LIM"
$PromMemLim       = Get-RequiredEnv "PROM_MEM_LIM"
$ThanosStorePers  = Get-RequiredEnv "THANOS_STORE_PERSISTENCE"
$ThanosCompPers   = Get-RequiredEnv "THANOS_COMPACTOR_PERSISTENCE"

# ==============================================================================
# PHASE 1: VERIFY KUBERNETES & UPDATE WINDOWS HOSTS
# ==============================================================================
Write-Phase "PHASE 1: VERIFY KUBERNETES & HOSTS FILE"
kubectl config use-context $KubeContext | Out-Null
kubectl get nodes | Out-Null

$HostsPath = "$env:SystemRoot\System32\drivers\etc\hosts"
$HostsContent = Get-Content $HostsPath -Raw
foreach ($h in @($HostArgoCD, $HostGrafana, $HostThanos, $HostMinio)) {
    if ($HostsContent -notmatch "(?m)^127\.0\.0\.1\s+$([regex]::Escape($h))\b") {
        try {
            Add-Content -Path $HostsPath -Value "127.0.0.1 $h"
            Write-Log "✅ Added '127.0.0.1 $h' to hosts file." -ForegroundColor Green
        } catch {
            Write-Log "⚠️ Gagal menulis '$h' ke hosts (jalankan PowerShell sebagai Administrator)." -ForegroundColor Yellow
        }
    }
}

# ==============================================================================
# PHASE 2: START DOCKER COMPOSE STACK (JENKINS, NEXUS, SONARQUBE, POSTGRES)
# ==============================================================================
Write-Phase "PHASE 2: START DOCKER COMPOSE STACK"
$ComposeFile = Join-Path $ProjectRoot "config\docker-compose.yml"
docker compose -f $ComposeFile --env-file $EnvFile --project-directory $ProjectRoot -p "npm-cicd" up -d
Write-Log "✅ Docker Compose services started using .env variables." -ForegroundColor Green

# ==============================================================================
# PHASE 3: INSTALL INGRESS-NGINX
# ==============================================================================
Write-Phase "PHASE 3: INSTALL INGRESS-NGINX"
helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx --force-update | Out-Null
helm repo update | Out-Null
helm upgrade --install ingress-nginx ingress-nginx/ingress-nginx `
    --namespace ingress-nginx --create-namespace `
    --set controller.service.type=LoadBalancer `
    --wait --timeout 5m | Out-Null
Write-Log "✅ Ingress-Nginx ready." -ForegroundColor Green

# ==============================================================================
# PHASE 4: INSTALL ARGOCD (PASSWORD FROM .ENV)
# ==============================================================================
Write-Phase "PHASE 4: INSTALL ARGOCD"
kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f - | Out-Null
helm repo add argo https://argoproj.github.io/argo-helm --force-update | Out-Null
helm repo update | Out-Null

$ArgoBcrypt = docker run --rm httpd:2.4-alpine htpasswd -nbBC 10 "" $ArgoPass | ForEach-Object { $_.Split(":")[1].Trim() }
helm upgrade --install argocd argo/argo-cd -n argocd `
    --set configs.params."server\.insecure"=true `
    --set configs.secret.argocdServerAdminPassword="$ArgoBcrypt" `
    --set server.ingress.enabled=true `
    --set server.ingress.ingressClassName=nginx `
    --set server.ingress.hostname="$HostArgoCD" `
    --wait --timeout 5m | Out-Null
Write-Log "✅ ArgoCD ready at http://$HostArgoCD (User: $ArgoUser)." -ForegroundColor Green

# ==============================================================================
# PHASE 5: DEPLOY PGADMIN IN MONITORING NAMESPACE (CREDENTIALS FROM .ENV)
# ==============================================================================
Write-Phase "PHASE 5: DEPLOY PGADMIN IN NAMESPACE '$MonNs'"
kubectl create namespace $MonNs --dry-run=client -o yaml | kubectl apply -f - | Out-Null
helm repo add runix https://helm.runix.net --force-update | Out-Null
helm repo update | Out-Null
helm upgrade --install pgadmin runix/pgadmin4 -n $MonNs `
    --set env.email="$PgAdminEmail" `
    --set env.password="$PgAdminPass" `
    --set service.type=LoadBalancer `
    --set service.port=8081 `
    --wait --timeout 5m | Out-Null
Write-Log "✅ pgAdmin deployed in namespace '$MonNs' (http://localhost:8081)." -ForegroundColor Green

# ==============================================================================
# PHASE 6: INSTALL HASHICORP VAULT & SYNC SECRETS FROM .ENV
# ==============================================================================
Write-Phase "PHASE 6: HASHICORP VAULT & SECRET SYNC"
if ($CleanVault) {
    helm uninstall vault -n vault --ignore-not-found=true 2>$null | Out-Null
    kubectl delete pvc --all -n vault --ignore-not-found=true 2>$null | Out-Null
    Remove-Item (Join-Path $ProjectRoot "vault-keys.json") -Force -ErrorAction SilentlyContinue
}

kubectl create namespace vault --dry-run=client -o yaml | kubectl apply -f - | Out-Null
helm repo add hashicorp https://helm.releases.hashicorp.com --force-update | Out-Null
helm repo update | Out-Null
helm upgrade --install vault hashicorp/vault -n vault `
    --set server.dev.enabled=false `
    --set server.standalone.enabled=true `
    --set server.service.type=LoadBalancer `
    --wait --timeout 5m | Out-Null

$VaultKeysFile = Join-Path $ProjectRoot "vault-keys.json"
$InitStatus = kubectl exec -n vault vault-0 -- vault status -format=json 2>$null | ConvertFrom-Json
if (-not $InitStatus.initialized) {
    $InitOut = kubectl exec -n vault vault-0 -- vault operator init -key-shares=1 -key-threshold=1 -format=json
    $InitOut | Out-File -FilePath $VaultKeysFile -Encoding utf8
}

$VaultKeys = Get-Content $VaultKeysFile -Raw | ConvertFrom-Json
$UnsealKey = $VaultKeys.unseal_keys_b64[0]
$RootToken = $VaultKeys.root_token

kubectl exec -n vault vault-0 -- vault operator unseal $UnsealKey | Out-Null
kubectl exec -n vault vault-0 -- vault login $RootToken | Out-Null
kubectl exec -n vault vault-0 -- vault secrets enable -path=secret kv-v2 2>$null | Out-Null

kubectl exec -n vault vault-0 -- vault kv put secret/postgres host="host.docker.internal" port="5432" username="$PgUser" password="$PgPass" database="$PgDb" | Out-Null
kubectl exec -n vault vault-0 -- vault kv put secret/jenkins username="$JenkinsUser" password="$JenkinsPass" url="http://localhost:8080" | Out-Null
kubectl exec -n vault vault-0 -- vault kv put secret/nexus username="$NexusUser" password="$NexusPass" url="http://localhost:8082" | Out-Null
kubectl exec -n vault vault-0 -- vault kv put secret/sonarqube username="$SonarUser" password="$SonarPass" url="http://localhost:9002" | Out-Null
kubectl exec -n vault vault-0 -- vault kv put secret/argocd username="$ArgoUser" password="$ArgoPass" url="http://$HostArgoCD" | Out-Null
kubectl exec -n vault vault-0 -- vault kv put secret/pgadmin email="$PgAdminEmail" password="$PgAdminPass" url="http://localhost:8081" | Out-Null
Write-Log "✅ Vault unsealed & core secrets synced from .env." -ForegroundColor Green

# ==============================================================================
# PHASE 7: DEPLOY OBSERVABILITY STACK (MINIO, PROMETHEUS, GRAFANA, THANOS)
# ==============================================================================
if (-not $SkipMonitoring) {
    Write-Phase "PHASE 7: DEPLOY OBSERVABILITY STACK IN '$MonNs'"
    $MonManifestDir = Join-Path $ProjectRoot "k8s\monitoring"
    New-Item -ItemType Directory -Path $MonManifestDir -Force | Out-Null

    # 7.1 MinIO Deployment + Bucket Job
    $MinioYaml = @"
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $MonReleaseMin
  namespace: $MonNs
spec:
  replicas: 1
  selector:
    matchLabels:
      app: $MonReleaseMin
  template:
    metadata:
      labels:
        app: $MonReleaseMin
    spec:
      containers:
        - name: minio
          image: minio/minio:latest
          args: ["server", "/data", "--console-address", ":9001"]
          env:
            - name: MINIO_ROOT_USER
              value: "$MonMinioUser"
            - name: MINIO_ROOT_PASSWORD
              value: "$MonMinioPass"
          ports:
            - containerPort: 9000
            - containerPort: 9001
---
apiVersion: v1
kind: Service
metadata:
  name: $MonReleaseMin
  namespace: $MonNs
spec:
  selector:
    app: $MonReleaseMin
  ports:
    - name: api
      port: 9000
      targetPort: 9000
    - name: console
      port: 9001
      targetPort: 9001
"@
    $MinioFile = Join-Path $MonManifestDir "minio.yaml"
    $MinioYaml | Out-File -FilePath $MinioFile -Encoding utf8
    kubectl apply -f $MinioFile | Out-Null
    kubectl rollout status deployment/$MonReleaseMin -n $MonNs --timeout=180s | Out-Null

    kubectl delete job minio-create-bucket -n $MonNs --ignore-not-found=true 2>$null | Out-Null
    $BucketJobYaml = @"
apiVersion: batch/v1
kind: Job
metadata:
  name: minio-create-bucket
  namespace: $MonNs
spec:
  template:
    spec:
      restartPolicy: OnFailure
      containers:
        - name: mc
          image: minio/mc:latest
          command:
            - /bin/sh
            - -c
            - |
              mc alias set local http://${MonReleaseMin}.${MonNs}.svc.cluster.local:9000 "$MonMinioUser" "$MonMinioPass" &&
              mc mb --ignore-existing local/$MonMinioBucket
"@
    $BucketJobFile = Join-Path $MonManifestDir "minio-bucket-job.yaml"
    $BucketJobYaml | Out-File -FilePath $BucketJobFile -Encoding utf8
    kubectl apply -f $BucketJobFile | Out-Null
    kubectl wait --for=condition=complete job/minio-create-bucket -n $MonNs --timeout=120s | Out-Null

    # 7.2 Thanos Object Store Secret
    $ObjStoreYaml = @"
type: S3
config:
  bucket: "$MonMinioBucket"
  endpoint: "${MonReleaseMin}.${MonNs}.svc.cluster.local:9000"
  access_key: "$MonMinioUser"
  secret_key: "$MonMinioPass"
  insecure: true
"@
    $ObjStoreFile = Join-Path $MonManifestDir "objstore.yml"
    $ObjStoreYaml | Out-File -FilePath $ObjStoreFile -Encoding utf8
    kubectl create secret generic thanos-objstore-config -n $MonNs --from-file=objstore.yml=$ObjStoreFile --dry-run=client -o yaml | kubectl apply -f - | Out-Null

    # 7.3 Kube-Prometheus Stack + Grafana (Password murni dari .env)
    helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update | Out-Null
    helm repo add bitnami https://charts.bitnami.com/bitnami --force-update | Out-Null
    helm repo update | Out-Null

    $PromValues = @"
nodeExporter:
  enabled: false

grafana:
  adminUser: "$GrafanaUser"
  adminPassword: "$GrafanaPass"

prometheus:
  prometheusSpec:
    replicas: $PromReplicas
    retention: $PromRetention
    replicaExternalLabelName: "replica"
    prometheusExternalLabelName: "cluster"
    externalLabels:
      cluster: "$KubeContext"
    resources:
      requests:
        cpu: "$PromCpuReq"
        memory: "$PromMemReq"
      limits:
        cpu: "$PromCpuLim"
        memory: "$PromMemLim"
    thanos:
      objectStorageConfig:
        existingSecret:
          name: thanos-objstore-config
          key: objstore.yml
  thanosService:
    enabled: true
  thanosServiceMonitor:
    enabled: true
"@
    $PromValuesFile = Join-Path $MonManifestDir "prom-values.yaml"
    $PromValues | Out-File -FilePath $PromValuesFile -Encoding utf8
    helm upgrade --install $MonReleaseProm prometheus-community/kube-prometheus-stack -n $MonNs -f $PromValuesFile --wait --timeout 8m | Out-Null

    # 7.4 Thanos Query, StoreGateway & Compactor
    $ThanosValues = @"
objstoreConfig: |-
  type: S3
  config:
    bucket: "$MonMinioBucket"
    endpoint: "${MonReleaseMin}.${MonNs}.svc.cluster.local:9000"
    access_key: "$MonMinioUser"
    secret_key: "$MonMinioPass"
    insecure: true
query:
  enabled: true
  dnsDiscovery:
    sidecarsService: "${MonReleaseProm}-kube-prometheus-thanos-discovery"
    sidecarsNamespace: "$MonNs"
storegateway:
  enabled: true
  persistence:
    enabled: $ThanosStorePers
compactor:
  enabled: true
  persistence:
    enabled: $ThanosCompPers
"@
    $ThanosValuesFile = Join-Path $MonManifestDir "thanos-values.yaml"
    $ThanosValues | Out-File -FilePath $ThanosValuesFile -Encoding utf8
    helm upgrade --install $MonReleaseTha bitnami/thanos -n $MonNs -f $ThanosValuesFile --wait --timeout 5m | Out-Null

    # 7.5 Ingress Monitoring
    $MonIngress = @"
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: monitoring-ingress
  namespace: $MonNs
spec:
  ingressClassName: nginx
  rules:
    - host: $HostGrafana
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: ${MonReleaseProm}-grafana
                port:
                  number: 80
    - host: $HostThanos
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: ${MonReleaseTha}-query
                port:
                  number: 9090
    - host: $HostMinio
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: $MonReleaseMin
                port:
                  number: 9001
"@
    $MonIngressFile = Join-Path $MonManifestDir "monitoring-ingress.yaml"
    $MonIngress | Out-File -FilePath $MonIngressFile -Encoding utf8
    kubectl apply -f $MonIngressFile | Out-Null

    # Sync MinIO & Grafana credentials to Vault
    kubectl exec -n vault vault-0 -- vault kv put secret/minio username="$MonMinioUser" password="$MonMinioPass" bucket="$MonMinioBucket" url="http://$HostMinio" | Out-Null
    kubectl exec -n vault vault-0 -- vault kv put secret/grafana username="$GrafanaUser" password="$GrafanaPass" url="http://$HostGrafana" | Out-Null
    Write-Log "✅ Observability stack deployed & synced to Vault." -ForegroundColor Green
}

# ==============================================================================
# PHASE 8: SUMMARY (ALL VALUES FROM .ENV)
# ==============================================================================
Write-Phase "DEPLOYMENT SUMMARY"
Write-Host " - Jenkins UI   : http://localhost:8080  (User: $JenkinsUser | Pass: $JenkinsPass)" -ForegroundColor White
Write-Host " - Nexus 3 UI   : http://localhost:8082  (User: $NexusUser | Pass: $NexusPass)" -ForegroundColor White
Write-Host " - SonarQube UI : http://localhost:9002  (User: $SonarUser | Pass: $SonarPass)" -ForegroundColor White
Write-Host " - PostgreSQL   : localhost:5432         (User: $PgUser | Pass: $PgPass | DB: $PgDb)" -ForegroundColor White
Write-Host " - pgAdmin 4    : http://localhost:8081  (Email: $PgAdminEmail | Pass: $PgAdminPass | NS: $MonNs)" -ForegroundColor White
Write-Host " - Argo CD UI   : http://$HostArgoCD     (User: $ArgoUser | Pass: $ArgoPass)" -ForegroundColor White
Write-Host " - Vault UI     : http://localhost:8200  (Root Token: $RootToken)" -ForegroundColor White
if (-not $SkipMonitoring) {
    Write-Host " - Grafana UI   : http://$HostGrafana    (User: $GrafanaUser | Pass: $GrafanaPass)" -ForegroundColor White
    Write-Host " - MinIO UI     : http://$HostMinio      (User: $MonMinioUser | Pass: $MonMinioPass)" -ForegroundColor White
    Write-Host " - Thanos Query : http://$HostThanos" -ForegroundColor White
}