# ==============================================================================
# MASTER DEVOPS LAB CLEANUP & UNINSTALLATION SCRIPT
# Target: Docker Desktop Kubernetes + Local Docker Compose Stack
#
# Usage:
#   .\scripts\powershell\uninstall.ps1                 -> Full cleanup (volumes kept)
#   .\scripts\powershell\uninstall.ps1 -KeepIngress    -> Keep ingress-nginx
#   .\scripts\powershell\uninstall.ps1 -KeepMonitoring -> Keep monitoring stack
# ==============================================================================
param (
    [switch]$KeepIngress,
    [switch]$KeepMonitoring
)

$ErrorActionPreference = "Continue"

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

# Resolve Project Root dynamically (assuming script lives in scripts\powershell\uninstall.ps1)
$ProjectRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
Set-Location $ProjectRoot
$EnvFile = Join-Path $ProjectRoot ".env"

# ==============================================================================
# PHASE 0: LOAD .ENV (IF AVAILABLE)
# ==============================================================================
Write-Phase "PHASE 0: LOAD .ENV CONFIGURATION"
if (Test-Path $EnvFile) {
    Get-Content $EnvFile | ForEach-Object {
        $line = $_.Trim()
        if ($line -and -not $line.StartsWith("#") -and ($line -match '^[A-Za-z_][A-Za-z0-9_]*=(.*)$')) {
            $parts = $line -split "=", 2
            if ($parts.Length -eq 2) {
                [Environment]::SetEnvironmentVariable($parts[0].Trim(), $parts[1].Trim(), "Process")
            }
        }
    }
    Write-Log "✅ Loaded .env from $EnvFile" -ForegroundColor Green
} else {
    Write-Log "⚠️ .env not found at $EnvFile, using default/fallback names." -ForegroundColor Yellow
}

$KubeContext    = if ($env:KUBE_CONTEXT) { $env:KUBE_CONTEXT } else { "docker-desktop" }
$MonNs          = if ($env:NAMESPACE) { $env:NAMESPACE } else { "monitoring" }
$MonReleaseMin  = if ($env:RELEASE_MINIO) { $env:RELEASE_MINIO } else { "minio" }
$MonReleaseProm = if ($env:RELEASE_PROM) { $env:RELEASE_PROM } else { "kube-prom" }
$MonReleaseTha  = if ($env:RELEASE_THANOS) { $env:RELEASE_THANOS } else { "thanos" }

if (Get-Command kubectl -ErrorAction SilentlyContinue) {
    kubectl config use-context $KubeContext 2>$null | Out-Null
}

# ==============================================================================
# PHASE 1: REMOVING ARGO CD & APP NAMESPACES
# ==============================================================================
Write-Phase "PHASE 1: REMOVING ARGO CD & APPLICATION NAMESPACES"
if (Get-Command kubectl -ErrorAction SilentlyContinue) {
    kubectl patch application --all -n argocd -p '{"metadata":{"finalizers":[]}}' --type=merge 2>$null | Out-Null
    kubectl patch appproject --all -n argocd -p '{"metadata":{"finalizers":[]}}' --type=merge 2>$null | Out-Null
    kubectl delete applications --all -n argocd --ignore-not-found=true --force --grace-period=0 2>$null | Out-Null
    kubectl delete appprojects --all -n argocd --ignore-not-found=true --force --grace-period=0 2>$null | Out-Null
    kubectl delete crd applications.argoproj.io applicationsets.argoproj.io appprojects.argoproj.io applicationsyncwindows.argoproj.io --ignore-not-found=true 2>$null | Out-Null
    kubectl patch namespace argocd --type=json -p='[{"op": "remove", "path": "/metadata/finalizers"}]' 2>$null | Out-Null
    kubectl delete namespace argocd --ignore-not-found=true --force --grace-period=0 2>$null | Out-Null
    Write-Log "✅ Argo CD removed." -ForegroundColor Green

    foreach ($ns in @("dev-apps", "staging-apps", "prod-apps")) {
        kubectl delete namespace $ns --force --grace-period=0 --ignore-not-found=true 2>$null | Out-Null
    }
    Write-Log "✅ Application namespaces cleaned." -ForegroundColor Green
}

# ==============================================================================
# PHASE 2: REMOVING VAULT, PGADMIN & ARTEMIS
# ==============================================================================
Write-Phase "PHASE 2: REMOVING VAULT, PGADMIN & ARTEMIS"
if (Get-Command helm -ErrorAction SilentlyContinue) {
    helm uninstall vault -n vault --ignore-not-found=true 2>$null | Out-Null
    kubectl delete namespace vault --force --grace-period=0 --ignore-not-found=true 2>$null | Out-Null
    kubectl delete mutatingwebhookconfiguration,validatingwebhookconfiguration -l app.kubernetes.io/name=vault --ignore-not-found=true 2>$null | Out-Null
    kubectl delete clusterrole,clusterrolebinding -l app.kubernetes.io/name=vault --ignore-not-found=true 2>$null | Out-Null
    Write-Log "✅ Vault removed." -ForegroundColor Green

    helm uninstall pgadmin -n default --ignore-not-found=true 2>$null | Out-Null
    Write-Log "✅ PGAdmin removed." -ForegroundColor Green

    helm uninstall artemis -n artemis --ignore-not-found=true --no-hooks 2>$null | Out-Null
    kubectl delete namespace artemis --force --grace-period=0 --ignore-not-found=true 2>$null | Out-Null
    Write-Log "✅ Artemis removed." -ForegroundColor Green
}

# ==============================================================================
# PHASE 3: REMOVING MONITORING STACK (PROMETHEUS, THANOS, MINIO, GRAFANA)
# ==============================================================================
if (-not $KeepMonitoring) {
    Write-Phase "PHASE 3: REMOVING MONITORING STACK ($MonNs)"
    if (Get-Command helm -ErrorAction SilentlyContinue) {
        foreach ($rel in @($MonReleaseTha, $MonReleaseProm, $MonReleaseMin, "prometheus-stack")) {
            if ($rel) {
                helm uninstall $rel -n $MonNs --ignore-not-found=true 2>$null | Out-Null
            }
        }
    }
    if (Get-Command kubectl -ErrorAction SilentlyContinue) {
        kubectl delete job minio-create-bucket -n $MonNs --ignore-not-found=true 2>$null | Out-Null
        kubectl delete deployment $MonReleaseMin -n $MonNs --ignore-not-found=true 2>$null | Out-Null
        kubectl delete service $MonReleaseMin -n $MonNs --ignore-not-found=true 2>$null | Out-Null
        kubectl delete ingress monitoring-ingress -n $MonNs --ignore-not-found=true 2>$null | Out-Null
        kubectl delete secret thanos-objstore-config -n $MonNs --ignore-not-found=true 2>$null | Out-Null
        kubectl delete pvc --all -n $MonNs --ignore-not-found=true 2>$null | Out-Null
        kubectl delete namespace $MonNs --force --grace-period=0 --ignore-not-found=true 2>$null | Out-Null

        $PromCrds = kubectl get crd -o name 2>$null | Where-Object { $_ -match "monitoring\.coreos\.com" }
        if ($PromCrds) {
            $PromCrds | ForEach-Object { kubectl delete $_ --ignore-not-found=true 2>$null | Out-Null }
        }
    }
    Write-Log "✅ Monitoring stack & CRDs removed." -ForegroundColor Green
} else {
    Write-Log "⏭️ Skipping monitoring cleanup (-KeepMonitoring active)." -ForegroundColor Yellow
}

# ==============================================================================
# PHASE 4: REMOVING INGRESS-NGINX
# ==============================================================================
Write-Phase "PHASE 4: REMOVING INGRESS-NGINX CONTROLLER"
if (-not $KeepIngress) {
    if (Get-Command helm -ErrorAction SilentlyContinue) {
        helm uninstall ingress-nginx -n ingress-nginx --ignore-not-found=true 2>$null | Out-Null
    }
    if (Get-Command kubectl -ErrorAction SilentlyContinue) {
        kubectl delete namespace ingress-nginx --ignore-not-found=true --force --grace-period=0 2>$null | Out-Null
    }
    Write-Log "✅ Ingress-Nginx removed." -ForegroundColor Green
} else {
    Write-Log "⏭️ Skipping Ingress-Nginx cleanup (-KeepIngress active)." -ForegroundColor Yellow
}

# ==============================================================================
# PHASE 5: CLEANING LOCAL TEMP FILES & GENERATED MANIFESTS
# ==============================================================================
Write-Phase "PHASE 5: CLEANING LOCAL TEMP FILES & GENERATED MANIFESTS"
foreach ($file in @("vault-keys.json", "argo-patch.json")) {
    $targetFile = Join-Path $ProjectRoot $file
    if (Test-Path $targetFile) {
        Remove-Item $targetFile -Force -ErrorAction SilentlyContinue
        Write-Log "🗑️ Removed: $targetFile" -ForegroundColor Yellow
    }
}

$GeneratedMonDir = Join-Path $ProjectRoot "k8s\monitoring"
if (-not $KeepMonitoring -and (Test-Path $GeneratedMonDir)) {
    Remove-Item -Path $GeneratedMonDir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Log "🗑️ Removed generated manifests: $GeneratedMonDir" -ForegroundColor Yellow
}

# ==============================================================================
# PHASE 6: STOPPING DOCKER COMPOSE SERVICES (VOLUMES PRESERVED)
# ==============================================================================
Write-Phase "PHASE 6: STOPPING DOCKER COMPOSE SERVICES (VOLUMES PRESERVED)"
if (Get-Command docker -ErrorAction SilentlyContinue) {
    $composeFile = Join-Path $ProjectRoot "config\docker-compose.yml"
    if (Test-Path $composeFile) {
        Write-Log "Stopping Docker Compose stack from $ProjectRoot..." -ForegroundColor Cyan
        docker compose -f $composeFile --project-directory $ProjectRoot -p "npm-cicd" down --remove-orphans 2>$null | Out-Null
        docker compose -f $composeFile --project-directory $ProjectRoot -p "config" down --remove-orphans 2>$null | Out-Null
        Write-Log "✅ Docker Compose containers stopped (volumes preserved)." -ForegroundColor Green
    } else {
        Write-Log "⚠️ docker-compose.yml not found at $composeFile." -ForegroundColor Yellow
    }
    docker logout 2>$null | Out-Null
}

Write-Host "`n==================================================================" -ForegroundColor Green
Write-Host " ✅ CLEANUP COMPLETED! (Terraform CLI & Docker Volumes Preserved)" -ForegroundColor Green
Write-Host "==================================================================" -ForegroundColor Green