# Zero Trust Azure Lab

A small Azure environment, defined in Terraform, where no connection is trusted by default.

**Status: phase 1 of 6.** This phase builds the segmented network. No workload, identity or monitoring controls exist yet.

## Architecture

```mermaid
flowchart LR
  internet((Internet))
  subgraph hub["Hub: 10.10.0.0/16"]
    mgmt["Management<br/>10.10.1.0/24"]
  end
  subgraph app["App: 10.20.0.0/16"]
    web["App tier<br/>10.20.1.0/24"]
  end
  subgraph data["Data: 10.30.0.0/16"]
    db["Data tier<br/>10.30.1.0/24"]
  end
  mgmt -->|TCP 443| web
  web -->|TCP 1433| db
  internet -. denied .-x web
  mgmt -. no network path .-x db
```

| From | To | Allowed |
|---|---|---|
| Management | App | TCP 443 |
| App | Data | TCP 1433 |
| Management | Data | Nothing: the networks are not peered |
| Internet | Any tier | Nothing |
| Any tier | Internet | Nothing |

Resources inside the same subnet also cannot reach each other. Azure's own platform services, such as its built-in DNS, are exempt from security groups.

## Design decisions

- **Deny rules cannot be turned off.** The `segment` module adds a deny-all rule in both directions. Callers can only add specific allow rules. Azure's built-in rules would otherwise allow all traffic between peered networks.
- **Each connection is checked twice**, outbound at the source and inbound at the destination. One wrong rule is not enough to open a path.
- **All allowed traffic is defined in one place**, `local.flows` in `infra/main.tf`, so a reviewer can read the whole policy at once.
- **App and data are peered directly.** A textbook hub-and-spoke design sends this traffic through a firewall in the hub. Azure Firewall costs too much for a personal lab, so security groups do the filtering. The tradeoff is no central traffic inspection.
- **Private endpoints obey security groups.** Azure skips them by default, which would leave a gap when the database arrives in phase 2.

## ˚˖𓍢ִ໋❀ Threat model ˚˖𓍢ִ໋❀

| Threat | Control in this phase | Not covered yet |
|---|---|---|
| A compromised app server moves to other systems | It can only open the database port | Abuse of that database connection |
| Stolen data is sent out | No outbound internet access from any tier | Exfiltration through an allowed connection, or hidden in DNS lookups |
| A database is exposed by accident | No inbound path from the internet to the subnet | Public endpoints on Azure services (phase 2) |
| An admin account is stolen | None: network rules do not limit Azure admins | Conditional Access and PIM (phase 3) |

## Standards

| Control | NIST SP 800-207 | DoD Zero Trust pillar |
|---|---|---|
| Separate networks with default deny | Micro-segmentation (section 3.1.2) | Network and Environment |
| Infrastructure defined and tested as code | Supporting practice | Automation and Orchestration |

This is a learning project that borrows these ideas. It is not a compliance claim.

## Run it (˶ˆᗜˆ˵)

You need Terraform 1.7 or later. Deploying also needs the Azure CLI and a **personal** Azure subscription.

Test the policy without an Azure account:

```bash
cd infra
terraform init
terraform test
```

Deploy:

```bash
az login
az account show   # confirm this is your personal subscription
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)

terraform plan -out lab.tfplan
terraform apply lab.tfplan
```

Remove everything:

```bash
terraform destroy
```

Commit the `.terraform.lock.hcl` file that `terraform init` creates. It pins the provider version.

## Cost

Virtual networks, subnets and security groups are free. Peering is charged per GB of traffic, and nothing in this phase sends any. Set a budget alert before phase 2.

## Roadmap

1. **Segmented network** (this phase)
2. Workload: web app, database, private endpoints, managed identity, Key Vault
3. Identity: Conditional Access and just-in-time admin access
4. Monitoring: Log Analytics, Sentinel and alerts
5. Proof: scripts that attempt forbidden connections and record the failures
6. CI: automated tests and security scanning on every pull request
