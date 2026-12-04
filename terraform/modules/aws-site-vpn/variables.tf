variable "name" {
  description = "Name prefix."
  type        = string
}

variable "vpc_id" {
  description = "VPC to attach the virtual private gateway to."
  type        = string
}

variable "route_table_ids" {
  description = "Route tables that receive propagated on-prem routes."
  type        = list(string)
}

variable "onprem_public_ip" {
  description = "Public IPv4 address of the on-prem VPN edge."
  type        = string

  validation {
    condition     = can(cidrhost("${var.onprem_public_ip}/32", 0))
    error_message = "onprem_public_ip must be an IPv4 address."
  }
}

variable "onprem_cidrs" {
  description = "On-prem networks reachable through the tunnel."
  type        = list(string)
}

variable "onprem_bgp_asn" {
  description = "Customer gateway ASN (required by AWS even with static routing)."
  type        = number
  default     = 65010
}

variable "amazon_side_asn" {
  description = "Private ASN for the AWS side."
  type        = number
  default     = 64512
}

variable "tags" {
  description = "Tags applied to every resource."
  type        = map(string)
  default     = {}
}
