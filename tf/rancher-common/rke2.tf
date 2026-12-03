# RKE2 cluster for Rancher

resource "ssh_resource" "install_rke2" {
  host = var.node_public_ip
  commands = [
    "bash -c 'curl https://get.rke2.io | sudo INSTALL_RKE2_VERSION=${var.rancher_kubernetes_version} sh -'",
    "sudo mkdir -p /etc/rancher/rke2",
    "echo node-ip: \"${var.node_internal_ip}\" | sudo tee -a /etc/rancher/rke2/config.yaml",
    "echo node-external-ip: \"${var.node_public_ip}\" | sudo tee -a /etc/rancher/rke2/config.yaml",
    "sudo systemctl start rke2-server",
    "sudo systemctl enable rke2-server",
    "sleep 60"
  ]
  user        = var.node_username
  private_key = var.ssh_private_key_pem
}

resource "ssh_resource" "retrieve_config" {
  depends_on = [
    ssh_resource.install_rke2
  ]
  host = var.node_public_ip
  commands = [
    "sudo sed \"s/127.0.0.1/${var.node_public_ip}/g\" /etc/rancher/rke2/rke2.yaml"
  ]
  user        = var.node_username
  private_key = var.ssh_private_key_pem
}
