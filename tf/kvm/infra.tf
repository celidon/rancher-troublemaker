resource "tls_private_key" "global_key" {
  algorithm = "RSA"
  rsa_bits  = 2048
}

resource "local_sensitive_file" "ssh_private_key_pem" {
  filename        = "${path.module}/id_rsa"
  content         = tls_private_key.global_key.private_key_pem
  file_permission = "0600"
}

resource "local_file" "ssh_public_key_openssh" {
  filename = "${path.module}/id_rsa.pub"
  content  = tls_private_key.global_key.public_key_openssh
}

# Base openSUSE Leap 15.6 QCOW2 image
resource "libvirt_volume" "opensuse_base" {
  name = "${var.prefix}-opensuse-leap-15-base.qcow2"
  pool = var.kvm_storage_pool

  target = {
    format = {
      type = "qcow2"
    }
  }

  create = {
    content = {
      url = var.opensuse_image_source
    }
  }
}

# --- 1. Rancher Server Node ---

resource "libvirt_volume" "rancher_server_disk" {
  name     = "${var.prefix}-rancher-server.qcow2"
  pool     = var.kvm_storage_pool
  capacity = var.kvm_disk_gb * 1024 * 1024 * 1024

  target = {
    format = {
      type = "qcow2"
    }
  }

  backing_store = {
    path = libvirt_volume.opensuse_base.path
    format = {
      type = "qcow2"
    }
  }
}

resource "libvirt_cloudinit_disk" "rancher_server_init" {
  name = "${var.prefix}-rancher-server-init.iso"

  meta_data = yamlencode({
    instance-id    = "${var.prefix}-rancher-server"
    local-hostname = "${var.prefix}-rancher-server"
  })

  user_data = <<-EOF
    #cloud-config
    hostname: ${var.prefix}-rancher-server
    disable_root: false
    ssh_pwauth: false
    users:
      - name: root
        ssh_authorized_keys:
          - ${trimspace(tls_private_key.global_key.public_key_openssh)}
    packages:
      - qemu-guest-agent
      - curl
      - open-iscsi
      - iptables
    runcmd:
      - sed -i 's/^DHCLIENT_SET_DNS=.*/DHCLIENT_SET_DNS="no"/' /etc/sysconfig/network/dhcp
      - sed -i 's/^NETCONFIG_DNS_POLICY=.*/NETCONFIG_DNS_POLICY=""/' /etc/sysconfig/network/config
      - rm -f /etc/resolv.conf
      - printf "nameserver 1.1.1.1\nnameserver 8.8.8.8\n" > /etc/resolv.conf
      - systemctl restart wicked
      - sed -i 's/^#*PermitRootLogin.*/PermitRootLogin prohibit-password/' /etc/ssh/sshd_config
      - systemctl restart sshd
      - systemctl enable --now qemu-guest-agent
      - systemctl disable --now firewalld || true
  EOF
}

resource "libvirt_volume" "rancher_server_cloudinit_vol" {
  name = "${var.prefix}-rancher-server-cloudinit.iso"
  pool = var.kvm_storage_pool

  create = {
    content = {
      url = libvirt_cloudinit_disk.rancher_server_init.path
    }
  }
}

resource "libvirt_domain" "rancher_server" {
  name        = "${var.prefix}-rancher-server"
  type        = "kvm"
  vcpu        = var.kvm_vcpu
  memory      = var.kvm_memory_mb
  memory_unit = "MiB"
  running     = true

  os = {
    type         = "hvm"
    type_arch    = "x86_64"
    type_machine = "pc"
  }
  cpu = {
    mode = "host-passthrough"
  }
  devices = {
    disks = [
      {
        driver = {
          name = "qemu"
          type = "qcow2"
        }
        source = {
          volume = {
            pool   = var.kvm_storage_pool
            volume = libvirt_volume.rancher_server_disk.name
          }
        }
        target = {
          dev = "vda"
          bus = "virtio"
        }
      },
      {
        device = "cdrom"
        driver = {
          name = "qemu"
          type = "raw"
        }
        source = {
          volume = {
            pool   = var.kvm_storage_pool
            volume = libvirt_volume.rancher_server_cloudinit_vol.name
          }
        }
        target = {
          dev = "sda"
          bus = "sata"
        }
      }
    ]
    graphics = [
      {
        vnc = {
          listen = "127.0.0.1"
        }
      }
    ]

    video = [
      {
        model = {
          type = "virtio"
        }
      }
    ]
    interfaces = [
      {
        model = {
          type = "virtio"
        }
        source = {
          network = {
            network = var.kvm_network_name
          }
        }
      }
    ]

    consoles = [
      {
        type = "pty"
        target = {
          type = "serial"
          port = 0
        }
      }
    ]
  }
}

resource "null_resource" "wait_rancher_ip" {
  triggers = {
    domain_id = libvirt_domain.rancher_server.id
  }

  provisioner "local-exec" {
    command = <<-EOT
      for i in $(seq 1 60); do
        IP=$(virsh -c ${var.libvirt_uri} domifaddr ${libvirt_domain.rancher_server.name} | awk '/ipv4/ {print $4}' | cut -d'/' -f1)
        if [ -n "$IP" ]; then
          echo -n "$IP" > "${path.module}/.rancher_server_ip"
          exit 0
        fi
        sleep 3
      done
      echo "Timed out waiting for DHCP lease" >&2
      exit 1
    EOT
  }
}

data "local_file" "rancher_server_ip" {
  depends_on = [null_resource.wait_rancher_ip]
  filename   = "${path.module}/.rancher_server_ip"
}

locals {
  rancher_server_ip = trimspace(data.local_file.rancher_server_ip.content)
}

resource "null_resource" "wait_rancher_server" {
  triggers = {
    domain_id = libvirt_domain.rancher_server.id
    ip        = local.rancher_server_ip
  }

  provisioner "remote-exec" {
    inline = [
      "echo 'Waiting for cloud-init to complete...'",
      "cloud-init status --wait > /dev/null",
      "echo 'Completed cloud-init!'",
    ]

    connection {
      type        = "ssh"
      host        = local.rancher_server_ip
      user        = local.node_username
      private_key = tls_private_key.global_key.private_key_pem
    }
  }
}

# --- 2. Rancher Common Module ---

module "rancher_common" {
  source = "../rancher-common"

  node_public_ip             = null_resource.wait_rancher_server.triggers.ip
  node_internal_ip           = null_resource.wait_rancher_server.triggers.ip
  node_username              = local.node_username
  ssh_private_key_pem        = tls_private_key.global_key.private_key_pem
  rancher_kubernetes_version = var.rancher_kubernetes_version

  cert_manager_version    = var.cert_manager_version
  rancher_version         = var.rancher_version
  rancher_helm_repository = var.rancher_helm_repository

  rancher_server_dns = join(".", ["rancher", null_resource.wait_rancher_server.triggers.ip, "sslip.io"])
  admin_password     = var.rancher_server_admin_password

  workload_kubernetes_version = var.workload_kubernetes_version
  workload_cluster_name       = "quickstart-kvm-custom"
}

# --- 3. Workload Cluster Node ---

resource "libvirt_volume" "quickstart_node_disk" {
  name     = "${var.prefix}-workload-node.qcow2"
  pool     = var.kvm_storage_pool
  capacity = var.kvm_disk_gb * 1024 * 1024 * 1024

  target = {
    format = {
      type = "qcow2"
    }
  }

  backing_store = {
    path = libvirt_volume.opensuse_base.path
    format = {
      type = "qcow2"
    }
  }
}

resource "libvirt_cloudinit_disk" "quickstart_node_init" {
  name = "${var.prefix}-workload-node-init.iso"

  meta_data = yamlencode({
    instance-id    = "${var.prefix}-workload-node"
    local-hostname = "${var.prefix}-workload-node"
  })

  user_data = <<-EOF
    #cloud-config
    hostname: ${var.prefix}-workload-node
    disable_root: false
    ssh_pwauth: false
    users:
      - name: root
        ssh_authorized_keys:
          - ${trimspace(tls_private_key.global_key.public_key_openssh)}
    packages:
      - qemu-guest-agent
      - curl
      - open-iscsi
      - iptables
    write_files:
      - path: /root/register_workload.sh
        permissions: '0755'
        encoding: b64
        content: ${base64encode(templatefile("${path.module}/files/userdata_quickstart_node.template", {
          register_command = module.rancher_common.custom_cluster_command
        }))}
    runcmd:
      - sed -i 's/^DHCLIENT_SET_DNS=.*/DHCLIENT_SET_DNS="no"/' /etc/sysconfig/network/dhcp
      - sed -i 's/^NETCONFIG_DNS_POLICY=.*/NETCONFIG_DNS_POLICY=""/' /etc/sysconfig/network/config
      - rm -f /etc/resolv.conf
      - printf "nameserver 1.1.1.1\nnameserver 8.8.8.8\n" > /etc/resolv.conf
      - systemctl restart wicked
      - sed -i 's/^#*PermitRootLogin.*/PermitRootLogin prohibit-password/' /etc/ssh/sshd_config
      - systemctl restart sshd
      - systemctl enable --now qemu-guest-agent
      - systemctl disable --now firewalld || true
      - /root/register_workload.sh
  EOF
}

resource "libvirt_volume" "quickstart_node_cloudinit_vol" {
  name = "${var.prefix}-workload-node-cloudinit.iso"
  pool = var.kvm_storage_pool

  create = {
    content = {
      url = libvirt_cloudinit_disk.quickstart_node_init.path
    }
  }
}

resource "libvirt_domain" "quickstart_node" {
  name        = "${var.prefix}-workload-node"
  type        = "kvm"
  vcpu        = var.kvm_vcpu
  memory      = var.kvm_memory_mb
  memory_unit = "MiB"
  running     = true

  os = {
    type         = "hvm"
    type_arch    = "x86_64"
    type_machine = "pc"
  }
  cpu = {
    mode = "host-passthrough"
  }
  devices = {
    disks = [
      {
        driver = {
          name = "qemu"
          type = "qcow2"
        }
        source = {
          volume = {
            pool   = var.kvm_storage_pool
            volume = libvirt_volume.quickstart_node_disk.name
          }
        }
        target = {
          dev = "vda"
          bus = "virtio"
        }
      },
      {
        device = "cdrom"
        driver = {
          name = "qemu"
          type = "raw"
        }
        source = {
          volume = {
            pool   = var.kvm_storage_pool
            volume = libvirt_volume.quickstart_node_cloudinit_vol.name
          }
        }
        target = {
          dev = "sda"
          bus = "sata"
        }
      }
    ]
    graphics = [
      {
        vnc = {
          listen = "127.0.0.1"
        }
      }
    ]

    video = [
      {
        model = {
          type = "virtio"
        }
      }
    ]

    interfaces = [
      {
        model = {
          type = "virtio"
        }
        source = {
          network = {
            network = var.kvm_network_name
          }
        }
      }
    ]

    consoles = [
      {
        type = "pty"
        target = {
          type = "serial"
          port = 0
        }
      }
    ]
  }
}

resource "null_resource" "wait_quickstart_ip" {
  triggers = {
    domain_id = libvirt_domain.quickstart_node.id
  }

  provisioner "local-exec" {
    command = <<-EOT
      for i in $(seq 1 60); do
        IP=$(virsh -c ${var.libvirt_uri} domifaddr ${libvirt_domain.quickstart_node.name} | awk '/ipv4/ {print $4}' | cut -d'/' -f1)
        if [ -n "$IP" ]; then
          echo -n "$IP" > "${path.module}/.workload_node_ip"
          exit 0
        fi
        sleep 3
      done
      echo "Timed out waiting for DHCP lease" >&2
      exit 1
    EOT
  }
}

data "local_file" "quickstart_node_ip" {
  depends_on = [null_resource.wait_quickstart_ip]
  filename   = "${path.module}/.workload_node_ip"
}

locals {
  workload_node_ip = trimspace(data.local_file.quickstart_node_ip.content)
}

resource "null_resource" "wait_quickstart_node" {
  triggers = {
    domain_id = libvirt_domain.quickstart_node.id
    ip        = local.workload_node_ip
  }

  provisioner "remote-exec" {
    inline = [
      "echo 'Waiting for cloud-init to complete...'",
      "cloud-init status --wait > /dev/null",
      "echo 'Completed cloud-init!'",
    ]

    connection {
      type        = "ssh"
      host        = local.workload_node_ip
      user        = local.node_username
      private_key = tls_private_key.global_key.private_key_pem
    }
  }
}
