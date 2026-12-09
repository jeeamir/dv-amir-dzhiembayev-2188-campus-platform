# Server: the only node reachable from the internet, and only on 80/443.
# No SSH and no Kubernetes API from outside: admin access is SSM Session Manager.
resource "aws_security_group" "server" {
  name        = "${var.prefix}-sg-server"
  description = "k3s server: HTTP/HTTPS from the internet, everything else only from the VPC"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.prefix}-sg-server" }
}

# Accepted: public HTTP is the app's entry point (Traefik ingress).
#trivy:ignore:aws-ec2-no-public-ingress-sgr
resource "aws_vpc_security_group_ingress_rule" "server_http" {
  security_group_id = aws_security_group.server.id
  description       = "HTTP to the Traefik ingress"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

# Accepted: public HTTPS is the app's entry point (Traefik ingress).
#trivy:ignore:aws-ec2-no-public-ingress-sgr
resource "aws_vpc_security_group_ingress_rule" "server_https" {
  security_group_id = aws_security_group.server.id
  description       = "HTTPS to the Traefik ingress"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_ingress_rule" "server_from_vpc" {
  security_group_id = aws_security_group.server.id
  description       = "k3s API, flannel, kubelet and NAT traffic from inside the VPC"
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "-1"
}

# Accepted: the server pulls images/packages and NATs the private subnet to the internet.
#trivy:ignore:aws-ec2-no-public-egress-sgr
resource "aws_vpc_security_group_egress_rule" "server_all" {
  security_group_id = aws_security_group.server.id
  description       = "Outbound to the internet (images, packages, AWS APIs, NAT)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# Agent: no public IP and no inbound traffic from the internet at all.
resource "aws_security_group" "agent" {
  name        = "${var.prefix}-sg-agent"
  description = "k3s agent: inbound only from the VPC"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.prefix}-sg-agent" }
}

resource "aws_vpc_security_group_ingress_rule" "agent_from_vpc" {
  security_group_id = aws_security_group.agent.id
  description       = "k3s, flannel, kubelet and pod traffic from inside the VPC"
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "-1"
}

# Accepted: the agent pulls images and reaches AWS APIs through the NAT on the server.
#trivy:ignore:aws-ec2-no-public-egress-sgr
resource "aws_vpc_security_group_egress_rule" "agent_all" {
  security_group_id = aws_security_group.agent.id
  description       = "Outbound via the NAT instance (images, AWS APIs, S3 backups)"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
