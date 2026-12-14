# Kafka role: ZooKeeper to KRaft changes (branch `kafka4xchanges1`)

This document records every change made to the `kafka` role, and the matching `cli` changes,
compared to `master`. It exists so the context is not lost. It is a working note, not user
documentation (see `README.md` for that).

- Compared against: the merge-base of `master` and `kafka4xchanges1`
  (`git diff $(git merge-base master HEAD)`). A plain `git diff master` also shows unrelated files
  because `master` has moved on since the branch was cut.
- ansible-devops: 23 files changed in the role (1650 insertions, 2190 deletions) in the commits on the
  branch, plus the **uncommitted** work listed in section 1.
- cli: 5 files changed.

Status legend used below: **[branch]** = commit already on `kafka4xchanges1` before this session,
**[commit da732d196]** = API version detection, committed this session, **[uncommitted]** = written this
session, not yet committed.

---
## 0. Why this change exists (the short version)

1. ZooKeeper is deprecated. Kafka 3.9.x is the last line that supports it, Kafka 4.x is KRaft only.
2. The role used to deploy a ZooKeeper cluster. It now deploys KRaft clusters built from `KafkaNodePool`
   resources, and the `upgrade` action migrates existing ZooKeeper clusters to KRaft.
3. Strimzi operators can only manage a narrow range of Kafka versions, and Strimzi 1.0 drops the
   `v1beta2` API. An existing cluster therefore cannot jump from operator 0.45 / Kafka 3.9.0 straight to
   the latest operator / Kafka 4.3.2. It has to be moved in stages (section 5): operators 0.46 and 0.49, then 1.x.

### Facts verified against the catalog and upstream (not from memory)

| Operator | Kafka versions it supports | `Kafka` CRD API |
|---|---|---|
| 0.45.1 | 3.8.0 to 3.9.1 | `v1beta2` only |
| 0.46.1 | 3.9.0, 4.0.0 | `v1beta2` only |
| 0.48.0 | 4.0.0, 4.1.0 | `v1beta2` only |
| 0.49.1 | 4.0.0 to 4.1.1 | `v1` (storage still `v1beta2`) |
| 0.51.0 | 4.1.0 to 4.2.0 | `v1` (storage still `v1beta2`) |
| 1.0.1 | 4.1.0 to 4.2.0 | `v1` only (storage `v1`) |
| 1.3.2 | 4.2.0 to 4.3.2 | `v1` only |

Source: `kafka-versions.yaml` and `040-Crd-kafka.yaml` of each upstream tag, and the
`PackageManifest` on the test cluster. OLM refuses to install an operator whose CRDs drop an API version
that is still in `status.storedVersions` of the existing CRDs, which is what blocked the first attempt:
`risk of data loss updating "kafkabridges.kafka.strimzi.io": new CRD removes version v1beta2 that is
listed as a stored version on the existing CRD`.

---

## 1. Files in the role, grouped by status

### Already on the branch before this session [branch]

| File | Change |
|---|---|
| `defaults/main.yaml` | default Kafka version 3.9.0 / 3.8.0 changed to 4.3.2; `kafka_allow_rollback` added |
| `tasks/provider/redhat/install.yml` | refuses to install over an existing ZooKeeper cluster |
| `tasks/provider/redhat/install-kafka.yml` | KRaft templates, node pool CRD wait, operator channel pin removed |
| `tasks/provider/redhat/migrate.yml` (new) | ZooKeeper to KRaft migration |
| `tasks/provider/redhat/rollback-operator.yml` (new) | AMQ Streams only: roll the operator back to `amq-streams-2.9.x` |
| `tasks/provider/redhat/upgrade-operator-after-rollback.yml` (new) | AMQ Streams only: upgrade back after migration |
| `tasks/provider/redhat/upgrade.yml` | detect operator and cluster state, rollback, migrate |
| `tasks/provider/redhat/prepare-kafka-upgrade.yml` | early exit if already on the target channel, KRaft and Ready |
| `tasks/provider/redhat/run-kafka-subscription-upgrade.yml` | delete/recreate subscription instead of patching the channel |
| `tasks/provider/strimzi/upgrade.yml` | entry point for the strimzi provider upgrade |
| `tasks/determine-storage-classes.yml` | ZooKeeper storage removed |
| `templates/redhat/clusters/small.yml.j2`, `large.yml.j2` | node pools plus a `Kafka` CR with no ZooKeeper |
| `templates/redhat/nodepools/controller.yml.j2` (new), `broker.yml.j2` (new, removed this session) | node pool templates for the migration |
| `templates/redhat/logging-configmap.yml.j2` | Log4j 1 to Log4j 2 |
| `templates/redhat/masuser.yml.j2` | `operation` to `operations` list |
| `templates/redhat/metrics-configmap.yml.j2` | ZooKeeper JMX rules removed |
| `templates/redhat/dashboards*/kafka-zookeeper.yml.j2` | ZooKeeper dashboards deleted |
| `tasks/provider/redhat/run-kafka-instances-upgrade.yml`, `check-kafka-instances-upgrade.yml` | deleted |
| `README.md` | documents `kafka_allow_rollback` |

### Committed this session [commit da732d196]

API version detection: `detect-kafka-api-version.yml` (new) plus replacing every hardcoded
`kafka.strimzi.io/v1` with `kafka.strimzi.io/{{ kafka_api_version }}` in 13 files.

### Uncommitted work from this session [uncommitted]

New files:
`determine-node-pools.yml`, `strimzi-get-operator-version.yml`, `strimzi-prepare-v1.yml`,
`strimzi-run-stage.yml`, `strimzi-run-v1-conversion.yml`, `strimzi-staged-upgrade.yml`,
`strimzi-switch-channel.yml`, `wait-kafka-ready.yml`, `templates/redhat/nodepools/broker-adopt.yml.j2`,
`templates/redhat/v1-api-conversion.yml.j2`, and this file.

Modified: `defaults/main.yaml`, `determine-storage-classes.yml`, `install-kafka.yml`, `migrate.yml`,
`run-kafka-subscription-upgrade.yml`, `strimzi/upgrade.yml`, `clusters/small.yml.j2`,
`clusters/large.yml.j2`, `masuser.yml.j2`, `nodepools/controller.yml.j2`.

Deleted: `templates/redhat/nodepools/broker.yml.j2` (replaced by `broker-adopt.yml.j2`).

All paths below are relative to `ibm/mas_devops/roles/kafka/`.

---

## 2. `defaults/main.yaml`

| Lines (in the new file) | Change vs master | Why |
|---|---|---|
| `kafka_allow_rollback` | New. Reads `KAFKA_ALLOW_ROLLBACK`, default `false`. [branch] | Gate for the AMQ Streams operator rollback. Strimzi does not use it. |
| `kafka_defaults.strimzi.version` | `3.9.0` to `4.3.2`. [branch] | New default Kafka version. Only valid for a fresh install or after the staged upgrade. |
| `kafka_defaults.redhat.version` | `3.8.0` to `4.2.0`. | AMQ Streams (Streams for Apache Kafka 3.2) supports Kafka 4.1.0 and 4.2.0 only. |
| `kafka_controller_storage_class` | New. Reads `KAFKA_CONTROLLER_STORAGE_CLASS`. [uncommitted] | Controllers only store metadata. They can use a different class from brokers. Defaults to the broker class in `determine-storage-classes.yml`. |
| `kafka_controller_storage_size` | New. Reads `KAFKA_CONTROLLER_STORAGE_SIZE`, default `20Gi`. [uncommitted] | The branch gave controllers the broker size (100Gi by default), which is wasteful. |
| `kafka_broker_pool_name`, `kafka_controller_pool_name` | New. `kafka` and `controller`. | Pool names are now variables, so an existing cluster's pools can be reused instead of creating new ones. Strimzi names pods `<cluster>-<pool>-<id>`, so a fresh install gets `<cluster>-kafka-N` and `<cluster>-controller-N` (no repeated cluster name). Overridden by `determine-node-pools.yml`. |
| `kafka_broker_replicas`, `kafka_controller_replicas` | New. `3`. [uncommitted] | Same reason, replicas come from the existing pool when there is one. |
| `kafka_broker_delete_claim`, `kafka_controller_delete_claim` | New. `true`. [uncommitted] | Same reason. Existing pools keep their own value. Fresh installs keep the old behaviour. |
| `kafka_strimzi_upgrade_stages` | New list of two stages. [uncommitted] | The operator stage table, see section 5. |
| comment above `zookeeper_storage_*` | Variables kept, comment says they are ignored. [uncommitted] | Existing pipelines and Tekton params still set them. Removing them would break those. |

---

## 3. Fresh install path (KRaft only)

### `tasks/provider/redhat/install.yml` [branch]
- Runs `detect-kafka-api-version.yml` [commit da732d196], then looks up an existing `Kafka` CR and
  `Subscription`.
- If a cluster exists in `ZooKeeper` mode it fails with instructions to run `KAFKA_ACTION=upgrade`.
- If a KRaft cluster exists it prints that it will be updated. `install-kafka.yml` is only included when
  there is no existing cluster.

### `tasks/provider/redhat/install-kafka.yml`
| Change | Status | Why |
|---|---|---|
| Removed the two ZooKeeper storage lines from the debug output | branch | No ZooKeeper. |
| `package_channel` is now `kafka_default_channel`, the `strimzi-0.45.x` pin is removed | branch | The old pin kept Strimzi on 0.45. **Side effect:** this is what made the first upgrade jump straight to `strimzi-1.x`. Section 5 puts a guard in front of it. |
| Waits for `kafkanodepools.kafka.strimzi.io` CRD | branch | Node pools are required now. |
| Includes `detect-kafka-api-version.yml` after the CRD waits | commit da732d196 | The API version can change when the operator is installed or upgraded. |
| "Check for existing ZooKeeper cluster before deploying" block | branch | Defensive duplicate of the check in `install.yml`, because `run-kafka-subscription-upgrade.yml` also reaches this file. |
| `include_tasks: determine-node-pools.yml` | uncommitted | Reuses the existing pools' names, replicas and storage so applying the template cannot create a second set of brokers. |
| Cluster template is chosen by `kafka_cluster_size` | branch | `small.yml.j2` or `large.yml.j2`. |
| `api_version` of the status lookup uses `kafka_api_version` | commit da732d196 | |
| Sets `kafka_provider_name` if not set | branch | Needed when this file is reached from the upgrade path. |

### `tasks/determine-storage-classes.yml`
| Change | Status | Why |
|---|---|---|
| ZooKeeper storage class default and assert removed | branch | No ZooKeeper, a missing class must not fail the run. |
| New task defaulting `kafka_controller_storage_class` to `kafka_storage_class` | uncommitted | |
| New task printing "ZOOKEEPER_STORAGE_CLASS is ignored" when it is set | uncommitted | Tells users the setting no longer does anything. |
| Debug line shows the controller class instead of the ZooKeeper class | branch/uncommitted | |

### `templates/redhat/clusters/small.yml.j2` and `large.yml.j2`
Both files have the same structure. `large` differs only in sizes: controller and broker pods get 8Gi memory
and 2 to 4 CPU, and `jvmOptions` is `6156m`. `small` uses 4Gi and 1 to 2 CPU, and `3072m`.

Each file is three YAML documents:
1. `KafkaNodePool` for the controllers (role `controller`, 3 replicas by default).
2. `KafkaNodePool` for the brokers (role `broker`, 3 replicas by default).
3. The `Kafka` CR.

| Change | Status |
|---|---|
| Pools are separate resources, one for controllers and one for brokers | branch |
| `apiVersion` uses `{{ kafka_api_version }}` for all three documents | commit da732d196 |
| Pool names, replicas, deleteClaim, and storage class/size come from variables | uncommitted |
| Controller storage uses `kafka_controller_storage_*` | uncommitted |
| `Kafka` CR gets annotations `strimzi.io/node-pools: enabled` and `strimzi.io/kraft: enabled` | branch |
| `spec.kafka.replicas`, `resources` and `storage` removed (now on the pools) | branch |
| `log.message.format.version` removed | branch |
| `spec.zookeeper` block removed | branch |
| `entityOperator.tlsSidecar` and `topicOperator.zookeeperSessionTimeoutSeconds` removed | branch |
| `metadataVersion` removed | uncommitted. It was set to the full Kafka version, e.g. `4.3.2`, which is not a valid metadata version (`4.3-IV0`). Strimzi now chooses it. |
| `kraftMetadata: shared` on pool volumes | branch. **Risk:** not verified against the 0.45/0.46 operators. It was accepted by the 0.45.1 CRD on the test cluster. |

Known open item: the broker anti-affinity label still reads `strimzi.io/name = <cluster>-kafka`. On the
test cluster the pod label is `mas-monitork3-system-kafka`, so it matches.

### `templates/redhat/masuser.yml.j2`
| Change | Status |
|---|---|
| `apiVersion` uses `kafka_api_version` | commit da732d196 |
| Every ACL `operation: All` became `operations: [All]` | branch |
| Duplicate `cluster` ACL entry removed, the cluster ACL has no `name` or `patternType` | branch |
| The conditional I added in da732d196 (`operations` on v1, `operation` on v1beta2) was **removed** | uncommitted. The 0.45.1 CRD on the test cluster accepts both `operation` and `operations` on `v1beta2`, so one form works on both API versions. |

### `templates/redhat/logging-configmap.yml.j2` [branch]
Log4j 1 properties replaced by Log4j 2 (`rootLogger.level`, `appender.stdout.*`, `logger.<name>.*`).
Kafka 4.x ships Log4j 2. **Risk (not verified):** Kafka 3.9.x uses Log4j 1, so applying this Log4j 2
ConfigMap to a cluster still running Kafka 3.x (for example a fresh install with `KAFKA_VERSION=3.9.0`)
may break logging. On the test cluster the ConfigMap `kafka-logging-config` still holds the old Log4j 1
content because the role has not reached `install-kafka.yml` yet. The staged upgrade only reaches it in the
final step, when Kafka is already on 4.x.

### `templates/redhat/metrics-configmap.yml.j2` [branch]
Removed the `zookeeper-metrics-config.yml` key (31 lines of JMX exporter rules).

### Dashboards [branch, completed this session]
`templates/redhat/dashboards/kafka-zookeeper.yml.j2` (1700 lines) and the v5 copy were already deleted
on the branch. `install-kafka.yml` applies the dashboards with a glob over the directory, so no task needs
to change. I did **not** search the rest of the repo for other references to these file names.

---

## 4. API version detection [commit da732d196]

Problem found on the test cluster: the branch hardcoded `kafka.strimzi.io/v1`, but operator 0.45.1 only serves
`v1beta2`, so `k8s_info` returned `api_found: false`, which the role reported as "Kafka instance not found".

- `tasks/provider/redhat/detect-kafka-api-version.yml` (new): reads the `kafkas.kafka.strimzi.io` CRD, sets
  `kafka_api_version` to `v1` if `v1` is served, else `v1beta2`. If the CRD does not exist yet it defaults to `v1`.
- 35 hardcoded `kafka.strimzi.io/v1` references in tasks and templates now use the variable.
- Detection is called at the start of `strimzi/upgrade.yml`, `redhat/upgrade.yml`, `redhat/install.yml`,
  `redhat/migrate.yml`, after the CRD waits in `install-kafka.yml`, after the operator is replaced in
  `upgrade-operator-after-rollback.yml`, and (uncommitted) in `run-kafka-subscription-upgrade.yml`.
- `strimzi/upgrade.yml` now fails with "API not available, is the operator installed" when `api_found` is
  false, and the "not found" message tells the user to set `KAFKA_CLUSTER_NAME`.

### Cluster name when none is given (`tasks/provider/redhat/resolve-kafka-cluster-name.yml`)

`mas update` runs the role with only `KAFKA_ACTION`, `KAFKA_NAMESPACE` and `KAFKA_PROVIDER`, so
`KAFKA_CLUSTER_NAME` is empty and `kafka_cluster_name` would fall back to `maskafka`. The `master` upgrade code did
not need a name because it listed every `Kafka` in the namespace. This branch reads one instance by name, so the
upgrade entry points (`strimzi/upgrade.yml` and `redhat/upgrade.yml`) now include this task first:

- `KAFKA_CLUSTER_NAME` set: nothing changes, that instance is used.
- Not set and exactly one `Kafka` in `KAFKA_NAMESPACE`: that instance's name is used.
- Not set and several instances: the role fails and lists their names. It does not touch any of them.
- Not set and none: `kafka_cluster_name` stays the default, so the existing "not found" message is shown.

Known limitation: one Kafka instance per namespace is supported. `master` patched the version on every instance in
the namespace. Doing that here would need the migration for each instance before the operator moves, and the
operator stages and the `v1` conversion (operator and CRDs are shared) run once. Left for later.

Tested on `monitork3` (AMQ Streams, KRaft cluster, no `KAFKA_CLUSTER_NAME`): the name resolved to
`mas-monitork3-system` and the run ended with `failed=0`.

---

## 5. Upgrade path for an existing cluster

### Entry point, `tasks/provider/strimzi/upgrade.yml` [uncommitted rewrite of the branch version]
Order of operations in a single run:
1. Detect the API version.
2. Look up the `Kafka` CR. Fail with a clear message if the API or the cluster is missing.
3. If `status.kafkaMetadataState == ZooKeeper`, run `migrate.yml` (section 6).
4. Re-read the `Kafka` CR (migration changes it).
5. `strimzi-staged-upgrade.yml`: take the operator through the stages below.
6. Reset `migration_needed`, then include `redhat/upgrade.yml` for the final move to the default channel
   and the requested Kafka version.

On the branch, step 5 did not exist and the play ended with `meta: end_play` right after the migration,
so the user had to run the upgrade twice and the second run jumped straight to the newest channel.

### Stage table (`kafka_strimzi_upgrade_stages` in `defaults/main.yaml`)
| Stage | Operator channel | Kafka moved to | Extra |
|---|---|---|---|
| 1 | `strimzi-0.46.x` | `4.0.0` | |
| 2 | `strimzi-0.49.x` | `4.0.0` (already there, so Kafka is not moved) | `prepare_v1: true` runs `strimzi-prepare-v1.yml` first |
| final | default channel (`strimzi-1.x`) | `KAFKA_VERSION` (4.3.2) | CRD conversion, then guard, then switch |

A stage is skipped when the installed operator is already at or above `stage.operator` (compared with
`version()`). **0.47/0.48 are skipped on purpose**, both operators support Kafka 4.0/4.1 so 0.46 to 0.49 is
a valid OLM path (the catalog channels list every earlier entry, `replaces` is empty).

**The 0.51 stage and the Kafka 4.1.1 and 4.2.0 steps were removed.** They were tested by hand and are not needed:
- 0.46.1 is the only operator that supports both Kafka 3.9.0 and 4.0.0, and 0.49 is the first that serves `v1`,
  so neither stage can be skipped.
- On `strimzi-1.x` (1.3.2) the operator reports `UnsupportedKafkaVersionException` for Kafka 4.0.0 until
  `spec.kafka.version` is patched. A single patch from 4.0.0 to 4.3.2 then worked and the cluster went Ready, with
  the offsets and the message checksum unchanged. The role does this in its final step.
- A direct jump from 0.45.1 to `strimzi-1.x` fails in OLM (`new CRD removes version v1beta2 that is listed as a
  stored version`), so the 0.46 and 0.49 stages and the conversion to `v1` storage stay.

### New helper files [uncommitted]
| File | Purpose |
|---|---|
| `strimzi-get-operator-version.yml` | Sets `kafka_current_operator_csv` and `kafka_current_operator_version` from the subscription's `installedCSV`. |
| `strimzi-staged-upgrade.yml` | Asserts the cluster is `KRaft` and `Ready` before any change, then loops the stage table, skipping stages already passed. |
| `strimzi-run-stage.yml` | One stage: optional `strimzi-prepare-v1.yml`, switch channel, re-detect API version, patch `spec.kafka.version`, wait for Ready. |
| `strimzi-switch-channel.yml` | Asserts the channel exists in the catalog, deletes the subscription and CSV, waits for the old deployment to go, applies the new subscription with `apply_subscription` (which honours `OLM_APPROVAL_MODE`), waits for `AtLatestKnown`. CRDs and `Kafka` resources are never touched. |
| `wait-kafka-ready.yml` | Waits for `Ready=True`, `observedGeneration == generation`, and optionally for `operatorLastSuccessfulVersion` and `kafkaVersion` to reach the expected values. `kafka_ready_wait_retries` x 20s (default 270, so 90 minutes, `KAFKA_READY_WAIT_RETRIES`). |
| `strimzi-prepare-v1.yml` | Before moving to 0.49: converts KafkaUser ACL `operation` to `operations`, copies `spec.kafka.resources` onto broker pools that have none, removes `spec.kafka.resources` from the `Kafka` CR, waits for Ready. Based on the 0.49.1 docs (`ref-kafka-v1-changes.adoc`). |
| `strimzi-run-v1-conversion.yml` and `templates/redhat/v1-api-conversion.yml.j2` | Runs the Strimzi `v1-api-conversion.sh` tool (`convert-resource`, then `crd-upgrade`) as a Job using the running operator's image, with a service account and cluster role that are removed afterwards. **Run on a cluster, passed** (full ZooKeeper upgrade, see section 10). It still creates a ClusterRole and ClusterRoleBinding, which the product does not allow. |

### `tasks/provider/redhat/run-kafka-subscription-upgrade.yml`
Branch version [branch]: lists Kafka clusters, deletes the subscription and the CSV, waits, then includes
`install-kafka.yml`. This replaced the original "patch the channel and wait for approval" logic.

Added this session [uncommitted], inserted before the subscription is deleted:
- Re-detect the API version.
- Look up all Strimzi CRDs and compute which ones still list `v1beta2` in `status.storedVersions`.
- For the strimzi provider with `v1` served and v1beta2 still stored, run the two conversion jobs.
- Guard: if the target channel is `stable` or `strimzi-<N>.` with N >= 1, **assert that no CRD stores
  `v1beta2`**, and fail before the operator is removed if one does. This is the check that would have stopped
  the first failure, which left the cluster with no operator.

### `tasks/provider/redhat/upgrade.yml` and `prepare-kafka-upgrade.yml` [branch]
- `upgrade.yml`: reads the operator CSV by the display name `Streams for Apache Kafka`, so it is
  **AMQ Streams only**. For Strimzi (display name `Strimzi`) `current_operator_version` is not set and the
  `operator_is_kraft_only` logic is skipped. It handles three cases: rollback (3.x operator, ZooKeeper cluster),
  migration, and the normal path into `prepare-kafka-upgrade.yml`. `strimzi/upgrade.yml` now includes it only
  as the last step.
- `prepare-kafka-upgrade.yml`: if the subscription is already on the default channel, and the cluster is
  `KRaft` and `Ready`, ends the play ("no action required"). Otherwise runs the subscription upgrade.

### AMQ Streams upgrade flow [branch]
AMQ Streams ships Kafka 4.1 and 4.2 only (operator 3.2.x, channels `stable`, `amq-streams-3.2.x`), so the
default Kafka version for `redhat` is `4.2.0` (the Strimzi staged upgrade does not apply). The 2.9.x operator is the
last one that can run the ZooKeeper to KRaft migration: a 3.2.x operator reports
`supports only KRaft-based Apache Kafka clusters` for a ZooKeeper cluster.

Flow of `upgrade` for AMQ Streams:
1. The migration runs on the `amq-streams-2.9.x` operator (`migrate.yml`). If the cluster is on a 3.x operator
   and `KAFKA_ALLOW_ROLLBACK=true`, `rollback-operator.yml` first moves the subscription back to 2.9.x.
2. `convert-kafkauser-acls.yml` (new) rewrites the `KafkaUser` ACLs from `operation` to `operations`. The
   `kafkausers` CRD of the 3.2.x operator requires `operations`, and without this OLM fails the install plan
   (`updated validation is too restrictive ... operations: Required value`) after the old operator is gone.
3. The subscription moves to the default channel. After a rollback this is done by
   `upgrade-operator-after-rollback.yml`. Otherwise `prepare-kafka-upgrade.yml` runs after the migration, so
   there is no longer a "run the upgrade again" step.
4. The `kafka-logging-config` ConfigMap is rewritten as Log4j 2 (Kafka 4.2 crash-loops with
   `No type attribute provided for component log4j` on the Log4j 1 format).
5. Only `spec.kafka.version` is patched. `metadataVersion` is left to the operator (the old patch set it to the
   plain Kafka version, which is not a valid metadata version). The role then waits with `wait-kafka-ready.yml`.

No staged versions are needed: the 3.2.x operator accepts a patch from 3.9.0 straight to 4.2.0 on a KRaft
cluster in practice (tested 3.9.0 to 4.1.0 to 4.2.0 by hand, and 3.9.0 to 4.2.0 through the role).

`prepare-kafka-upgrade.yml` now only exits early when the subscription is on the default channel and the cluster is
KRaft, Ready **and** on `KAFKA_VERSION`. When the channel matches but the Kafka version does not, it runs
`install-kafka.yml`. `install-kafka.yml` also waits (`wait-kafka-ready.yml`) for the operator to reconcile the
generation it applied before it reads the listener status.

Tested live for AMQ (a Kafka 3.9.0 ZooKeeper cluster built with the `master` role on `amq-streams-2.9.x`, 900 test
messages): the ZooKeeper to KRaft migration, then the move to `stable` and Kafka 4.2.0, both through the role, with
the offsets and the message checksum unchanged afterwards. A repeat `upgrade` on the finished cluster changed
nothing (`changed=0`). The migration and the move to 4.2.0 happened in two runs, because the first run stopped at
the OLM failure that `convert-kafkauser-acls.yml` now prevents, so migration plus move in one single run was not
tested. A fresh AMQ install through the new role was not tested either.

Not verified for AMQ: the staged v1beta2 to v1 conversion (the 3.2.2 CRDs still serve and store `v1beta2`, and a
later AMQ release that drops it would need the conversion that only the Strimzi path runs).

---

## 6. ZooKeeper to KRaft migration (`tasks/provider/redhat/migrate.yml`)

The branch version created pools named `<cluster>-controller` and `<cluster>-broker`. On the test cluster this
**replaced the brokers**: the old pods `mas-monitork3-system-kafka-N` and their PVCs
`data-0-mas-monitork3-system-kafka-N` were gone, and new ones named
`mas-monitork3-system-mas-monitork3-system-broker-N` had been created 27 minutes earlier. The
documented procedure (`proc-migrating-clusters-node-pools.adoc`, Strimzi 0.45.1) says:

> To preserve cluster data and the names of its nodes and resources, the node pool name must be `kafka`.
> Otherwise, nodes and resources are created with new names, including the persistent volume storage used by
> the nodes. Consequently, your previous data may not be available.

Message data is **not copied** during a ZooKeeper to KRaft migration. Only the metadata moves. The brokers
keep their PVCs and node IDs, but only if the pool is named `kafka`.

Rewritten this session [uncommitted]. Steps in order:

| Step | What it does | Why |
|---|---|---|
| 1 | Detect API version, look up the `Kafka` CR, assert `kafkaMetadataState == ZooKeeper`. | Unchanged from the branch. |
| 2 | Save a copy of the `Kafka` CR to `./<cluster>-backup.yml`. | Unchanged. |
| 3 | Set `kafka_broker_pool_name: kafka`. Assert the CR has `spec.kafka.replicas` and `storage`. | The pool name that adopts the brokers. Fails before any change if the CR cannot be read. |
| 4 | Build `kafka_adopt_storage`, a copy of the existing storage with `deleteClaim: false` on every volume. | So deleting the pool can never delete the data volumes. Strimzi's own example uses `false`. |
| 5 | Apply `templates/redhat/nodepools/broker-adopt.yml.j2`: role `broker`, replicas, storage and resources copied from the `Kafka` CR. | No rolling update at this point. |
| 6 | Annotate `strimzi.io/node-pools: enabled` and `strimzi.io/kraft: disabled`. | Documented step. |
| 7 | Wait for `Ready`, then assert the broker pods are still named `<cluster>-kafka-N` and that the count matches. | **Safety check.** Fails before controllers are added if the brokers were renamed. |
| 8 | Apply `controller.yml.j2` and immediately annotate `strimzi.io/kraft: migration`. | The docs say do these two together, controller errors in a ZooKeeper cluster are expected until the annotation is applied. |
| 9 | Wait for `kafkaMetadataState == KRaftPostMigration` (30 x 30s). | Documented. |
| 10 | Annotate `strimzi.io/kraft: enabled`. | **Point of no return.** After this the migration cannot be rolled back. |
| 11 | Remove `spec.zookeeper` and wait for `KRaft` and for the ZooKeeper pods to go. | Unchanged. |
| 12 | Remove deprecated fields: `kafka.replicas`, **`kafka.resources` (new)**, `kafka.storage`, `config.log.message.format.version`, `topicOperator.zookeeperSessionTimeoutSeconds`, `entityOperator.tlsSidecar`. | `kafka.resources` is removed because the resources now live on the broker pool. |
| 13 | Assert `kafkaMetadataState == KRaft`. | |

Not done yet:
- A check that the **unidirectional Topic Operator** is in use before migrating. The Strimzi docs and a web
  source both say it is required.
- A before and after comparison of topic and partition counts and offsets.
- This path has **not been tested** against a real ZooKeeper cluster. The test cluster was already migrated by
  the old code.

`templates/redhat/nodepools/controller.yml.j2` [uncommitted]: now uses pool name, replica, storage and
`deleteClaim` variables, and sets resources (4Gi memory, 1 to 2 CPU) explicitly, the old one had none.
`templates/redhat/nodepools/broker-adopt.yml.j2` (new): renders the adopting pool with `to_json` for storage
and resources. `templates/redhat/nodepools/broker.yml.j2` is deleted because it created a pool with the wrong name.

---

## 7. `determine-node-pools.yml` [uncommitted]

Looks up `KafkaNodePool` resources labelled `strimzi.io/cluster=<cluster>`. If a pool with role `broker`
exists it takes over `kafka_broker_pool_name`, `kafka_broker_replicas`, `kafka_broker_delete_claim`, and the
storage class and size. The same is done for a controller-only pool. Storage class and size are taken from
the existing pool because a volume's storage class cannot be changed in place. If no pools exist the defaults
apply. It is called from `install-kafka.yml` before the cluster template is applied, so re-running install,
or the final step of an upgrade, cannot create a second set of brokers.

---

## 8. CLI changes (`cli` repo, branch `kafka4xchanges1`) [branch]

| File | Change | Why / risk |
|---|---|---|
| `python/src/mas/cli/install/settings/kafkaSettings.py` | Default Kafka version prompt `3.9.0` to `4.3.2` (strimzi) and `3.8.0` to `4.2.0` (amq-streams). | Matches the role defaults. |
| `python/src/mas/cli/update/app.py` | `detectKafka` queries `kafka.strimzi.io/v1` instead of `v1beta2`. | **Bug on operators that serve only `v1beta2`**, the lookup finds nothing. Needs the same fallback as the role. |
| `python/src/mas/cli/must_gather/dependencies/kafka.py` | Collects `Kafka` and `KafkaUser` as `v1`. | Same risk on older operators. |
| `image/cli/app-root/src/finalizer.py` | `getKafkaVersion` tries `v1` then `v1beta2`. Cluster name stays `mas-<id>-system`. | The only place with a proper fallback. |
| `tekton/src/pipelines/taskdefs/dependencies/kafka.yml.j2` | Default `kafka_cluster_name` is `mas-<mas_instance_id>-system` (the `<id>-kfk` default was reverted). | Keeps the cluster name consistent with existing installs. This is the **install** pipeline only. |

`mas update` does not pass a cluster name (the `update-kafka` task in `mas-update.yml.j2` only passes
`kafka_action`, `kafka_namespace` and `kafka_provider`). The role handles that, see "Cluster name when none is
given" in section 4.

Not done in the CLI: `--kafka-allow-rollback`, ZooKeeper vs KRaft detection in `detectKafka`, unit tests.

---

## 9. State of the test cluster (`api.monitork3.cp.fyre.ibm.com`, namespace `strimzi`)

Recorded at the end of this session so you know what was changed by hand:

- Cluster `mas-monitork3-system`: `KRaft`, Kafka 3.9.0, pools `mas-monitork3-system-broker` and
  `mas-monitork3-system-controller` (the **old, wrongly named** pools from the branch migration).
- During the first run of the role the operator went `0.45.1` to `1.3.2`. OLM rejected `1.3.2`
  (`RequirementsNotMet`, stored `v1beta2` versions) and the role had already deleted the 0.45.1 operator, so
  the cluster ran with no operator. Fixed by hand: subscription to `strimzi-0.45.x` and then recreated on
  `strimzi-0.46.x`.
- Current operator: `strimzi-cluster-operator.v0.46.1`, `Succeeded`. All CRDs still store `v1beta2` and serve
  only `v1beta2`.
- The staged-upgrade run found operator 0.46.1 already installed (I had re-subscribed to
  `strimzi-0.46.x` by hand), so it skipped stage 1 and began stage 2, which runs `strimzi-prepare-v1.yml`
  before moving to 0.49. I stopped it by hand during the Ready wait that follows. What the prepare step
  changed: the `masuser` ACLs were converted to `operations`, `kafka.resources` was copied onto the broker
  pool (the pool now has 2 CPU/4Gi limits) and **removed from the `Kafka` CR**. The controller pool has
  no resources.
- That change rolled the brokers. `broker-2` was still in `ContainerCreating` at the last check, with the last
  event `Pulling image`, and the `Kafka` CR was `NotReady` (`FatalProblem`). The image is already on the node
  (`crictl pull` returned "up to date"). **The cause is not found.** I did not get as far as the kubelet
  logs or the NFS server `10.14.97.56`. I have not established that this is unrelated to the role's change.
- The Kafka CR still has `spec.kafka.version: 3.9.0`. No Kafka version bump has been applied.
- Two failed install pods in `mas-monitork3-pipelines` are unrelated.

---

## 10. Known problems and open items

1. **The v1 prepare step rolls the brokers.** Removing `spec.kafka.resources` from the `Kafka` CR and
   setting it on the pool changes the pod spec, which rolls every broker. In the one live run this was followed by
   a stuck broker (section 9). Decide whether that roll is acceptable at that point, and whether the step
   should wait for each broker. The step also runs before the operator is replaced, so a failure leaves the
   cluster on the old operator with the new pool settings.
2. `run-kafka-subscription-upgrade.yml`, the Strimzi final step: the CSV lookup and deletion use
   `kafka_sub_info.resources[0].status.currentCSV`. If the subscription has no `currentCSV` this fails.
3. `wait-kafka-ready.yml` never fails the run early if the operator reports `FatalProblem`, it only
   times out after `kafka_ready_wait_retries` x 20s.
4. The `kafka_version` stage values, `kraftMetadata: shared` on old operators and the Log4j 2 ConfigMap on
   3.x Kafka are unverified (sections 3 and 5).
5. AMQ Streams has no conversion to the `v1` API (see section 5), and the install-plan approval is Automatic.
6. The AMQ `masuser` ACL rewrite only touches `KafkaUser` resources in the Kafka namespace.
7. No automated tests. Only parse checks (`yaml`, Jinja), `ansible-playbook --syntax-check` for install and
   upgrade on both providers, a render test of `broker-adopt.yml.j2`, and one live partial run.
8. CLI gaps are listed at the end of section 8.
9. Strimzi data safety: the **adopt** path is not tested. The data question on the test cluster (whether the
   branch's migration lost message data) is unanswered. The broker data directories are about 1 MB.
10. **Found in live testing, fixed in the role:**
    - `strimzi-run-stage.yml` skipped a stage when only the operator version was checked, leaving the operator
      ahead of Kafka (0.51.0 with Kafka 3.9.0). It now runs a stage when either is behind, and decides once
      (a `when` on a block is re-evaluated for every task in it).
    - `strimzi-staged-upgrade.yml` read `status.kafkaMetadataState`, which is empty until the operator has
      reconciled after an operator change. It falls back to the `strimzi.io/kraft: enabled` annotation, and now
      waits for the cluster to be Ready, reconciled and at its `spec` version before starting.
    - Kafka 4.2.0 crash-loops on the old log4j 1 `kafka-logging-config` ConfigMap ("No type attribute provided
      for component log4j"). Kafka 4.0.0 and 4.1.1 started with it. The stage that moves to 4.2.0 or later now
      applies `logging-configmap.yml.j2` first. Confirmed on the test cluster: controller-4 recovered once the
      ConfigMap was replaced.
    - Node image pulls took 5 to 10 minutes per pod on the test cluster, so a stage takes 30 to 60 minutes.
      The default wait was raised from 40 to 90 minutes.
    - **Tested end to end:** a ZooKeeper cluster built with the `master` role (operator 0.45.1, Kafka 3.9.0, 900
      messages), then the role's `upgrade` on this branch. 272 tasks, 0 failed. It migrated to KRaft, went through 0.46.1
      (Kafka 4.0.0) and 0.49.1, converted the custom resources to `v1`, made `v1` the stored version, moved to
      `strimzi-1.x` (1.3.2) and Kafka 4.3.2. Result: Ready, no ZooKeeper pods, `storedVersions` is `["v1"]`, the
      offsets and the message checksum are unchanged.
    - **Manual tests that led to the stage change:** a direct jump from 0.45.1 to `strimzi-1.x` is rejected by OLM
      because the CRDs store `v1beta2`. The Strimzi conversion tool cannot run inside the operator pod, because the
      operator's service account has no access to CRDs. 1.3.2 accepts a patch from Kafka 4.0.0 straight to 4.3.2,
      so the 0.51 stage is not needed.
    - **Still open:** the `v1-api-conversion.yml.j2` template creates a ClusterRole and ClusterRoleBinding, which the
      product does not allow. Doing the conversion with Ansible tasks was tested by hand with `oc` only
      (`storage` flag on the CRDs, re-saving the objects, and `storedVersions` through the status subresource). It
      needs `update` on the 10 CRDs and on their `status`, and `patch` on the custom resources, which the
      pipeline account does not have.

---

## 11. How to run the role locally against a cluster (what was done this session)

```bash
# one-off: a venv with mas-devops and ansible
uv venv --python 3.12 /tmp/mdv
uv pip install --python /tmp/mdv/bin/python /Users/akashbogam/PBR/python-devops ansible-core==2.20.4 kubernetes pip

# make the local collection visible
mkdir -p /tmp/ac/ansible_collections/ibm
ln -s /Users/akashbogam/PBR/ansible-devops/ibm/mas_devops /tmp/ac/ansible_collections/ibm/mas_devops

PATH=/tmp/mdv/bin:$PATH ANSIBLE_COLLECTIONS_PATH=/tmp/ac:$HOME/.ansible/collections \
KAFKA_PROVIDER=strimzi KAFKA_ACTION=upgrade KAFKA_NAMESPACE=strimzi \
KAFKA_CLUSTER_NAME=mas-monitork3-system KAFKA_VERSION=4.3.2 ROLE_NAME=kafka \
ansible-playbook ibm/mas_devops/playbooks/run_role.yml
```

Do **not** use the container's installed copy of the collection to test changes. It is baked into the image
(`/opt/app-root/lib64/python3.12/site-packages/ansible_collections/ibm/mas_devops/`), so edits in the
workspace have no effect there until the image is rebuilt.
