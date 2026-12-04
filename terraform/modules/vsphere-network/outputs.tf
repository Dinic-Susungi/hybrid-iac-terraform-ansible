output "port_group_ids" {
  description = "Port group managed object IDs keyed by tier."
  value       = { for k, pg in vsphere_distributed_port_group.this : k => pg.id }
}

output "port_groups" {
  description = "Port group details keyed by tier (name, VLAN, CIDR)."
  value = {
    for k, pg in var.port_groups : k => {
      id      = vsphere_distributed_port_group.this[k].id
      name    = pg.name
      vlan_id = pg.vlan_id
      cidr    = pg.cidr
    }
  }
}
