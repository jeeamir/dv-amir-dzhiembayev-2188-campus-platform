data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
}

locals {
  registry_host = split("/", aws_ecr_repository.app.repository_url)[0]
}

# k3s server: control plane + Traefik ingress + NAT instance for the private subnet.
resource "aws_instance" "server" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.server_instance_type
  subnet_id              = aws_subnet.public.id
  vpc_security_group_ids = [aws_security_group.server.id]
  iam_instance_profile   = aws_iam_instance_profile.node.name
  source_dest_check      = false # required to forward (NAT) traffic of the private subnet

  metadata_options {
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 2          # pods (Fluent Bit, backups) can reach the node role
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.root_volume_gb
    encrypted   = true
  }

  user_data = templatefile("${path.module}/templates/server.sh.tftpl", {
    prefix        = var.prefix
    region        = var.region
    vpc_cidr      = var.vpc_cidr
    private_cidr  = var.private_subnet_cidr
    k3s_channel   = var.k3s_channel
    token_param   = aws_ssm_parameter.k3s_token.name
    registry_host = local.registry_host
    k8s_namespace = var.prefix
  })

  tags = { Name = "${var.prefix}-k3s-server" }
}

# Stable public address for the app: survives stop/start of the server.
resource "aws_eip" "server" {
  domain   = "vpc"
  instance = aws_instance.server.id

  tags = { Name = "${var.prefix}-server-eip" }
}

# k3s agent: private subnet, no public IP; joins the server over the VPC.
resource "aws_instance" "agent" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.agent_instance_type
  subnet_id              = aws_subnet.private.id
  vpc_security_group_ids = [aws_security_group.agent.id]
  iam_instance_profile   = aws_iam_instance_profile.node.name

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = var.root_volume_gb
    encrypted   = true
  }

  user_data = templatefile("${path.module}/templates/agent.sh.tftpl", {
    prefix      = var.prefix
    region      = var.region
    server_ip   = aws_instance.server.private_ip
    k3s_channel = var.k3s_channel
    token_param = aws_ssm_parameter.k3s_token.name
  })

  # The agent needs the NAT route to download k3s at first boot.
  depends_on = [aws_route.private_nat, aws_route_table_association.private]

  tags = { Name = "${var.prefix}-k3s-agent" }
}
