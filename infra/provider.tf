terraform {
  required_providers {
    openstack = {
      source = "terraform-provider-openstack/openstack"
      version = "3.4.0"
    }
  }
}

provider "openstack" {
  auth_url    = var.openstack_auth_url
  user_name = var.openstack_username
  password = var.openstack_password
  tenant_name = var.openstack_project_name
  domain_name = "Default"
  region = "RegionOne"
}



