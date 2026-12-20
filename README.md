# terraform-aws-teleport-cluster

Terraform module to deploy a self-hosted
[Teleport](https://github.com/gravitational/teleport) cluster on AWS, with auth
and proxy servers behind one Network Load Balancer.

## Features

- Auth and proxy servers in their own auto scaling groups across your subnets
- Cluster state and audit events in DynamoDB, session recordings in S3
- One load balancer in TLS routing mode, so every client protocol uses port 443
- The auth port is reachable only from inside the cluster by default
- Private by default, with optional PrivateLink or a public load balancer
- Let's Encrypt wildcard certificate, issued and renewed for you
- Spot instances by default to keep costs down
- Submodules for SSH tunnels and database logins through Teleport

## Usage

```hcl
module "teleport_cluster" {
  source = "github.com/cruxstack/terraform-aws-teleport-cluster?ref=v2.x.x"

  teleport_runtime_version   = "18.0.0"
  teleport_letsencrypt_email = "admin@example.com"
  teleport_setup_mode        = false
  dns_parent_zone_id         = "Z0123456789ABCDEFGHIJ"
  dns_parent_zone_name       = "example.com"
  vpc_id                     = "vpc-0123456789abcdef0"
  vpc_private_subnet_ids     = ["subnet-0123456789abcdef0", "subnet-0123456789abcdef1"]
}
```

Servers run the official Teleport OSS AMI for `teleport_runtime_version`. The
cluster is served under `dns_parent_zone_name` at a name built from the label's
`environment`, `name` and `attributes`.

`teleport_setup_mode` defaults to `true`, which runs one auth server and no
proxies. Set it to `false` to run the counts in `instance_config`.

The load balancer is internal by default. Reach it over PrivateLink, a VPN or
Direct Connect, or make it internet-facing; see
[Network design](#network-design). For a full setup, see
[`examples/complete`](examples/complete).

## Inputs

This module also accepts the [`cloudposse/label/null`](https://registry.terraform.io/modules/cloudposse/label/null/latest) context inputs, such as `name`, `tags` and `context`.

| Name | Description | Type | Default | Required |
| --- | --- | --- | --- | --- |
| `teleport_runtime_version` | The runtime version of Teleport. | `string` | n/a | yes |
| `teleport_letsencrypt_email` | The email address to use for Let's Encrypt. | `string` | n/a | yes |
| `dns_parent_zone_id` | The ID of the parent DNS zone. | `string` | n/a | yes |
| `dns_parent_zone_name` | The name of the parent DNS zone. | `string` | n/a | yes |
| `vpc_id` | The ID of the VPC to deploy resources into. | `string` | n/a | yes |
| `vpc_private_subnet_ids` | The IDs of the private subnets in the VPC. Required: hosts the auth/proxy ASGs and the consolidated NLB when `nlb_internal = true` (the default). | `list(string)` | n/a | yes |
| `teleport_setup_mode` | Toggle Teleport setup mode. | `bool` | `true` | no |
| `teleport_experimental_mode` | Toggle Teleport experimental mode. | `bool` | `false` | no |
| `instance_config` | Configuration for the auth and proxy instance ASGs. The `node` role is no longer supported in v2. Client allow-lists moved from this object to `nlb_allowed_cidrs` on the consolidated NLB. | `object` | `{}` | no |
| `teleport_letsencrypt_key_type` | Key type of the Let's Encrypt certificate the proxies serve: `ecdsa-p256`, `ecdsa-p384`, `rsa-2048`, `rsa-3072` or `rsa-4096`. `null` keeps certbot's default (ECDSA P-256). When the current certificate's key differs, the auth node's hourly renewal re-issues it. | `string` | `null` | no |
| `teleport_signature_algorithm_suite` | Signature algorithm suite for the cluster's certificate authorities (`auth_service.authentication.signature_algorithm_suite`), such as `legacy` or `balanced-v1`. `null` keeps the suite the cluster already has. A change applies only to keys created afterwards; rotate the CAs to replace existing keys. | `string` | `null` | no |
| `teleport_auth_address` | Host:port (or host; `:3025` is appended automatically when no port is supplied) the proxy nodes will dial to reach the auth service. Defaults to the cluster's public FQDN (`<dns_label>.<dns_parent_zone_name>`), but that name is shadowed by PrivateLink private DNS in any VPC that hosts a consumer endpoint for this cluster — including the cluster's own producer VPC. Setting this to the NLB's raw DNS name (e.g. `module.<self>.teleport_nlb_dns_name`) or an internal address that PrivateLink does not shadow is the recommended override when running the cluster behind PrivateLink with private DNS enabled. | `string` | `""` | no |
| `nlb_internal` | When true (default) the consolidated NLB uses an internal scheme and lives in `vpc_private_subnet_ids`; same-VPC proxy<->auth traffic resolves to private ENI IPs and the cluster SG admits it cleanly. When false the NLB is internet-facing in `vpc_public_subnet_ids` and same-VPC consumers (incl. the proxy reaching auth on :3025) hairpin through the VPC NAT EIPs — populate `nlb_auth_allowed_cidrs` with those EIPs in that scenario. Expose an internal NLB externally via PrivateLink, VPN, or Direct Connect. | `bool` | `true` | no |
| `vpc_public_subnet_ids` | The IDs of the public subnets in the VPC. Required when `nlb_internal = false`; may be empty when `nlb_internal = true` (the default). | `list(string)` | `[]` | no |
| `nlb_allowed_cidrs` | CIDRs allowed to reach the consolidated NLB on the public client port (443). | `list(string)` | `["0.0.0.0/0"]` | no |
| `nlb_auth_allowed_cidrs` | CIDRs allowed to reach the consolidated NLB on the auth listener (3025). Defaults to empty so :3025 stays gated to members of the cluster security group only. Required when `nlb_internal = false` and same-VPC proxies must reach auth via the NLB's public IPs (set to the VPC NAT gateway EIPs). | `list(string)` | `[]` | no |
| `nlb_privatelink_enabled` | When true an `aws_vpc_endpoint_service` is created for the consolidated NLB so consumers in other VPCs/accounts can reach Teleport over PrivateLink. Only the public client port (443) is reachable through the endpoint service; auth (3025) remains gated to the cluster security group. | `bool` | `false` | no |
| `nlb_privatelink_config` | Configuration for the optional PrivateLink endpoint service. `acceptance_required` defaults to true so the provider must approve each consumer endpoint. | `object` | `{}` | no |
| `deletion_protection_enabled` | Enable deletion protection on stateful resources (DynamoDB tables and the consolidated NLB). When `null` (the default) the value follows `!teleport_experimental_mode` so non-experimental clusters protect their resources while experimental clusters remain tear-down friendly. | `bool` | `null` | no |
| `artifacts_bucket_name` | The name of the S3 bucket for artifacts. | `string` | `""` | no |
| `logs_bucket_name` | The name of the S3 bucket for logs. | `string` | `""` | no |

See the [registry](https://registry.terraform.io/modules/cruxstack/teleport-cluster/aws/latest?tab=inputs)
for every input.

## Outputs

| Name | Description |
| --- | --- |
| `security_group_id` | The ID of the security group created for the Teleport service. |
| `security_group_name` | The name of the security group created for the Teleport service. |
| `teleport_auth_config` | The configuration details for the Teleport auth service. |
| `teleport_dns_name` | The DNS name of the Teleport service. |
| `teleport_nlb_arn` | ARN of the consolidated Teleport NLB. |
| `teleport_nlb_dns_name` | DNS name of the consolidated Teleport NLB. |
| `teleport_nlb_security_group_id` | Security group attached to the consolidated Teleport NLB. |
| `teleport_nlb_target_group_arns` | Map of target group ARNs keyed by listener name. |
| `teleport_nlb_vpce_service_arn` | PrivateLink endpoint service ARN. Empty when PrivateLink is disabled. |
| `teleport_nlb_vpce_service_id` | PrivateLink endpoint service ID. Empty when PrivateLink is disabled. |
| `teleport_nlb_vpce_service_name` | PrivateLink endpoint service name (for consumers). Empty when PrivateLink is disabled. |
| `teleport_nlb_zone_id` | Hosted zone ID of the consolidated Teleport NLB (useful for Route53 alias records). |
| `teleport_proxy_config` | The configuration details for the Teleport proxy service. |

## Network design

The load balancer has two listeners:

| Listener | Target | Who can reach it |
| --- | --- | --- |
| `:443` | proxy servers on `:3080` | `nlb_allowed_cidrs` and members of the cluster security group |
| `:3025` | auth servers on `:3025` | members of the cluster security group, plus `nlb_auth_allowed_cidrs` |

Two security groups on the load balancer enforce this. A dedicated one holds
the CIDR rules. The shared cluster security group, which the auth and proxy
servers also belong to, lets its members reach each other on every port; that
covers the proxy-to-auth channel on `:3025`. The same rules apply to
PrivateLink traffic, so consumer endpoints can't reach `:3025` unless
`nlb_auth_allowed_cidrs` allows them.

The proxy target group uses PROXY protocol v2 and the proxies have
`proxy_protocol` on, so the audit log records the real client IP. Anything
that reaches a proxy on `:3080` without going through the load balancer is
rejected.

### Internal load balancer

With the default `nlb_internal = true`, the load balancer sits in the private
subnets and proxy-to-auth traffic stays inside the VPC. Clients reach the
cluster in one of these ways:

- PrivateLink: set `nlb_privatelink_enabled = true` and have consumers create
  endpoints for the endpoint service.
- A VPN or Direct Connect that routes into the cluster VPC.
- A bastion or workstation inside the VPC.

### Internet-facing load balancer

Set `nlb_internal = false` and pass `vpc_public_subnet_ids` to expose the
cluster on the internet. The proxies then reach auth through the load
balancer's public address, so their traffic arrives from the VPC's NAT gateway
IPs and the security group rejects it. Allow those IPs on `:3025`:

```hcl
module "teleport_cluster" {
  # ... required inputs ...

  nlb_internal           = false
  vpc_public_subnet_ids  = ["subnet-0123456789abcdef2", "subnet-0123456789abcdef3"]
  nlb_allowed_cidrs      = ["0.0.0.0/0"]
  nlb_auth_allowed_cidrs = ["203.0.113.10/32", "203.0.113.11/32"] # VPC NAT EIPs
}
```

Teleport still requires mutual TLS on `:3025`, but keep the list to the NAT
gateway IPs.

### Access over PrivateLink

PrivateLink lets consumers in other VPCs and accounts reach Teleport without
the public internet:

```hcl
module "teleport_cluster" {
  # ... required inputs ...

  nlb_privatelink_enabled = true
  nlb_privatelink_config = {
    acceptance_required = true
    allowed_principals = [
      "arn:aws:iam::111111111111:root",
      "arn:aws:iam::222222222222:root",
    ]
  }
}
```

Consumers create an `aws_vpc_endpoint` for the service name in
`teleport_nlb_vpce_service_name`. Only `:443` is reachable through it.

If you set `nlb_privatelink_config.private_dns_name`, the module adds the
Route 53 TXT record AWS needs to verify the name, in `dns_parent_zone_id`.
Consumers can then turn on `private_dns_enabled` on their endpoints.

Private DNS takes over the cluster name in every VPC with a consumer endpoint,
including the cluster's own VPC if it has one. There, proxy-to-auth traffic
goes through the endpoint and, with an internet-facing load balancer, times
out on `:3025`. Set `teleport_auth_address` to the load balancer's own DNS name
to keep that traffic off PrivateLink:

```hcl
teleport_auth_address = module.teleport_cluster.teleport_nlb_dns_name
```

## Certificate key type

The auth servers get the proxies' wildcard certificate from Let's Encrypt with
certbot, which issues ECDSA P-256 keys by default. Set
`teleport_letsencrypt_key_type` to request another key type:

```hcl
module "teleport_cluster" {
  # ... required inputs ...

  teleport_letsencrypt_key_type = "rsa-4096"
}
```

An existing certificate changes at the first hourly renewal check on an auth
server launched with the setting, and the proxies load it within the hour.
Auth servers are replaced daily; replace them sooner to apply it sooner.

## Submodules

- [`teleport-ssh-tunnel`](modules/teleport-ssh-tunnel) opens an SSH tunnel
  through a Teleport node, for providers that need a direct connection.
- [`teleport-db-login`](modules/teleport-db-login) runs `tsh db login` and
  returns the host, port and certificates for a database provider.

## Upgrading

### From v1 to v2

v2 targets Teleport 18 and has breaking changes:

1. One load balancer replaces the separate auth and proxy load balancers. AWS
   replaces them and their target groups; the Route 53 proxy records move in
   place with `moved` blocks.
2. TLS routing is required. The proxy uses config `version: v2` and listens
   only on `:3080`, behind `:443`, and auth sets
   `proxy_listener_mode: multiplex`; see Teleport issue
   [#57009](https://github.com/gravitational/teleport/issues/57009). SSH,
   Kubernetes and database traffic all use `:443`.
3. The `node` role is gone: `module.node_servers`, `instance_config.node` and
   the `teleport_node_config` output. Existing node groups are destroyed on
   the next apply.
4. `vpc_security_group_allowed_cidrs` and `instance_config.*.allowed_cidrs` are
   gone. Use `nlb_allowed_cidrs`.
5. The load balancer sends PROXY protocol v2 to the proxies. Direct connections
   to `:3080` are rejected.
6. `nlb_internal` defaults to `true`. v1 was internet-facing. Set
   `nlb_internal = false` and `vpc_public_subnet_ids` to keep public access.
7. `ddb_deletion_protection_enabled` and `nlb_deletion_protection` are
   replaced by `deletion_protection_enabled`, which defaults to the opposite
   of `teleport_experimental_mode`.
8. Terraform 1.9.0 or later is required.

## License

Apache-2.0. See [LICENSE](LICENSE).
