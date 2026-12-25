terraform {
  required_providers {
    digitalocean = {
      source  = "digitalocean/digitalocean"
      version = "2.112.1"
    }
  }
}

provider "digitalocean" {
  token = var.do_token
}
