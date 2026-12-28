# Architecture and decisions

This document explains how the retail store runs on AWS and the reasons behind
each choice. The [README](../README.md) covers the repository layout, the setup
and how to stop the platform. Everything runs in AWS account `941455296646`,
region `eu-central-1` (Frankfurt).

## 1. Overview

```mermaid
flowchart LR
  user((Customer)) -->|HTTPS 443<br>HTTP 80 -> 301| alb[ALB<br>ACM certificate]
  r53[Route53<br>edretail.c-loud.am] -.alias A.-> alb

  subgraph vpc[VPC 10.20.0.0/16, 2 AZs]
    subgraph eks[EKS 1.36 Auto Mode, namespace retail]
      ui[ui<br>Java]
      catalog[catalog<br>Go]
      carts[carts<br>Java]
      checkout[checkout<br>Node]
      orders[orders<br>Java]
    end
    nat[NAT gateway]
    mysql[(RDS MySQL 8.4)]
    pg[(RDS PostgreSQL 16)]
    valkey[(ElastiCache Valkey 8<br>TLS)]
  end

  alb --> ui
  ui --> catalog & carts & checkout & orders
  checkout --> orders
  catalog --> mysql
  orders --> pg
  checkout --> valkey
  carts -->|Pod Identity| ddb[(DynamoDB<br>retail-edik-carts)]
  orders -->|Pod Identity| sqs[[SQS<br>orders-events]]
  ecr[(ECR<br>service images)] -.images.-> nat
  nat -.outbound traffic.- eks
```

| Component | Language | Backend on AWS | How it connects |
|---|---|---|---|
| ui | Java (Spring) | none | calls the other services over cluster DNS |
| catalog | Go | RDS MySQL 8.4 | user/password from Secret `catalog-db` |
| carts | Java | DynamoDB `retail-edik-carts` | IAM role via EKS Pod Identity, no keys |
| checkout | Node.js | ElastiCache Valkey 8 (Redis compatible) | TLS (in-transit encryption on) |
| orders | Java | RDS PostgreSQL 16 + SQS `retail-edik-orders-events` | Secret `orders-db`; SQS via Pod Identity |

Pods and nodes are in private subnets, so all their outbound traffic, including
image pulls and the calls to DynamoDB and SQS, leaves through the NAT gateway.
The diagram draws the DynamoDB and SQS connections directly to stay readable.

A full order goes through every backend: the cart is stored in DynamoDB,
checkout keeps the session in Valkey, orders saves the order in PostgreSQL and
publishes an "order created" event to SQS.

## 2. Infrastructure

### Two stacks

The infrastructure is split by lifetime:

- **bootstrap** is created once, by hand, by an administrator
  (`terraform apply` in `infra/bootstrap`). It holds what must survive a
  platform rebuild: the Terraform state bucket, ECR repositories (images),
  the IAM roles that CI uses, the Route53 zone (its NS records are delegated
  from the parent domain and must not change) and the TLS certificate.
  It is not run from CI on purpose: CI would need permission to change its
  own roles.
- **platform** is everything that costs money per hour. It is applied and
  destroyed by the `infra` pipeline.

State is in S3 bucket `retail-edik-tfstate-941455296646` (versioned,
encrypted, public access blocked, TLS-only bucket policy). Locking uses S3
native lock files (`use_lockfile`), so no DynamoDB lock table is needed.
Provider versions are pinned by the committed `.terraform.lock.hcl`.

### Network

- VPC `10.20.0.0/16` in two availability zones (`terraform-aws-modules/vpc`).
- Private subnets (`/20`) for EKS nodes, pods, RDS and ElastiCache; public
  subnets (`/24`) only for the ALB and the NAT gateway.
- One NAT gateway instead of one per AZ: a deliberate cost saving for a study
  project. In production there would be one per AZ.
- Subnets are tagged `kubernetes.io/role/elb` / `internal-elb` so the load
  balancer controller knows where to place ALBs.

### EKS

- EKS 1.36 in **Auto Mode** (`terraform-aws-modules/eks` v21). AWS manages
  the nodes (Karpenter-based node pools `general-purpose` and `system`),
  the VPC CNI, CoreDNS, kube-proxy, EBS CSI and the AWS Load Balancer
  Controller, so there are no node groups or controllers to maintain here.
- Access is controlled with **EKS access entries**, not the `aws-auth` ConfigMap:

  | Principal | Access policy | Scope |
  |---|---|---|
  | `edik-admin` (human) | AmazonEKSClusterAdminPolicy | cluster |
  | `gha-retail-edik-tf-apply` | AmazonEKSClusterAdminPolicy | cluster |
  | `gha-retail-edik-tf-plan` | AmazonEKSAdminViewPolicy | cluster (read-only) |
  | `gha-retail-edik-deploy` | AmazonEKSEditPolicy | namespace `retail` only |

- The API endpoint is public so GitHub-hosted runners can reach it; every
  call still needs IAM authentication and an access entry.
- Control-plane logging and KMS secret encryption are off to stay within the
  free-plan budget (Kubernetes Secrets are still encrypted at rest by EKS
  with AWS-owned keys).

### Data services

| Need | Sample default | Used here | Why |
|---|---|---|---|
| catalog DB | MySQL container | RDS MySQL 8.4, db.t4g.micro | managed backups, patching |
| orders DB | PostgreSQL container | RDS PostgreSQL 16, db.t4g.micro | same |
| checkout store | Redis container | ElastiCache Valkey 8, cache.t4g.micro, TLS | managed, Redis-compatible, cheaper than Redis OSS engine |
| carts store | DynamoDB (supported) | DynamoDB on-demand + GSI `idx_global_customerId` | serverless, pay per request |
| orders events | RabbitMQ | **SQS** | the orders service already supports SQS; serverless, no broker to run (Amazon MQ would cost ~$0.05/h even idle) |
| catalog search | OpenSearch (optional) | not used | optional feature, OpenSearch is expensive |

All data services are in private subnets. One security group
`retail-edik-data` allows only ports 3306/5432/6379 and only from the private
subnet CIDRs. RDS and ElastiCache are encrypted at rest; ElastiCache also in
transit.

Terraform generates the database passwords (`random_password`), keeps them in
its state and passes them to the small `cluster-config` chart (see below), which
creates the Kubernetes Secrets. Only the `infra` pipeline handles them: the
`build` and `deploy` pipelines and the application's Helm values never contain
them.

Study-project shortcuts (would be different in production): both RDS instances
(MySQL and PostgreSQL) run in a single AZ without a standby, keep backups for
1 day and have `skip_final_snapshot` and no deletion protection; ElastiCache has
one node.

### Cluster objects created by Terraform

`infra/platform/charts/cluster-config` is a small local Helm chart that
Terraform installs (helm provider). It creates:

- namespace `retail`;
- `IngressClassParams` + `IngressClass alb` (controller `eks.amazonaws.com/alb`,
  scheme internet-facing): Auto Mode ships the controller but not the class;
- Secrets `catalog-db` and `orders-db` with the generated DB credentials.

### Passing settings from Terraform to the deploy

The deploy pipeline never reads Terraform state (state contains passwords).
Terraform publishes only non-secret values to SSM Parameter Store:

- `/retail-edik/app-settings` (platform): DB endpoints, Valkey endpoint,
  DynamoDB table, SQS queue, namespace;
- `/retail-edik/domain` (bootstrap): domain, Route53 zone id, ACM certificate ARN.

`deploy/deploy.sh` reads these two parameters and passes them to Helm.

## 3. Security and access

### No long-lived keys

GitHub Actions logs in to AWS with **OIDC**: each job receives a short-lived
token from GitHub and exchanges it for temporary credentials of one IAM role.
No AWS access keys are stored in GitHub. Role ARNs are repository
*variables* (an ARN is not a secret).

The trust policies match the immutable numeric IDs GitHub puts into the token
(`repo:EdXachatryan@<owner_id>/retail-store-aws@<repo_id>:ref:refs/heads/main`).
If the repository were deleted and someone created a new one with the same
name, its workflows still could not assume these roles.

### One role per job

| Role | Who can assume | Permissions |
|---|---|---|
| `gha-retail-edik-ecr-push` | `main` only | `ecr:GetAuthorizationToken` + push/pull on the 5 project repositories only |
| `gha-retail-edik-tf-plan` | jobs in the GitHub environment `terraform-plan`, after the owner approved the run | `ReadOnlyAccess`, no writes at all |
| `gha-retail-edik-tf-apply` | `main` only | `PowerUserAccess` (no IAM) + IAM only on `retail-edik-*` roles/policies, new roles only with the permissions boundary, EKS OIDC provider, service-linked roles |
| `gha-retail-edik-deploy` | `main` only | `eks:DescribeCluster` on the project cluster, `ecr:DescribeImages` on the 5 project repositories, `ssm:GetParameter` on `/retail-edik/*`, find the ALB, UPSERT one A record (see below) |

Notes:

- Pull requests can only plan, and only after the owner approves the run.
  Anything that changes AWS runs on `main`.
- **Why a read-only plan needs approval:** `plan` must read the Terraform
  state, and the state contains the database passwords. A pull request can
  change the Terraform code or the workflow that runs, so without approval
  anyone who can push a branch could print them. The trust policy accepts only
  tokens issued for the environment `terraform-plan`, and GitHub issues them
  after a required reviewer clicks "Approve". The reviewer rule must exist
  ([README, step 2](../README.md#2-protect-the-terraform-plan)): an environment without it approves everything.
- CI roles are named `gha-retail-edik-*` while the apply role may manage
  only `retail-edik-*` IAM objects, so the pipeline **cannot edit its own
  permissions**.
- It also cannot create a more powerful role for itself. Every role it creates
  must carry the **permissions boundary** `gha-retail-edik-boundary`
  (`infra/bootstrap/boundary.tf`): a ceiling that covers what EKS and the two
  pod roles need, and no way to create users, roles or policies. The pipeline
  can neither edit nor remove the boundary.
- The deploy role may change exactly one DNS record. The policy uses the
  conditions `route53:ChangeResourceRecordSetsNormalizedRecordNames =
  edretail.c-loud.am`, `...RecordTypes = A`, `...Actions = UPSERT` on the
  store's zone only.
- Inside Kubernetes the deploy role can edit only the `retail` namespace
  (access entry with namespace scope): it cannot touch `kube-system`, nodes
  or cluster-wide objects.

### Pods: EKS Pod Identity

Only two services call AWS APIs, and each has its own role:

| Service account | Role | Allowed |
|---|---|---|
| `retail/carts` | `retail-edik-carts` | item read/write + `DescribeTable` on table `retail-edik-carts` and its indexes |
| `retail/orders` | `retail-edik-orders` | `SendMessage`, `GetQueueUrl`, `GetQueueAttributes` on queue `retail-edik-orders-events` |

Pod Identity was chosen over IRSA: no OIDC provider per cluster and no
annotations on service accounts; the association (namespace + service
account -> role) is a Terraform resource. Other pods get no AWS credentials
at all.

### Other measures

- ECR: immutable tags, scan on push, lifecycle policy (keep 15 images).
- Images are tagged with the git commit SHA, never `latest`, so every running
  pod can be traced to a commit, and a rollback is "deploy an older SHA".
- TLS terminates at the ALB with an ACM certificate (DNS-validated, renewed
  automatically); HTTP is redirected to HTTPS; TLS policy
  `ELBSecurityPolicy-TLS13-1-2-2021-06` (TLS 1.2/1.3 only).
- Databases and cache are not reachable from the internet.

## 4. Pipelines

```mermaid
flowchart LR
  push[push to main] --> build
  push -->|infra/platform changed| infra
  push -->|deploy/ or chart changed| deploy
  build[build<br>5 images in parallel -> ECR] -->|workflow_run success| deploy[deploy<br>helm upgrade]
  infra[infra<br>terraform fmt, validate, plan, apply]
  pr[pull request] -->|plan only, after approval| infra
  pr -->|build without push| build
```

### build (`.github/workflows/build.yml`)

- Runs when code under `src/<service>/` changes.
- Matrix of the five services, built in parallel with Docker Buildx from the
  Dockerfiles in the repository, `linux/amd64`. All five always get the
  same tag, so one commit SHA describes one complete version of the app;
  unchanged services rebuild from cache in seconds.
- Pull requests build without AWS access (no role is assumed).
- Pushes `<registry>/retail-edik/<service>:<git sha>` only on `main`;
  on pull requests it only builds (proves the Dockerfile works).
- If the tag already exists in ECR the build is skipped (tags are immutable).
- Layer cache in GitHub Actions cache, one scope per service.

### infra (`.github/workflows/infra.yml`)

- Pull request: `fmt -check` and `validate` without AWS access, then `plan` with
  the read-only role once the owner approves the job.
- Push to `main`: the same checks, then `plan` and `apply` with the apply role.
- Manual run with `destroy`: uninstalls the application first (the ALB is
  created by Kubernetes, not Terraform, and would block VPC deletion), waits
  until the load balancer is gone, removes the DNS record, then
  `terraform destroy`.
- Cost switch: repository variable `PLATFORM_ENABLED`. If it is not `true`,
  apply and deploy are skipped, so a push cannot recreate a destroyed platform.
- `concurrency` makes sure two Terraform runs never touch the same state.

### deploy (`.github/workflows/deploy.yml`)

- Runs after every successful `build` on `main` (via `workflow_run`), on
  changes to `deploy/` or the umbrella chart, or by hand with an optional tag.
- Runs `deploy/deploy.sh`:
  1. image tag = newest commit on `main` for which ECR has all five images;
     a tag given by hand is checked the same way, so a missing image stops the
     deploy before the cluster is touched;
  2. reads settings from SSM;
  3. `helm upgrade --install retail src/app/chart -f deploy/values/aws.yaml`
     with images, endpoints, queue/table names, host and certificate,
     and `--wait`;
  4. waits for the ALB and UPSERTs the alias record `edretail.c-loud.am -> ALB`.
- Rollback: run the workflow by hand with an older commit SHA as `tag`.

A push that changes both code and deploy config is deployed once: the
push-triggered deploy sees that the push changes a service, skips itself,
and leaves the deploy to the build's `workflow_run` (by then the images exist).

## 5. DNS and HTTPS

- `edretail.c-loud.am` is a Route53 hosted zone. The parent domain `c-loud.am`
  delegates the subdomain to Route53 with four NS records:
  `ns-1129.awsdns-13.org`, `ns-1642.awsdns-13.co.uk`, `ns-309.awsdns-38.com`
  and `ns-759.awsdns-30.net`.
- The zone was created once by hand and imported into the bootstrap stack,
  so the NS values given to the parent domain never change; `prevent_destroy`
  protects it.
- The ACM certificate is validated with a DNS record in the same zone.
- The ALB is created by Kubernetes (Ingress), so Terraform does not know its
  name. `deploy.sh` creates the alias A record after each deploy. An alias
  record is free and follows the ALB if its IPs change. (ExternalDNS would do
  the same, but would be one more controller with its own IAM role for a
  single record.)

## 6. Cost

The platform is billed by the hour, so it is destroyed when nobody uses it (see
[Stop and restart](../README.md#stop-and-restart)). Images, state, DNS zone and
certificate live in the bootstrap stack, so nothing has to be rebuilt afterwards.

Main hourly costs while running: EKS control plane, Auto Mode nodes, NAT
gateway, ALB, two RDS micro instances, one ElastiCache micro node. DynamoDB,
SQS, ECR, Route53 and ACM cost almost nothing at this traffic.

## 7. Changes to the sample application

The Terraform code, workflows and release tooling of the sample repository
(`terraform/`, `.github/`, `oss/`, release-please, renovate, mergify) are not
used here and were removed. These problems in the application were fixed:

1. **checkout used a mock orders service.** The sample's umbrella values set
   `checkout.retail.checkout.endpoints.orders`, but the checkout chart reads
   `app.endpoints.orders`. Without the right key checkout silently falls back
   to `MockOrdersService` and orders never reach the orders service. Fixed in
   `deploy/values/aws.yaml`.
2. **orders chart had no SQS option** although the code supports it
   (`SqsMessagingConfig`). Added `RETAIL_ORDERS_MESSAGING_SQS_TOPIC` to
   `src/orders/chart/templates/configmap.yml`.
3. **carts and orders need `AWS_REGION`.** Their AWS SDK clients use the
   default region chain, which has nothing to read inside a pod. Added an
   optional `AWS_REGION` to both charts' ConfigMaps.
4. **checkout Dockerfile** pulled `node` from Docker Hub; changed to the same
   image from the ECR Public mirror (`public.ecr.aws/docker/library/node`)
   to avoid Docker Hub rate limits in CI.
5. **ui had public debugging endpoints.** `/proxy/orders` listed every order
   with name, email and address, and `/utility/panic` stopped the ui, both
   without login. `/proxy/**` and `/utility/**` now exist only when
   `RETAIL_UI_UTILITY_ENABLED=true` (off by default, never set on AWS).

## 8. Known limitations

- Each service runs one pod, and an update stops it before the new one is ready,
  so a deploy of new images makes the store unavailable for about a minute.
  `helm --wait` accepts this state, so the job can finish before the pods are
  ready.
- Single NAT gateway, single-AZ RDS and ElastiCache (cost).
- The configuration table in `src/orders/README.md` still names
  `RETAIL_CHECKOUT_PERSISTENCE_PROVIDER`; the code reads
  `RETAIL_ORDERS_PERSISTENCE_PROVIDER`.
- No Horizontal Pod Autoscaler or PodDisruptionBudgets yet.
- No CloudWatch Container Insights / alarms yet (cost).
- Some GitHub actions still target Node.js 20 (deprecation warning only).
- The sample's `recommendations` service has only an API spec, no code,
  so it is not deployed.
