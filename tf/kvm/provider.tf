terraform {
  required_providers {
     libvirt = {
      source  = "dmacvicar/libvirt"
      version = "0.9.9"
    }
    local = {
      source  = "hashicorp/local"
      version = "2.4.0"
    }
    tls = {
      source  = "hashicorp/tls"
      version = "4.0.4"
    }
  }
  required_version = ">= 1.0.0"
}

provider "libvirt" {
  uri = var.libvirt_uri
}
