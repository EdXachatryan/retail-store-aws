# Retail Store on AWS

[![build](https://github.com/EdXachatryan/retail-store-aws/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/EdXachatryan/retail-store-aws/actions/workflows/build.yml)
[![infra](https://github.com/EdXachatryan/retail-store-aws/actions/workflows/infra.yml/badge.svg?branch=main)](https://github.com/EdXachatryan/retail-store-aws/actions/workflows/infra.yml)
[![deploy](https://github.com/EdXachatryan/retail-store-aws/actions/workflows/deploy.yml/badge.svg?branch=main)](https://github.com/EdXachatryan/retail-store-aws/actions/workflows/deploy.yml)

Final project of the ACA DevOps course: the
[AWS Containers Retail Sample](https://github.com/aws-containers/retail-store-sample-app),
a store made of five services, running on Amazon EKS. Terraform creates the
infrastructure, Helm installs the application, and GitHub Actions runs both.

- **Live store:** https://edretail.c-loud.am
- **Design and decisions:** [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)
- **Maintainer:** [EdXachatryan](https://github.com/EdXachatryan)

## Screenshots

- **Store:** [home](docs/images/deployed/01-home.jpg), [catalog](docs/images/deployed/02-catalog.jpg),
  [cart](docs/images/deployed/03-cart.jpg), [order](docs/images/deployed/04-order.jpg)
- **Pipelines:** [all runs](docs/images/deployed/05-pipelines.png), [build](docs/images/deployed/08-build-run.png),
  [deploy](docs/images/deployed/09-deploy-run.png)
- **Commits:** [history](docs/images/deployed/10-commits.png)
- **AWS:** [pods](docs/images/deployed/06-pods.png), [DynamoDB](docs/images/deployed/07-dynamodb.png)

## Repository layout

| Path | Contents |
|---|---|
| `src/<service>/` | Code, Dockerfile and Helm chart of `ui`, `catalog`, `cart`, `checkout` and `orders` |
| `src/app/chart/` | Umbrella Helm chart that installs all five services |
| `infra/bootstrap/` | Terraform, applied once by hand: state bucket, ECR, pipeline roles, DNS zone, certificate |
| `infra/platform/` | Terraform, applied by the pipeline: network, EKS, databases, cache, queue |
| `deploy/` | Deploy script and Helm values for AWS |
| `.github/workflows/` | The `build`, `infra` and `deploy` [pipelines](docs/ARCHITECTURE.md#4-pipelines) |
| `docs/` | Architecture document and screenshots |

## Setup

You need the AWS CLI, Terraform 1.10 or newer, kubectl, Helm, the GitHub CLI,
an AWS user with administrator rights and a Route53 hosted zone for the domain.

### 1. Create the long-lived resources

Run this once, as the IAM user `edik-admin`. For another user, first change
`admin_principal_arns` in `infra/platform/variables.tf`.

The state bucket does not exist yet, so the first run keeps its state on your
computer and the last command moves it to S3. The two GitHub IDs in
`terraform.tfvars` are not secrets.

```bash
cd infra/bootstrap
gh api repos/EdXachatryan/retail-store-aws \
  -q '"github_owner_id = \"\(.owner.id)\"\ngithub_repo_id  = \"\(.id)\""' > terraform.tfvars
printf 'terraform {\n  backend "local" {}\n}\n' > backend_override.tf
terraform init && terraform apply
rm backend_override.tf
terraform init -migrate-state
```

### 2. Protect the Terraform plan

Create the GitHub environment `terraform-plan` with yourself as required
reviewer. Do this before step 3: without a reviewer, anyone who can push a
branch can read the database passwords. On the free GitHub plan, required
reviewers work only in public repositories.

```bash
gh api -X PUT repos/EdXachatryan/retail-store-aws/environments/terraform-plan \
  -F 'reviewers[][type]=User' -F "reviewers[][id]=$(gh api user -q .id)"
```

### 3. Set the repository variables

| Variable | Value |
|---|---|
| `AWS_REGION` | `eu-central-1` |
| `ECR_REGISTRY` | `terraform output ecr_registry` in `infra/bootstrap` |
| `AWS_ROLE_ECR_PUSH`, `AWS_ROLE_TF_PLAN`, `AWS_ROLE_TF_APPLY`, `AWS_ROLE_DEPLOY` | `terraform output github_role_arns` in `infra/bootstrap` |
| `PLATFORM_ENABLED` | `true` |

### 4. Start the store

```bash
gh workflow run infra.yml -f action=apply -R EdXachatryan/retail-store-aws
```

When `infra` has finished, build the images. `deploy` starts by itself after a
successful build.

```bash
gh workflow run build.yml -R EdXachatryan/retail-store-aws
```

## Stop and restart

The platform costs money every hour, so remove it when nobody uses it. This
also deletes the data in the databases.

```bash
gh variable set PLATFORM_ENABLED --body false -R EdXachatryan/retail-store-aws
gh workflow run infra.yml -f action=destroy -R EdXachatryan/retail-store-aws
```

The images, Terraform state, DNS zone and certificate stay. To restart, set
`PLATFORM_ENABLED` to `true`, run `infra` with `apply`, then run `deploy`.

## License

The application comes from
[aws-containers/retail-store-sample-app](https://github.com/aws-containers/retail-store-sample-app)
under the MIT-0 license (see [LICENSE](LICENSE)), with
[a few changes](docs/ARCHITECTURE.md#7-changes-to-the-sample-application).
This project is for educational purposes only.
