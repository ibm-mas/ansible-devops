import base64

from utils import run_task, task_path

_TASK_FILE = task_path("aiservice_upgrade", "update_llm_secret.yml")
_INSTANCE_NAMESPACE = "aiservice-test"


def _encode(value: str) -> str:
    return base64.b64encode(value.encode()).decode()


def _decode(secret: dict, key: str) -> str:
    return base64.b64decode(secret["data"][key]).decode()


def _base_variables() -> dict:
    return {
        "aiservice_instance_id": "test",
        "aiservice_namespace": _INSTANCE_NAMESPACE,
        "aiservice_llm_provider": "geap",
        "aiservice_llm_api_format": "openai",
        "aiservice_watsonxai_url": "https://provider.example",
        "aiservice_llm_model_id": "gemini-test",
        "aiservice_llm_client_id": "client-id",
        "aiservice_llm_client_secret": "client-secret",
        "aiservice_llm_refresh_token": "refresh-token",
    }


def _add_existing_secret(fake_k8s, namespace: str, secret_name: str):
    fake_k8s.add_secret(
        namespace,
        secret_name,
        {
            "wx_apikey": _encode("existing-watsonx-key"),
            "wx_project_id": _encode("existing-project"),
            "wx_url": _encode("https://old-watsonx.example"),
            "llm_api_format": _encode("old-format"),
            "llm_model_id": _encode("old-model"),
            "llm_client_id": _encode("old-client-id"),
            "llm_client_secret": _encode("old-client-secret"),
            "llm_refresh_token": _encode("old-refresh-token"),
        },
    )


def _seed_instance_secrets(fake_k8s):
    tenant_namespaces = (f"{_INSTANCE_NAMESPACE}-user-a", f"{_INSTANCE_NAMESPACE}-user-b")
    for namespace in (_INSTANCE_NAMESPACE, *tenant_namespaces, f"{_INSTANCE_NAMESPACE}-pipelines", "other-instance"):
        fake_k8s.add_namespace(namespace)

    for tenant_namespace in tenant_namespaces:
        secret_name = f"{tenant_namespace}----wx-secret"
        _add_existing_secret(fake_k8s, _INSTANCE_NAMESPACE, secret_name)
        _add_existing_secret(fake_k8s, tenant_namespace, secret_name)

    # This matching-looking secret is in a namespace excluded by the role.
    _add_existing_secret(fake_k8s, f"{_INSTANCE_NAMESPACE}-pipelines", f"{_INSTANCE_NAMESPACE}-pipelines-user----wx-secret")


class TestUpdateLLMSecret:

    def test_updates_instance_and_tenant_secrets_and_preserves_watsonx_data(self, fake_k8s):
        _seed_instance_secrets(fake_k8s)

        result = run_task(_TASK_FILE, fake_k8s, _base_variables())

        assert result.returncode == 0, f"ansible-playbook failed:\nSTDOUT:\n{result.stdout}\nSTDERR:\n{result.stderr}"
        for namespace in (_INSTANCE_NAMESPACE, f"{_INSTANCE_NAMESPACE}-user-a", f"{_INSTANCE_NAMESPACE}-user-b"):
            secrets = [secret for (secret_namespace, _), secret in fake_k8s._secrets.items() if secret_namespace == namespace]
            assert secrets
            for secret in secrets:
                assert _decode(secret, "llm_provider") == "geap"
                assert _decode(secret, "llm_api_format") == "openai"
                assert _decode(secret, "wx_url") == "https://provider.example"
                assert _decode(secret, "llm_model_id") == "gemini-test"
                assert _decode(secret, "llm_client_id") == "client-id"
                assert _decode(secret, "llm_client_secret") == "client-secret"
                assert _decode(secret, "llm_refresh_token") == "refresh-token"
                assert _decode(secret, "wx_apikey") == "existing-watsonx-key"
                assert _decode(secret, "wx_project_id") == "existing-project"

        pipeline_secret = fake_k8s._secrets[(f"{_INSTANCE_NAMESPACE}-pipelines", f"{_INSTANCE_NAMESPACE}-pipelines-user----wx-secret")]
        assert "llm_provider" not in pipeline_secret["data"]

    def test_empty_optional_values_do_not_clear_existing_settings(self, fake_k8s):
        _seed_instance_secrets(fake_k8s)
        variables = _base_variables()
        variables.update(
            {
                "aiservice_llm_api_format": "",
                "aiservice_watsonxai_url": "",
                "aiservice_llm_model_id": "",
                "aiservice_llm_client_id": "",
                "aiservice_llm_client_secret": "",
                "aiservice_llm_refresh_token": "",
            }
        )

        result = run_task(_TASK_FILE, fake_k8s, variables)

        assert result.returncode == 0, f"ansible-playbook failed:\nSTDOUT:\n{result.stdout}\nSTDERR:\n{result.stderr}"
        secret = fake_k8s._secrets[(_INSTANCE_NAMESPACE, f"{_INSTANCE_NAMESPACE}-user-a----wx-secret")]
        assert _decode(secret, "llm_provider") == "geap"
        assert _decode(secret, "llm_api_format") == "old-format"
        assert _decode(secret, "wx_url") == "https://old-watsonx.example"
        assert _decode(secret, "llm_model_id") == "old-model"
        assert _decode(secret, "llm_client_id") == "old-client-id"

    def test_rejects_incomplete_oauth_credentials(self, fake_k8s):
        _seed_instance_secrets(fake_k8s)
        variables = _base_variables()
        variables.update({"aiservice_llm_client_secret": "", "aiservice_llm_refresh_token": ""})

        result = run_task(_TASK_FILE, fake_k8s, variables)

        assert result.returncode != 0
        assert "must all be set together" in result.stdout + result.stderr
        secret = fake_k8s._secrets[(_INSTANCE_NAMESPACE, f"{_INSTANCE_NAMESPACE}-user-a----wx-secret")]
        assert "llm_provider" not in secret["data"]

    def test_fails_when_instance_has_no_matching_tenant_secrets(self, fake_k8s):
        fake_k8s.add_namespace(_INSTANCE_NAMESPACE)
        fake_k8s.add_namespace(f"{_INSTANCE_NAMESPACE}-user-a")
        fake_k8s.add_secret(f"{_INSTANCE_NAMESPACE}-user-a", "unrelated-secret")

        result = run_task(_TASK_FILE, fake_k8s, _base_variables())

        assert result.returncode != 0
        assert "No <tenant>----wx-secret found" in result.stdout + result.stderr