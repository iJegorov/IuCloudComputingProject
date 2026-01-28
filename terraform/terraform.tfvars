aws_region     = "eu-north-1"
vpc_cidr       = "10.0.0.0/16"
public_subnets = ["10.0.1.0/24", "10.0.2.0/24"] # two subnets each has /24 = 256 IPs
private_subnets= ["10.0.3.0/24", "10.0.4.0/24"]
docker_image   = "ivje08/flask-todo-app:latest"
db_username    = "admin"
db_password    = "IUtheBest123!"