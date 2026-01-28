# VPC - main network
resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "todo-vpc"
  }
}

# Internet Gateway
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "todo-igw"
  }
}

# Public Subnets (one per AZ)
resource "aws_subnet" "public" {
  count                   = length(var.public_subnets)
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.public_subnets[count.index]
  availability_zone       = element(["${var.aws_region}a", "${var.aws_region}b"], count.index)
  map_public_ip_on_launch = true

  tags = {
    Name = "public-subnet-${count.index + 1}"
    "kubernetes.io/role/elb" = "1"
  }
}

# Private Subnets (one per AZ)
resource "aws_subnet" "private" {
  count             = length(var.private_subnets)
  vpc_id            = aws_vpc.main.id
  cidr_block        = var.private_subnets[count.index]
  availability_zone = element(["${var.aws_region}a", "${var.aws_region}b"], count.index)

  tags = {
    Name = "private-subnet-${count.index + 1}"
  }
}


# Public Route Table + association to public subnets + Internet Gateway route
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"  # destination - all the internet
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name = "public-rt"
  }
}

resource "aws_route_table_association" "public" {
  count          = length(aws_subnet.public)
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}


# Elastic IPs for two NAT Gateways
resource "aws_eip" "nat" {
  count  = 2
  domain = "vpc"

  tags = {
    Name = "nat-eip-${count.index + 1}"
  }
}

# Two NAT Gateways (one in each public subnet/AZ)
resource "aws_nat_gateway" "nat" {
  count         = 2
  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.public[count.index].id

  tags = {
    Name = "todo-nat-${count.index + 1}"
  }

  depends_on = [aws_internet_gateway.igw]
}

# Private Route Tables - one per AZ, each pointing to its local NAT
resource "aws_route_table" "private" {
  count  = 2
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.nat[count.index].id
  }

  tags = {
    Name = "private-rt-${count.index + 1}"
  }
}

# Associate each private subnet with its corresponding private route table
resource "aws_route_table_association" "private" {
  count          = 2
  subnet_id      = aws_subnet.private[count.index].id
  route_table_id = aws_route_table.private[count.index].id
}



#-----------------------security-----------------------#
# security groups are stateful - when inbound to specific then outbound is allowed
# Internet → CloudFront → ALB (port 80)  
#          → EC2 (port 5000, only from ALB)  
#          → RDS (port 3306, only from EC2)

# Security Group for ALB (public access)
resource "aws_security_group" "alb_sg" {
  name        = "alb-sg"
  description = "Security group for ALB"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]  # Allow HTTP from anywhere (CloudFront will use it)
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "alb-sg" }
}

# Security Group for EC2 instances (only from ALB)
resource "aws_security_group" "ec2_sg" {
  name        = "ec2-sg"
  description = "Security group for EC2 Flask instances"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port       = 5000          # Your Flask port
    to_port         = 5000
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]  # Only ALB is allowed to talk to EC2 instances
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "ec2-sg" }
}

# Security Group for RDS (only from EC2)
resource "aws_security_group" "rds_sg" {
  name        = "rds-sg"
  description = "Security group for RDS MySQL"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port       = 3306                # MySQL port
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.ec2_sg.id]  # Only from EC2 instances
  }

  tags = { Name = "rds-sg" }
}



# RDS MySQL Single-AZ - setup
resource "aws_db_instance" "mysql" {
  identifier             = "todo-db"
  engine                 = "mysql"
  engine_version         = "8.0"
  instance_class         = "db.t3.micro"
  allocated_storage      = 20
  storage_type           = "gp2"
  username               = var.db_username
  password               = var.db_password
  db_name                = "alchemydb"
  vpc_security_group_ids = [aws_security_group.rds_sg.id]
  db_subnet_group_name   = aws_db_subnet_group.private.name   # create below
  publicly_accessible    = false
  skip_final_snapshot    = true
  multi_az               = false

  tags = { Name = "todo-rds" }
}

# Picks one subnet from that group and places the database instance there
resource "aws_db_subnet_group" "private" {
  name       = "todo-private-subnets"
  subnet_ids = aws_subnet.private[*].id

  tags = { Name = "todo-db-subnet-group" }
}



# Launch Template for EC2 (Dockerized Flask app)
resource "aws_launch_template" "flask" {
  name_prefix   = "todo-flask-"
  image_id      = "ami-0683ee28af6610487"
  instance_type = "t3.micro"

  vpc_security_group_ids = [aws_security_group.ec2_sg.id]

  # bash script to install docker and pull docker image.
  # Container listens on port 5000 through EC2
  user_data = base64encode(<<-EOF
    #!/bin/bash
    dnf update -y
    dnf install docker -y
    systemctl start docker
    systemctl enable docker
    usermod -aG docker ec2-user
    docker pull ${var.docker_image}
    docker run -d -p 5000:5000 \
      -e DATABASE_URL="mysql+pymysql://${var.db_username}:${var.db_password}@${aws_db_instance.mysql.endpoint}/alchemydb" \
      --name todo-app ${var.docker_image}
    EOF
  )

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "todo-flask-instance"
    }
  }
}

# Target Group for ALB
resource "aws_lb_target_group" "flask" {
  name     = "todo-flask-tg"
  port     = 5000  # port 5000 - EC2 instances
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id
  target_type = "instance"

  # connection health check
  health_check {
    path                = "/"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 30
    timeout             = 5
    healthy_threshold   = 3
    unhealthy_threshold = 3
  }
}

# Auto Scaling Group
resource "aws_autoscaling_group" "flask" {
  name                = "todo-flask-asg"
  min_size            = 1
  max_size            = 4   # max 4 instances
  desired_capacity    = 1
  vpc_zone_identifier = aws_subnet.private[*].id # Place instances in both private subnets
  target_group_arns   = [aws_lb_target_group.flask.arn]

  launch_template {
    id      = aws_launch_template.flask.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "todo-flask"
    propagate_at_launch = true
  }
}



# Application Load Balancer
resource "aws_lb" "main" {
  name               = "todo-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_sg.id]
  subnets            = aws_subnet.public[*].id   # alb will be in both public subnets

  enable_deletion_protection = false

  tags = {
    Name = "todo-alb"
  }
}

# Listener (HTTP on port 80)
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80       # Listens on port 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.flask.arn  # forwards all traffic to the EC2 instances on port 5000
  }
}



# CloudFront Distribution (fronts the ALB)
resource "aws_cloudfront_distribution" "todo" {
  origin {
    domain_name = aws_lb.main.dns_name  # connects CloudFront CDN to ALB
    origin_id   = "ALBOrigin"

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "http-only"   # ALB is HTTP
      origin_ssl_protocols   = ["TLSv1.2"]
    }
  }

  enabled             = true
  is_ipv6_enabled     = true
  comment             = "ToDo app CDN"
  default_root_object = "/"

  default_cache_behavior {
    allowed_methods        = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
    cached_methods         = ["GET", "HEAD"]               # still cache static if you want
    target_origin_id       = "ALBOrigin"
    viewer_protocol_policy = "redirect-to-https"

    forwarded_values {
      query_string = true
      cookies {
        forward = "all"                                  
      }
      headers = ["*"]  # forward all headers
    }

    # Disable caching for dynamic content
    min_ttl     = 0
    default_ttl = 0
    max_ttl     = 0

    compress = true
  }

  price_class = "PriceClass_100"  # cheapest...

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }

  tags = {
    Name = "todo-cloudfront"
  }
}