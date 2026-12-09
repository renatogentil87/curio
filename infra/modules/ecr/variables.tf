variable "environment" {
  description = "dev, stage and prod ecr environment"
  type        = string
}

variable "service" {
  description = "Service name eg. web or api. Repo name is <env>-curio-<service>"
  type        = string
}

variable "keep_images" {
  description = "how many images to keep bfore the lifecycle policy expires old ones"
  type        = number
  default     = 5
}
