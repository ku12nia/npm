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

This repository provides a ready-to-use **Full-Stack Local DevOps, GitOps & Observability** ecosystem. It integrates an automated CI/CD pipeline using Jenkins, static application security testing (SAST) with **SonarQube**, local database management (PostgreSQL + pgAdmin), **HashiCorp Vault** for centralized secrets management, **HashiCorp Terraform** for infrastructure automation, long-term HA metrics storage with **Prometheus + Thanos + MinIO + Grafana**, a local artifact registry via **Sonatype Nexus 3** with a **3-Tier Binary Cache**, and automated Kubernetes deployments via **ArgoCD** following the **App of Apps** pattern.

The infrastructure can be executed natively on **Windows Host (PowerShell + Docker Desktop Kubernetes)** via modular automation scripts or inside an **Ubuntu Linux Virtual Machine (Vagrant)**.

---

## 🏗️ Architecture & Ecosystem

This project applies **Separation of Concerns**, dividing workloads between local Docker Compose services and Kubernetes deployments:

### 1. Core Services (Docker Compose & 3-Tier Binary Cache)
- **Jenkins (`http://localhost:8080`):** Orchestrates automated CI/CD pipelines (checkout, SonarQube SAST analysis, unit testing, Docker image build & promotion, and Helm values updates).
- **SonarQube (`http://localhost:9002`):** Enforces code quality and security gates (`node-app-backend`). Automatically configured during setup with custom credentials and a static token (`jenkins-token-fixed`) saved to `.env` and synced to Vault.
- **Sonatype Nexus 3 (`http://localhost:8082`):** Hosts the `raw-binaries` repository (`docker-24.0.9.tgz`, `buildx-v0.14.0.linux-amd64`, `kubectl`, `argocd-linux-amd64`, `sonar-scanner-cli-5.0.1.3006-linux.zip`, `terraform_1.9.0_linux_amd64.zip`) backed by a 3-Tier Binary Cache (`bin/` -> local Nexus -> Downloads/Internet).
- **PostgreSQL (`localhost:5432`):** Relational database backend for application workloads.

### 2. Kubernetes Services (`docker-desktop`)
- **Ingress-Nginx Controller (`ingress-nginx` namespace):** Routes local hostnames (`argocd.local`, `thanos.local`, `grafana.local`, `minio.local`) to cluster services.
- **ArgoCD (`argocd` namespace — `http://argocd.local`):** GitOps continuous delivery controller managing `k8s/argocd/` and synchronizing workloads into `dev-apps`, `staging-apps`, and `prod-apps`.
- **HashiCorp Vault (`vault` namespace — `http://localhost:8200`):** Deployed with persistent storage (`1Gi`), automatically initialized/unsealed via `vault-keys.json` (with `.env` JSON backup recovery), and pre-seeded with all service credentials under KV v2 (`secret/`).
- **pgAdmin 4 (`default` namespace — `http://localhost:8081`):** Web GUI for managing PostgreSQL.
- **Observability Stack (`monitoring` namespace):**
  - **MinIO (`http://minio.local`):** S3-compatible object storage (`thanos` bucket) initialized via `minio-create-bucket` Job.
  - **Kube-Prometheus Stack (`kube-prom`):** High-availability Prometheus (`PROM_REPLICAS=2`) with Thanos sidecar integration and **Grafana (`http://grafana.local`)**.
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
 ┃ ┣ 📂 argocd                        # ArgoCD Ingress, RBAC, and Application manifests
 ┃ ┃ ┣ 📜 argocd.yaml
 ┃ ┃ ┗ 📜 application.yaml
 ┃ ┣ 📂 helm-chart                    # Application Helm Chart (dev, staging, prod values)
 ┃ ┃ ┣ 📂 templates
 ┃ ┃ ┣ 📜 Chart.yaml
 ┃ ┃ ┣ 📜 values-dev.yaml
 ┃ ┃ ┣ 📜 values-staging.yaml
 ┃ ┃ ┗ 📜 values-prod.yaml
 ┃ ┗ 📂 monitoring                    # Auto-generated manifests by install.ps1 (Phase 8)
 ┃   ┣ 📜 minio-stack.yaml
 ┃   ┣ 📜 thanos-objstore-secret.yaml
 ┃   ┣ 📜 prom-values.yaml
 ┃   ┣ 📜 thanos-values.yaml
 ┃   ┗ 📜 monitoring-ingress.yaml
 ┣ 📂 scripts
 ┃ ┣ 📂 bash                          # Linux / Vagrant setup & teardown scripts
 ┃ ┃ ┣ 📜 install.sh
 ┃ ┃ ┣ 📜 teardown.sh
 ┃ ┃ ┗ 📜 Vagrantfile
 ┃ ┗ 📂 powershell                    # Unified Windows PowerShell automation scripts
 ┃   ┣ 📜 install.ps1                 # Master installer (Phases 0–9)
 ┃   ┗ 📜 uninstall.ps1               # Master cleanup & uninstaller (Phases 0–6)
 ┣ 📂 src                             # Node.js application source & unit tests
 ┣ 📜 .env                            # Environment variables, credentials & metadata
 ┗ 📜 vault-keys.json                 # Auto-generated Vault unseal key & root token
```

---

## ⚙️ Environment Variables (`.env` Setup)

Create a `.env` file in the project root (`npm/.env`) before running `install.ps1`:

```env
# --- Jenkins Workspace ---
LOCAL_PROJECT_PATH=C:/Users/evoel/Downloads/labs_dedi/npm
WORKSPACE_NAME=npm-cicd
WORKSPACE_DIR=/var/jenkins_home/workspace/npm-cicd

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
PROM_REPLICAS=2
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

*(Note: `install.ps1` also automatically parses optional Telegram Bot tokens, `chatId`, and backup Vault JSON blocks if included in `.env` comments/notes.)*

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
- **Phase 3:** Validates Kubernetes context (`docker-desktop`) and installs `ingress-nginx`.
- **Phase 4:** Deploys ArgoCD (`v3.6.1`), locks admin password, applies `k8s/argocd/argocd.yaml` & `application.yaml`, and exposes `http://argocd.local`.
- **Phase 5:** Deploys `pgadmin4` via Helm (`port 8081`).
- **Phase 6:** Deploys HashiCorp Vault, initializes/unseals via `vault-keys.json`, enables KV v2 (`secret/`), and syncs all credentials.
- **Phase 7:** Configures SonarQube password (`Kul!kS0narLocal`), creates `node-app-backend`, generates `jenkins-token-fixed`, updates `.env`, and syncs to Vault.
- **Phase 8:** Generates manifests in `k8s/monitoring/`, deploys MinIO + bucket job, `kube-prom`, `thanos`, `monitoring-ingress`, and syncs Grafana password to Vault.
- **Phase 9:** Automatically registers `argocd.local`, `thanos.local`, `grafana.local`, and `minio.local` into `C:\Windows\System32\drivers\etc\hosts` and flushes DNS.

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

| Service             | Endpoint                | Default / Configured Credentials
| ------------------- | ----------------------- | :-------------------------------
| **Jenkins**         | `http://localhost:8080` | User: `jenkins` / Pass: `P4ssw0rdJenk!ns` (or `initialAdminPassword`)
| **PostgreSQL**      | `localhost:5432`        | User: `postgres` / Pass: `pg-local`
| **pgAdmin 4**       | `http://localhost:8081` | User: `dedimk.devops@gmail.com` / Pass: `pgadmin-local`
| **Nexus 3**         | `http://localhost:8082` | User: `admin` / Pass: `P4ssw0rdNexus`
| **HashiCorp Vault** | `http://localhost:8200` | Root Token stored in `vault-keys.json` & printed in terminal
| **SonarQube**       | `http://localhost:9002` | User: `admin` / Pass: `Kul!kS0narLocal`
| **ArgoCD UI**       | `http://argocd.local`   | User: `admin` / Pass: `P4ssw0rdArgoCD`
| **Grafana UI**      | `http://grafana.local`  | User: `admin` / Pass: Auto-extracted from K8s secret & Vault
| **Thanos Query UI** | `http://thanos.local`   | Internal Data Source: `http://thanos-query.monitoring.svc.cluster.local:9090`
| **MinIO Console**   | `http://minio.local`    | User: `admin` / Pass: `P4ssw0rdMinIO`

> **💡 Tip (Connecting Kubernetes pgAdmin to Docker PostgreSQL):** Because pgAdmin runs inside Kubernetes while PostgreSQL runs on Docker Desktop, use your host machine's local IPv4 address (e.g., `192.168.x.x` from `ipconfig`) instead of `localhost` when adding the server in pgAdmin.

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

## 🛠 Git & Operations Troubleshooting

### Clearing Windows Git Credential Conflicts
If Git pushes authenticate with a cached account in Windows Credential Manager:
```powershell
cmdkey /delete:LegacyGeneric:target=git:https://github.com
echo "ghp_YOUR_NEW_TOKEN" | gh auth login --with-token
```

### CI/CD Multi-Environment Promotion
- **`dev` (`nodePort: 30001`):** Builds Docker image (`01-dev`), runs unit tests & SonarQube scan, pushes to Docker Hub, and updates `values-dev.yaml`.
- **`staging` (`nodePort: 30002`) & `prod` (`nodePort: 30000`):** Re-tags verified dev images (`IMAGE_TAG_TO_PROMOTE`) without rebuilding, gated by manual approval for Production.

---

## 🛠 Troubleshooting & Optimasi Resource (VmmemWSL RAM / Disk 99%)

Running the entire JVM stack (Jenkins, SonarQube, Nexus) alongside Kubernetes, Prometheus, and Thanos on a single local machine can cause VmmemWSL to run out of RAM and experience swap thrashing—leading to disk usage reaching 99% or causing the API server at 127.0.0.1:6443 to encounter TLS handshake timeouts.

### CI/CD Multi-Environment Promotion
- Create or edit the file `C:\Users\<USER>\.wslconfig` to prevent WSL2 from consuming all of Windows memory and to limit swap activity to the disk:
```TOML
[wsl2]
memory=6GB
processors=4
swap=1GB
pageReporting=true
autoMemoryReclaim=gradual
```

---

## 🗑️ Uninstall & Cleanup

Run `uninstall.ps1` from the project root to cleanly tear down Kubernetes releases, namespaces, CRDs, generated manifests, temporary files (`vault-keys.json`, `argo-patch.json`), and Docker Compose containers **while preserving Docker volumes and Terraform CLI**:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass

# 1. Full Cleanup (Preserves Docker volumes & Terraform CLI)
.\scripts\powershell\uninstall.ps1

# 2. Optional Flags:
.\scripts\powershell\uninstall.ps1 -KeepIngress     # Keep ingress-nginx controller
.\scripts\powershell\uninstall.ps1 -KeepMonitoring  # Keep Prometheus/Thanos/Grafana stack
```

#### Cleanup Phases (`uninstall.ps1`):
- **Phase 0:** Loads `.env` to resolve context, namespace, and Helm release names.
- **Phase 1:** Strips ArgoCD finalizers and deletes `argocd`, `dev-apps`, `staging-apps`, and `prod-apps` namespaces plus ArgoCD CRDs.
- **Phase 2:** Uninstalls HashiCorp Vault (including webhooks & cluster roles), pgAdmin, and Artemis.
- **Phase 3:** Uninstalls `thanos`, `kube-prom`, `minio`, PVCs, `monitoring` namespace, and `monitoring.coreos.com` CRDs.
- **Phase 4:** Uninstalls `ingress-nginx` (unless `-KeepIngress` is passed).
- **Phase 5:** Deletes local temporary files (`vault-keys.json`, `argo-patch.json`) and generated `k8s/monitoring/` manifests.
- **Phase 6:** Stops Docker Compose services (`config/docker-compose.yml`) while preserving persistent data volumes.

---

## 👨‍💻 Connect & Contribute

[![LinkedIn Profile](https://img.shields.io/badge/LinkedIn-Dedi_Mohammad_Kurnia-0A66C2?style=for-the-badge&logo=linkedin)](https://www.linkedin.com/in/dedimohammadkurnia/)