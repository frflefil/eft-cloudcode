# ==============================================================================
# BALANCEADORES DE CARGA (ALBs) Y CAPA DE CÓMPUTO EC2 (MÓDULO LOCAL)
# ==============================================================================

resource "aws_lb" "this" {
  for_each = local.balanceadores

  name               = each.value.nombre_alb
  internal           = false
  load_balancer_type = "application"
  security_groups    = [module.alb_sg[each.key].security_group_id]
  subnets            = module.vpc.public_subnets

  tags = merge(local.tags_comunes, {
    Name = each.value.nombre_alb
    Role = each.key
  })
}

resource "aws_lb_target_group" "this" {
  for_each = local.balanceadores

  name        = each.value.nombre_tg
  port        = 80
  protocol    = "HTTP"
  vpc_id      = module.vpc.vpc_id
  target_type = "instance"

  health_check {
    enabled             = true
    path                = each.value.health_path
    port                = "80"
    protocol            = "HTTP"
    interval            = 25
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
    matcher             = "200"
  }

  tags = merge(local.tags_comunes, {
    Name = each.value.nombre_tg
    Role = each.key
  })
}

resource "aws_lb_listener" "http" {
  for_each = local.balanceadores

  load_balancer_arn = aws_lb.this[each.key].arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this[each.key].arn
  }
}

# ------------------------------------------------------------------------------
# Servidor Web Estático (Nginx + templatefile + jsonencode)
# ------------------------------------------------------------------------------
module "servidor_estatico" {
  source = "./modules/servidor"

  name                        = format("%s-ec2-sitio-estatico", local.prefijo)
  environment                 = local.ambiente_normalizado
  ami_id                      = data.aws_ami.ubuntu.id
  instance_type               = local.tipo_instancia
  subnet_id                   = module.vpc.public_subnets[0]
  vpc_security_group_ids      = [module.static_web_sg.id]
  associate_public_ip_address = true
  iam_instance_profile        = var.iam_instance_profile

  user_data = templatefile("${path.module}/templates/web_estatico.sh.tftpl", {
    ambiente_upper       = local.ambiente_upper
    integrantes          = local.integrantes_formateados
    prefijo              = local.prefijo
    asignatura           = var.asignatura
    aws_region           = var.aws_region
    vpc_cidr             = var.vpc_cidr
    zonas                = join(", ", local.azs_seleccionadas)
    tipo_instancia       = local.tipo_instancia
    s3_bucket_name       = data.aws_s3_bucket.assets.id
    banner_institucional = trimspace(file("${path.module}/templates/banner.txt"))
    status_json = jsonencode({
      environment   = local.ambiente_upper
      region        = var.aws_region
      prefix        = local.prefijo
      instance_type = local.tipo_instancia
      s3_bucket     = data.aws_s3_bucket.assets.id
      owners        = local.integrantes_limpios
      az_count      = length(local.azs_seleccionadas)
    })
  })

  tags = merge(local.tags_comunes, {
    Role = "Sitio-Estatico"
  })
}

resource "aws_lb_target_group_attachment" "static_attachment" {
  target_group_arn = aws_lb_target_group.this["web"].arn
  target_id        = module.servidor_estatico.id
  port             = 80
}

# ------------------------------------------------------------------------------
# Servidores Backend Docker (Iteración dinámica con count = local.cantidad_backends)
# ------------------------------------------------------------------------------
module "servidor_backend" {
  source = "./modules/servidor"
  count  = local.cantidad_backends

  name                        = format("%s-ec2-backend-%d", local.prefijo, count.index + 1)
  environment                 = local.ambiente_normalizado
  ami_id                      = data.aws_ami.ubuntu.id
  instance_type               = local.tipo_instancia
  subnet_id                   = module.vpc.public_subnets[count.index % length(module.vpc.public_subnets)]
  vpc_security_group_ids      = [module.backend_sg.id]
  associate_public_ip_address = true
  iam_instance_profile        = var.iam_instance_profile

  user_data = templatefile("${path.module}/templates/backend_docker.sh.tftpl", {
    backend_numero = count.index + 1
    total_backends = local.cantidad_backends
    ambiente_upper = local.ambiente_upper
    aws_region     = var.aws_region
    tipo_instancia = local.tipo_instancia
    prefijo        = local.prefijo
    integrantes    = local.integrantes_formateados
    subred_id      = local.subredes_publicas[count.index % length(local.subredes_publicas)]
    health_json = jsonencode({
      status        = "healthy"
      node_id       = count.index + 1
      environment   = local.ambiente_upper
      region        = var.aws_region
      instance_type = local.tipo_instancia
      prefix        = local.prefijo
    })
  })

  tags = merge(local.tags_comunes, {
    Role      = "Backend-Docker"
    ReplicaId = tostring(count.index + 1)
  })
}

resource "aws_lb_target_group_attachment" "backend_attachment" {
  count            = local.cantidad_backends
  target_group_arn = aws_lb_target_group.this["api"].arn
  target_id        = module.servidor_backend[count.index].id
  port             = 80
}
