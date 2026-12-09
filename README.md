![Jenkins](https://img.shields.io/badge/Jenkins-CI-blue?logo=jenkins)
![ArgoCD](https://img.shields.io/badge/ArgoCD-CD-orange?logo=argo)
![Kubernetes](https://img.shields.io/badge/Kubernetes-GitOps-blue?logo=kubernetes)
![Docker](https://img.shields.io/badge/Docker-Desktop-2496ED?logo=docker)
![Vagrant](https://img.shields.io/badge/Vagrant-Virtualization-1563FF?logo=vagrant)
![Terraform](https://img.shields.io/badge/Terraform-Infrastructure-7B42BC?logo=terraform)
![Nexus](https://img.shields.io/badge/Nexus-Repository-1B1C1D?logo=sonatype)
![SonarQube](https://img.shields.io/badge/SonarQube-Security-4E9BCD?logo=sonarqube)
![Postgres](https://img.shields.io/badge/PostgreSQL-Database-336791?logo=postgresql)
![Vault](https://img.shields.io/badge/Vault-Secrets-FF0000?logo=vault)
![Prometheus](https://img.shields.io/badge/Prometheus-Monitoring-E6522C?logo=prometheus)
![Thanos](https://img.shields.io/badge/Thanos-HA_Metrics-7B42BC?logo=prometheus)
![Grafana](https://img.shields.io/badge/Grafana-Dashboard-F46800?logo=grafana)
![MinIO](https://img.shields.io/badge/MinIO-Object_Storage-C72E49?logo=minio)
![Artemis](https://img.shields.io/badge/ActiveMQ_Artemis-Message_Broker-D22128?logo=apache&logoColor=white)
[![LinkedIn](https://img.shields.io/badge/Connect-LinkedIn-0A66C2?logo=linkedin)](https://www.linkedin.com/in/dedimohammadkurnia/)

This repository provides a ready-to-use **Full-Stack Local DevOps, GitOps & Observability** ecosystem. It integrates an automated CI/CD pipeline using **Jenkins**, static application security testing (SAST) with **SonarQube**, local database management (**PostgreSQL + pgAdmin 4**), **HashiCorp Vault** for centralized secrets management, **HashiCorp Terraform** for infrastructure automation, long-term HA metrics storage with **Prometheus + Thanos + MinIO + Grafana**, a local artifact registry via **Sonatype Nexus 3** with a **3-Tier Binary Cache**, and automated Kubernetes deployments via **ArgoCD** following the **App of Apps** pattern.

All web UIs—across both Docker Compose and Kubernetes namespaces—are unified behind **Ingress-Nginx** using clean `.local` domains.

---

## 🏗️ Architecture & Ecosystem

This project applies **Separation of Concerns**, dividing workloads between local Docker Compose services and Kubernetes deployments while unifying access through a single Ingress controller:

### 1. Core Services (Docker Compose + Kubernetes Ingress Bridge)
- **Jenkins (`http://jenkins.local` / `http://localhost:8080`):** Orchestrates automated CI/CD pipelines (checkout, SonarQube SAST analysis, unit testing, Docker image build & promotion, and Helm values updates).
- **SonarQube (`http://sonarqube.local` / `http://localhost:9002`):** Enforces code quality and security gates (`node-app-backend`). Automatically configured during setup with custom credentials and a static token (`jenkins-token-fixed`) saved to `.env` and synced to Vault.
- **Sonatype Nexus 3 (`http://nexus.local` / `http://localhost:8082`):** Hosts the `raw-binaries` repository (`docker-24.0.9.tgz`, `buildx-v0.14.0.linux-amd64`, `kubectl`, `argocd-linux-amd64`, `sonar-scanner-cli-5.0.1.3006-linux.zip`, `terraform_1.9.0_linux_amd64.zip`) backed by a 3-Tier Binary Cache (`bin/` -> local Nexus -> Downloads/Internet).
- **PostgreSQL (`localhost:5432`):** Relational database backend for application workloads.

### 2. Kubernetes Services (`docker-desktop`)
- **Ingress-Nginx Controller (`ingress-nginx` namespace):** Routes all local hostnames (`jenkins.local`, `nexus.local`, `sonarqube.local`, `argocd.local`, `pgadmin.local`, `vault.local`, `thanos.local`, `grafana.local`, `minio.local`) to both Kubernetes services and Docker Compose host ports via `host.docker.internal` endpoints.
- **ArgoCD (`argocd` namespace — `http://argocd.local`):** Lightweight GitOps continuous delivery controller managing `k8s/argocd/` and synchronizing workloads into `dev-apps`, `staging-apps`, and `prod-apps`.
- **HashiCorp Vault (`vault` namespace — `http://vault.local` / `http://localhost:8200`):** Deployed with persistent storage (`1Gi`), automatically initialized/unsealed via `vault-keys.json` (with `.env` JSON backup recovery), and pre-seeded with all service credentials under KV v2 (`secret/`).
- **pgAdmin 4 (`monitoring` namespace — `http://pgadmin.local` / `http://localhost:8081`):** Web GUI for managing PostgreSQL.
- **Observability Stack (`monitoring` namespace):**
  - **MinIO (`http://minio.local`):** S3-compatible object storage (`thanos` bucket) initialized via `minio-create-bucket` Job with `MINIO_BROWSER_REDIRECT_URL` configured to prevent console redirect loops.
  - **Kube-Prometheus Stack (`kube-prom`):** Prometheus with Thanos sidecar integration and **Grafana (`http://grafana.local`)**.
  - **Thanos (`thanos`):** Deployed with Query (`http://thanos.local`), StoreGateway, and Compactor components backed by MinIO object storage.

---

## 📂 Repository Structure

```text
📦 npm
 ┣ 📜 Jenkinsfile                     # Multi-environment CI/CD pipeline script
 ┣ 📂 bin                             # Cached Linux binaries uploaded to Nexus raw-binaries
 ┣ 📂 config                          # Local Docker Compose & Jenkins build definitions
 ┃ ┣ 📜 docker-compose.yml            # Jenkins, PostgreSQL, Nexus, SonarQube stack
 ┃ ┣ 📜 Dockerfile.win                # Jenkins Dockerfile for Windows Host workflow
 ┃ ┣ 📜 Dockerfile.linux              # Jenkins Dockerfile for Linux Host workflow
 ┃ ┗ 📜 prometheus.yml                # Prometheus configuration reference
 ┣ 📂 k8s
 ┃ ┣ 📂 argocd                        # ArgoCD values, Ingress, and Application manifests
 ┃ ┃ ┣ 📜 argocd-values.yaml
 ┃ ┃ ┣ 📜 argocd-ingress.yaml
 ┃ ┃ ┗ 📜 application.yaml
 ┃ ┣ 📂 compose-ingress               # Auto-generated K8s Service/Endpoints/Ingress for Compose
 ┃ ┃ ┗ 📜 docker-compose-ingress.yaml
 ┃ ┣ 📂 helm-chart                    # Application Helm Chart (dev, staging, prod values)
 ┃ ┃ ┣ 📂 templates
 ┃ ┃ ┣ 📜 Chart.yaml
 ┃ ┃ ┣ 📜 values-dev.yaml
 ┃ ┃ ┣ 📜 values-staging.yaml
 ┃ ┃ ┗ 📜 values-prod.yaml
 ┃ ┣ 📂 monitoring                    # Auto-generated manifests by install.ps1 (Phase 8)
 ┃ ┃ ┣ 📜 minio-stack.yaml
 ┃ ┃ ┣ 📜 thanos-objstore-secret.yaml
 ┃ ┃ ┣ 📜 prom-values.yaml
 ┃ ┃ ┣ 📜 thanos-values.yaml
 ┃ ┃ ┗ 📜 monitoring-ingress.yaml
 ┃ ┣ 📜 pgadmin-ingress.yaml          # Auto-generated Ingress for pgAdmin 4
 ┃ ┗ 📜 vault-ingress.yaml            # Auto-generated Ingress for HashiCorp Vault UI
 ┣ 📂 scripts
 ┃ ┣ 📂 bash                          # Linux / Vagrant setup & teardown scripts
 ┃ ┃ ┣ 📜 install.sh
 ┃ ┃ ┣ 📜 teardown.sh
 ┃ ┃ ┗ 📜 Vagrantfile
 ┃ ┗ 📂 powershell                    # Unified Windows PowerShell automation scripts
 ┃   ┣ 📜 install.ps1                 # Master installer (Phases 0–9)
 ┃   ┗ 📜 uninstall.ps1               # Master uninstaller + Scale-Down/Up Hibernate mode
 ┣ 📂 src                             # Node.js application source & unit tests
 ┣ 📜 .env                            # Environment variables, credentials & local hostnames
 ┗ 📜 vault-keys.json                 # Auto-generated Vault unseal key & root token
```

---

## ⚙️ Environment Variables (`.env` Setup)

Create a `.env` file in the project root (`npm/.env`) before running `install.ps1`:

```env
# --- Jenkins Workspace & Credentials ---
LOCAL_PROJECT_PATH=C:/Users/evoel/Downloads/labs_dedi/npm
WORKSPACE_NAME=npm-cicd
WORKSPACE_DIR=/var/jenkins_home/workspace/npm-cicd
JENKINS_USER=jenkins
JENKINS_PASSWORD=P4ssw0rdJenk!ns

# --- Docker Hub Credentials ---
DOCKER_USER=ku12nia
DOCKER_PASS=[YOUR_DOCKER_PAT]

# --- Database & PGAdmin ---
POSTGRES_PASSWORD=pg-local
PGADMIN_EMAIL=dedimk.devops@gmail.com
PGADMIN_PASSWORD=pgadmin-local

# --- Nexus Artifactory ---
NEXUS_PASSWORD=P4ssw0rdNexus

# --- SonarQube ---
SONAR_TOKEN=squ_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx
SONAR_PASSWORD=Kul!kS0narLocal

# --- ArgoCD & Grafana ---
ARGOCD_PASSWORD=P4ssw0rdArgoCD
GRAFANA_PASSWORD=P4ssw0rdGrafana

# --- Artemis ---
ARTEMIS_USER=admin
ARTEMIS_PASSWORD=artemisadmin

# --- Kubernetes & Monitoring Stack ---
KUBE_CONTEXT=docker-desktop
NAMESPACE=monitoring

# --- MinIO Object Storage (Kubernetes Monitoring Backend) ---
MINIO_ROOT_USER=admin
MINIO_ROOT_PASSWORD=password123
MINIO_BUCKET=thanos
MINIO_MEM_REQUEST=256Mi
MINIO_MEM_LIMIT=512Mi
MINIO_IMAGE=pgsty/minio:latest
MINIO_CLI_IMAGE=amazon/aws-cli:latest

# --- Prometheus HA & Resource Limits ---
PROM_REPLICAS=1
PROM_RETENTION=6h
PROM_CPU_REQUEST=250m
PROM_CPU_LIMIT=500m
PROM_MEM_REQUEST=512Mi
PROM_MEM_LIMIT=1Gi

# --- Thanos Components ---
THANOS_IMAGE_REGISTRY=quay.io
THANOS_IMAGE_REPO=thanos/thanos
THANOS_IMAGE_TAG=v0.37.2
THANOS_QUERY_MEM_REQUEST=128Mi
THANOS_QUERY_MEM_LIMIT=256Mi
THANOS_STORE_MEM_REQUEST=512Mi
THANOS_STORE_MEM_LIMIT=1Gi
THANOS_COMPACTOR_MEM_REQUEST=128Mi
THANOS_COMPACTOR_MEM_LIMIT=256Mi

# --- Local Ingress Domains ---
HOST_JENKINS=jenkins.local
HOST_NEXUS=nexus.local
HOST_SONARQUBE=sonarqube.local
HOST_ARGOCD=argocd.local
HOST_PGADMIN=pgadmin.local
HOST_VAULT=vault.local
HOST_THANOS=thanos.local
HOST_GRAFANA=grafana.local
HOST_MINIO=minio.local

# --- Helm Release Names ---
RELEASE_MINIO=minio
RELEASE_PROM=kube-prom
RELEASE_THANOS=thanos

# --- Webhook Proxy (Smee.io) ---
WEBHOOK_PROXY_URL=https://smee.io/SXA0wgagJl6hvkFk
```

*(Note: `install.ps1` also automatically parses optional Telegram Bot tokens, `chatId`, and backup Vault JSON blocks if included in `.env`.)*

---

## 🚀 Step-by-Step Installation

### Option A: Windows Host (PowerShell + Docker Desktop) — Recommended
Ensure **Docker Desktop** and its built-in **Kubernetes** cluster are running, then open **PowerShell as Administrator**:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

# 1. Full Idempotent Setup (CI/CD, GitOps, Vault, SonarQube & Observability Stack)
.\scripts\powershell\install.ps1

# 2. Optional Flags:
.\scripts\powershell\install.ps1 -CleanVault      # Force reset & re-initialize HashiCorp Vault
.\scripts\powershell\install.ps1 -SkipMonitoring  # Deploy CI/CD & GitOps stack only
```

#### Installation Phases (`install.ps1`):
- **Phase 0:** Loads `.env`, validates `docker`, `kubectl`, `helm`, and verifies the 3-Tier Binary Cache (`bin/`).
- **Phase 1:** Fixes volume permissions (`npm_jenkins_home`, `nexus_data`) and starts Docker Compose services (`config/docker-compose.yml`).
- **Phase 2:** Waits for Nexus 3 REST API, configures admin credentials, creates `raw-binaries`, and uploads cached binaries.
- **Phase 3:** Validates Kubernetes context (`docker-desktop`), installs `ingress-nginx`, and configures the **Docker Compose Ingress Bridge** (`jenkins.local`, `nexus.local`, `sonarqube.local`).
- **Phase 4:** Deploys lightweight ArgoCD, sets admin password from `.env`, and exposes `http://argocd.local`.
- **Phase 5:** Deploys `pgadmin4` into the `monitoring` namespace and exposes `http://pgadmin.local`.
- **Phase 6:** Deploys HashiCorp Vault, initializes/unseals via `vault-keys.json`, enables KV v2 (`secret/`), syncs all credentials, and exposes `http://vault.local`.
- **Phase 7:** Configures SonarQube password, creates `node-app-backend`, generates `jenkins-token-fixed`, updates `.env`, and syncs to Vault.
- **Phase 8:** Generates manifests in `k8s/monitoring/`, deploys MinIO + bucket job, `kube-prom`, `thanos`, and `monitoring-ingress`.
- **Phase 9:** Automatically registers all `.local` domains into `C:\Windows\System32\drivers\etc\hosts` and flushes DNS.

### Option B: Vagrant Workflow (Linux VM)
```bash
cd scripts/bash
vagrant up
vagrant ssh
sudo su
cd /workspace/scripts/bash
sed -i -e 's/\r$//' install.sh
./install.sh
```

---

## 🌐 Accessing Services & Auto-Seeded Credentials

| Service             | Ingress URL               | Fallback Direct URL     | Configured Credentials (.env)
| ------------------- | ------------------------- | ----------------------- | :----------------------------------------
| **Jenkins**         | `http://jenkins.local`    | `http://localhost:8080` | User: `JENKINS_USER` / Pass: `JENKINS_PASSWORD`
| **Nexus 3**         | `http://nexus.local`      | `http://localhost:8082` | User: `admin` / Pass: `NEXUS_PASSWORD`
| **SonarQube**       | `http://sonarqube.local`  | `http://localhost:9002` | User: `admin` / Pass: `SONAR_PASSWORD`
| **ArgoCD UI**       | `http://argocd.local`     | —                       | User: `admin` / Pass: `ARGOCD_PASSWORD`
| **pgAdmin 4**       | `http://pgadmin.local`    | `http://localhost:8081` | User: `PGADMIN_EMAIL` / Pass: `PGADMIN_PASSWORD`
| **HashiCorp Vault** | `http://vault.local`      | `http://localhost:8200` | Root Token in `vault-keys.json` & terminal
| **Grafana UI**      | `http://grafana.local`    | —                       | User: `admin` / Pass: `GRAFANA_PASSWORD`
| **Thanos Query UI** | `http://thanos.local`     | —                       | DS: `http://thanos-query.monitoring.svc.cluster.local:9090`
| **MinIO Console**   | `http://minio.local`      | —                       | User: `MINIO_ROOT_USER` / Pass: `MINIO_ROOT_PASSWORD`
| **PostgreSQL**      | —                         | `localhost:5432`        | User: `postgres` / Pass: `POSTGRES_PASSWORD`

> **💡 Tip (Connecting Kubernetes pgAdmin to Docker PostgreSQL):** Because pgAdmin runs inside Kubernetes while PostgreSQL runs on Docker Desktop, use `host.docker.internal` (or your host machine's local IPv4 address from `ipconfig`) instead of `localhost` when adding the server in pgAdmin.

---

## 🔐 Automated Vault Secrets Structure

`install.ps1` populates HashiCorp Vault (`secret/`) with the following paths:

```text
secret/
 ┣ 📂 database/postgres        -> { username, password }
 ┣ 📂 pgadmin                  -> { admin_email, admin_password }
 ┣ 📂 minio                    -> { root_user, root_password }
 ┣ 📂 artemis                  -> { admin_user, admin_password }
 ┣ 📂 nexus                    -> { admin_user, admin_password }
 ┣ 📂 argocd                   -> { admin_user, admin_password }
 ┣ 📂 sonarqube                -> { url, password, token }
 ┣ 📂 grafana                  -> { admin_user, admin_password, url }
 ┗ 📂 jenkins/
   ┣ 📜 admin                  -> { admin_user, admin_password }
   ┣ 📜 github                 -> { username, token }
   ┣ 📜 dockerhub              -> { username, password }
   ┣ 📜 telegram               -> { bot_token, chat_id }
   ┗ 📜 github-webhook         -> { repo_url, webhook_proxy_url }
```

---

## 🛠️ Hibernate (Scale-Down / Scale-Up) & Full Cleanup

`uninstall.ps1` supports both **zero-data-loss hibernation** (to free up RAM/CPU while keeping PVCs, MinIO buckets, Vault storage, and Docker volumes intact) and **full teardown**:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

# 1. Hibernate Lab (Scale all K8s pods to 0 & stop Compose containers; preserves all data/PVCs)
.\scripts\powershell\uninstall.ps1 -ScaleDown

# 2. Wake Up Lab (Scale K8s pods back up in dependency order & start Compose containers)
.\scripts\powershell\uninstall.ps1 -ScaleUp
# Note: Re-run .\scripts\powershell\install.ps1 after -ScaleUp if Vault requires auto-unseal.

# 3. Partial or Full Cleanup (Preserves Docker volumes & Terraform CLI)
.\scripts\powershell\uninstall.ps1 -OnlyArgoSamples  # Remove ArgoCD sample apps only
.\scripts\powershell\uninstall.ps1 -KeepMonitoring   # Keep Prometheus/Thanos/Grafana & pgAdmin
.\scripts\powershell\uninstall.ps1 -KeepIngress      # Keep ingress-nginx controller
.\scripts\powershell\uninstall.ps1                   # Full cleanup of all K8s & Compose resources
```

---

---

## 💡 Important Note: Remote Connection from Kubernetes pgAdmin to Docker PostgreSQL
Because pgAdmin is deployed inside **Kubernetes (Helm)** and PostgreSQL runs on **Docker Desktop**, standard `localhost` or `127.0.0.1` configuration inside pgAdmin will result in a `Connection Refused` error. 

* **The Fix:** When registering the PostgreSQL server inside the pgAdmin UI, use your active Host machine's local IPv4 address (e.g., `192.168.0.136` obtained via `ipconfig`) instead of `localhost`. Ensure Docker Desktop is running and port `5432` is correctly mapped.

---

## 🔐 Automated Vault Secrets Structure

The automated setup populates Vault KV Engine (`secret/`) with the following schema:

```text
secret/
 ┣ 📂 database/postgres  -> { username, password }
 ┣ 📂 pgadmin           -> { admin_email, admin_password }
 ┣ 📂 minio             -> { root_user, root_password }
 ┣ 📂 artemis           -> { admin_user, admin_password }
 ┣ 📂 nexus             -> { admin_user, admin_password }
 ┣ 📂 argocd            -> { admin_user, admin_password }
 ┣ 📂 grafana           -> { admin_user, admin_password }
 ┣ 📂 sonarqube         -> { admin_user, admin_password }
 ┣ 📂 jenkins/
 ┃ ┣ 📜 admin           -> { admin_user, admin_password }
 ┃ ┣ 📜 github          -> { username, token }
 ┃ ┗ 📜 dockerhub       -> { username, password }
```

---

## 🛠 Troubleshooting & Operations Guide

### 1. Automated Vault Re-initialization & Unseal
If Vault pods restart, the installation scripts automatically read `vault-keys.json` to execute the unseal operation.
* **Force Reset Vault:** To wipe and re-create Vault cleanly:
  ```bash
  helm uninstall vault -n vault --no-hooks --ignore-not-found
  kubectl delete namespace vault --force --grace-period=0
  rm vault-keys.json
  ```

### 2. Offline Mitigation & Local Artifactory (Nexus)
To prevent network timeouts (e.g., connection refused or HTTP 000 errors) during Jenkins image builds:
* The installation scripts leverage the Nexus REST API to automatically create a `raw-binaries` repository near the end of environment initialization. 
* Local binary files (e.g., `kubectl`, `docker.tgz`, `sonar-scanner-cli-5.0.1.3006-linux.zip`) stored in the `bin/` folder are uploaded automatically to speed up Jenkins agent provisioning.

### 3. CI/CD Strategy: Image Promotion & Multi-Environment
To maintain production stability, the pipeline follows the **Build Once, Deploy Anywhere** pattern:
* **Dev Environment (`dev`):** Jenkins checks out source code, runs unit tests, analyzes code via SonarQube, builds the Docker image (e.g. `01-dev`), pushes to Docker Hub, and updates `values-dev.yaml`.
* **Staging / Production (`staging` / `prod`):** **No rebuilds allowed.** Pipeline accepts `IMAGE_TAG_TO_PROMOTE` (e.g. `01-dev`), pulls the stable image, re-tags it (e.g. `01-staging` or `01-prod`), and updates `values-staging.yaml` / `values-prod.yaml`.
* **Production Gate:** Pipeline enforces a manual **Approval Gate** before deploying to Production.
* **NodePort Allocation:** To prevent port collision, ports are segmented in values files:
  - Dev: `nodePort: 30001`
  - Staging: `nodePort: 30002`
  - Production: `nodePort: 30000`

### 4. Resolving ArgoCD OutOfSync & Kubernetes Deployment Errors

#### A. Error: `spec.selector: field is immutable`
* **Fix (Pipeline-level):** Pass `--replace` or `--sync-option Replace=true` during ArgoCD CLI sync execution:
  ```bash
  argocd app sync node-app-dev --replace
  ```

#### B. Error: `namespaces "dev-apps" not found`
* **Fix:** Enforce automated namespace creation during ArgoCD application registration:
  ```bash
  argocd app create node-app-dev \
    --sync-option CreateNamespace=true \
    --upsert
  ```

### 5. Resolving Jenkins Test & Build Counter Issues
If build numbers get out of sync or you need to reset back to `#01-dev`:
1. Open **Jenkins -> Manage Jenkins -> Script Console**.
2. Run script to clear build history and reset counter:
   ```groovy
   def job = Jenkins.instance.getItem("npm-cicd")
   job.builds.each { it.delete() }
   job.nextBuildNumber = 1
   job.saveNextBuildNumber()
   println "Build history cleared. Next build will start at #1"
   ```

### 6. Docker & System Maintenance
```bash
# Clean unused containers, networks, and images
docker system prune -a --volumes

# Reset WSL2 Networking (For Windows Docker Desktop users experiencing SSL Timeout)
wsl --shutdown
```

---

## 🔧 Troubleshooting & Resource Optimization

### Optimizing VmmemWSL Memory & Disk Usage
Running JVM workloads (Jenkins, SonarQube, Nexus) alongside Kubernetes, Prometheus, and Thanos locally can cause WSL2 memory pressure. Create or edit `C:\Users\<USER>\.wslconfig` to cap resource consumption:

```toml
[wsl2]
memory=6GB
processors=4
swap=1GB
pageReporting=true
autoMemoryReclaim=gradual
```

### Clearing Windows Git Credential Conflicts
If Git pushes authenticate with a cached account in Windows Credential Manager:
```powershell
cmdkey /delete:LegacyGeneric:target=git:https://github.com
echo "ghp_YOUR_NEW_TOKEN" | gh auth login --with-token
```

---

## 🛠 Git Version Control Guide

Set up local Git credentials before making commits:

```bash
git config --global user.name "Dedi Mohammad Kurnia"
git config --global user.email "dedimk.devops@gmail.com"
```

Standard Commit & Push Workflow:
```bash
git status
git add .
git commit -m "feat(ci): refactor pipeline for multi-environment image promotion"
git push origin dev
```

🚨 **Handling Accidental Credentials Exposure:**
If GitHub Push Protection blocks your commit:
```bash
git reset --soft origin/main
git add .
git commit -m "fix(security): sanitize exposed secrets"
git push
```

🔑 **Troubleshooting Windows Git Credential Conflicts:**
If you encounter an issue where a commit or push incorrectly uses a teammate's account credentials due to stale cache in the Windows Credential Manager, clear and reset your credentials by following these steps:

1. **Clear old generic credentials from Windows Credential Manager:**
   ```powershell
   cmdkey /delete:LegacyGeneric:target=git:https://github.com
   ```

2. **Re-authenticate via GitHub CLI (`gh`):**
   ```bash
   echo "ghp_TOKEN_BARU_ANDA" | gh auth login --with-token
   ```

🌿 **Resolving "Detached HEAD" Push Issues:**
If you accidentally made commits while in a detached HEAD state and `git push origin dev` throws a `fatal: You are not currently on a branch` error, save your changes by creating a temporary branch and pushing it to remote `dev`:
```powershell
git checkout -b temp-dev
git push origin temp-dev:dev

# Switch back to local dev branch
git checkout dev
git pull origin dev
```

---

## 👨‍💻 Connect & Contribute

[![LinkedIn Profile](https://img.shields.io/badge/LinkedIn-Dedi_Mohammad_Kurnia-0A66C2?style=for-the-badge&logo=linkedin)](https://www.linkedin.com/in/dedimohammadkurnia/)