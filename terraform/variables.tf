variable "aws_region"        { type = string }
variable "vpc_cidr"          { type = string }
variable "public_subnets"    { type = list(string) }
variable "private_subnets"   { type = list(string) }
variable "docker_image"      { type = string }
variable "db_username"       { type = string }

variable "db_password" {
    type = string
    sensitive = true
}