# ==============================================================================
# MASTER DEVOPS LAB AUTOMATION SCRIPT
# Stack 1 (CI/CD & GitOps): Jenkins, PostgreSQL, MinIO, Nexus 3, SonarQube,
#                          Ingress-Nginx, ArgoCD, PGAdmin, HashiCorp Vault
# Stack 2 (Observability) : MinIO (S3 Backend), Kube-Prometheus, Thanos,
#                          Grafana, Monitoring Ingress & Windows Hosts
#
# Usage:
#   .\scripts\powershell\install.ps1                  -> Full idempotent setup
#   .\scripts\powershell\install.ps1 -CleanVault      -> Force reset & re-init Vault
#   .\scripts\powershell\install.ps1 -SkipMonitoring  -> Setup CI/CD & GitOps only
# ==============================================================================
param (
    [switch]$CleanVault,
    [switch]$SkipMonitoring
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

# Resolve Project Root dynamically (assuming script lives in scripts\powershell\install.ps1)
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $ProjectRoot

# ==============================================================================
# PHASE 0: ENVIRONMENT (.env), CLI VALIDATION & 3-TIER BINARY CACHE
# ==============================================================================
Write-Phase "PHASE 0: ENVIRONMENT, CLI VALIDATION & 3-TIER BINARY CACHE"

$envFilePath = Join-Path $ProjectRoot ".env"
if (Test-Path $envFilePath) {
    Write-Log "Loading environment variables from $envFilePath..." -ForegroundColor Cyan
    $envContentRaw = Get-Content $envFilePath -Raw

    # 1. Standard KEY=VALUE parser (ignores comments, JSON lines, and notes)
    Get-Content $envFilePath | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#") -and ($line -match '^[A-Za-z_][A-Za-z0-9_]*=(.*)$')) {
            $parts = $line -split "=", 2
            if ($parts.Length -eq 2) {
                [Environment]::SetEnvironmentVariable($parts[0].Trim(), $parts[1].Trim(), "Process")
            }
        }
    }

    # 2. Extract Telegram Bot Token, Chat ID & Smee Webhook Proxy from .env notes
    if ($envContentRaw -match '([0-9]{8,12}:[A-Za-z0-9_-]{30,})') {
        [Environment]::SetEnvironmentVariable("TELEGRAM_BOT_TOKEN", $matches[1], "Process")
    }
    if ($envContentRaw -match 'chatId\s*=\s*"([^"]+)"') {
        [Environment]::SetEnvironmentVariable("TELEGRAM_CHAT_ID", $matches[1], "Process")
    }
    if (-not $env:WEBHOOK_PROXY_URL -and ($envContentRaw -match '(https://smee\.io/[A-Za-z0-9]+)')) {
        [Environment]::SetEnvironmentVariable("WEBHOOK_PROXY_URL", $matches[1], "Process")
    }

    # 3. Extract Vault JSON block if present in .env as fallback backup
    if ($envContentRaw -match '(?s)(\{\s*"unseal_keys_b64".*?"root_token"\s*:\s*"[^"]+"\s*\})') {
        [Environment]::SetEnvironmentVariable("VAULT_BACKUP_JSON", $matches[1], "Process")
    }

    Write-Log "✅ .env loaded successfully (including Telegram, Webhook & Vault metadata)." -ForegroundColor Green
} else {
    Write-Log "❌ Error: .env file not found at $envFilePath! Please create it before proceeding." -ForegroundColor Red
    exit 1
}

# Validasi Prasyarat CLI & Docker Engine
$RequiredTools = @("docker", "kubectl", "helm")
foreach ($tool in $RequiredTools) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        Write-Log "❌ Tool '$tool' tidak ditemukan di PATH. Harap install terlebih dahulu." -ForegroundColor Red
        exit 1
    }
}

docker info > $null 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Log "❌ Docker Desktop belum berjalan. Silakan jalankan Docker Desktop terlebih dahulu." -ForegroundColor Red
    exit 1
}
Write-Log "✅ Docker Engine dan CLI (docker, kubectl, helm) siap." -ForegroundColor Green

# 3-Tier Binary Cache (bin/ -> Nexus -> Downloads/Internet)
$binFolderPath = Join-Path $ProjectRoot "bin"
if (-not (Test-Path -Path $binFolderPath -PathType Container)) {
    New-Item -ItemType Directory -Path $binFolderPath -Force | Out-Null
    Write-Log "📁 Created project bin folder at: $binFolderPath" -ForegroundColor Cyan
} else {
    Write-Log "📁 Using project bin folder at: $binFolderPath" -ForegroundColor Cyan
}

$requiredBinaries = @(
    "docker-24.0.9.tgz",
    "buildx-v0.14.0.linux-amd64",
    "kubectl",
    "argocd-linux-amd64",
    "sonar-scanner-cli-5.0.1.3006-linux.zip",
    "terraform_1.9.0_linux_amd64.zip"
)

$binaryUrls = @{
    "docker-24.0.9.tgz"                        = "https://download.docker.com/linux/static/stable/x86_64/docker-24.0.9.tgz"
    "buildx-v0.14.0.linux-amd64"               = "https://github.com/docker/buildx/releases/download/v0.14.0/buildx-v0.14.0.linux-amd64"
    "kubectl"                                  = "https://dl.k8s.io/release/v1.30.0/bin/linux/amd64/kubectl"
    "argocd-linux-amd64"                       = "https://github.com/argoproj/argo-cd/releases/download/v3.6.1/argocd-linux-amd64"
    "sonar-scanner-cli-5.0.1.3006-linux.zip"   = "https://binaries.sonarsource.com/Distribution/sonar-scanner-cli/sonar-scanner-cli-5.0.1.3006-linux.zip"
    "terraform_1.9.0_linux_amd64.zip"          = "https://releases.hashicorp.com/terraform/1.9.0/terraform_1.9.0_linux_amd64.zip"
}

$missingFiles = $requiredBinaries | Where-Object { -not (Test-Path (Join-Path $binFolderPath $_)) }
if ($missingFiles.Count -gt 0) {
    Write-Log "⚠️ Missing binaries in bin/. Checking local Nexus -> Downloads -> Internet..." -ForegroundColor Yellow
    $nexusRawBase   = "http://127.0.0.1:8082/repository/raw-binaries"
    $fallbackSource = Join-Path $env:USERPROFILE "Downloads"

    foreach ($miss in $missingFiles) {
        $destPath = Join-Path $binFolderPath $miss

        $nexusCode = cmd /c "curl.exe -s -o nul -w %{http_code} ""$nexusRawBase/$miss"" 2>nul"
        if ($nexusCode -and $nexusCode.Trim() -eq "200") {
            Write-Log "⚡ Pulling $miss from local Nexus cache..." -ForegroundColor Cyan
            curl.exe -fsSL "$nexusRawBase/$miss" -o "$destPath"
            continue
        }

        $possibleSource = Join-Path $fallbackSource $miss
        if (Test-Path $possibleSource) {
            Write-Log "🔄 Auto-copying $miss from Downloads..." -ForegroundColor Cyan
            Copy-Item -Path $possibleSource -Destination $destPath -Force
            continue
        }

        if ($binaryUrls.ContainsKey($miss)) {
            Write-Log "⬇️ Downloading $miss from official release..." -ForegroundColor Cyan
            curl.exe -fsSL "$($binaryUrls[$miss])" -o "$destPath"
        }
    }

    $stillMissing = $requiredBinaries | Where-Object { -not (Test-Path (Join-Path $binFolderPath $_)) }
    if ($stillMissing.Count -gt 0) {
        Write-Log "❌ Error: Required binaries still missing in '$binFolderPath': $($stillMissing -join ', ')" -ForegroundColor Red
        exit 1
    }
}
Write-Log "✅ All required binaries are complete and verified." -ForegroundColor Green


# ==============================================================================
# PHASE 1: DOCKER COMPOSE SERVICES (Jenkins, PostgreSQL, MinIO, Nexus, SonarQube)
# ==============================================================================
Write-Phase "PHASE 1: DOCKER COMPOSE SERVICES (Jenkins, PostgreSQL, MinIO, Nexus, SonarQube)"

if (-not [string]::IsNullOrWhiteSpace($env:DOCKER_USER) -and -not [string]::IsNullOrWhiteSpace($env:DOCKER_PASS)) {
    Write-Log "Logging in to Docker Hub as $($env:DOCKER_USER)..." -ForegroundColor Cyan
    $env:DOCKER_PASS | docker login --username $env:DOCKER_USER --password-stdin | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Log "❌ Docker login failed! Check your credentials in .env" -ForegroundColor Red
        exit 1
    }
    Write-Log "✅ Docker login successful!" -ForegroundColor Green
} else {
    Write-Log "⚠️ DOCKER_USER/DOCKER_PASS not found, skipping explicit login..." -ForegroundColor Yellow
}

Write-Log "Fixing volume permissions for Jenkins and Nexus..." -ForegroundColor Cyan
$null = cmd /c "docker run --rm -v npm_jenkins_home:/var/jenkins_home alpine chown -R 1000:1000 /var/jenkins_home 2>nul"
$null = cmd /c "docker run --rm -v nexus_data:/nexus-data alpine chown -R 200:200 /nexus-data 2>nul"

Write-Log "Launching Docker Compose stack (utilizing layer cache)..." -ForegroundColor Cyan
docker compose -f config/docker-compose.yml build jenkins
docker compose -f config/docker-compose.yml up -d

Write-Log "Waiting for Docker containers to initialize (20s)..." -ForegroundColor Magenta
Start-Sleep -Seconds 20

$jenkinsId = docker ps -q --filter "name=jenkins"
$jenkinsPass = ""
if ($jenkinsId) {
    $rawPass = cmd /c "docker exec $jenkinsId sh -c ""if [ -f /var/jenkins_home/secrets/initialAdminPassword ]; then cat /var/jenkins_home/secrets/initialAdminPassword; fi"" 2>nul"
    if ($rawPass) { $jenkinsPass = ($rawPass | Out-String).Trim() }
}
if ([string]::IsNullOrWhiteSpace($jenkinsPass)) {
    $jenkinsPass = "Already initialized (or configured via JCasC); use registered credentials."
}


# ==============================================================================
# PHASE 2: NEXUS REPOSITORY & BINARY UPLOADS
# ==============================================================================
Write-Phase "PHASE 2: NEXUS REPOSITORY & BINARY UPLOADS"

$ProgressPreference = 'SilentlyContinue'
$nexusUrl  = "http://127.0.0.1:8082"
$repoName  = "raw-binaries"
$nexusPass = $env:NEXUS_PASSWORD

Write-Log "Waiting for Nexus 3 REST API to be ready..." -ForegroundColor Yellow
$nexusReady = $false
for ($i = 1; $i -le 30; $i++) {
    try {
        Invoke-RestMethod -Uri "$nexusUrl/service/rest/v1/status" -Method Get -TimeoutSec 5 -ErrorAction Stop | Out-Null
        $nexusReady = $true
        Write-Log "✅ Nexus 3 is up and ready!" -ForegroundColor Green
        break
    } catch {
        Start-Sleep -Seconds 5
        Write-Log "Attempting to connect to Nexus ($i/30)..." -ForegroundColor DarkGray
    }
}

if (-not $nexusReady) {
    Write-Log "❌ Nexus failed to respond in time." -ForegroundColor Red
    exit 1
}

if ([string]::IsNullOrWhiteSpace($nexusPass)) {
    Write-Log "⚠️ NEXUS_PASSWORD not found in .env! Skipping Nexus uploads." -ForegroundColor Red
} else {
    $base64AuthInfo = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes(("admin:{0}" -f $nexusPass)))
    $headers = @{
        Authorization  = ("Basic {0}" -f $base64AuthInfo)
        "Content-Type" = "application/json"
    }

    try {
        Invoke-RestMethod -Uri "$nexusUrl/service/rest/v1/repositories" -Method Get -Headers $headers -ErrorAction Stop | Out-Null
    } catch {
        $nexusContainerId = docker ps -q --filter "name=nexus"
        if ($nexusContainerId) {
            $initNexusPass = cmd /c "docker exec $nexusContainerId cat /nexus-data/admin.password 2>nul"
            if ($initNexusPass) {
                $initNexusPass = ($initNexusPass | Out-String).Trim()
                Write-Log "🔄 First-time Nexus setup detected. Updating admin password..." -ForegroundColor Cyan
                $initBase64 = [Convert]::ToBase64String([System.Text.Encoding]::ASCII.GetBytes(("admin:{0}" -f $initNexusPass)))
                $initHeaders = @{ Authorization = ("Basic {0}" -f $initBase64); "Content-Type" = "text/plain" }
                Invoke-RestMethod -Uri "$nexusUrl/service/rest/v1/security/users/admin/change-password" -Method Put -Headers $initHeaders -Body $nexusPass -ErrorAction Stop | Out-Null
                $eulaBody = @{ accepted = $true } | ConvertTo-Json
                Invoke-RestMethod -Uri "$nexusUrl/service/rest/v1/system/eula" -Method Post -Headers $headers -Body $eulaBody -ErrorAction SilentlyContinue | Out-Null
                Start-Sleep -Seconds 2
                Write-Log "✅ Nexus admin password updated to .env value." -ForegroundColor Green
            }
        }
    }

    $repoPayload = @{
        name    = $repoName
        online  = $true
        storage = @{
            blobStoreName               = "default"
            strictContentTypeValidation = $false
            writePolicy                 = "ALLOW"
        }
        raw = @{ contentDisposition = "ATTACHMENT" }
    } | ConvertTo-Json -Depth 10

    try {
        Invoke-RestMethod -Uri "$nexusUrl/service/rest/v1/repositories/raw/hosted" -Method Post -Headers $headers -Body $repoPayload -ErrorAction Stop | Out-Null
        Write-Log "✅ Repository '$repoName' created via API." -ForegroundColor Green
    } catch {
        $statusCode = $_.Exception.Response.StatusCode.Value__
        if ($statusCode -eq 401) {
            Write-Log "❌ Authentication Failed! Invalid Nexus password." -ForegroundColor Red
            exit 1
        } else {
            Write-Log "✅ Repository '$repoName' already exists. Checking artifacts..." -ForegroundColor Green
        }
    }

    if (Test-Path $binFolderPath) {
        $files = Get-ChildItem -Path $binFolderPath -File
        foreach ($file in $files) {
            $uploadUrl  = "$nexusUrl/repository/$repoName/$($file.Name)"
            $existsCode = cmd /c "curl.exe -s -o nul -w %{http_code} -u ""admin:$nexusPass"" ""$uploadUrl"" 2>nul"
            if ($existsCode -and $existsCode.Trim() -eq "200") {
                Write-Log "✅ $($file.Name) already exists in Nexus (skipped)." -ForegroundColor DarkGray
                continue
            }

            Write-Log "⬆️ Uploading $($file.Name) to Nexus..." -ForegroundColor Yellow
            $curlOutput = curl.exe --silent --show-error --fail -u "admin:$nexusPass" -T "$($file.FullName)" "$uploadUrl" 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Log "✅ Uploaded $($file.Name)." -ForegroundColor Green
            } else {
                Write-Log "⚠️ Failed to upload $($file.Name): $curlOutput" -ForegroundColor Red
            }
        }
    }
}
$ProgressPreference = 'Continue'


# ==============================================================================
# PHASE 3: KUBERNETES CLUSTER VALIDATION & CORE NETWORKING (Ingress-Nginx)
# ==============================================================================
Write-Phase "PHASE 3: KUBERNETES CLUSTER VALIDATION & INGRESS-NGINX"

$KubeContext = if ($env:KUBE_CONTEXT) { $env:KUBE_CONTEXT } else { "docker-desktop" }
kubectl config use-context $KubeContext | Out-Null
kubectl cluster-info > $null 2>&1
if ($LASTEXITCODE -ne 0) {
    Write-Log "❌ Kubernetes cluster ($KubeContext) tidak aktif! Pastikan Kubernetes di Docker Desktop sudah diaktifkan." -ForegroundColor Red
    exit 1
}
Write-Log "✅ Connected to Kubernetes context: $KubeContext" -ForegroundColor Green

helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx --force-update | Out-Null
helm repo update | Out-Null
helm upgrade --install ingress-nginx ingress-nginx/ingress-nginx `
    --namespace ingress-nginx `
    --create-namespace `
    --set controller.service.type=LoadBalancer `
    --wait --timeout 300s
if ($LASTEXITCODE -ne 0) { Write-Log "❌ Ingress-Nginx deployment failed." -ForegroundColor Red; exit 1 }
Write-Log "✅ Ingress-Nginx Controller ready." -ForegroundColor Green


# ==============================================================================
# PHASE 4: ARGO CD SETUP, CRD FIX & INGRESS
# ==============================================================================
Write-Phase "PHASE 4: ARGO CD SETUP, CRD FIX & INGRESS"

kubectl create namespace argocd --dry-run=client -o yaml | kubectl apply -f - | Out-Null

Write-Log "Applying ArgoCD manifests (with Server-Side Apply for CRDs)..." -ForegroundColor Cyan
kubectl apply --server-side --force-conflicts -n argocd -f https://raw.githubusercontent.com/argoproj/argo-cd/v3.6.1/manifests/install.yaml
if ($LASTEXITCODE -ne 0) { Write-Log "❌ Failed to apply ArgoCD install.yaml" -ForegroundColor Red; exit 1 }

kubectl wait --for=condition=Established crd/applicationsets.argoproj.io --timeout=60s

Write-Log "Waiting for Argo CD pods to become ready..." -ForegroundColor Magenta
kubectl wait --for=condition=ready pod --all -n argocd --timeout=300s

$argocdPass = "P4ssw0rdArgoCD"
Write-Log "Locking the ArgoCD admin password..." -ForegroundColor Cyan
$bcryptOutput = kubectl exec -n argocd deploy/argocd-server -- argocd account bcrypt --password $argocdPass
$bcryptHash   = ($bcryptOutput | Select-Object -Last 1).Trim()
$encodedHash  = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($bcryptHash))
$encodedMtime = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes((Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ")))
$patchContent = "{ `"data`": { `"admin.password`": `"$encodedHash`", `"admin.passwordMtime`": `"$encodedMtime`" } }"
$patchFile    = Join-Path $ProjectRoot "argo-patch.json"
$patchContent | Out-File -FilePath $patchFile -Encoding utf8
kubectl patch secret argocd-secret -n argocd --type='merge' --patch-file $patchFile | Out-Null
Remove-Item $patchFile -ErrorAction SilentlyContinue
kubectl delete secret argocd-initial-admin-secret -n argocd --ignore-not-found=true 2>$null | Out-Null

$argocdCustomManifest = Join-Path $ProjectRoot "k8s\argocd\argocd.yaml"
if (Test-Path $argocdCustomManifest) {
    Write-Log "Applying custom ArgoCD ConfigMaps & Ingress ($argocdCustomManifest)..." -ForegroundColor Cyan
    kubectl apply -f $argocdCustomManifest
    if ($LASTEXITCODE -ne 0) { Write-Log "❌ Failed to apply $argocdCustomManifest" -ForegroundColor Red; exit 1 }
} else {
    Write-Log "❌ File $argocdCustomManifest not found!" -ForegroundColor Red
    exit 1
}

kubectl rollout restart deploy/argocd-server -n argocd | Out-Null
kubectl rollout status deploy/argocd-server -n argocd --timeout=120s

$argocdAppsManifest = Join-Path $ProjectRoot "k8s\argocd\application.yaml"
if (Test-Path $argocdAppsManifest) {
    Write-Log "Applying ArgoCD Applications ($argocdAppsManifest)..." -ForegroundColor Cyan
    kubectl apply -f $argocdAppsManifest
}
Write-Log "✅ ArgoCD successfully configured and exposed at http://argocd.local." -ForegroundColor Green


# ==============================================================================
# PHASE 5: PGADMIN SETUP ON KUBERNETES
# ==============================================================================
Write-Phase "PHASE 5: PGADMIN SETUP ON KUBERNETES"

helm repo add runix https://helm.runix.net --force-update | Out-Null
helm repo update | Out-Null
helm upgrade --install pgadmin runix/pgadmin4 -n default `
    --set env.email="$env:PGADMIN_EMAIL" `
    --set env.password="$env:PGADMIN_PASSWORD" `
    --set service.type=LoadBalancer `
    --set service.port=8081 | Out-Null
Write-Log "✅ PGAdmin deployed." -ForegroundColor Green


# ==============================================================================
# PHASE 6: HASHICORP VAULT (Idempotent Deploy, Auto-Unseal & Secret Sync)
# ==============================================================================
Write-Phase "PHASE 6: HASHICORP VAULT (Idempotent Deploy, Auto-Unseal & Secret Sync)"

$keyFile = Join-Path $ProjectRoot "vault-keys.json"

if ($CleanVault) {
    Write-Log "🧹 -CleanVault flag active. Removing previous Vault installations..." -ForegroundColor Yellow
    $prevPref = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $null = cmd /c "helm uninstall vault -n vault --no-hooks 2>nul"
    $null = cmd /c "kubectl delete namespace vault --ignore-not-found=true --wait=true --timeout=120s 2>nul"
    $null = cmd /c "kubectl delete mutatingwebhookconfiguration,validatingwebhookconfiguration -l app.kubernetes.io/name=vault --ignore-not-found=true 2>nul"
    $null = cmd /c "kubectl delete clusterrole,clusterrolebinding -l app.kubernetes.io/name=vault --ignore-not-found=true 2>nul"
    $ErrorActionPreference = $prevPref
    if (Test-Path $keyFile) { Remove-Item $keyFile -Force -ErrorAction SilentlyContinue }
}

kubectl create namespace vault --dry-run=client -o yaml | kubectl apply -f - | Out-Null
helm repo add hashicorp https://helm.releases.hashicorp.com --force-update | Out-Null
helm repo update | Out-Null

Write-Log "Ensuring Vault Helm release is deployed..." -ForegroundColor Cyan
helm upgrade --install vault hashicorp/vault -n vault `
    --set "server.dev.enabled=false" `
    --set "server.dataStorage.enabled=true" `
    --set "server.dataStorage.size=1Gi" `
    --set "injector.enabled=true" `
    --set "ui.enabled=true" `
    --set "ui.serviceType=LoadBalancer" `
    --set "ui.externalPort=8200" | Out-Null

Write-Log "Waiting for Vault pod to be running..." -ForegroundColor Magenta
$vaultPodReady = $false
for ($i = 1; $i -le 60; $i++) {
    $podPhase = cmd /c "kubectl get pod vault-0 -n vault -o jsonpath={.status.phase} 2>nul"
    if ($podPhase -and $podPhase.Trim() -eq "Running") {
        Write-Log "✅ Vault pod is running." -ForegroundColor Green
        $vaultPodReady = $true
        break
    }
    Start-Sleep -Seconds 3
}
if (-not $vaultPodReady) {
    Write-Log "❌ Vault pod 'vault-0' did not reach Running state within 180s." -ForegroundColor Red
    exit 1
}

Start-Sleep -Seconds 5
Write-Log "Checking Vault status..." -ForegroundColor Cyan
$vaultStatusJson = cmd /c "kubectl exec -n vault vault-0 -- vault status -format=json 2>nul"
if (-not $vaultStatusJson) {
    Write-Log "❌ Failed to connect to Vault container." -ForegroundColor Red
    exit 1
}
$vaultStatus = ($vaultStatusJson -join "`n") | ConvertFrom-Json

if (-not $vaultStatus.initialized) {
    Write-Log "⚙️ Initializing Vault (1 Key Share)..." -ForegroundColor Cyan
    kubectl exec -n vault vault-0 -- vault operator init -key-shares=1 -key-threshold=1 -format=json | Out-File -FilePath $keyFile -Encoding utf8
    Write-Log "✅ Vault initialized & keys saved to $keyFile." -ForegroundColor Green
} elseif (-not (Test-Path $keyFile)) {
    if (-not [string]::IsNullOrWhiteSpace($env:VAULT_BACKUP_JSON)) {
        Write-Log "🔄 Restoring missing vault-keys.json from .env backup block..." -ForegroundColor Cyan
        $env:VAULT_BACKUP_JSON | Out-File -FilePath $keyFile -Encoding utf8
        Write-Log "✅ Restored $keyFile from .env." -ForegroundColor Green
    } else {
        Write-Log "❌ Vault is already initialized, but $keyFile is missing! Run with -CleanVault to reset." -ForegroundColor Red
        exit 1
    }
}

$vaultKeys      = Get-Content $keyFile | ConvertFrom-Json
$unsealKey      = $vaultKeys.unseal_keys_b64[0]
$vaultRootToken = $vaultKeys.root_token

$vaultStatusJson = cmd /c "kubectl exec -n vault vault-0 -- vault status -format=json 2>nul"
$vaultStatus     = ($vaultStatusJson -join "`n") | ConvertFrom-Json
if ($vaultStatus.sealed) {
    Write-Log "🔐 Unsealing Vault..." -ForegroundColor Cyan
    kubectl exec -n vault vault-0 -- vault operator unseal $unsealKey | Out-Null
    Write-Log "🔓 Vault unsealed successfully!" -ForegroundColor Green
} else {
    Write-Log "🔓 Vault is already unsealed." -ForegroundColor Green
}

Write-Log "Logging into Vault and enabling KV v2 secrets engine..." -ForegroundColor Cyan
kubectl exec -n vault vault-0 -- vault login $vaultRootToken | Out-Null
$secretsListJson = cmd /c "kubectl exec -n vault vault-0 -- vault secrets list -format=json 2>nul"
$secretsList     = ($secretsListJson -join "`n") | ConvertFrom-Json
if (-not $secretsList.'secret/') {
    kubectl exec -n vault vault-0 -- vault secrets enable -path=secret -version=2 kv | Out-Null
    Write-Log "✅ KV v2 Secrets Engine enabled at 'secret/'." -ForegroundColor Green
}

Write-Log "Storing/syncing service credentials into Vault..." -ForegroundColor Yellow
$secretsMap = @{
    "secret/database/postgres"        = @{ username = "postgres"; password = "$env:POSTGRES_PASSWORD" }
    "secret/pgadmin"                  = @{ admin_email = "$env:PGADMIN_EMAIL"; admin_password = "$env:PGADMIN_PASSWORD" }
    "secret/minio"                    = @{ root_user = "$env:MINIO_ROOT_USER"; root_password = "$env:MINIO_ROOT_PASSWORD" }
    "secret/artemis"                  = @{ admin_user = "$env:ARTEMIS_USER"; admin_password = "$env:ARTEMIS_PASSWORD" }
    "secret/nexus"                    = @{ admin_user = "admin"; admin_password = "$env:NEXUS_PASSWORD" }
    "secret/argocd"                   = @{ admin_user = "admin"; admin_password = "$argocdPass" }
    "secret/jenkins/admin"            = @{ admin_user = "jenkins"; admin_password = "$env:JENKINS_PASSWORD" }
    "secret/jenkins/github"           = @{ username = "$env:GITHUB_USER"; token = "$env:GITHUB_TOKEN" }
    "secret/jenkins/dockerhub"        = @{ username = "$env:DOCKER_USER"; password = "$env:DOCKER_PASS" }
    "secret/jenkins/telegram"         = @{ bot_token = "$env:TELEGRAM_BOT_TOKEN"; chat_id = "$env:TELEGRAM_CHAT_ID" }
    "secret/jenkins/github-webhook"   = @{ repo_url = "https://github.com/ku12nia/npm"; webhook_proxy_url = "$env:WEBHOOK_PROXY_URL" }
}
foreach ($path in $secretsMap.Keys) {
    $pairs = $secretsMap[$path]
    $kvArgs = @("kv", "put", $path)
    $hasValues = $false
    foreach ($k in $pairs.Keys) {
        $val = $pairs[$k]
        if (-not [string]::IsNullOrEmpty($val)) {
            $kvArgs += "$k=$val"
            $hasValues = $true
        }
    }
    if ($hasValues) {
        kubectl exec -n vault vault-0 -- vault @kvArgs | Out-Null
    }
}
Write-Log "✅ All credentials successfully synced to Vault." -ForegroundColor Green


# ==============================================================================
# PHASE 7: AUTOMATED SONARQUBE CONFIGURATION & TOKEN GENERATION
# ==============================================================================
Write-Phase "PHASE 7: AUTOMATED SONARQUBE CONFIGURATION & TOKEN GENERATION"

$sonarUrl       = "http://localhost:9002"
$username       = "admin"
$customPassword = if ($env:SONAR_PASSWORD) { $env:SONAR_PASSWORD } else { "Kul!kS0narLocal" }

Write-Log "Waiting for SonarQube to be ready..." -ForegroundColor Yellow
$maxRetries = 30
$retryCount = 0
$isUp = $false
while (-not $isUp -and $retryCount -lt $maxRetries) {
    try {
        $response = Invoke-RestMethod -Uri "$sonarUrl/api/system/status" -Method Get -TimeoutSec 5
        if ($response.status -eq "UP") {
            $isUp = $true
            Write-Log "[SUCCESS] SonarQube service is up and running!" -ForegroundColor Green
        }
    } catch {
        Start-Sleep -Seconds 5
        $retryCount++
        Write-Log "Attempting to connect to SonarQube ($retryCount/$maxRetries)..." -ForegroundColor DarkGray
    }
}
if (-not $isUp) { Write-Log "[ERROR] SonarQube failed to respond in time." -ForegroundColor Red; exit 1 }

$authString     = "{0}:{1}" -f $username, $customPassword
$base64AuthInfo = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($authString))
$headers        = @{ Authorization = "Basic $base64AuthInfo" }
try {
    Invoke-RestMethod -Uri "$sonarUrl/api/authentication/validate" -Method Get -Headers $headers -ErrorAction Stop | Out-Null
    Write-Log "[SUCCESS] Authenticated successfully with custom password." -ForegroundColor Green
} catch {
    Write-Log "[INFO] Custom password not set yet. Trying default credentials (admin:admin)..." -ForegroundColor Yellow
    $defaultAuthString = "{0}:admin" -f $username
    $defaultBase64     = [Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes($defaultAuthString))
    $defaultHeaders    = @{ Authorization = "Basic $defaultBase64" }
    $body              = @{ login = "admin"; previousPassword = "admin"; password = $customPassword }
    Invoke-RestMethod -Uri "$sonarUrl/api/users/change_password" -Method Post -Headers $defaultHeaders -Body $body -ContentType "application/x-www-form-urlencoded" -ErrorAction Stop | Out-Null
    Write-Log "[SUCCESS] Admin password successfully updated to: $customPassword" -ForegroundColor Green
}

$projectKey  = "node-app-backend"
$projectName = "Node JS Backend App"
$encodedName = [uri]::EscapeDataString($projectName)
try {
    Invoke-RestMethod -Uri "$sonarUrl/api/projects/create?project=$projectKey&name=$encodedName" -Method Post -Headers $headers -ContentType "application/x-www-form-urlencoded" -ErrorAction Stop | Out-Null
    Write-Log "[SUCCESS] SonarQube project successfully created!" -ForegroundColor Green
} catch {
    Write-Log "[INFO] The SonarQube project may already exist; continuing..." -ForegroundColor Yellow
}

$tokenName = "jenkins-token-fixed"
try {
    try { Invoke-RestMethod -Uri "$sonarUrl/api/user_tokens/revoke?name=$tokenName" -Method Post -Headers $headers -ErrorAction SilentlyContinue | Out-Null } catch {}
    $tokenResponse = Invoke-RestMethod -Uri "$sonarUrl/api/user_tokens/generate?name=$tokenName" -Method Post -Headers $headers -ErrorAction Stop
    $sonarToken    = $tokenResponse.token

    $envContent = Get-Content $envFilePath -Raw
    if ($envContent -match "SONAR_TOKEN=") { $envContent = $envContent -replace "SONAR_TOKEN=.*", "SONAR_TOKEN=$sonarToken" }
    else { $envContent = $envContent.TrimEnd() + "`nSONAR_TOKEN=$sonarToken" }
    if ($envContent -match "SONAR_PASSWORD=") { $envContent = $envContent -replace "SONAR_PASSWORD=.*", "SONAR_PASSWORD=$customPassword" }
    else { $envContent = $envContent.TrimEnd() + "`nSONAR_PASSWORD=$customPassword" }
    Set-Content -Path $envFilePath -Value $envContent -Encoding utf8
    Write-Log "[SUCCESS] SONAR_TOKEN and SONAR_PASSWORD saved to .env!" -ForegroundColor Green

    kubectl exec -n vault vault-0 -- vault kv put secret/sonarqube url="http://sonarqube:9000" password="$customPassword" token="$sonarToken" | Out-Null
    Write-Log "[SUCCESS] SONAR_TOKEN synced to Vault (secret/sonarqube)!" -ForegroundColor Green
} catch {
    Write-Log "[ERROR] Failed to generate SonarQube token: $_" -ForegroundColor Red
}


# ==============================================================================
# PHASE 8: OBSERVABILITY STACK (Prometheus + Thanos + MinIO + Grafana)
# ==============================================================================
$MonNs            = if ($env:NAMESPACE) { $env:NAMESPACE } else { "monitoring" }
$MonReleaseMinio  = if ($env:RELEASE_MINIO) { $env:RELEASE_MINIO } else { "minio" }
$MonMinioImg      = if ($env:MINIO_IMAGE) { $env:MINIO_IMAGE } else { "pgsty/minio:latest" }
$MonMinioCliImg   = if ($env:MINIO_CLI_IMAGE) { $env:MINIO_CLI_IMAGE } else { "amazon/aws-cli:latest" }
$MonMinioUser     = if ($env:MINIO_ROOT_USER) { $env:MINIO_ROOT_USER } else { "admin" }
$MonMinioPass     = if ($env:MINIO_ROOT_PASSWORD) { $env:MINIO_ROOT_PASSWORD } else { "password123" }
$MonMinioBucket   = if ($env:MINIO_BUCKET) { $env:MINIO_BUCKET } else { "thanos" }
$MonMinioMemReq   = if ($env:MINIO_MEM_REQUEST) { $env:MINIO_MEM_REQUEST } else { "256Mi" }
$MonMinioMemLim   = if ($env:MINIO_MEM_LIMIT) { $env:MINIO_MEM_LIMIT } else { "512Mi" }

$MonReleaseProm   = if ($env:RELEASE_PROM) { $env:RELEASE_PROM } else { "kube-prom" }
$PromReplicas     = if ($env:PROM_REPLICAS) { $env:PROM_REPLICAS } else { "2" }
$PromRetention    = if ($env:PROM_RETENTION) { $env:PROM_RETENTION } else { "6h" }
$PromCpuReq       = if ($env:PROM_CPU_REQUEST) { $env:PROM_CPU_REQUEST } else { "250m" }
$PromMemReq       = if ($env:PROM_MEM_REQUEST) { $env:PROM_MEM_REQUEST } else { "512Mi" }
$PromCpuLim       = if ($env:PROM_CPU_LIMIT) { $env:PROM_CPU_LIMIT } else { "500m" }
$PromMemLim       = if ($env:PROM_MEM_LIMIT) { $env:PROM_MEM_LIMIT } else { "1Gi" }

$MonReleaseThanos = if ($env:RELEASE_THANOS) { $env:RELEASE_THANOS } else { "thanos" }
$ThanosRegistry   = if ($env:THANOS_IMAGE_REGISTRY) { $env:THANOS_IMAGE_REGISTRY } else { "quay.io" }
$ThanosRepo       = if ($env:THANOS_IMAGE_REPO) { $env:THANOS_IMAGE_REPO } else { "thanos/thanos" }
$ThanosTag        = if ($env:THANOS_IMAGE_TAG) { $env:THANOS_IMAGE_TAG } else { "v0.37.2" }
$ThanosQMemReq    = if ($env:THANOS_QUERY_MEM_REQUEST) { $env:THANOS_QUERY_MEM_REQUEST } else { "128Mi" }
$ThanosQMemLim    = if ($env:THANOS_QUERY_MEM_LIMIT) { $env:THANOS_QUERY_MEM_LIMIT } else { "256Mi" }
$ThanosSMemReq    = if ($env:THANOS_STORE_MEM_REQUEST) { $env:THANOS_STORE_MEM_REQUEST } else { "512Mi" }
$ThanosSMemLim    = if ($env:THANOS_STORE_MEM_LIMIT) { $env:THANOS_STORE_MEM_LIMIT } else { "1Gi" }
$ThanosCMemReq    = if ($env:THANOS_COMPACTOR_MEM_REQUEST) { $env:THANOS_COMPACTOR_MEM_REQUEST } else { "128Mi" }
$ThanosCMemLim    = if ($env:THANOS_COMPACTOR_MEM_LIMIT) { $env:THANOS_COMPACTOR_MEM_LIMIT } else { "256Mi" }

$HostThanos       = if ($env:HOST_THANOS) { $env:HOST_THANOS } else { "thanos.local" }
$HostGrafana      = if ($env:HOST_GRAFANA) { $env:HOST_GRAFANA } else { "grafana.local" }
$HostMinio        = if ($env:HOST_MINIO) { $env:HOST_MINIO } else { "minio.local" }
$GrafanaPass      = "Not Deployed"

if (-not $SkipMonitoring) {
    Write-Phase "PHASE 8: OBSERVABILITY STACK (Prometheus + Thanos + MinIO + Grafana)"

    kubectl create namespace $MonNs --dry-run=client -o yaml | kubectl apply -f - | Out-Null

    $MonitoringManifestsDir = Join-Path $ProjectRoot "k8s\monitoring"
    if (-not (Test-Path $MonitoringManifestsDir)) {
        New-Item -ItemType Directory -Path $MonitoringManifestsDir -Force | Out-Null
    }

    # 1. Manifest MinIO (Deployment, Service & Bucket Init Job)
    $MinioManifestPath = Join-Path $MonitoringManifestsDir "minio-stack.yaml"
    $MinioManifestContent = @"
apiVersion: apps/v1
kind: Deployment
metadata:
  name: $MonReleaseMinio
  namespace: $MonNs
spec:
  selector:
    matchLabels:
      app: $MonReleaseMinio
  strategy:
    type: Recreate
  template:
    metadata:
      labels:
        app: $MonReleaseMinio
    spec:
      containers:
        - name: minio
          image: $MonMinioImg
          args:
            - server
            - /data
            - --console-address
            - ":9001"
          env:
            - name: MINIO_ROOT_USER
              value: "$MonMinioUser"
            - name: MINIO_ROOT_PASSWORD
              value: "$MonMinioPass"
          ports:
            - containerPort: 9000
              name: api
            - containerPort: 9001
              name: console
          resources:
            requests:
              memory: "$MonMinioMemReq"
            limits:
              memory: "$MonMinioMemLim"
          volumeMounts:
            - name: data
              mountPath: /data
      volumes:
        - name: data
          emptyDir: {}
---
apiVersion: v1
kind: Service
metadata:
  name: $MonReleaseMinio
  namespace: $MonNs
spec:
  selector:
    app: $MonReleaseMinio
  ports:
    - name: api
      port: 9000
      targetPort: 9000
    - name: console
      port: 9001
      targetPort: 9001
---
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
          image: $MonMinioCliImg
          env:
            - name: AWS_ACCESS_KEY_ID
              value: "$MonMinioUser"
            - name: AWS_SECRET_ACCESS_KEY
              value: "$MonMinioPass"
            - name: AWS_DEFAULT_REGION
              value: "us-east-1"
          command:
            - /bin/sh
            - -c
            - |
              until aws --endpoint-url http://$MonReleaseMinio`:9000 s3 ls; do sleep 2; done;
              aws --endpoint-url http://$MonReleaseMinio`:9000 s3 mb s3://$MonMinioBucket || true;
"@
    Set-Content -Path $MinioManifestPath -Value $MinioManifestContent -Encoding UTF8

    # 2. Secret Object Storage untuk Thanos
    $ObjstoreSecretPath = Join-Path $MonitoringManifestsDir "thanos-objstore-secret.yaml"
    $ObjstoreSecretContent = @"
apiVersion: v1
kind: Secret
metadata:
  name: thanos-objstore-config
  namespace: $MonNs
type: Opaque
stringData:
  objstore.yml: |
    type: S3
    config:
      bucket: "$MonMinioBucket"
      endpoint: "$MonReleaseMinio.$MonNs.svc.cluster.local:9000"
      access_key: "$MonMinioUser"
      secret_key: "$MonMinioPass"
      insecure: true
"@
    Set-Content -Path $ObjstoreSecretPath -Value $ObjstoreSecretContent -Encoding UTF8

    # 3. Helm Values Kube-Prometheus Stack
    $PromValuesPath = Join-Path $MonitoringManifestsDir "prom-values.yaml"
    $PromValuesContent = @"
nodeExporter:
  enabled: false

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
    Set-Content -Path $PromValuesPath -Value $PromValuesContent -Encoding UTF8

    # 4. Helm Values Thanos
    $ThanosValuesPath = Join-Path $MonitoringManifestsDir "thanos-values.yaml"
    $ThanosValuesContent = @"
global:
  security:
    allowInsecureImages: true

image:
  registry: $ThanosRegistry
  repository: $ThanosRepo
  tag: $ThanosTag

existingObjstoreSecret: "thanos-objstore-config"

query:
  enabled: true
  dnsDiscovery:
    enabled: true
    sidecarsService: "$MonReleaseProm-kube-prometheus-thanos-discovery"
    sidecarsNamespace: "$MonNs"
  resources:
    requests:
      memory: "$ThanosQMemReq"
    limits:
      memory: "$ThanosQMemLim"

queryFrontend:
  enabled: false

storegateway:
  enabled: true
  resources:
    requests:
      memory: "$ThanosSMemReq"
    limits:
      memory: "$ThanosSMemLim"

compactor:
  enabled: true
  retentionResolutionRaw: 30d
  retentionResolution5m: 90d
  retentionResolution1h: 1y
  resources:
    requests:
      memory: "$ThanosCMemReq"
    limits:
      memory: "$ThanosCMemLim"
"@
    Set-Content -Path $ThanosValuesPath -Value $ThanosValuesContent -Encoding UTF8

    # 5. Ingress Manifest untuk Thanos Query, Grafana, dan MinIO Console
    $IngressPath = Join-Path $MonitoringManifestsDir "monitoring-ingress.yaml"
    $IngressContent = @"
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: monitoring-ingress
  namespace: $MonNs
  annotations:
    nginx.ingress.kubernetes.io/proxy-body-size: "50m"
spec:
  ingressClassName: nginx
  rules:
    - host: $HostThanos
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: $MonReleaseThanos-query
                port:
                  number: 9090
    - host: $HostGrafana
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: $MonReleaseProm-grafana
                port:
                  number: 80
    - host: $HostMinio
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
                name: $MonReleaseMinio
                port:
                  number: 9001
"@
    Set-Content -Path $IngressPath -Value $IngressContent -Encoding UTF8
    Write-Log "✅ Monitoring YAML manifests generated in $MonitoringManifestsDir." -ForegroundColor Green

    # Deploy MinIO & Secret
    kubectl delete job minio-create-bucket -n $MonNs --ignore-not-found | Out-Null
    kubectl apply -f $MinioManifestPath | Out-Null
    kubectl apply -f $ObjstoreSecretPath | Out-Null

    Write-Log "Waiting for MinIO Pod & bucket '$MonMinioBucket'..." -ForegroundColor Magenta
    kubectl wait --for=condition=ready pod -l app=$MonReleaseMinio -n $MonNs --timeout=180s
    kubectl wait --for=condition=complete job/minio-create-bucket -n $MonNs --timeout=180s

    # Helm Repos & Deploy Stack
    helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update | Out-Null
    helm repo add bitnami https://charts.bitnami.com/bitnami --force-update | Out-Null
    helm repo update | Out-Null

    Write-Log "Deploying Kube-Prometheus Stack..." -ForegroundColor Cyan
    helm upgrade --install $MonReleaseProm prometheus-community/kube-prometheus-stack `
        --namespace $MonNs `
        -f $PromValuesPath `
        --wait --timeout 10m

    Write-Log "Deploying Thanos ($ThanosRegistry/$ThanosRepo`:$ThanosTag)..." -ForegroundColor Cyan
    helm upgrade --install $MonReleaseThanos bitnami/thanos `
        --namespace $MonNs `
        -f $ThanosValuesPath `
        --wait --timeout 10m

    kubectl delete pod -l app.kubernetes.io/component=storegateway -n $MonNs --ignore-not-found | Out-Null
    kubectl apply -f $IngressPath | Out-Null

    $GrafanaPassB64   = kubectl get secret -n $MonNs "$MonReleaseProm-grafana" -o jsonpath="{.data.admin-password}"
    $GrafanaPassBytes = [System.Convert]::FromBase64String($GrafanaPassB64)
    $GrafanaPass      = [System.Text.Encoding]::UTF8.GetString($GrafanaPassBytes)

    # Sync Grafana password to Vault
    kubectl exec -n vault vault-0 -- vault kv put secret/grafana admin_user="admin" admin_password="$GrafanaPass" url="http://$HostGrafana" | Out-Null
    Write-Log "✅ Observability stack deployed & Grafana credentials synced to Vault." -ForegroundColor Green
} else {
    Write-Log "⏭️ Skipping Observability Stack (-SkipMonitoring flag active)." -ForegroundColor Yellow
}


# ==============================================================================
# PHASE 9: WINDOWS HOSTS CONFIGURATION & FINAL SUMMARY
# ==============================================================================
Write-Phase "PHASE 9: WINDOWS HOSTS CONFIGURATION & ACCESS SUMMARY"

$HostsFile    = "C:\Windows\System32\drivers\etc\hosts"
$LocalDomains = @("argocd.local")
if (-not $SkipMonitoring) {
    $LocalDomains += @($HostThanos, $HostGrafana, $HostMinio)
}

$HostsContent   = Get-Content $HostsFile -Raw
$MissingDomains = $LocalDomains | Where-Object { $HostsContent -notmatch [regex]::Escape($_) }

if ($MissingDomains.Count -gt 0) {
    $NewEntry = "127.0.0.1 $($MissingDomains -join ' ')"
    try {
        Add-Content -Path $HostsFile -Value "`n$NewEntry" -ErrorAction Stop
        ipconfig /flushdns | Out-Null
        Write-Log "✅ Added '$NewEntry' to Windows hosts file." -ForegroundColor Green
    } catch {
        Write-Log "⚠️ Failed to update $HostsFile (requires Administrator). Run manually in Admin PowerShell:" -ForegroundColor Yellow
        Write-Host "    Add-Content -Path `"$HostsFile`" -Value `"`n$NewEntry`"" -ForegroundColor White
    }
} else {
    Write-Log "✅ All local domains are already configured in Windows hosts file." -ForegroundColor Green
}

Write-Host "`n==================================================================" -ForegroundColor Green
Write-Host " ✅ DONE! ALL DEVOPS & MONITORING COMPONENTS INSTALLED!" -ForegroundColor Green
Write-Host "==================================================================" -ForegroundColor Green
Write-Host "ACCESS YOUR SERVICES:" -ForegroundColor White
Write-Log " - Jenkins         : http://localhost:8080"
Write-Log "   InitAdmin       : $jenkinsPass (Login: jenkins / jenkins)" -ForegroundColor Green
Write-Log " - Argo CD         : http://argocd.local (User: admin, Pass: $argocdPass)" -ForegroundColor Green
Write-Log " - Nexus 3         : http://localhost:8082 (User: admin, Pass: $nexusPass)" -ForegroundColor Green
Write-Log " - SonarQube       : http://localhost:9002 (User: admin, Pass: $customPassword)" -ForegroundColor Green
Write-Log " - PostgreSQL      : localhost:5432 (User: postgres, Pass: $($env:POSTGRES_PASSWORD))"
Write-Log " - PGAdmin         : http://localhost:8081 (User: $($env:PGADMIN_EMAIL), Pass: $($env:PGADMIN_PASSWORD))"
Write-Log " - HashiCorp Vault : http://localhost:8200 (Token: $vaultRootToken)" -ForegroundColor Green
if (-not $SkipMonitoring) {
    Write-Log " - Thanos Query UI : http://$HostThanos" -ForegroundColor Cyan
    Write-Log " - Grafana UI      : http://$HostGrafana (User: admin | Pass: $GrafanaPass)" -ForegroundColor Cyan
    Write-Log " - MinIO (Thanos)  : http://$HostMinio (User: $MonMinioUser | Pass: $MonMinioPass)" -ForegroundColor Cyan
    Write-Log " - Grafana Prom DS : http://$MonReleaseThanos-query.$MonNs.svc.cluster.local:9090" -ForegroundColor DarkCyan
}
Write-Host "==================================================================" -ForegroundColor Green