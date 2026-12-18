aws_region   = "ap-south-1"
project_name = "springboot-ecs-devops"

vpc_cidr             = "10.0.0.0/16"
public_subnet_cidrs  = ["10.0.1.0/24", "10.0.2.0/24"]
private_subnet_cidrs = ["10.0.11.0/24", "10.0.12.0/24"]

jenkins_instance_type = "t3.small"
key_name              = ""          # set to your EC2 key pair name to enable SSH
admin_cidr            = "0.0.0.0/0" # CHANGE to your IP, e.g. "203.0.113.10/32"

container_port    = 8080
health_check_path = "/actuator/health"
image_tag         = "latest"
task_cpu          = 512
task_memory       = 1024
desired_count     = 2
