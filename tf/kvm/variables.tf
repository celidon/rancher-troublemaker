# Variables for KVM infra module
variable "libvirt_uri" {
  type        = string
  description = "Libvirt connection URI (e.g., qemu:///system or qemu+ssh://user@host/system)"
  default     = "qemu:///system"
}

variable "kvm_storage_pool" {
  type        = string
  description = "Libvirt storage pool for VM disks and cloud-init ISOs"
  default     = "default"
}

variable "kvm_network_name" {
  type        = string
  description = "Libvirt network name (must provide DHCP leases)"
  default     = "default"
}

variable "opensuse_image_source" {
  type        = string
  description = "URL or local path to openSUSE Leap 15.6 Cloud QCOW2 image"
  default     = "https://download-repositories.opensuse.org/download/repositories/Cloud:/Images:/Leap_15.6/images/openSUSE-Leap-15.6.x86_64-NoCloud.qcow2"
}

variable "kvm_vcpu" {
  type        = number
  description = "vCPUs per KVM node"
  default     = 4
}

variable "kvm_memory_mb" {
  type        = number
  description = "Memory in MB per KVM node"
  default     = 16384
}

variable "kvm_disk_gb" {
  type        = number
  description = "Root disk size in GB per KVM node"
  default     = 50
}

variable "prefix" {
  type        = string
  description = "Prefix added to names of all resources"
  default     = "troublemaker"
}

variable "rancher_kubernetes_version" {
  type        = string
  description = "Kubernetes version to use for Rancher server cluster"
  default     = "v1.36.4+rke2r1"
}

variable "workload_kubernetes_version" {
  type        = string
  description = "Kubernetes version to use for managed workload cluster"
  default     = "v1.36.4+rke2r1"
}

variable "cert_manager_version" {
  type        = string
  description = "Version of cert-manager to install alongside Rancher (format: 0.0.0)"
  default     = "1.21.0"
}

variable "rancher_version" {
  type        = string
  description = "Rancher server version (format: v0.0.0)"
  default     = "2.15.2"
}

variable "rancher_helm_repository" {
  type        = string
  description = "The helm repository, where the Rancher helm chart is installed from"
  default     = "https://charts.rancher.com/server-charts/prime"
}

variable "rancher_server_admin_password" {
  type        = string
  description = "Admin password to use for Rancher server bootstrap, min. 12 characters"
  default     = "mwCHPvFr3xeT"
}

locals {
  node_username = "root"
}
