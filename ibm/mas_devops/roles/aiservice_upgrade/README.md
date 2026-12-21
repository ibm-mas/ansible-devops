# aiservice_upgrade
This role validates if a given AI SERVICE installation is ready to be upgraded to a specific subscription channel, and (as long as dry run mode is not enabled) will execute the upgrade.

- It will validate that the current subscription channel is able to be upgraded to the target channel.
- It will upgrade the AI SERVICE to the desired channel (as long as dry run is not enabled).
- It will validate that the AI Service has been successfully reconciled at the upgraded version.
- It will **not** validate that all AI Service services successfully deploy after the reconcile (but we will be working on this limitation).

## Role Variables

| Variable | Required | Default |
|----------|----------|---------|
| [`aiservice_instance_id`](#aiservice_instance_id) | Yes | None |
| [`aiservice_channel`](#aiservice_channel) | No | Auto-selected |
| [`aiservice_tenant_channel`](#aiservice_tenant_channel) | No | Value of `aiservice_channel` |
| [`aiservice_upgrade_dryrun`](#aiservice_upgrade_dryrun) | No | `false` |
| [`aiservice_llm_provider`](#aiservice_llm_provider) | No | None |
| [`aiservice_llm_api_format`](#aiservice_llm_api_format) | No | None |
| [`aiservice_watsonxai_url`](#aiservice_watsonxai_url) | No | None |
| [`aiservice_llm_model_id`](#aiservice_llm_model_id) | No | None |
| [`aiservice_llm_client_id`](#aiservice_llm_client_id) | No | None |
| [`aiservice_llm_client_secret`](#aiservice_llm_client_secret) | No | None |
| [`aiservice_llm_refresh_token`](#aiservice_llm_refresh_token) | No | None |

### Upgrade Target

#### aiservice_instance_id
AI Service instance identifier to upgrade — a valid AI Service instance ID (typically lowercase alphanumeric), matching the instance ID from the AI Service installation.

- **Required**
- Environment Variable: `AISERVICE_INSTANCE_ID`
- Default: None

The value is case-sensitive; verify the instance exists before upgrading. An incorrect instance ID will cause the upgrade to fail.

#### aiservice_channel
Target subscription channel for the AI Service upgrade — a valid AI Service subscription channel such as `9.0.x` or `9.1.x`.

- **Optional**
- Environment Variable: `AISERVICE_CHANNEL`
- Default: None (auto-selected based on the installed version)

When unset, the role automatically selects the next release; if already on the latest release, no action is taken. Set it explicitly when you need a specific target version — the role validates that a supported upgrade path exists from the current version, and no upgrade is performed if validation fails. Review the release notes before changing channels; channel changes may trigger operator restarts.

#### aiservice_tenant_channel
Subscription channel for the AI Service tenant operator — a valid AI Service subscription channel such as `9.0.x` or `9.1.x`.

- **Optional**
- Environment Variable: `AISERVICE_TENANT_CHANNEL`
- Default: Value of `aiservice_channel`

Overriding the tenant operator channel is only for development purposes; normally it should match the `aiservice_channel` value.

### Upgrade Validation

#### aiservice_upgrade_dryrun
Dry-run mode, which performs all validation checks for upgrade compatibility without making any changes to the AI Service installation — `true` or `false`.

- **Optional**
- Environment Variable: `AISERVICE_UPGRADE_DRYRUN`
- Default: `false`

When `false`, validation runs and the upgrade is executed if validation passes. Dry-run mode is highly recommended before production upgrades — it helps ensure upgrade feasibility and identify potential issues before committing to the operation.

### LLM Provider Settings
These variables let an existing installation (for example one that only used watsonx.ai) switch to another LLM provider, such as Google GEAP or AWS Bedrock Mantle, as part of the upgrade. They are only used when `aiservice_llm_provider` is set, and they are never applied in dry-run mode.

The role does **not** recreate the tenant secret. It patches only the `llm_*` keys into every existing `<tenant>----wx-secret` of the instance (in the `aiservice-<instance>` namespace and in each tenant namespace), so existing keys such as `wx_apikey` are preserved. Empty variables are never written. Running pods read secrets at start up, so restart the tenant's predictor pods (or recreate the models) afterwards.

#### aiservice_llm_provider
LLM provider written to the `llm_provider` key, for example `geap` or `aws-bedrock-mantle`.

- **Optional**
- Environment Variable: `AISERVICE_LLM_PROVIDER`
- Default: None (no LLM changes are made)

#### aiservice_llm_api_format
API format written to the `llm_api_format` key, for example `openai`.

- **Optional**
- Environment Variable: `AISERVICE_LLM_API_FORMAT`
- Default: None

#### aiservice_watsonxai_url
Base URL of the new LLM provider, written to the existing `wx_url` key. Set it when switching away from watsonx.ai, since the old URL points at watsonx.ai.

- **Optional**
- Environment Variable: `AISERVICE_WATSONXAI_URL`
- Default: None (the existing `wx_url` is kept)

#### aiservice_llm_model_id
Model identifier written to the `llm_model_id` key.

- **Optional**
- Environment Variable: `AISERVICE_LLM_MODEL_ID`
- Default: None

#### aiservice_llm_client_id
OAuth client ID written to the `llm_client_id` key. Must be set together with `aiservice_llm_client_secret` and `aiservice_llm_refresh_token`.

- **Optional**
- Environment Variable: `AISERVICE_LLM_CLIENT_ID`
- Default: None

#### aiservice_llm_client_secret
OAuth client secret written to the `llm_client_secret` key. Must be set together with `aiservice_llm_client_id` and `aiservice_llm_refresh_token`.

- **Optional**
- Environment Variable: `AISERVICE_LLM_CLIENT_SECRET`
- Default: None

#### aiservice_llm_refresh_token
OAuth refresh token written to the `llm_refresh_token` key. Must be set together with `aiservice_llm_client_id` and `aiservice_llm_client_secret`.

- **Optional**
- Environment Variable: `AISERVICE_LLM_REFRESH_TOKEN`
- Default: None

## Example Playbook

### Automatic Target Selection
Running this playbook will upgrade AI Service to the next release. If you run this playbook when you are already on the latest release then it will take no action.

```yaml
- hosts: localhost
  any_errors_fatal: true
  vars:
    aiservice_instance_id: instance1
    aiservice_upgrade_dryrun: False
  roles:
    - ibm.mas_devops.aiservice_upgrade
```

### Explicit Upgrade Target
Running this playbook will attempt to upgrade AI Service to the specified release. If the specified release cannot be upgraded to from the installed version of AI Service then no action will be taken.

```yaml
- hosts: localhost
  any_errors_fatal: true
  vars:
    aiservice_instance_id: instance1
    aiservice_channel: 9.1.x
    aiservice_upgrade_dryrun: False
  roles:
    - ibm.mas_devops.aiservice_upgrade
```

### Upgrade and switch to Google GEAP
```yaml
- hosts: localhost
  any_errors_fatal: true
  vars:
    aiservice_instance_id: instance1
    aiservice_llm_provider: geap
    aiservice_llm_api_format: openai
  roles:
    - ibm.mas_devops.aiservice_upgrade
```

## License

EPL-2.0
