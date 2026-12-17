output "public_ip" {
  value = aws_instance.jenkins.public_ip
}

output "jenkins_url" {
  value = "http://${aws_instance.jenkins.public_ip}:8080"
}

output "security_group_id" {
  value = aws_security_group.jenkins.id
}

output "iam_role_name" {
  value = aws_iam_role.jenkins.name
}
