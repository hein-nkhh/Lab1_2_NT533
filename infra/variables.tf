variable "openstack_auth_url" {
  default = "https://cloud-identity.uitiot.vn/v3/"
}

variable "openstack_project_name" {
  default = "NT533.P21"
}

variable "openstack_username" {
  description = "MSSV của bạn"
  default     = "22520474"
}

# KHÔNG set default password ở đây để bảo mật.
# Khi chạy 'terraform apply', nó sẽ hỏi, hoặc bạn set biến môi trường TF_VAR_openstack_password
variable "openstack_password" {
  description = "Password OpenStack"
  sensitive   = true
}

variable "group_name" {
  default = "nhom13"
}

variable "image_name" {
  default = "CentOS 7"
}

variable "flavor_name" {
  default = "d20.s1"
}

variable "external_network_name" {
  description = "Tên mạng Public của trường (thường là admin_floating_net hoặc public)"
  default     = "Public_Net" # Cần check lại tên chính xác trên Dashboard
}