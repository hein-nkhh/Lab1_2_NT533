# -----------------------------------------------------------------------------
# 1. Network & Router
# -----------------------------------------------------------------------------

data "openstack_networking_network_v2" "public_net" {
  name     = var.external_network_name
  external = true
}

resource "openstack_networking_network_v2" "local" {
  name           = "${var.group_name}_local"
  admin_state_up = "true"
}

resource "openstack_networking_subnet_v2" "subnet_local" {
  name            = "${var.group_name}_local_subnet"
  network_id      = openstack_networking_network_v2.local.id
  cidr            = "10.10.10.0/24"
  ip_version      = 4
  dns_nameservers = ["8.8.8.8", "8.8.4.4"]
}

resource "openstack_networking_router_v2" "router_1" {
  name                = "${var.group_name}_R"
  admin_state_up      = true
  external_network_id = data.openstack_networking_network_v2.public_net.id
}

# Nối Router vào Subnet Local
resource "openstack_networking_router_interface_v2" "router_int_local" {
  router_id = openstack_networking_router_v2.router_1.id
  subnet_id = openstack_networking_subnet_v2.subnet_local.id
}

# -----------------------------------------------------------------------------
# 2. Internal Networks (Mạng nội bộ)
# -----------------------------------------------------------------------------
resource "openstack_networking_network_v2" "net" {
  count          = 3
  name           = "${var.group_name}_net0${count.index + 1}"
  admin_state_up = "true"
}

resource "openstack_networking_subnet_v2" "subnet_net" {
  count      = 3
  name       = "${var.group_name}_subnet0${count.index + 1}"
  network_id = openstack_networking_network_v2.net[count.index].id
  cidr       = "192.168.${count.index + 1}.0/24"
  ip_version = 4
  no_gateway = true 
}

# -----------------------------------------------------------------------------
# 3. Security Group & Keypair
# -----------------------------------------------------------------------------
resource "tls_private_key" "pk" {
  algorithm = "RSA"
  rsa_bits  = 4096
}

resource "openstack_compute_keypair_v2" "key" {
  name       = var.group_name
  public_key = tls_private_key.pk.public_key_openssh
}

resource "local_file" "ssh_key" {
  filename        = "${path.module}/Keypair/${var.group_name}_1.pem"
  content         = tls_private_key.pk.private_key_pem
  file_permission = "0600"
}

resource "openstack_networking_secgroup_v2" "secgroup" {
  name        = "${var.group_name}_allow_all"
  description = "Allow SSH, ICMP"
}

resource "openstack_networking_secgroup_rule_v2" "rule_ssh" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "tcp"
  port_range_min    = 22
  port_range_max    = 22
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.secgroup.id
}

resource "openstack_networking_secgroup_rule_v2" "rule_icmp" {
  direction         = "ingress"
  ethertype         = "IPv4"
  protocol          = "icmp"
  remote_ip_prefix  = "0.0.0.0/0"
  security_group_id = openstack_networking_secgroup_v2.secgroup.id
}

# -----------------------------------------------------------------------------
# 4. Instances
# -----------------------------------------------------------------------------

# --- PC0 (Router Node) ---
resource "openstack_networking_port_v2" "port_pc0_local" {
  name               = "pc0_local"
  network_id         = openstack_networking_network_v2.local.id
  security_group_ids = [openstack_networking_secgroup_v2.secgroup.id]
  
  # FIX LỖI 400: Buộc phải có IP cố định
  fixed_ip {
    subnet_id = openstack_networking_subnet_v2.subnet_local.id
  }
  
}

resource "openstack_networking_port_v2" "port_pc0_internal" {
  count                 = 3
  name                  = "pc0_net0${count.index + 1}"
  network_id            = openstack_networking_network_v2.net[count.index].id
  port_security_enabled = false
  
  # FIX LỖI 400: Buộc phải có IP cố định cho các port này
  fixed_ip {
    subnet_id = openstack_networking_subnet_v2.subnet_net[count.index].id
  }
}

resource "openstack_compute_instance_v2" "pc0" {
  name            = "${var.group_name}_pc0"
  image_name      = var.image_name
  flavor_name     = var.flavor_name
  key_pair        = openstack_compute_keypair_v2.key.name

  network { port = openstack_networking_port_v2.port_pc0_local.id }

  dynamic "network" {
    for_each = openstack_networking_port_v2.port_pc0_internal
    content {
      port = network.value.id
    }
  }

  user_data = <<-EOF
    #!/bin/bash
    # 1. Bật IP Forwarding
    sysctl -w net.ipv4.ip_forward=1
    echo "net.ipv4.ip_forward=1" >> /etc/sysctl.conf

    iptables -F
    iptables -X
    iptables -t nat -F
    iptables -t nat -X
    iptables -P INPUT ACCEPT
    iptables -P FORWARD ACCEPT
    iptables -P OUTPUT ACCEPT

    service iptables save

    # 2. Cấu hình DNS để tải gói tin
    echo "nameserver 8.8.8.8" > /etc/resolv.conf

    # 3. Tạo file cấu hình mạng cho các card phụ (eth1, eth2, eth3)
    # eth1 -> net01 (192.168.1.5)
    cat <<EOT > /etc/sysconfig/network-scripts/ifcfg-eth1
    DEVICE=eth1
    BOOTPROTO=static
    ONBOOT=yes
    TYPE=Ethernet
    IPADDR=192.168.1.5
    NETMASK=255.255.255.0
    EOT

    # eth2 -> net02 (192.168.2.5)
    cat <<EOT > /etc/sysconfig/network-scripts/ifcfg-eth2
    DEVICE=eth2
    BOOTPROTO=static
    ONBOOT=yes
    TYPE=Ethernet
    IPADDR=192.168.2.5
    NETMASK=255.255.255.0
    EOT

    # eth3 -> net03 (192.168.3.5)
    cat <<EOT > /etc/sysconfig/network-scripts/ifcfg-eth3
    DEVICE=eth3
    BOOTPROTO=static
    ONBOOT=yes
    TYPE=Ethernet
    IPADDR=192.168.3.5
    NETMASK=255.255.255.0
    EOT

    # Khởi động lại mạng để nhận IP mới
    systemctl restart network

    # 4. Sửa lỗi Mirror CentOS 7 EOL và cài Quagga
    sed -i s/mirror.centos.org/vault.centos.org/g /etc/yum.repos.d/*.repo
    sed -i s/^#.*baseurl=http/baseurl=http/g /etc/yum.repos.d/*.repo
    sed -i s/^mirrorlist=http/#mirrorlist=http/g /etc/yum.repos.d/*.repo
    yum install -y quagga

    # 5. Cấu hình Quagga (Zebra & RIP)
    touch /etc/quagga/zebra.conf
    cat <<EOT > /etc/quagga/ripd.conf
    router rip
      version 2
      network eth1
      network eth2
      network eth3
    EOT

    # Chạy dịch vụ
    systemctl start zebra
    systemctl start ripd
    systemctl enable zebra
    systemctl enable ripd
    
    # Đặt password console
    echo "centos:123456" | chpasswd
  EOF
}

# --- PC1, PC2, PC3 ---
resource "openstack_networking_port_v2" "port_pcs_local" {
  count              = 3
  name               = "port_pc${count.index + 1}_local"
  network_id         = openstack_networking_network_v2.local.id
  security_group_ids = [openstack_networking_secgroup_v2.secgroup.id]

  fixed_ip {
    subnet_id = openstack_networking_subnet_v2.subnet_local.id
  }
}

resource "openstack_networking_port_v2" "port_pcs_internal" {
  count                 = 3
  name                  = "port_pc${count.index + 1}_internal"
  network_id            = openstack_networking_network_v2.net[count.index].id
  port_security_enabled = false # QUAN TRỌNG NHẤT LÀ DÒNG NÀY

  fixed_ip {
    subnet_id = openstack_networking_subnet_v2.subnet_net[count.index].id
    ip_address = "192.168.${count.index + 1}.6"
  }
}

resource "openstack_compute_instance_v2" "pcs" {
  count           = 3
  name            = "${var.group_name}_pc${count.index + 1}"
  image_name      = var.image_name
  flavor_name     = var.flavor_name
  key_pair        = openstack_compute_keypair_v2.key.name
  
  network { port = openstack_networking_port_v2.port_pcs_local[count.index].id }
  network { port = openstack_networking_port_v2.port_pcs_internal[count.index].id }

  user_data = <<-EOF
    #!/bin/bash
    echo "nameserver 8.8.8.8" > /etc/resolv.conf

    # Terraform sẽ thay thế ${count.index + 1} trước khi gửi script vào máy ảo
    cat <<EOT > /etc/sysconfig/network-scripts/ifcfg-eth1
    DEVICE=eth1
    BOOTPROTO=static
    ONBOOT=yes
    TYPE=Ethernet
    IPADDR=192.168.${count.index + 1}.6
    NETMASK=255.255.255.0
    EOT

    systemctl restart network

    # Sửa Mirror và cài Quagga
    sed -i s/mirror.centos.org/vault.centos.org/g /etc/yum.repos.d/*.repo
    sed -i s/^#.*baseurl=http/baseurl=http/g /etc/yum.repos.d/*.repo
    sed -i s/^mirrorlist=http/#mirrorlist=http/g /etc/yum.repos.d/*.repo
    yum install -y quagga

    # Cấu hình Quagga
    touch /etc/quagga/zebra.conf
    echo "password centos" > /etc/quagga/zebra.conf
    
    cat <<EOT > /etc/quagga/ripd.conf
    router rip
      version 2
      network eth1
    EOT

    systemctl start zebra
    systemctl start ripd
    echo "centos:123456" | chpasswd
  EOF
  
}

# -----------------------------------------------------------------------------
# 5. Floating IP
# -----------------------------------------------------------------------------

resource "openstack_networking_floatingip_v2" "fip_pc0" {
  pool    = data.openstack_networking_network_v2.public_net.name
  port_id = openstack_networking_port_v2.port_pc0_local.id
  
  # FIX LỖI 404: Phải chờ Router nối xong vào Subnet mới được xin IP
  depends_on = [openstack_networking_router_interface_v2.router_int_local]
}

resource "openstack_networking_floatingip_v2" "fip_pcs" {
  count   = 3
  pool    = data.openstack_networking_network_v2.public_net.name
  port_id = openstack_networking_port_v2.port_pcs_local[count.index].id
  
  # FIX LỖI 404: Phải chờ Router nối xong
  depends_on = [openstack_networking_router_interface_v2.router_int_local]
}