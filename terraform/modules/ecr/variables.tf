variable "project_name" {
  type = string
}

variable "keep_image_count" {
  description = "Number of images to keep in the repository"
  type        = number
  default     = 10
}
