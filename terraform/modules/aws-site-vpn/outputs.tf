output "vpn_connection_id" {
  description = "VPN connection ID."
  value       = aws_vpn_connection.this.id
}

output "tunnel_endpoints" {
  description = "AWS outside IPs to configure on the on-prem edge router."
  value = [
    aws_vpn_connection.this.tunnel1_address,
    aws_vpn_connection.this.tunnel2_address,
  ]
}

output "tunnel_preshared_keys" {
  description = "Tunnel PSKs (store in the network team's vault, not in tickets)."
  value = [
    aws_vpn_connection.this.tunnel1_preshared_key,
    aws_vpn_connection.this.tunnel2_preshared_key,
  ]
  sensitive = true
}
