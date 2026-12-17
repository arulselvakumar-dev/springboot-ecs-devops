# springboot-ecs-devops

A Spring Boot app deployed to **AWS ECS Fargate** behind an **Application Load Balancer**, with infrastructure built by **Terraform** and a CI/CD pipeline run by **Jenkins** (build image, push to ECR, redeploy ECS).

## Architecture

```
Internet -> ALB (public subnets) -> ECS Fargate tasks (private subnets) -> NAT Gateway -> Internet
Jenkins EC2 (public subnet) -> builds Docker image -> ECR -> ECS force-new-deployment
```

## Project structure

```
springboot-ecs-devops/
├── application/            Spring Boot app, pom.xml, multi-stage Dockerfile
├── terraform/
│   ├── provider.tf  variables.tf  main.tf  outputs.tf  terraform.tfvars
│   └── modules/
│       ├── vpc/            VPC, subnets, IGW, NAT, route tables
│       ├── jenkins/        Jenkins EC2, security group, IAM role, user data
│       ├── ecr/            ECR repository and lifecycle policy
│       ├── alb/            ALB, security group, target group, listener
│       └── ecs/            Cluster, roles, task definition, service, security group
├── Jenkinsfile             CI/CD pipeline
└── README.md
```

## Prerequisites

- AWS account and AWS CLI configured (`aws configure`)
- Terraform >= 1.5
- Git

## 1. Provision the infrastructure

```bash
cd terraform
# Edit terraform.tfvars first: set admin_cidr to your IP (x.x.x.x/32) and optionally key_name
terraform init
terraform plan
terraform apply
```

Note the outputs: `alb_url`, `jenkins_url`, `ecr_repository_url`.

> The ECS service points at `<ecr_repository_url>:latest`. The repository is empty after the first apply, so the tasks cannot start until the pipeline pushes the first image (step 3). This is expected.

## 2. Set up Jenkins

1. Wait 3-5 minutes after `apply` for the user data script to finish.
2. Open `jenkins_url` and get the initial password:
   `ssh ec2-user@<jenkins_ip> 'sudo cat /var/lib/jenkins/secrets/initialAdminPassword'`
   (needs `key_name` set), or use the `jenkins_initial_password_command` output.
3. Install the suggested plugins and create the admin user.
4. Push this project to a Git repository.
5. Create a **Pipeline** job: Pipeline script from SCM, Git, your repo URL, script path `Jenkinsfile`.

Jenkins uses its EC2 IAM role, so no AWS keys are stored in Jenkins.

## 3. Run the pipeline

Click **Build Now**. Stages:

1. Checkout
2. Prepare (finds the AWS account ID and ECR registry)
3. Build and Test Image (Docker multi-stage build runs `mvn package` with unit tests)
4. Push to ECR (`:<build number>` and `:latest`)
5. Deploy to ECS (`update-service --force-new-deployment`, waits until stable)

Then open `alb_url`. You should see the JSON message from the app. Health check: `/actuator/health`.

## Run the app locally

```bash
cd application
docker build -t springboot-ecs-devops .
docker run -p 8080:8080 springboot-ecs-devops
curl http://localhost:8080/api/hello
```

## Clean up

```bash
cd terraform
terraform destroy
```

The NAT Gateway, ALB, and EC2 instance bill hourly, so destroy when you are done practising.

## Notes

- Change `AWS_REGION` in the `Jenkinsfile` if you change `aws_region` in `terraform.tfvars`.
- One NAT Gateway is used to save cost. Add one per AZ for full high availability.
- Restrict `admin_cidr` to your own IP. Do not leave Jenkins open to the world.
