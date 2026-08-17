provider "kubernetes" {
  config_path = pathexpand("~/.kube/pulsedesk-config")
}

provider "helm" {
  kubernetes {
    config_path = pathexpand("~/.kube/pulsedesk-config")
  }
}

variable "app_domain" {
  type        = string
  description = "Frontend domain, for example app.example.com."
}

variable "api_domain" {
  type        = string
  description = "Backend API domain, for example api.example.com."
}


resource "aws_iam_role_policy" "aws_load_balancer_controller" {
  name = "aws-load-balancer-controller"
  role = module.cluster.worker_iam_role_name

  # Save the exact official controller policy at this path.
  policy = file("${path.module}/aws-load-balancer-controller-iam-policy.json")
}

resource "helm_release" "aws_load_balancer_controller" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  namespace  = "kube-system"

  set {
    name  = "clusterName"
    value = var.name_prefix
  }

  set {
    name  = "region"
    value = var.aws_region
  }

  set {
    name  = "vpcId"
    value = module.vpc.vpc_id
  }

  set {
    name  = "serviceAccount.create"
    value = "true"
  }

  depends_on = [aws_iam_role_policy.aws_load_balancer_controller]
}

resource "kubernetes_ingress_v1" "pulsedesk" {
  metadata {
    name      = "pulsedesk"
    namespace = "default"

    annotations = {
      "alb.ingress.kubernetes.io/scheme"      = "internet-facing"
      "alb.ingress.kubernetes.io/target-type" = "instance"
      "alb.ingress.kubernetes.io/group.name" = "pulsedesk"
      "alb.ingress.kubernetes.io/listen-ports" = jsonencode([
        { HTTP = 80 }

      ])


    }
  }

  spec {
    ingress_class_name = "alb"

    rule {
      host = var.app_domain

      http {
        path {
          path      = "/"
          path_type = "Prefix"

          backend {
            service {
              name = "frontend-service"

              port {
                number = 80
              }
            }
          }
        }
      }
    }

    rule {
      host = var.api_domain

      http {
        path {
          path      = "/"
          path_type = "Prefix"

          backend {
            service {
              name = "backend-service"

              port {
                number = 8000
              }
            }
          }
        }
      }
    }
  }

  depends_on = [helm_release.aws_load_balancer_controller]
}