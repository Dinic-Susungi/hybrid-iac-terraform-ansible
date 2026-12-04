variable "dvs_uuid" {
  description = "UUID of the existing vSphere Distributed Switch."
  type        = string
}

variable "port_groups" {
  description = "Port groups keyed by tier name."
  type = map(object({
    name    = string
    vlan_id = number
    cidr    = string
    ports   = optional(number, 16)
  }))

  validation {
    condition     = alltrue([for pg in values(var.port_groups) : pg.vlan_id >= 1 && pg.vlan_id <= 4094])
    error_message = "vlan_id must be between 1 and 4094."
  }

  validation {
    condition     = alltrue([for pg in values(var.port_groups) : can(cidrhost(pg.cidr, 0))])
    error_message = "Each cidr must be a valid IPv4 CIDR block."
  }
}

variable "active_uplinks" {
  description = "Active uplink names on the DVS."
  type        = list(string)
  default     = ["uplink1"]
}

variable "standby_uplinks" {
  description = "Standby uplink names on the DVS."
  type        = list(string)
  default     = ["uplink2"]
}
