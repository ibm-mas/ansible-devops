# servicemesh_domain_config

Configures Routes, Services, Gateway deployments and Istio configuration to route external requests to MAS through an installed [Red Hat OpenShift Service Mesh](https://docs.redhat.com/en/documentation/red_hat_openshift_service_mesh) instance.

This role is a **sample implementation** that can be run directly from this collection. It is **standalone**: it is not run by the MAS install pipelines. Run it after Service Mesh has been installed (see the `servicemesh` role) and MAS has been installed with Service Mesh enabled (see `mas_use_service_mesh` and `mas_manual_route_mgmt` in the `suite_install` role).

## How It Works

With manual route management enabled, MAS does not create OpenShift Routes. Instead it writes a `routeref-*` ConfigMap into each application namespace (`mas-{mas_instance}-{app}`), which holds the definition of the Route. This role builds the routing configuration from those ConfigMaps.

The role:

1. Fails if no Istio control plane in `servicemesh_namespace` is `Ready`.
2. Creates the gateway namespace (`servicemesh_gateway_namespace`), labelled for sidecar injection.
3. Applies the mesh observability resources: a `Telemetry` resource, an `istiod` `ServiceMonitor`, `istio-proxy` `PodMonitor`s and Kiali monitoring access.
4. Applies the NetworkPolicies listed in the table below.
5. For each `routeref-*` ConfigMap, creates in the gateway namespace a gateway `Deployment` and `Service`, an Istio passthrough `Gateway`, a `VirtualService` to the original MAS service, and an OpenShift `Route` with the host and TLS termination from the ConfigMap.

The NetworkPolicies each select all pods (`podSelector: {}`) in the namespace:

| Policy | Type | Where | What it allows |
|--------|------|-------|----------------|
| `allow-prometheus-scraping` | Ingress | Each MAS namespace and the gateway namespace | TCP `15020` (`istio-proxy` metrics), only from the `openshift-monitoring` and `openshift-user-workload-monitoring` namespaces |
| `allow-all-egress` | Egress | Each MAS namespace, not the gateway namespace | Egress to any destination on any port, so that sidecars can reach `istiod` and MAS pods can still reach the services they depend on. This is the same policy applied by `suite_install` and `suite_app_install` when `mas_use_service_mesh` is `true` |
| `allow-openshift-ingress` | Ingress | Gateway namespace only | Ingress from the OpenShift router (`openshift-ingress` and the namespaces in the `network.openshift.io/policy-group: ingress` group) |

Every MAS application namespace is processed unless `mas_app_id` is set. Run the role again if you later install further MAS applications, or configure anything else in MAS that creates a new route.

## Role Variables

| Variable | Required | Default |
|----------|----------|---------|
| [`mas_instance`](#mas_instance) | Yes | None |
| [`mas_domain`](#mas_domain) | No | None |
| [`mas_app_id`](#mas_app_id) | No | All MAS namespaces |
| [`servicemesh_namespace`](#servicemesh_namespace) | No | `istio-system` |
| [`servicemesh_gateway_namespace`](#servicemesh_gateway_namespace) | No | `mas-{mas_instance}-servicemesh` |
| [`gateway_strategy`](#gateway_strategy) | No | `many_gateways` |

### Domain Routing

#### mas_domain

The external domain URL for which request handling will be configured.

- **Optional**
- Environment Variable: `MAS_DOMAIN`
- Default: None but task resolves MAS_DOMAIN as `{mas_instance}.{cluster ingress domain}` from `ingresses.config.openshift.io/cluster`

#### mas_app_id

Limit the configuration to a single MAS application namespace (`mas-{mas_instance}-{mas_app_id}`), for example `manage` or `core`.

- **Optional**
- Environment Variable: `MAS_APP_ID`
- Default: None (the `core`, `facilities`, `iot`, `manage`, `monitor`, `optimizer` and `predict` namespaces are all configured)

Namespaces that have no `routeref-*` ConfigMaps are skipped.

#### mas_instance

The instance of MAS to which requests will be routed.

- **Required**
- Environment Variable: `MAS_INSTANCE_ID`
- Default: None

The `domain` specified in this MAS instance must match `mas_domain`, or requests will be incorrectly routed. Multiple MAS instances may be configured on a cluster with the same domain, allowing traffic to a domain to be switched from one instance to another.

#### servicemesh_namespace

The namespace in which the Istio control plane is deployed.

- **Optional**
- Environment Variable: `SERVICEMESH_NAMESPACE`
- Default: `istio-system`

#### servicemesh_gateway_namespace

The namespace into which the service mesh domain configuration will be installed.

- **Optional**
- Environment Variable: `SERVICEMESH_GATEWAY_NAMESPACE`
- Default: `mas-{mas_instance}-servicemesh`

When controlling traffic between multiple MAS instances, this variable allows an independent namespace for the routing configuration to be used, without using the name of either instance.

#### gateway_strategy

Strategy used to create the gateways for the MAS routes.

- **Optional**
- Environment Variable: `GATEWAY_STRATEGY`
- Default: `many_gateways`

`many_gateways`, which creates a separate gateway for each `routeref-*` ConfigMap, is the only strategy currently provided.

## Example Playbook

```yaml
- hosts: localhost
  vars:
    mas_domain: "test92.apps.servicemesh-489.cp.fyre.ibm.com"
    mas_instance: "test92"
  roles:
    - ibm.mas_devops.servicemesh_domain_config
```

## License

EPL-2.0
