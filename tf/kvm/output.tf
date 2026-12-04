output "rancher_server_url" {
  value = module.rancher_common.rancher_url
}

output "rancher_node_ip" {
  value = local.rancher_server_ip
}

output "workload_node_ip" {
  value = local.workload_node_ip
}
