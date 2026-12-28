#!/usr/bin/env bash
# Deploys the whole application (umbrella chart src/app/chart) to EKS.
# Used by .github/workflows/deploy.yml and can be run by hand:
#   deploy/deploy.sh [image-tag]
# Without a tag it uses the newest commit of the current branch for which ECR
# holds the images of all five services. With a tag (rollback) it checks that
# those images still exist. Either way it stops before touching the cluster if
# there is nothing to deploy.
set -euo pipefail

fail() { echo "error: $*" >&2; exit 1; }

PROJECT=retail-edik
REGION="${AWS_REGION:-eu-central-1}"
ROOT="$(git rev-parse --show-toplevel)"
cd "$ROOT"

SERVICES=(ui catalog cart checkout orders)

# Non-secret settings published by Terraform:
#   /retail-edik/app-settings  platform stack: endpoints, table and queue names
#   /retail-edik/domain        bootstrap stack: domain, Route53 zone, ACM certificate
read_parameter() { aws ssm get-parameter --region "$REGION" --name "/$PROJECT/$1" --query Parameter.Value --output text; }
json_field() { python3 -c 'import json,sys; print(json.loads(sys.argv[1])[sys.argv[2]])' "$1" "$2"; }
SETTINGS="$(read_parameter app-settings)"
DOMAIN_SETTINGS="$(read_parameter domain)"
setting() { json_field "$SETTINGS" "$1"; }

NAMESPACE="$(setting namespace)"
DOMAIN="$(json_field "$DOMAIN_SETTINGS" domain)"
ZONE_ID="$(json_field "$DOMAIN_SETTINGS" hostedZoneId)"
CERT_ARN="$(json_field "$DOMAIN_SETTINGS" certificateArn)"

ACCOUNT="$(aws sts get-caller-identity --query Account --output text)"
REGISTRY="$ACCOUNT.dkr.ecr.$REGION.amazonaws.com"

# Tags that exist in ECR for every service, one per line. The script asks ECR
# instead of guessing from git history: images are tagged with the last commit of a push,
# which is not always the commit that changed a service (merge commits, or a
# docs commit pushed together with a code change).
complete_tags() {
  local svc tags common=""
  for svc in "${SERVICES[@]}"; do
    tags="$(aws ecr describe-images --region "$REGION" --repository-name "$PROJECT/$svc" \
      --filter tagStatus=TAGGED --query 'imageDetails[].imageTags[]' --output text | tr -s '[:space:]' '\n' | sort -u)"
    if [ "$svc" = "${SERVICES[0]}" ]; then
      common="$tags"
    else
      common="$(comm -12 <(echo "$common") <(echo "$tags"))"
    fi
  done
  echo "$common"
}
AVAILABLE="$(complete_tags)"

TAG="${1:-}"
if [ -n "$TAG" ]; then
  if ! grep -qxF -- "$TAG" <<<"$AVAILABLE"; then
    fail "ECR does not have images of all five services for '$TAG'. Use the full commit SHA; ECR keeps only the last 15 images of each service."
  fi
else
  # newest commit first; the first one that has images wins
  TAG="$(awk 'NR == FNR { if ($1 != "") have[$1]; next } !found && ($1 in have) { print $1; found = 1 }' \
    <(echo "$AVAILABLE") <(git rev-list --topo-order HEAD))"
  [ -n "$TAG" ] || fail "no commit of this branch has images of all five services in ECR. Run the build workflow first."
fi
echo "image tag: $TAG"

aws eks update-kubeconfig --region "$REGION" --name "$PROJECT" >/dev/null

images=()
for svc in "${SERVICES[@]}"; do
  images+=(--set-string "$svc.image.repository=$REGISTRY/$PROJECT/$svc")
  images+=(--set-string "$svc.image.tag=$TAG")
done

echo "installing the application into namespace $NAMESPACE"
helm dependency update src/app/chart >/dev/null

helm upgrade --install retail src/app/chart \
  --namespace "$NAMESPACE" \
  -f deploy/values/aws.yaml \
  "${images[@]}" \
  --set-string "catalog.app.persistence.endpoint=$(setting catalogDb)" \
  --set-string "orders.app.persistence.endpoint=$(setting ordersDb)" \
  --set-string "orders.app.messaging.sqs.topic=$(setting ordersQueue)" \
  --set-string "orders.app.aws.region=$REGION" \
  --set-string "cart.app.persistence.dynamodb.tableName=$(setting cartsTable)" \
  --set-string "cart.app.aws.region=$REGION" \
  --set-string "checkout.app.persistence.redis.endpoint=$(setting checkoutRedis)" \
  --set-string "ui.ingress.hosts[0]=$DOMAIN" \
  --set-string "ui.ingress.annotations.alb\.ingress\.kubernetes\.io/certificate-arn=$CERT_ARN" \
  --wait --timeout 15m

kubectl get pods,ingress -n "$NAMESPACE"

echo "waiting for the load balancer"
# helm --wait does not wait for the ALB, so wait for its host name here
ALB_HOST=""
for _ in $(seq 1 60); do
  ALB_HOST="$(kubectl get ingress -n "$NAMESPACE" -o jsonpath='{.items[0].status.loadBalancer.ingress[0].hostname}')"
  [ -n "$ALB_HOST" ] && break
  sleep 10
done
[ -n "$ALB_HOST" ] || fail "the Ingress still has no load balancer after 10 minutes. Check: kubectl describe ingress -n $NAMESPACE"

# Point the domain at the ALB (alias record: free, follows the ALB's IPs)
ALB_ZONE="$(aws elbv2 describe-load-balancers --region "$REGION" \
  --query "LoadBalancers[?DNSName=='$ALB_HOST'].CanonicalHostedZoneId | [0]" --output text)"
CHANGE="$(printf '{"Comment":"set by deploy.sh","Changes":[{"Action":"UPSERT","ResourceRecordSet":{"Name":"%s","Type":"A","AliasTarget":{"HostedZoneId":"%s","DNSName":"%s","EvaluateTargetHealth":false}}}]}' \
  "$DOMAIN" "$ALB_ZONE" "$ALB_HOST")"
aws route53 change-resource-record-sets --hosted-zone-id "$ZONE_ID" --change-batch "$CHANGE" >/dev/null

echo
echo "load balancer: $ALB_HOST"
echo "store URL: https://$DOMAIN"
