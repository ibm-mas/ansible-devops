import base64
from pathlib import Path

import yaml

from utils import run_task, task_path

_TEMPLATE_FILE = Path(__file__).resolve().parents[4] / "roles" / "aiservice_tenant" / "templates" / "watsonx" / "secret.yml.j2"


def _decode(secret: dict, key: str) -> str:
    return base64.b64decode(secret["data"][key]).decode()


class TestTenantLLMSecret:

    def test_secret_template_writes_llm_settings_for_both_namespaces(self, fake_k8s, tmp_path):
        instance_namespace = "aiservice-test"
        tenant_namespace = "aiservice-test-user"
        secret_name = f"{tenant_namespace}----wx-secret"
        variables = {
            "aiservice_namespace": instance_namespace,
            "tenantNamespace": tenant_namespace,
            "aiservice_watsonxai_secret": secret_name,
            "aiservice_watsonxai_apikey": "watsonx-key",
            "aiservice_watsonxai_project_id": "watsonx-project",
            "aiservice_watsonxai_url": "https://watsonx.example",
            "aiservice_watsonxai_deployment_id": "",
            "aiservice_watsonxai_space_id": "",
            "aiservice_watsonxai_ca_crt": "",
            "aiservice_watsonxai_verify": "true",
            "aiservice_watsonxai_on_prem": False,
            "aiservice_watsonxai_instance_id": "",
            "aiservice_watsonxai_version": "",
            "aiservice_watsonxai_username": "",
            "aiservice_llm_provider": "geap",
            "aiservice_llm_api_format": "openai",
            "aiservice_llm_model_id": "gemini-test",
            "aiservice_llm_client_id": "client-id",
            "aiservice_llm_client_secret": "client-secret",
            "aiservice_llm_refresh_token": "refresh-token",
        }

        output_dir = tmp_path / "rendered"
        output_dir.mkdir()
        task_file = tmp_path / "render.yml"
        task_file.write_text(
            yaml.safe_dump(
                [
                    {
                        "name": "Render AI Service tenant secret",
                        "ansible.builtin.template": {
                            "src": str(_TEMPLATE_FILE),
                            "dest": str(output_dir / "secret-{{ item }}.yml"),
                        },
                        "loop": [instance_namespace, tenant_namespace],
                    }
                ]
            ),
            encoding="utf-8",
        )

        result = run_task(str(task_file), fake_k8s, variables)

        assert result.returncode == 0, f"ansible-playbook failed:\nSTDOUT:\n{result.stdout}\nSTDERR:\n{result.stderr}"
        for namespace in (instance_namespace, tenant_namespace):
            secret = yaml.safe_load((output_dir / f"secret-{namespace}.yml").read_text(encoding="utf-8"))
            assert secret["metadata"]["namespace"] == namespace
            assert _decode(secret, "wx_apikey") == "watsonx-key"
            assert _decode(secret, "llm_provider") == "geap"
            assert _decode(secret, "llm_api_format") == "openai"
            assert _decode(secret, "llm_model_id") == "gemini-test"
            assert _decode(secret, "llm_client_id") == "client-id"
            assert _decode(secret, "llm_client_secret") == "client-secret"
            assert _decode(secret, "llm_refresh_token") == "refresh-token"