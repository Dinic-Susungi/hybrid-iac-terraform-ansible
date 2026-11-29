# Architecture

## Address plan

| Site | Network | CIDR | VLAN / Subnet | Purpose |
|------|---------|------|---------------|---------|
| On-prem | `PG-WEB-430` | 10.40.30.0/24 | VLAN 430 | Web tier |
| On-prem | `PG-APP-431` | 10.40.31.0/24 | VLAN 431 | App tier and NFS server management |
| On-prem | `PG-STOR-432` | 10.40.32.0/24 | VLAN 432 | NFS traffic only (second NIC on app nodes and nfs01), no default gateway |
| On-prem | mgmt | 10.40.99.0/24 | existing | Ansible controller, Nagios, bastion |
| AWS | public | 10.60.0.0/24, 10.60.1.0/24 | 2 AZ | NAT gateway only |
| AWS | app | 10.60.10.0/24, 10.60.11.0/24 | 2 AZ | DR app nodes (.31 in each AZ) |
| AWS | data | 10.60.20.0/24, 10.60.21.0/24 | 2 AZ | EFS mount targets |

The AWS CIDR `10.60.0.0/16` is chosen so it can never overlap the on-prem `10.40.0.0/16`.
Both are routed across the VPN.

## Compute

| Host | vCPU | RAM | Disks | NICs | Anti-affinity |
|------|-----:|----:|-------|------|---------------|
| web01/02 | 2 | 4 GB | 50 GB OS | web | `onprem-lab-web-separate` |
| app01/02 | 2 | 8 GB | 50 GB OS + 40 GB data | app, storage | `onprem-lab-app-separate` |
| nfs01 | 4 | 8 GB | 50 GB OS + 2 × 200 GB data | app, storage | — |
| drapp01/02 | m7i.large | 8 GB | 40 GB gp3 root + 40 GB gp3 data | app subnet (one per AZ) | AZ spread |

Anti-affinity rules are DRS "should" rules (`mandatory = false`). That way a
maintenance-mode host evacuation still succeeds.

## Storage design

### LVM layout (driven by `lvm_storage_volume_groups`)

| Host | VG | PVs | LV | Size | Type | Mount | Options |
|------|----|-----|----|-----:|------|-------|---------|
| nfs01 | `vg_nfs` | sdb, sdc | `lv_shared` | 150 GiB | **raid1** | `/srv/nfs/shared` | nodev,nosuid |
| app01/02, drapp01/02 | `vg_app` | sdb / NVMe | `lv_app` | 20 GiB | linear | `/srv/app` | nodev,nosuid |
| | | | `lv_applogs` | 10 GiB | linear | `/var/log/app` (`var_log_t`) | nodev,nosuid,noexec |

**Why LVM RAID1 on virtual disks?** Put the two VMDKs on **different datastores**
(override `datastore_id` per disk, or use separate storage policies) and RAID1 survives
the loss of a single datastore or LUN. On a single vSAN datastore it adds nothing,
because vSAN FTT already mirrors the data, so leave `raid1: false` there. The role
supports both.

Free extents are left in every VG on purpose, so `lvextend -r` can grow any
filesystem online.

### NFS

| Setting | Value | Why |
|---------|-------|-----|
| Versions | 4.1 and 4.2 only (`vers3=n`, `vers4.0=n`) | One TCP port (2049). No rpcbind, mountd or statd to open or harden |
| Masked units | `rpcbind.socket`, `rpcbind.service`, `rpc-statd.service` | Red Hat's documented NFSv4-only configuration |
| Export | `/srv/nfs/shared 10.40.32.0/24(rw,sync,root_squash,no_subtree_check,sec=sys)` | Only the storage VLAN can mount it, and root is squashed |
| Firewall | `storage-tier` zone, source 10.40.32.0/24, service `nfs` | Other networks fall through to `public`, where nfs is closed |
| Client options | `vers=4.2,proto=tcp,hard,timeo=600,retrans=2,nodev,nosuid,_netdev` | `hard` means application I/O blocks instead of getting corrupted if nfs01 restarts |
| EFS options | `nfsvers=4.1,rsize=1048576,wsize=1048576,hard,timeo=600,retrans=2,noresvport` | The options AWS documents for EFS. `noresvport` lets reconnects use a new source port |

## STIG considerations

On-prem guests are cloned from the template built by `rhel9-stig-openscap-pipeline`.
Some STIG rules conflict with this design:

| Rule | Conflict | Resolution |
|------|----------|------------|
| `package_nfs-utils_removed` | NFS server and clients need nfs-utils | Host-group waiver for `nfs_servers`, `app_nodes` and `dr_app_nodes`. Compensating controls: v4-only, source-bound firewall zone, root_squash, a storage VLAN with no gateway |
| `encrypt_partitions` | Already waived (W-001) | `storage_policy` = VM Encryption on-prem. KMS-encrypted EBS/EFS on AWS |
| `sudo_remove_nopasswd` | AWS AMIs ship `ec2-user` with NOPASSWD sudo | **Known gap / roadmap:** add a first-boot step that creates `ansible-svc` with password sudo and removes the cloud-init NOPASSWD entry, then run the STIG pipeline against `dr_app_nodes`. Until then, the DR nodes are reachable only over the VPN or SSM |

## Failure domains

| Failure | Impact | Mitigation |
|---------|--------|------------|
| One ESXi host | One VM per tier | DRS anti-affinity + vSphere HA restart |
| One datastore | nfs01 runs degraded | LVM RAID1 legs on separate datastores. Replace the leg (see runbook) |
| nfs01 | Shared mount hangs (`hard`) on app nodes | Planned: a second NFS server with DRBD, or move the share to the storage array's NAS |
| Whole on-prem site | — | DR app nodes in AWS with EFS. Web/LB tier failover is handled by GSLB or DNS (out of scope) |
| One AWS AZ | One DR app node | Nodes spread across AZs, with an EFS mount target in each AZ |
| One VPN tunnel | None | AWS provides two tunnels and the edge router runs both |
