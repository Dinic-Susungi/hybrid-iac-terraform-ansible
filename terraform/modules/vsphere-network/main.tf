# One distributed port group per tier VLAN. Security policy is locked down on
# every group: no promiscuous mode, no forged transmits, no MAC changes
# (VMware vSphere Security Configuration Guide / STIG ESXi network rules).

resource "vsphere_distributed_port_group" "this" {
  for_each = var.port_groups

  name                            = each.value.name
  distributed_virtual_switch_uuid = var.dvs_uuid
  vlan_id                         = each.value.vlan_id
  number_of_ports                 = each.value.ports
  auto_expand                     = true

  allow_promiscuous      = false
  allow_forged_transmits = false
  allow_mac_changes      = false

  # Fail over between the two uplinks; detect upstream switch failures by link state
  active_uplinks  = var.active_uplinks
  standby_uplinks = var.standby_uplinks
  teaming_policy  = "loadbalance_srcid"
  notify_switches = true
  failback        = true

  description = "${each.key} tier - VLAN ${each.value.vlan_id} - ${each.value.cidr} (managed by Terraform)"
}
