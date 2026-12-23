terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = "us-east-1"
}

# ------------------------------------------------------------
# VPC
# ------------------------------------------------------------
resource "aws_vpc" "main" {
  cidr_block = "10.0.0.0/16"

  tags = {
    Name = "main-vpc"
  }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "main-igw"
  }
}

# ------------------------------------------------------------
# Subnets
# ------------------------------------------------------------
resource "aws_subnet" "public1" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.1.0/24"
  availability_zone = "us-east-1a"

  tags = {
    Name = "public-subnet1"
  }
}

resource "aws_subnet" "public2" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.2.0/24"
  availability_zone = "us-east-1b"

  tags = {
    Name = "public-subnet2"
  }
}

resource "aws_subnet" "private_app1" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.3.0/24"
  availability_zone = "us-east-1a"

  tags = {
    Name = "private_app1_subnet"
  }
}

resource "aws_subnet" "private_app2" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.4.0/24"
  availability_zone = "us-east-1b"

  tags = {
    Name = "private_app2_subnet"
  }
}

resource "aws_subnet" "private_db1" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.5.0/24"
  availability_zone = "us-east-1a"

  tags = {
    Name = "private_db1_subnet"
  }
}

resource "aws_subnet" "private_db2" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "10.0.6.0/24"
  availability_zone = "us-east-1b"

  tags = {
    Name = "private_db2_subnet"
  }
}

# ------------------------------------------------------------
# NAT Gateway
# ------------------------------------------------------------
resource "aws_eip" "nat" {
  domain = "vpc"

  tags = {
    Name = "nat-gateway-eip"
  }
}

resource "aws_nat_gateway" "main" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public1.id

  depends_on = [aws_internet_gateway.igw]

  tags = {
    Name = "main-nat-gateway"
  }
}

# ------------------------------------------------------------
# Route tables
# ------------------------------------------------------------
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = {
    Name = "public_route_table"
  }
}

resource "aws_route_table" "private" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.main.id
  }

  tags = {
    Name = "private_route_table"
  }
}

# ------------------------------------------------------------
# Route table associations
# ------------------------------------------------------------
resource "aws_route_table_association" "public1" {
  subnet_id      = aws_subnet.public1.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "public2" {
  subnet_id      = aws_subnet.public2.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "private_app1" {
  subnet_id      = aws_subnet.private_app1.id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "private_app2" {
  subnet_id      = aws_subnet.private_app2.id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "private_db1" {
  subnet_id      = aws_subnet.private_db1.id
  route_table_id = aws_route_table.private.id
}

resource "aws_route_table_association" "private_db2" {
  subnet_id      = aws_subnet.private_db2.id
  route_table_id = aws_route_table.private.id
}

# ------------------------------------------------------------
# ALB
# ------------------------------------------------------------
resource "aws_security_group" "alb" {
  name        = "security-group-alb"
  description = "Allow HTTP"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTP from the internet"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "HTTP to the app instances"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["10.0.3.0/24", "10.0.4.0/24"]
  }

  tags = {
    Name = "security-group-alb"
  }
}

# ------------------------------------------------------------
# Target Group
# ------------------------------------------------------------
resource "aws_lb_target_group" "http" {
  name     = "tg-http"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    enabled             = true
    path                = "/health"      # ヘルスチェック先のパス
    protocol            = "HTTP"         # HTTP または HTTPS
    port                = "traffic-port" # トラフィックと同じポートを使う場合は "traffic-port"
    matcher             = "200"          # 正常とみなすHTTPステータスコード（"200-299"なども可）
    interval            = 30             # チェック間隔（秒）
    timeout             = 5              # タイムアウト（秒）
    healthy_threshold   = 3              # 正常とみなすまでの連続成功回数
    unhealthy_threshold = 2              # 異常とみなすまでの連続失敗回数
  }
}

resource "aws_lb" "main" {
  name               = "aws-lb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = [aws_subnet.public1.id, aws_subnet.public2.id]

  tags = {
    Name = "lb"
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"
  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.http.arn
  }
}

# ------------------------------------------------------------
# Applications Security_Group
# ------------------------------------------------------------
resource "aws_security_group" "app" {
  name        = "security-group-app"
  description = "Security group for application instances"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "Receiving HTTP from ALB"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
  }

  egress {
    description = "EC2 communicates with the database."
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = ["10.0.5.0/24", "10.0.6.0/24"]
  }

  egress {
    description = "HTTPS to the outside via NAT"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "security-group-app"
  }
}

resource "aws_security_group" "db" {
  name        = "security-group-db"
  description = "Security group for db"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "MySQL from app subnets"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = ["10.0.3.0/24", "10.0.4.0/24"]
  }

  tags = {
    Name = "security-group-db"
  }
}

# ------------------------------------------------------------
# Launch Template
# ------------------------------------------------------------
data "aws_ssm_parameter" "al2023_ami" {
  name = "resolve:ssm:/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}
resource "aws_launch_template" "app-lt" {
  name          = "app-lt"
  image_id      = data.aws_ssm_parameter.al2023_ami.value
  instance_type = "t3.micro"

  update_default_version = true

  vpc_security_group_ids = [aws_security_group.app.id]

  tag_specifications {
    resource_type = "instance"
    tags = {
      Name = "app-instance"
    }
  }
}

# ------------------------------------------------------------
# AMI
# ------------------------------------------------------------
data "aws_ami" "al2023" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_instance" "web" {
  ami                    = data.aws_ami.al2023.id
  instance_type          = "t3.micro"
  subnet_id              = aws_subnet.private_app1.id
  vpc_security_group_ids = [aws_security_group.app.id]

  tags = {
    Name = "web-server"
  }

  lifecycle {
    ignore_changes = [ami]
  }
}