variable "project_name" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "subnet_id" {
  description = "Public subnet for the Jenkins server"
  type        = string
}

variable "instance_type" {
  type    = string
  default = "t3.medium"
}

variable "key_name" {
  type    = string
  default = ""
}

variable "admin_cidr" {
  description = "CIDR allowed to reach Jenkins UI and SSH"
  type        = string
  default     = "0.0.0.0/0"
}
