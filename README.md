# hybrid-iac-terraform-ansible

[![ci](https://github.com/Dinic-Susungi/hybrid-iac-terraform-ansible/actions/workflows/ci.yml/badge.svg)](https://github.com/Dinic-Susungi/hybrid-iac-terraform-ansible/actions/workflows/ci.yml)
![Terraform](https://img.shields.io/badge/Terraform-1.10%2B-7B42BC?logo=terraform)
![vSphere](https://img.shields.io/badge/VMware-vSphere%208-607078?logo=vmware)
![AWS](https://img.shields.io/badge/AWS-DR%20site-FF9900?logo=amazonwebservices)
![RHEL 9](https://img.shields.io/badge/RHEL-9.x-EE0000?logo=redhat)

Infrastructure as code for a **hybrid RHEL 9 platform**. An on-prem VMware vSphere
site and an AWS disaster-recovery site are provisioned with **Terraform**, then
configured with **Ansible**. Terraform writes the inventory Ansible reads, so there are
no hand-maintained host lists.

| Layer | On-prem (vSphere 8) | DR (AWS) |
|-------|---------------------|----------|
| **Network** | 3 distributed port groups (web / app / storage VLANs) with promiscuous mode, forged transmits and MAC changes all set to Reject, and active/standby uplinks | 2-AZ VPC with public / app / data subnets, a NAT gateway, VPC flow logs (KMS-encrypted) and the default SG stripped. IKEv2 site-to-site VPN back to on-prem |
| **Compute** | Clones of the STIG-hardened `rhel9-stig-template`, with static IPs via guest customization, DRS anti-affinity per tier, VMX hardening settings and vSphere tags | RHEL 9 (Red Hat AMI) with IMDSv2 required, SSM instead of public SSH and fixed private IPs |
| **Storage** | Thin VMDKs on a VM Encryption storage policy, LVM on the guest, and **LVM RAID1** across two disks for the NFS export | Encrypted gp3 EBS (customer-managed KMS key) with LVM on the guest, plus **EFS** for shared data |
| **Shared files** | NFSv4.2-only server (`nfs01`, v3/rpcbind masked) on a dedicated storage VLAN | EFS (NFSv4.1) mounted with the options AWS recommends |
| **Config** | Ansible roles `rhel_base`, `lvm_storage`, `nfs_server` and `nfs_client`. The same roles run at both sites | |

---

## Architecture

```mermaid
flowchart LR
    subgraph ONPREM["On-prem · vSphere 8 · 10.40.0.0/16"]
        direction TB
        tpl[("rhel9-stig-template<br/>(Kickstart, STIG)")]
        subgraph PGWEB["PG-WEB-430 · 10.40.30.0/24"]
            web01["web01"] & web02["web02"]
        end
        subgraph PGAPP["PG-APP-431 · 10.40.31.0/24"]
            app01["app01<br/>vg_app"] & app02["app02<br/>vg_app"]
        end
        subgraph PGSTOR["PG-STOR-432 · 10.40.32.0/24"]
            nfs01["nfs01<br/>vg_nfs · LVM RAID1<br/>NFSv4.2 only"]
        end
        tpl -.clone.-> web01 & app01 & nfs01
        app01 & app02 -->|"nfs4 :2049<br/>storage NIC"| nfs01
        edge["Edge router<br/>198.51.100.10"]
    end

    subgraph AWS["AWS DR · us-east-1 · 10.60.0.0/16"]
        direction TB
        subgraph PRIV["App subnets (2 AZ)"]
            dr1["drapp01<br/>EBS gp3 + LVM"] & dr2["drapp02<br/>EBS gp3 + LVM"]
        end
        subgraph DATA["Data subnets (2 AZ)"]
            efs[("EFS · NFSv4.1<br/>KMS encrypted")]
        end
        vgw["Virtual private gateway"]
        dr1 & dr2 -->|":2049 SG-to-SG"| efs
    end

    edge <==>|"IPsec IKEv2 · AES-256-GCM<br/>2 tunnels"| vgw
    web01 & web02 -.->|":8080 over VPN<br/>(DR failover)"| dr1 & dr2

    subgraph TF["Terraform"]
        envon["envs/onprem-lab"] --> invon[["ansible/inventories/onprem-lab/hosts.yml"]]
        envaws["envs/aws-dr"] --> invaws[["ansible/inventories/aws-dr/hosts.yml"]]
    end
    invon & invaws --> ansible["ansible-playbook site.yml<br/>rhel_base → lvm_storage → nfs_server/client → validate"]
```

### How Terraform and Ansible connect

Each environment renders its own inventory with `yamlencode()` from module outputs.
Hosts are grouped by tier, and each host carries:

- `ansible_host`: the IP on the first NIC.
- `data_disks`: device paths in the order Terraform attached the disks. On vSphere that
  is `/dev/sdb`, `/dev/sdc` and so on, because `enable_disk_uuid` is set. On AWS it is
  `/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_vol…`, which stays stable on Nitro
  instances.
- Site facts (`env_type`, `env_subnets`, the EFS DNS name), which the roles use to pick
  between on-prem and AWS behaviour.

The `lvm_storage` role then builds volume groups from `pvs: "{{ data_disks }}"`, so
adding a disk in Terraform and re-running Ansible is enough to grow storage.

---

## Repository layout

```
.
├── terraform/
│   ├── modules/
│   │   ├── vsphere-network/   # DVS port groups, locked-down security policy, uplink teaming
│   │   ├── vsphere-vm/        # template clone, guest customization, data disks, VMX hardening
│   │   ├── aws-network/       # VPC, 3 subnet tiers x 2 AZs, NAT, flow logs, default-deny SG
│   │   ├── aws-site-vpn/      # VGW, customer gateway, IKEv2/AES-GCM tunnels, route propagation
│   │   └── aws-instance/      # RHEL 9 EC2, IMDSv2, encrypted gp3 root + data, stable NVMe paths
│   └── envs/
│       ├── onprem-lab/        # folder, tags, port groups, 5 VMs, DRS anti-affinity, inventory
│       └── aws-dr/            # KMS, network, VPN, SGs, SSM role, 2 app nodes, EFS, inventory
├── ansible/
│   ├── inventories/{example,onprem-lab,aws-dr}/   # group_vars committed, hosts.yml generated
│   ├── playbooks/{site,base,storage,nfs,validate}.yml
│   └── roles/{rhel_base,lvm_storage,nfs_server,nfs_client}/
├── tools/tf_fmt_check.py      # offline fmt approximation (CI runs real terraform fmt)
├── docs/{architecture.md, runbook.md, vcenter-permissions.md}
└── .github/workflows/ci.yml   # fmt, validate x2 envs, tflint (+aws ruleset), yamllint, ansible-lint, syntax
```

---

## Usage

```bash
make deps

# --- On-prem -----------------------------------------------------------------
cd terraform/envs/onprem-lab
cp terraform.tfvars.example terraform.tfvars        # sizing, IPs, VLANs
cp backend.hcl.example backend.hcl                  # S3 state bucket
export TF_VAR_vsphere_user='svc-terraform@vsphere.local' TF_VAR_vsphere_password='...'
cd -

make init  ENV=onprem-lab
make plan  ENV=onprem-lab
make apply ENV=onprem-lab          # also writes ansible/inventories/onprem-lab/hosts.yml
make configure ENV=onprem-lab      # rhel_base → LVM (RAID1 on nfs01) → NFS server/clients → validate

# --- AWS DR ------------------------------------------------------------------
export AWS_PROFILE=lab-dr
make init plan apply configure ENV=aws-dr
terraform -chdir=terraform/envs/aws-dr output vpn_tunnel_endpoints   # configure the edge router
```

Day-2 operations (growing a filesystem, adding a node, replacing a failed RAID leg,
testing DR) are in [`docs/runbook.md`](docs/runbook.md).

---

## Security notes

- **No secrets in state or tfvars.** vCenter credentials come from `TF_VAR_*`, AWS
  credentials from a profile or SSO, and guest secrets from Ansible Vault. The VPN PSKs
  are a `sensitive` output.
- **State**: S3 backend with `encrypt = true` and native S3 locking (`use_lockfile`).
- **Least privilege**: the vCenter role used by Terraform is in
  [`docs/vcenter-permissions.md`](docs/vcenter-permissions.md). EC2 instances only get
  `AmazonSSMManagedInstanceCore`.
- **STIG interplay**: the on-prem guests come from the
  [`rhel9-stig-openscap-pipeline`](https://github.com/Dinic-Susungi/rhel9-stig-openscap-pipeline)
  template. That STIG profile includes `package_nfs-utils_removed`, so NFS hosts need a
  documented waiver through that repo's waiver process.
  [`docs/architecture.md`](docs/architecture.md#stig-considerations) has the details.

---

## License

MIT © 2026 Dominique Susungi
