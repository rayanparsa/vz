# DNS records in lab.test, managed with RFC 2136 dynamic updates signed with a TSIG key.
# Run from this folder on the Mac: terraform init && terraform apply

terraform {
  required_providers {
    dns = {
      source  = "hashicorp/dns"
      version = "~> 3.4"
    }
  }
}

provider "dns" {
  update {
    server        = "10.125.0.11"
    key_name      = "terraform."
    key_algorithm = "hmac-sha256"
    key_secret    = "cynl/VL2dOiWp8a0rGm5M4EpIp4bfLZBtEFZw6HBomQ=" # example only, public in this repository
  }
}

resource "dns_a_record_set" "app" {
  zone      = "lab.test."
  name      = "app"
  addresses = ["10.125.0.20", "10.125.0.21"]
  ttl       = 300
}

resource "dns_cname_record" "api" {
  zone  = "lab.test."
  name  = "api"
  cname = "app.lab.test."
  ttl   = 300
}

resource "dns_ptr_record" "app20" {
  zone = "0.125.10.in-addr.arpa."
  name = "20"
  ptr  = "app.lab.test."
  ttl  = 300
}
