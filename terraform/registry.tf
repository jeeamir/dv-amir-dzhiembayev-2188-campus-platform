# Accepted: AES256 at rest; a customer-managed KMS key costs money outside the free tier.
#trivy:ignore:aws-ecr-repository-customer-key
resource "aws_ecr_repository" "app" {
  name                 = "${var.prefix}/recipe-book"
  image_tag_mutability = "IMMUTABLE" # a tag (git SHA / semver) always means the same image
  force_delete         = true        # lets "terraform destroy" remove the repo with its images

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }
}

# Keep the registry small: only the last 20 images stay.
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the last 20 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 20
      }
      action = { type = "expire" }
    }]
  })
}
