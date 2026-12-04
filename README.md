# Taiga 3-Tier AWS Deployment (Terraform IaC)

This project showcases an automated, single-command Infrastructure as Code (IaC) deployment of **Taiga** (an open-source agile project management platform) on AWS. Built with **Terraform**, **Docker Compose v2**, **Host Nginx**, and **Amazon RDS PostgreSQL 16**, it demonstrates production-minded 3-tier cloud architecture, network isolation, automated TLS, and cost-conscious infrastructure design.

Originally created as the capstone project for an **AWS Academy Cloud Architecting** course, this repository retains minor course-related resource tags and Learner Lab configurations (such as `LabInstanceProfile`) visible in the Terraform templates and verification screenshots.

![Taiga self-hosted project management software](img/taiga-self-hosted.png)

Taiga is an open-source agile project management platform that is suitable for self-hosting. Please see https://taiga.io/ for details.

---

## Key Highlights

* **Single-Command Provisioning & Teardown:** `terraform apply` provisions all **21 AWS resources** end-to-end (VPC, subnets, route tables, Security Groups, EC2, Elastic IP, RDS, and Resource Group) with zero manual Console configuration (*no ClickOps*).
* **True 3-Tier Network Isolation:** The PostgreSQL 16 database runs in private subnets across two Availability Zones (RDS DB Subnet Group) with no public IP. Inbound port `5432` is strictly restricted via **Security Group chaining** from the web/app tier only, with **SSL/TLS enforced** (`PGSSLMODE=require`).
* **Automated Zero-Cost HTTPS (`nip.io` + Let's Encrypt):** Standard Let's Encrypt / Certbot validation requires a valid domain name rather than a bare IP address. Mapping the EC2 Elastic IP to `<eip>.nip.io` (a free wildcard DNS service) provides an instant, zero-config FQDN without purchasing a custom domain or managing Route 53 zones, enabling fully automated TLS certificate provisioning during `cloud-init`.
* **Secure Secret Handling:** Database and initial Taiga `admin` credentials are generated dynamically using Terraform's `random_password` resource and exposed exclusively through `sensitive = true` outputs.
* **Cost-Aware Design:** Omitting an unnecessary NAT Gateway and using a 100% open-source software stack keeps the estimated 24/7 baseline cost at **$55.96/month** (modeled for a 25-user team in `us-east-1`).

---

## Adapting the Upstream Stack (`taiga-docker` → `taiga-aws-iac-app`)

The official [`taigaio/taiga-docker`](https://github.com/taigaio/taiga-docker) repository is designed for manual, single-host deployments where the database and reverse proxy run inside the same Docker Compose stack. To turn it into a decoupled, unattended 3-tier AWS deployment, I refactored the application stack into a dedicated companion repository ([`nlholm/taiga-aws-iac-app`](https://github.com/nlholm/taiga-aws-iac-app)):

| Area | Upstream (`taiga-docker`) | Custom Adaptation (`taiga-aws-iac-app` + IaC) |
| :--- | :--- | :--- |
| **Database Tier** | Local `taiga-db` container on the same host | Removed `taiga-db`; connected `taiga-back` and workers to private **Amazon RDS PostgreSQL 16** |
| **Database Security** | Unencrypted local Docker network | Customized `config.py` to enforce `PGSSLMODE=require` and fixed bind-mount permissions |
| **Reverse Proxy & TLS** | Containerized `taiga-gateway` (HTTP) | Replaced with **Host Nginx** + Certbot TLS, routing `/`, `/api`, `/admin`, and WebSockets (`/events`) to loopback container ports (`127.0.0.1`) |
| **Automation** | Manual `.env` setup & interactive scripts | Modernized for **Docker Compose v2**; unattended `bootstrap.sh` via Terraform `templatefile()` with safe variable escaping and automated Django `admin` user creation |

---

## Tech Stack

* **IaC & Cloud:** Terraform, AWS (VPC, EC2, EBS, Elastic IP, RDS PostgreSQL 16, Security Groups, Resource Groups)
* **Compute & Runtime:** Ubuntu 24.04 LTS (`t3.medium`), Docker Engine, Docker Compose v2, Cloud-Init (`user_data`)
* **Web & Security:** Host Nginx Reverse Proxy, Let's Encrypt / Certbot, `nip.io`, SSL/TLS (`PGSSLMODE=require`)
* **Application:** Taiga (`taiga-front`, `taiga-back` / Django REST API, `taiga-events`, RabbitMQ)

---

## Quick Start

### Prerequisites
* Git, Terraform (`>= 1.5`), and AWS CLI configured with valid credentials
* An SSH public key at `~/.ssh/vm-keypair.pub` on Linux/macOS/WSL2 (or `%USERPROFILE%\.ssh\vm-keypair.pub` on native Windows; path configurable in `variables.tf`)

### Deploy
```bash
git clone https://github.com/nlholm/taiga-aws-iac-demo.git
cd taiga-aws-iac-demo
terraform init
terraform plan
terraform apply -auto-approve
```

Wait ~3–4 minutes after `apply` completes for `cloud-init` to pull Docker images, run Django migrations, and issue the Let's Encrypt certificate. Then retrieve the generated `admin` password:

```bash
terraform output -raw taiga_admin_password
```

### Teardown
```bash
terraform destroy -auto-approve
```

---

## Verification

### Automated Terraform Deployment & Outputs
`terraform apply` provisions the full stack and exports the HTTPS/HTTP endpoints, private RDS endpoint, SSH command, and masked admin credentials:

![Terraform Apply Output](img/terraform-apply.png)

### Live Application Over HTTPS
End-to-end verification across Host Nginx (TLS), Django REST API, WebSockets, and private Amazon RDS PostgreSQL:

![Taiga Kanban Board over HTTPS](img/taiga-kanban.png)

---

## Lessons Learned

* **Upstream container stacks assume single-host setups:** Adapting `taiga-docker` to a true 3-tier AWS architecture meant stripping out the bundled database and gateway containers, enforcing `PGSSLMODE=require` against Amazon RDS PostgreSQL 16, and moving reverse proxying and TLS termination to Host Nginx.
* **Unattended bootstrapping requires defensive scripting:** Combining Terraform `templatefile()` with Bash (`bootstrap.sh`) requires strict variable escaping (`$${...}`), explicit Docker Compose v2 syntax, and clean file permissions on bind-mounted config files so `cloud-init` succeeds reliably on first boot.
* **Security and cost efficiency can coexist:** Isolating RDS in private subnets with Security Group chaining (`5432` from the web/app SG only) while omitting a NAT Gateway kept the architecture secure without adding ~$32–$35/month in idle networking overhead.
* **Working within cloud guardrails:** Deploying inside AWS Academy Learner Lab restrictions (such as using `LabInstanceProfile` and disabling enhanced RDS monitoring) reinforced the importance of understanding IAM boundaries and Terraform provider defaults rather than relying on copy-paste templates.

## Related Repository
* Application & container configuration: [`nlholm/taiga-aws-iac-app`](https://github.com/nlholm/taiga-aws-iac-app)

## Production Hardening

Because this repository serves as a lightweight showcase derived from a course lab environment (`dev` in AWS Academy Learner Lab), it prioritizes rapid single-command provisioning and low baseline cost over full production redundancy[cite: 7, 8]. In a production environment, I would harden the setup across key areas:

* **Secrets & State Management:** Move secrets from Terraform state and `random_password` outputs to **AWS Secrets Manager** (with rotation policies and least-privilege IAM roles)[cite: 7, 8], and store Terraform state in an encrypted, versioned remote backend (such as S3 with state locking) applied via CI/CD.
* **High Availability & Backups:** Enable **Multi-AZ** on Amazon RDS PostgreSQL, configure automated snapshots and retention/backup policies, add deletion protection (`deletion_protection = true` / `prevent_destroy`), and consider multi-instance compute if uptime SLAs require it[cite: 7].
* **Network & Access Hardening:** Restrict SSH (`22`) to trusted source IPs or use AWS Systems Manager Session Manager instead of direct SSH, adopt a custom domain with certificate expiry monitoring, and separate application tiers further as traffic and team scale grow[cite: 7, 8].

---

## Architecture Diagram

![3-Tier Taiga AWS Architecture](img/architecture.png)

Above: Architecture diagram for the AWS Terraform deployment of Taiga.