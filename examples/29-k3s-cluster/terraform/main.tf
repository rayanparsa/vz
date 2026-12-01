# A namespace, a deployment and a NodePort service, managed by Terraform.
# Needs ../kubeconfig (see the README). Run: terraform init && terraform apply

terraform {
  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.35"
    }
  }
}

provider "kubernetes" {
  config_path = "${path.module}/../kubeconfig"
}

resource "kubernetes_namespace_v1" "demo" {
  metadata { name = "demo" }
}

resource "kubernetes_deployment_v1" "whoami" {
  metadata {
    name      = "whoami"
    namespace = kubernetes_namespace_v1.demo.metadata[0].name
  }
  spec {
    replicas = 2
    selector { match_labels = { app = "whoami" } }
    template {
      metadata { labels = { app = "whoami" } }
      spec {
        container {
          name  = "whoami"
          image = "traefik/whoami:latest"
          port { container_port = 80 }
        }
      }
    }
  }
}

resource "kubernetes_service_v1" "whoami" {
  metadata {
    name      = "whoami"
    namespace = kubernetes_namespace_v1.demo.metadata[0].name
  }
  spec {
    type     = "NodePort"
    selector = { app = "whoami" }
    port {
      port        = 80
      target_port = 80
      node_port   = 30081
    }
  }
}
