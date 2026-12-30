# Zero Trust Azure Lab

A small Azure environment, defined in Terraform, where no connection is trusted by default.

**Status: phase 2 of 6.** The segmented network now runs a web app that reaches a database and a key vault over private connections, with no passwords. User sign-in and monitoring come in later phases. Automated tests pass, but this phase has not been deployed to Azure yet.

## Architecture

```mermaid
flowchart LR
  internet((Internet))
  subgraph hub["Hub: 10.10.0.0/16"]
    mgmt["Management<br/>10.10.1.0/24"]
  end
  subgraph app["App: 10.20.0.0/16"]
    front["Web app endpoint<br/>10.20.1.0/24"]
    runtime["Web app runtime<br/>10.20.2.0/24"]
  end
  subgraph data["Data: 10.30.0.0/16"]
    sql["Azure SQL"]
    vault["Key Vault"]
  end
  mgmt -->|TCP 443| front
  front --- runtime
  runtime -->|TCP 1433| sql
  runtime -->|TCP 443| vault
  internet -. denied .-x front
  mgmt -. no network path .-x data
```

| From | To | Allowed |
|---|---|---|
| Management | Web app endpoint | TCP 443 |
| Web app runtime | Azure SQL | TCP 1433 |
| Web app runtime | Key Vault | TCP 443 |
| Management | Data | Nothing: the networks are not peered |
| Internet | Any tier | Nothing |
| Any tier | Internet | Nothing |

The web app has two subnets because Azure requires separate ones for incoming and outgoing traffic. Azure's own platform services, such as its built-in DNS, are exempt from security groups.

The app itself is small on purpose. `GET /checks` reports whether it can reach the database and the vault, and `GET /health` reports whether it is running.

## Design decisions

- **Deny rules cannot be turned off.** The `segment` module adds a deny-all rule in both directions. Callers can only add specific allow rules. Azure's built-in rules would otherwise allow all traffic between peered networks.
- **Each connection is checked twice**, outbound at the source and inbound at the destination. One wrong rule is not enough to open a path.
- **All allowed traffic is defined in one place**, `local.flows` in `infra/main.tf`, so a reviewer can read the whole policy at once.
- **App and data are peered directly.** A textbook hub-and-spoke design sends this traffic through a firewall in the hub. Azure Firewall costs too much for a personal lab, so security groups do the filtering. The tradeoff is no central traffic inspection.
- **Private endpoints obey security groups.** Azure skips them by default, which would leave the database and vault unfiltered.
- **There are no passwords.** The app signs in to SQL and Key Vault with a managed identity. SQL logins and publishing passwords are turned off.
- **The app gets the least access that works.** It can read one table and read secrets. It cannot write to either.
- **The vault is empty.** Nothing in this phase needs a secret, so none is stored. The app only proves that it can reach the vault.
- **SQL uses the Proxy connection policy.** The faster Redirect policy needs ports 1433 to 65535 open.
- **Setup access is temporary and narrow.** Creating the database user and uploading the app need a way in, so `scripts/setup.sh` opens SQL and the web app to one IP address and closes them when it exits, even if the deployment stops partway. If closing fails, it says so and explains what to run. The vault never opens.

## ˚˖𓍢ִ໋❀ Threat model ˚˖𓍢ִ໋❀

| Threat | Control so far | Not covered yet |
|---|---|---|
| A compromised app moves to other systems | It can only reach SQL and the vault, with read access | Misuse of that read access |
| Stolen data is sent out | No outbound internet access from any tier | Data hidden in DNS lookups |
| The database or vault is exposed by accident | Public access is off, and tests fail if it is turned on | Changes made outside Terraform (phase 4) |
| A password or key leaks | There are none | Theft of a live token from the app |
| Someone abuses the setup opening | One IP address, plus an Entra sign-in for SQL and deployments | Others who share that IP can see the app itself |
| An admin account is stolen | None: network rules do not limit Azure admins | Conditional Access and PIM (phase 3) |

### Security scan

Checkov flags some settings that this lab leaves off on purpose:

- **Planned:** user sign-in (phase 3), SQL auditing and vulnerability assessment (phase 4).
- **Too costly for a lab:** zone redundancy, multiple instances and a production-grade plan.
- **Not needed here:** client certificates, SQL ledger and Azure Files storage.

## Standards

| Control | NIST SP 800-207 | DoD Zero Trust pillar |
|---|---|---|
| Separate networks with default deny | Micro-segmentation (section 3.1.2) | Network and Environment |
| Managed identity with least-privilege access | Per-session, least-privilege access (section 2.1) | User, Application and Workload |
| Private endpoints for data services | Protected communication regardless of location (section 2.1) | Data, Network and Environment |
| Infrastructure defined and tested as code | Supporting practice | Automation and Orchestration |

This is a learning project that borrows these ideas. It is not a compliance claim.

## Run it (˶ˆᗜˆ˵)

You need Terraform 1.7 or later. Test everything without an Azure account:

```bash
(cd infra && terraform init && terraform test)
(cd app && npm ci && npm test)
```

Deploying also needs a **personal** Azure subscription where you are an Owner, and these tools: Azure CLI, [sqlcmd (Go version)](https://github.com/microsoft/go-sqlcmd), Node.js 22, `curl` and `zip`. On Windows, use WSL.

Two limits can stop a new subscription:

- **App Service quota.** Free trials may not allow the B1 plan. An error that mentions quota means you need a paid subscription, a quota increase or another region.
- **SQL regions.** Some subscriptions cannot create SQL servers in busy regions.

To change region, remove any partial deployment with `terraform -chdir=infra destroy`. Then copy `infra/terraform.tfvars.example` to `infra/terraform.tfvars` and edit `location`.

```bash
az login
az account show   # confirm this is your personal subscription
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)

./scripts/setup.sh
```

The script shows the Terraform plan and waits for your approval. At the end it prints `{"database":"ok","vault":"ok"}` and closes public access, so the app's address stops responding from your computer. That is the intended result.

Remove everything when you finish, because the lab is billed by the hour:

```bash
terraform -chdir=infra destroy
```

The deleted vault stays recoverable for 7 days at no cost. Commit the `.terraform.lock.hcl` file that `terraform init` creates. It pins the provider versions.

## Cost

Approximate US prices. Check the [Azure pricing calculator](https://azure.microsoft.com/pricing/calculator/) before you deploy.

| Resource | Per month if left running |
|---|---|
| App Service plan, B1 Linux | $13 |
| Azure SQL, Basic | $5 |
| Three private endpoints at $0.01 per hour | $22 |
| Three private DNS zones | $1.50 |
| **Total** | **About $42, or 6 cents per hour** |

Set a budget alert before the first deployment.

## Roadmap

1. Segmented network (done)
2. **Workload: web app, database, private endpoints, managed identity, Key Vault** (this phase)
3. Identity: Conditional Access and just-in-time admin access
4. Monitoring: Log Analytics, Sentinel and alerts
5. Proof: scripts that attempt forbidden connections and record the failures
6. CI: security scanning on every pull request (tests already run there)
