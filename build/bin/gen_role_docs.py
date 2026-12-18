"""
Generate role documentation by copying README files from roles directory.

This script is used by mkdocs-gen-files plugin to automatically copy role
README files into the docs/roles directory during the mkdocs build process.

Each README is validated before it is copied: the mkdocs-carbon-theme
breadcrumbs template crashes with "No first item, sequence was empty" when a
page has no headings (empty TOC), so a README that is empty or contains no
markdown headings would otherwise turn into an opaque mkdocs build failure.
All offending roles are reported together and the build fails fast.

The script will skip generation if the target files already exist, even if
they are out of date. To regenerate docs, manually delete the docs/roles
directory before running mkdocs serve/build.
"""

import re
from pathlib import Path

import mkdocs_gen_files

# Define the list of roles to document
ROLES = [
    "aiservice",
    "aiservice_migration",
    "aiservice_rhoai",
    "aiservice_tenant",
    "aiservice_upgrade",
    "ansible_version_check",
    "arcgis",
    "aws_bucket_access_point",
    "aws_documentdb_user",
    "aws_policy",
    "aws_route53",
    "aws_user_creation",
    "aws_vpc",
    "cert_manager",
    "cis",
    "cos",
    "cos_bucket",
    "cp4d",
    "cp4d_service",
    "cp4d_uninstall",
    "db2",
    "dro",
    "download_backup_archive",
    "eck",
    "entitlement_key_rotation",
    "eso",
    "gencfg_jdbc",
    "gencfg_mongo",
    "gencfg_watsonstudio",
    "gencfg_workspace",
    "grafana",
    "ibm_catalogs",
    "ibmcloud_resource_key",
    "kafka",
    "key_rotation",
    "longhorn",
    "minio",
    "mirror_ocp",
    "mongodb",
    "nvidia_gpu",
    "ocp_cluster_monitoring",
    "ocp_config",
    "ocp_idms",
    "ocp_deprovision",
    "ocp_efs",
    "ocp_github_oauth",
    "ocp_login",
    "ocp_node_config",
    "ocp_provision",
    "ocp_roks_upgrade_registry_storage",
    "ocp_simulate_disconnected_network",
    "ocp_upgrade",
    "ocp_verify",
    "ocs",
    "registry",
    "servicemesh",
    "servicemesh_domain_config",
    "sls",
    "smtp",
    "suite_app_config",
    "suite_app_config_manage",
    "suite_app_install",
    "suite_app_uninstall",
    "suite_app_upgrade",
    "suite_app_rollback",
    "suite_app_backup",
    "suite_app_restore",
    "suite_config",
    "suite_db2_setup_for_manage",
    "suite_db2_setup_for_facilities",
    "suite_dns",
    "suite_certs",
    "suite_install",
    "suite_upgrade",
    "suite_rollback",
    "suite_uninstall",
    "suite_verify",
    "suite_backup",
    "suite_restore",
    "turbonomic",
    "upload_backup_archive",
]

# Get the root directory (where mkdocs.yml is located)
# Script is in build/bin/, so go up two levels to reach root
root_dir = Path(__file__).parent.parent.parent

# Source and destination directories
src_dir = root_dir / "ibm" / "mas_devops" / "roles"
dest_dir = Path("roles")

# Check if docs/roles directory exists in the actual filesystem
# If it does, skip generation entirely
physical_dest_dir = root_dir / "docs" / "roles"
if physical_dest_dir.exists() and any(physical_dest_dir.iterdir()):
    print(f"Role documentation already exists in {physical_dest_dir}. Skipping generation.")
    print("To regenerate docs, delete the docs/roles directory before running mkdocs.")
else:
    print(f"Generating role documentation from {src_dir} to {dest_dir}")

    # Roles whose README failed validation: (role name, reason)
    invalid_roles = []

    # ATX-style markdown heading ('#' to '######' followed by whitespace) at the start of a line
    heading_pattern = re.compile(r"^#{1,6}\s", re.MULTILINE)

    # Copy each role's README to the docs/roles directory
    for role in ROLES:
        src_file = src_dir / role / "README.md"
        dest_file = dest_dir / f"{role}.md"

        if src_file.exists():
            # Read the source README
            with open(src_file, "r", encoding="utf-8") as f:
                content = f.read()

            # Fail fast on READMEs that would crash the theme (see module docstring)
            if not content.strip():
                print(f"  ✗ Error: {src_file} is empty")
                invalid_roles.append((role, "empty file"))
            elif not heading_pattern.search(content):
                print(f"  ✗ Error: {src_file} contains no markdown headings")
                invalid_roles.append((role, "no markdown headings"))
            else:
                # Write to the virtual mkdocs file system
                with mkdocs_gen_files.open(dest_file, "w") as f:
                    f.write(content)

                print(f"  ✓ Copied {role}/README.md -> {dest_file}")
        else:
            print(f"  ✗ Warning: {src_file} not found, skipping {role}")

    if invalid_roles:
        details = "\n".join(f"  - {role}: {reason}" for role, reason in invalid_roles)
        raise SystemExit(
            f"Role documentation generation failed for {len(invalid_roles)} role(s) — "
            f"each role README must be non-empty and contain at least one markdown heading "
            f"(the docs site theme crashes on pages with no headings):\n{details}"
        )

    print(f"Role documentation generation complete!")
