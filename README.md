# springboot-ecs-devops

A complete DevOps project that deploys a **Spring Boot** application to **AWS ECS Fargate** behind an **Application Load Balancer**. The infrastructure is built with **Terraform** (modular), and a **Jenkins** pipeline builds the Docker image, pushes it to **Amazon ECR**, and redeploys the ECS service.

---

## Table of Contents

1. [Project overview](#1-project-overview)
2. [Tech stack](#2-tech-stack)
3. [Architecture](#3-architecture)
4. [Project structure](#4-project-structure)
5. [How each part works](#5-how-each-part-works)
6. [Prerequisites](#6-prerequisites)
7. [Deployment guide](#7-deployment-guide)
8. [Verify the deployment](#8-verify-the-deployment)
9. [Run the app locally](#9-run-the-app-locally)
10. [Troubleshooting](#10-troubleshooting)
11. [Cost and cleanup](#11-cost-and-cleanup)
12. [Security notes](#12-security-notes)
13. [Possible improvements](#13-possible-improvements)

---

## 1. Project overview

The goal is a fully automated path from code to a running container on AWS:

1. **Terraform** creates all AWS infrastructure: network, Jenkins server, container registry, ECS cluster and load balancer.
2. **Jenkins** (running on an EC2 instance) builds the Spring Boot Docker image and pushes it to ECR.
3. **ECS Fargate** runs the container in private subnets, with no servers to manage.
4. **The ALB** receives public traffic and forwards it to the running containers.

Once set up, a new build in Jenkins is all it takes to ship a new version of the application.

---

## 2. Tech stack

| Area | Tool |
|---|---|
| Application | Spring Boot 3.3 (Java 17), Maven, Spring Boot Actuator |
| Containerization | Docker (multi-stage build) |
| CI/CD | Jenkins (declarative pipeline) |
| Infrastructure as Code | Terraform (AWS provider ~> 5.0) with modules |
| Container registry | Amazon ECR |
| Container platform | Amazon ECS on Fargate |
| Load balancing | Application Load Balancer |
| Networking | VPC, public/private subnets, Internet Gateway, NAT Gateway |
| Logging | Amazon CloudWatch Logs |

---

## 3. Architecture

```
                         Internet
                            |
                   +--------v--------+
                   |  Internet       |
                   |  Gateway        |
                   +--------+--------+
                            |
   +------------------------+-------------------------------------+
   |  VPC 10.0.0.0/16                                              |
   |                                                               |
   |   PUBLIC SUBNETS (2 AZs)                                      |
   |   +-----------------------+   +---------------------------+   |
   |   | Application Load      |   | Jenkins EC2 (port 8080)   |   |
   |   | Balancer (port 80)    |   | NAT Gateway               |   |
   |   +----------+------------+   +---------------------------+   |
   |              |                                                |
   |   PRIVATE SUBNETS (2 AZs)                                     |
   |   +----------v------------------------------------------+     |
   |   |  ECS Fargate tasks (Spring Boot, port 8080)         |     |
   |   +-----------------------------------------------------+     |
   +---------------------------------------------------------------+

   Jenkins ---> builds image ---> Amazon ECR ---> ECS pulls image
```

**Traffic flow:** User -> ALB (public subnet) -> ECS task (private subnet).

**Outbound flow:** ECS tasks reach the internet and ECR through the NAT Gateway. They are never directly reachable from the internet.

**CI/CD flow:** Developer pushes code -> Jenkins builds image -> pushes to ECR -> tells ECS to redeploy -> ECS pulls the new image and replaces tasks.

---

## 4. Project structure

```
springboot-ecs-devops/
│
├── application/                    Spring Boot application
│   ├── src/
│   │   └── main/
│   │       ├── java/com/example/demo/
│   │       │   ├── DemoApplication.java
│   │       │   └── HelloController.java
│   │       └── resources/application.properties
│   ├── pom.xml
│   ├── Dockerfile
│   └── .dockerignore
│
├── terraform/
│   ├── provider.tf                 Terraform and AWS provider setup
│   ├── variables.tf                Input variables
│   ├── terraform.tfvars            Variable values (edit this)
│   ├── main.tf                     Calls all modules
│   ├── outputs.tf                  URLs and names printed after apply
│   │
│   └── modules/
│       ├── vpc/                    Network
│       ├── jenkins/                Jenkins server
│       ├── ecr/                    Image registry
│       ├── alb/                    Load balancer
│       └── ecs/                    Cluster, task, service
│
├── Jenkinsfile                     CI/CD pipeline
└── README.md                       This file
```

---

## 5. How each part works

### 5.1 Application (`application/`)

A small Spring Boot REST app:

- `GET /` returns a JSON status message.
- `GET /api/hello` returns a hello message.
- `GET /actuator/health` is the health endpoint used by the load balancer.

The app listens on port **8080**.

### 5.2 Dockerfile

A **multi-stage build** keeps the final image small and secure:

1. **Build stage** (`maven:3.9-eclipse-temurin-17`): downloads dependencies, compiles the code and runs unit tests with `mvn package`. Dependencies are copied and cached in a separate layer, so rebuilds are faster.
2. **Runtime stage** (`eclipse-temurin:17-jre-alpine`): contains only the JRE and the final `app.jar`, and runs as a **non-root user**.

If any unit test fails, the Docker build fails, so a broken version is never pushed.

### 5.3 Terraform root (`terraform/`)

| File | Purpose |
|---|---|
| `provider.tf` | Terraform version, AWS provider, default tags on every resource |
| `variables.tf` | Declares all inputs with defaults |
| `terraform.tfvars` | The values you edit (region, your IP, sizes) |
| `main.tf` | Wires the five modules together |
| `outputs.tf` | Prints the ALB URL, Jenkins URL, ECR URL and more |

### 5.4 Terraform modules

**`modules/vpc`**
- VPC (`10.0.0.0/16`)
- 2 public subnets and 2 private subnets in two Availability Zones
- Internet Gateway for the public subnets
- NAT Gateway (with an Elastic IP) so private subnets can reach the internet
- Public and private route tables and their associations

**`modules/jenkins`**
- Security group: ports 8080 (Jenkins UI) and 22 (SSH), limited to `admin_cidr`
- EC2 instance (Amazon Linux 2023) in a public subnet
- **User data script** that installs Java 17, Git, Docker and Jenkins, and starts them
- IAM role and instance profile so Jenkins can push to ECR and update the ECS service, with no AWS keys stored on the server

**`modules/ecr`**
- ECR repository named `springboot-ecs-devops-app`
- Image scanning on push
- Lifecycle policy that keeps only the last 10 images

**`modules/alb`**
- Security group allowing HTTP (port 80) from the internet
- Application Load Balancer in the public subnets
- Target group of type `ip` (required for Fargate) with a health check on `/actuator/health`
- HTTP listener on port 80 forwarding to the target group

**`modules/ecs`**
- Security group that only accepts traffic from the ALB's security group
- ECS cluster (Fargate) with Container Insights
- **Task execution role**: lets ECS pull the image from ECR and write logs
- **Task role**: permissions for the application code itself (empty by default)
- CloudWatch log group (7-day retention)
- Task definition (512 CPU units, 1024 MB memory, image `<ecr_url>:latest`)
- ECS service (2 tasks in private subnets) registered with the ALB target group

### 5.5 Jenkinsfile (the pipeline)

| Stage | What it does |
|---|---|
| **Checkout** | Pulls the code from Git |
| **Prepare** | Finds the AWS account ID and builds the ECR registry address |
| **Build and Test Image** | Runs `docker build` in `application/` (compiles and tests inside Docker) |
| **Push to ECR** | Logs in to ECR, tags the image with the build number and `latest`, and pushes both |
| **Deploy to ECS** | Runs `aws ecs update-service --force-new-deployment` and waits until the service is stable |

Because the task definition uses the `latest` tag, forcing a new deployment makes ECS pull the newest image and roll the tasks over with no downtime.

---

## 6. Prerequisites

- An **AWS account**
- **AWS CLI v2**, configured with `aws configure` (region `ap-south-1`)
- **Terraform** 1.5 or newer
- **Git**
- A **Git repository** (GitHub, etc.) to hold this project so Jenkins can fetch it
- Optional: an **EC2 key pair** if you want SSH access to the Jenkins server

Check your tools:

```bash
aws --version
terraform -version
git --version
aws sts get-caller-identity
```

---

## 7. Deployment guide

### Step 1: Configure variables

Edit `terraform/terraform.tfvars`:

```hcl
aws_region   = "ap-south-1"
admin_cidr   = "YOUR.IP.ADDRESS/32"   # your public IP, so only you can reach Jenkins
key_name     = ""                     # or your EC2 key pair name for SSH
```

Find your IP by searching "what is my IP" in a browser.

### Step 2: Create the infrastructure

```bash
cd terraform
terraform init
terraform plan
terraform apply
```

Type `yes` when asked. It takes about 5 to 8 minutes. When finished, Terraform prints:

- `alb_url`: the public URL of the application
- `jenkins_url`: the Jenkins UI
- `ecr_repository_url`: where images are pushed
- `ecs_cluster_name` and `ecs_service_name`

> **Expected:** right after the first apply, the ECS tasks cannot start because ECR is still empty. They will start after the first successful pipeline run (Step 4).

### Step 3: Set up Jenkins

1. Wait 3 to 5 minutes after `apply` for the server setup script to finish.
2. Open `jenkins_url` in your browser.
3. Get the initial admin password. With a key pair, run the command printed in the `jenkins_initial_password_command` output:
   ```bash
   ssh -i your-key.pem ec2-user@<jenkins_ip> 'sudo cat /var/lib/jenkins/secrets/initialAdminPassword'
   ```
4. Choose **Install suggested plugins**, then create your admin user.
5. Push this project to your Git repository.
6. Create the job: **New Item -> Pipeline -> OK**. Under Pipeline choose **Pipeline script from SCM**, SCM **Git**, enter your repository URL and branch, and set **Script Path** to `Jenkinsfile`. Save.

### Step 4: Run the pipeline

Click **Build Now**. Watch the stages go green. After the Deploy stage finishes, the application is live.

> If you changed `aws_region` in Terraform, update `AWS_REGION` in the `Jenkinsfile` to match.

---

## 8. Verify the deployment

Open the `alb_url` from the Terraform output:

```bash
curl http://<alb_dns_name>/
curl http://<alb_dns_name>/api/hello
curl http://<alb_dns_name>/actuator/health
```

Expected health response: `{"status":"UP"}`.

You can also check in the AWS Console:

- **ECS -> Clusters -> springboot-ecs-devops-cluster -> Services**: 2 running tasks
- **EC2 -> Target Groups**: targets show **healthy**
- **CloudWatch -> Log groups -> /ecs/springboot-ecs-devops**: application logs

---

## 9. Run the app locally

```bash
cd application
docker build -t springboot-ecs-devops .
docker run -p 8080:8080 springboot-ecs-devops
```

Then open http://localhost:8080/api/hello.

---

## 10. Troubleshooting

| Problem | Likely cause and fix |
|---|---|
| ECS tasks keep stopping with an image pull error | ECR is empty. Run the Jenkins pipeline once to push the first image. |
| ALB shows `503 Service Temporarily Unavailable` | No healthy tasks yet. Check ECS service events and the target group health. |
| Targets are `unhealthy` | Confirm the app is on port 8080 and `/actuator/health` returns 200. Check the CloudWatch logs. |
| Jenkins page does not load | The setup script may still be running. Wait a few minutes. On the server, check `sudo tail -f /var/log/cloud-init-output.log` and `sudo systemctl status jenkins`. |
| Jenkins page times out | `admin_cidr` does not match your current IP. Update it and run `terraform apply`. |
| `permission denied` on the Docker socket in Jenkins | Run `sudo usermod -aG docker jenkins && sudo systemctl restart jenkins` on the server. |
| `Unable to locate credentials` in the pipeline | The Jenkins instance profile is missing. Confirm the Jenkins EC2 has the IAM role attached. |
| `AccessDenied` on `ecs:UpdateService` | The IAM policy in the jenkins module was not applied. Re-run `terraform apply`. |
| `terraform apply` says the target group has no load balancer | Run `apply` again. The ECS service must be created after the ALB listener. |

---

## 11. Cost and cleanup

These resources bill while they exist:

- NAT Gateway (hourly plus data processing), usually the largest cost
- Application Load Balancer (hourly)
- Jenkins EC2 instance (`t3.medium`)
- Fargate tasks (2 tasks)

**When you finish practising, destroy everything:**

```bash
cd terraform
terraform destroy
```

Type `yes` to confirm. The ECR repository has `force_delete` enabled, so it is removed even with images inside.

---

## 12. Security notes

- **Restrict `admin_cidr`** to your own IP. The default `0.0.0.0/0` opens Jenkins to the whole internet.
- ECS tasks run in **private subnets** and only accept traffic from the ALB.
- Jenkins uses an **IAM role**, so there are no long-lived AWS keys on the server.
- The container runs as a **non-root user**.
- The Jenkins ECS permission uses `Resource = "*"` for simplicity. In a real environment, limit it to the specific service ARN.
- Never commit AWS keys or `.pem` files to Git.

---

## 13. Possible improvements

- Add HTTPS with an ACM certificate and a Route 53 domain
- Store Terraform state in S3 with DynamoDB locking
- Add ECS auto scaling based on CPU usage
- Add one NAT Gateway per AZ for high availability
- Add a Git webhook so Jenkins builds automatically on every push
- Tag images with the Git commit and register a new task definition revision instead of using `latest`
- Add Prometheus and Grafana monitoring
- Add Trivy image scanning and SonarQube code analysis to the pipeline
