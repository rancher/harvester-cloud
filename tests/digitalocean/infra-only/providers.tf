terraform {
  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "2.115.0"
    }
  }
}

provider "digitalocean" {
  token = var.do_token
}
