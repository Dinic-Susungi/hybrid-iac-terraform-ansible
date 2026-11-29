# Runbook: day-2 operations

## Grow an application filesystem (online)

1. Raise `size` for the LV in `group_vars/app_nodes.yml`, for example `lv_app: 20g → 30g`.
2. Run `make configure ENV=onprem-lab`. `lvol` grows the LV and `resizefs: true` grows XFS online.
3. If the VG is full, add a disk first. Append `{ size_gb = 40 }` to the VM's
   `data_disks` in `terraform.tfvars`, then `make plan apply`. The regenerated inventory
   lists the new device, and `lvg` with `pvresize` adds it to the VG.

```bash
# verify
ansible app_nodes -i ansible/inventories/onprem-lab/hosts.yml -b -m command -a "lvs -o lv_name,lv_size,devices vg_app"
```

> Shrinking is never automated (`shrink: false`). XFS can't be shrunk at all.

## Replace a failed RAID1 leg on nfs01

```bash
lvs -a -o name,segtype,devices,lv_health_status vg_nfs       # health shows "partial" / "refresh needed"
# 1. In vCenter (or Terraform): attach a replacement disk -> appears as /dev/sdd
pvcreate /dev/sdd && vgextend vg_nfs /dev/sdd
lvconvert --repair vg_nfs/lv_shared /dev/sdd                  # rebuild onto the new PV
watch lvs -o name,sync_percent vg_nfs                          # wait for 100.00
vgreduce --removemissing vg_nfs
```

Then update `data_disks` in Terraform so the code matches the VM again.

## Add an app node

1. Add `app03` to `vms` in `terraform.tfvars` and run `make plan apply`. The DRS rule
   picks up the new VM automatically.
2. Run `make configure ENV=onprem-lab`. The playbooks are idempotent, so existing nodes
   report `ok`.

## DR test (AWS)

| Step | Command / action | Expected |
|------|------------------|----------|
| 1 | `terraform -chdir=terraform/envs/aws-dr output vpn_tunnel_endpoints` | 2 tunnel IPs, both configured on the edge |
| 2 | `ansible dr_app_nodes -i ansible/inventories/aws-dr/hosts.yml -m ping` | pong over the VPN |
| 3 | `make validate ENV=aws-dr` | LVM mounts and EFS `vers=4.1` |
| 4 | From web01: `curl -s http://10.60.10.31:8080/app/health.jsp` | `OK drapp01` (after the app roles are applied) |
| 5 | Drop one tunnel on the edge router | Traffic continues on the second tunnel |

## Rebuild a VM from scratch

```bash
terraform -chdir=terraform/envs/onprem-lab apply -replace='module.vm["web02"].vsphere_virtual_machine.this'
make configure ENV=onprem-lab
```

## Tear down

```bash
make destroy ENV=aws-dr        # VPN, EFS, instances, VPC (KMS key enters its 30-day deletion window)
make destroy ENV=onprem-lab    # VMs, port groups, tags, folder, DRS rules
```
