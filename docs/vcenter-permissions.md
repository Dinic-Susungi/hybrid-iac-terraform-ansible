# vCenter role for Terraform (least privilege)

Create a role named `Terraform-Provisioner` and assign it to `svc-terraform@vsphere.local`.
Grant it on the objects Terraform manages, not at the vCenter root.

| Object | Propagate | Privileges |
|--------|-----------|------------|
| Datacenter `DC-LAB` | no | *Read-only* (needed to resolve the data sources) |
| Cluster `CL-LAB-01` | yes | Resource › Assign virtual machine to resource pool. Host › Inventory › Modify cluster (DRS rules) |
| Datastore `DS-VSAN-01` | no | Datastore › Allocate space, Browse datastore, Low level file operations |
| DVS `DVS-LAB-01` | yes | dvPort group › Create, Delete, Modify. Network › Assign network |
| VM folder `Linux/onprem-lab` | yes | Virtual machine › (Edit inventory, Interaction, Configuration, Provisioning › Clone template / Customize guest / Deploy template, Snapshot management) |
| Template `rhel9-stig-template` | no | Virtual machine › Provisioning › Clone template, Read customization specifications |
| Root (no propagate) | no | Tagging › Create/Delete/Assign tag and category. Profile-driven storage › View. Cryptographic operations › Encrypt new, Clone (needed for the VM Encryption storage policy) |

Notes:

- *Cryptographic operations* is the one privilege that tends to be missed. Without it,
  clones that use the VM Encryption policy fail with `NoPermission`, and the error does
  not say which privilege is missing.
- Keep the role out of *Host › Configuration* entirely. Terraform never touches ESXi
  host settings in this repo.
