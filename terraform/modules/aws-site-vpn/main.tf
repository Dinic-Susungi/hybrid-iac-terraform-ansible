# IPsec site-to-site VPN from the AWS DR VPC back to the on-prem edge router.
# Static routing (no BGP) keeps the lab router config simple; AWS still
# provisions two tunnels in different AZs for redundancy.

resource "aws_vpn_gateway" "this" {
  vpc_id          = var.vpc_id
  amazon_side_asn = var.amazon_side_asn

  tags = merge(var.tags, { Name = "${var.name}-vgw" })
}

resource "aws_customer_gateway" "onprem" {
  bgp_asn    = var.onprem_bgp_asn
  ip_address = var.onprem_public_ip
  type       = "ipsec.1"

  tags = merge(var.tags, { Name = "${var.name}-onprem-edge" })
}

resource "aws_vpn_connection" "this" {
  vpn_gateway_id      = aws_vpn_gateway.this.id
  customer_gateway_id = aws_customer_gateway.onprem.id
  type                = "ipsec.1"
  static_routes_only  = true

  tunnel1_ike_versions                 = ["ikev2"]
  tunnel1_phase1_encryption_algorithms = ["AES256-GCM-16"]
  tunnel1_phase1_integrity_algorithms  = ["SHA2-384"]
  tunnel1_phase1_dh_group_numbers      = [20]
  tunnel1_phase2_encryption_algorithms = ["AES256-GCM-16"]
  tunnel1_phase2_integrity_algorithms  = ["SHA2-384"]
  tunnel1_phase2_dh_group_numbers      = [20]

  tunnel2_ike_versions                 = ["ikev2"]
  tunnel2_phase1_encryption_algorithms = ["AES256-GCM-16"]
  tunnel2_phase1_integrity_algorithms  = ["SHA2-384"]
  tunnel2_phase1_dh_group_numbers      = [20]
  tunnel2_phase2_encryption_algorithms = ["AES256-GCM-16"]
  tunnel2_phase2_integrity_algorithms  = ["SHA2-384"]
  tunnel2_phase2_dh_group_numbers      = [20]

  tags = merge(var.tags, { Name = "${var.name}-vpn" })
}

resource "aws_vpn_connection_route" "onprem" {
  for_each = toset(var.onprem_cidrs)

  vpn_connection_id      = aws_vpn_connection.this.id
  destination_cidr_block = each.value
}

# Keyed by index: route table IDs may be unknown at plan time, the count is not.
resource "aws_vpn_gateway_route_propagation" "private" {
  for_each = { for i in range(length(var.route_table_ids)) : tostring(i) => i }

  vpn_gateway_id = aws_vpn_gateway.this.id
  route_table_id = var.route_table_ids[each.value]
}
