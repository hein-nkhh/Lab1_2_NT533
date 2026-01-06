output "ssh_commands" {
  value = {
    pc0 = "ssh -i Keypair/${var.group_name}.pem centos@${openstack_networking_floatingip_v2.fip_pc0.address}"
    pc1 = "ssh -i Keypair/${var.group_name}.pem centos@${openstack_networking_floatingip_v2.fip_pcs[0].address}"
    pc2 = "ssh -i Keypair/${var.group_name}.pem centos@${openstack_networking_floatingip_v2.fip_pcs[1].address}"
    pc3 = "ssh -i Keypair/${var.group_name}.pem centos@${openstack_networking_floatingip_v2.fip_pcs[2].address}"
  }
}

output "debug_info" {
  value = "Nếu IP là 10.x.x.x, bạn BẮT BUỘC phải dùng VPN của trường hoặc ngồi tại phòng Lab mới ping được."
}