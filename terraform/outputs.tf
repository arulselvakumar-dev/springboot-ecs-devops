output "alb_url" {
  description = "Open this URL to reach the Spring Boot app"
  value       = "http://${module.alb.alb_dns_name}"
}

output "jenkins_url" {
  value = module.jenkins.jenkins_url
}

output "jenkins_initial_password_command" {
  value = "ssh ec2-user@${module.jenkins.public_ip} 'sudo cat /var/lib/jenkins/secrets/initialAdminPassword'"
}

output "ecr_repository_url" {
  value = module.ecr.repository_url
}

output "ecs_cluster_name" {
  value = module.ecs.cluster_name
}

output "ecs_service_name" {
  value = module.ecs.service_name
}
