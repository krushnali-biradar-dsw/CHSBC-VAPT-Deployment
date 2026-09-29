#!/usr/bin/env python3
"""
One-Time Feast 0.49+ Migration Script for Client Environments.

Workflow:
1. Auto-detects Feast repositories in the current working directory
   (e.g., ./feature_repo, ./backup_fs_repo, or current directory).
2. Backs up all existing files to ./backup/ (separated by repository).
3. Updates each file in-place according to Feast 0.49+ syntax.
4. Validates Python AST syntax before writing to prevent any corrupted code.

Usage:
    python3 migrate.py                          # Auto-detects in current directory
    python3 migrate.py [path1] [path2] ...      # Explicit directory paths
    python3 migrate.py --backup-dir /my/backup   # Custom backup location
"""

import os
import sys
import re
import ast
import shutil
import argparse
from datetime import datetime


def backup_existing_files(source_dir: str, backup_base_dir: str):
    """
    Step 1: Copies all files from source directory into a dedicated backup folder.
    """
    source_dir = os.path.abspath(source_dir)
    folder_name = os.path.basename(source_dir)
    dest_backup = os.path.join(os.path.abspath(backup_base_dir), folder_name)

    print(f"\n============================================================")
    print(f"[STEP 1] Backing up '{folder_name}' to: {dest_backup}")
    print(f"============================================================")

    os.makedirs(dest_backup, exist_ok=True)

    backed_up_count = 0
    for filename in os.listdir(source_dir):
        src_path = os.path.join(source_dir, filename)
        # Only copy files (skip subdirectories like backup folders)
        if os.path.isfile(src_path):
            dst_path = os.path.join(dest_backup, filename)
            shutil.copy2(src_path, dst_path)
            print(f"  [+] Backed up: {filename} -> {dst_path}")
            backed_up_count += 1

    print(f"[DONE] Total {backed_up_count} files backed up successfully.\n")
    return dest_backup


def update_entities(file_path: str):
    """
    Migrates Entities.py:
    - join_key="x" / join_key='x' -> join_keys=["x"]
    - join_key=x -> join_keys=[x]
    - Ensures 'from feast import Entity'
    """
    if not os.path.isfile(file_path):
        return
    print(f"[*] Updating Entities: {os.path.basename(file_path)}")
    with open(file_path, "r", encoding="utf-8") as f:
        content = f.read()

    new_content = content

    # 1. Convert join_key=['xyz'] -> join_keys=['xyz']
    new_content = re.sub(r'\bjoin_key\s*=\s*\[(.*?)\]', r'join_keys=[\1]', new_content)

    # 2. Convert join_key="xyz" or join_key='xyz' -> join_keys=["xyz"]
    new_content = re.sub(
        r'\bjoin_key\s*=\s*(["\'][a-zA-Z0-9_\-]+["\'])',
        r'join_keys=[\1]',
        new_content
    )

    # 3. Convert join_key=var_name -> join_keys=[var_name]
    new_content = re.sub(
        r'\bjoin_key\s*=\s*([a-zA-Z0-9_]+)\b',
        r'join_keys=[\1]',
        new_content
    )

    # 4. Ensure import
    if "from feast import Entity" not in new_content and "import Entity" not in new_content:
        new_content = "from feast import Entity\n" + new_content

    # Validate AST and save
    ast.parse(new_content, filename=file_path)
    with open(file_path, "w", encoding="utf-8") as f:
        f.write(new_content)
    print("  [+] Entities.py updated successfully.")


def update_file_sources(file_path: str):
    """
    Migrates File_sources.py:
    - Ensures PostgreSQLSource import path for Feast 0.49
    - Replaces deprecated import locations
    """
    if not os.path.isfile(file_path):
        return
    print(f"[*] Updating File_sources: {os.path.basename(file_path)}")
    with open(file_path, "r", encoding="utf-8") as f:
        content = f.read()

    new_content = content
    canonical_import = (
        "from feast.infra.offline_stores.contrib.postgres_offline_store.postgres_source "
        "import PostgreSQLSource"
    )

    # Replace legacy import locations
    new_content = re.sub(
        r'from feast\.infra\.offline_stores\.contrib\.postgres_offline_store\.postgres import PostgreSQLSource',
        canonical_import,
        new_content
    )
    new_content = re.sub(
        r'from feast import [^\n]*PostgreSQLSource[^\n]*\n',
        canonical_import + "\n",
        new_content
    )

    # Ensure import is present if PostgreSQLSource is used
    if "PostgreSQLSource" in new_content and canonical_import not in new_content:
        new_content = canonical_import + "\n" + new_content

    ast.parse(new_content, filename=file_path)
    with open(file_path, "w", encoding="utf-8") as f:
        f.write(new_content)
    print("  [+] File_sources.py updated successfully.")


def update_feature_views(file_path: str):
    """
    Migrates Feature_views.py:
    - online=True -> online=False
    - batch_source= -> source=
    - features= -> schema=
    - Ensures timedelta and FeatureView imports
    """
    if not os.path.isfile(file_path):
        return
    print(f"[*] Updating Feature_views: {os.path.basename(file_path)}")
    with open(file_path, "r", encoding="utf-8") as f:
        content = f.read()

    new_content = content

    # 1. online=True -> online=False
    new_content = re.sub(r'\bonline\s*=\s*True\b', 'online=False', new_content)

    # 2. batch_source= -> source=
    new_content = re.sub(r'\bbatch_source\s*=', 'source=', new_content)

    # 3. features= -> schema=
    new_content = re.sub(r'\bfeatures\s*=\s*', 'schema=', new_content)

    # 4. Ensure imports
    headers = []
    if "from datetime import timedelta" not in new_content and "timedelta(" in new_content:
        headers.append("from datetime import timedelta")
    if "from feast import FeatureView" not in new_content and "FeatureView(" in new_content:
        headers.append("from feast import FeatureView")

    if headers:
        new_content = "\n".join(headers) + "\n" + new_content

    ast.parse(new_content, filename=file_path)
    with open(file_path, "w", encoding="utf-8") as f:
        f.write(new_content)
    print("  [+] Feature_views.py updated successfully.")


def update_feature_services(file_path: str):
    """
    Migrates Feature_services.py:
    - Ensures FeatureService import
    """
    if not os.path.isfile(file_path):
        return
    print(f"[*] Updating Feature_services: {os.path.basename(file_path)}")
    with open(file_path, "r", encoding="utf-8") as f:
        content = f.read()

    new_content = content
    if "from feast import FeatureService" not in new_content and "FeatureService(" in new_content:
        new_content = "from feast import FeatureService\n" + new_content

    ast.parse(new_content, filename=file_path)
    with open(file_path, "w", encoding="utf-8") as f:
        f.write(new_content)
    print("  [+] Feature_services.py updated successfully.")


def update_yaml(file_path: str):
    """
    Migrates feature_store.yaml:
    - entity_key_serialization_version: 3
    - postgresql:// -> postgresql+psycopg://
    """
    if not os.path.isfile(file_path):
        return
    print(f"[*] Updating feature_store.yaml: {os.path.basename(file_path)}")
    with open(file_path, "r", encoding="utf-8") as f:
        content = f.read()

    new_content = content

    # 1. Update serialization version to 3
    new_content = re.sub(
        r'entity_key_serialization_version:\s*[12]',
        'entity_key_serialization_version: 3',
        new_content
    )

    # 2. Update PostgreSQL registry driver to psycopg v3 (postgresql+psycopg://)
    new_content = re.sub(
        r'(path:\s*["\']?)postgresql://',
        r'\1postgresql+psycopg://',
        new_content
    )

    with open(file_path, "w", encoding="utf-8") as f:
        f.write(new_content)
    print("  [+] feature_store.yaml updated successfully.")


def resolve_target_directories(specified_paths):
    """
    Auto-detects target directories if none are passed via CLI.
    """
    if specified_paths:
        return specified_paths

    cwd = os.getcwd()
    detected = []

    # 1. Check if feature_repo and/or backup_fs_repo are in current working directory
    for candidate in ["feature_repo", "backup_fs_repo"]:
        p = os.path.join(cwd, candidate)
        if os.path.isdir(p):
            detected.append(p)

    if detected:
        return detected

    # 2. Check if current directory itself contains Feast files
    cwd_files = [f.lower() for f in os.listdir(cwd)]
    if any(k in cwd_files for k in ["entities.py", "feature_store.yaml", "file_sources.py", "feature_views.py"]):
        return [cwd]

    # 3. Fallback to standard container paths if present
    for candidate in ["/feast_ui_api/feature_repo", "/feast_ui_api/backup_fs_repo"]:
        if os.path.isdir(candidate):
            detected.append(candidate)

    if detected:
        return detected

    # Default to current directory
    return [cwd]


def run_migration(target_dir: str, backup_base_dir: str):
    target_dir = os.path.abspath(target_dir)
    if not os.path.isdir(target_dir):
        print(f"[ERROR] Directory does not exist: {target_dir}")
        return

    # STEP 1: Backup files
    actual_backup_dir = backup_existing_files(target_dir, backup_base_dir)

    # STEP 2: Update files
    print(f"============================================================")
    print(f"[STEP 2] Updating files in: {target_dir}")
    print(f"============================================================")

    # Case-insensitive file map
    dir_files = {f.lower(): os.path.join(target_dir, f) for f in os.listdir(target_dir)}

    update_entities(dir_files.get("entities.py", os.path.join(target_dir, "Entities.py")))
    update_file_sources(dir_files.get("file_sources.py", os.path.join(target_dir, "File_sources.py")))
    update_feature_views(dir_files.get("feature_views.py", os.path.join(target_dir, "Feature_views.py")))
    update_feature_services(dir_files.get("feature_services.py", os.path.join(target_dir, "Feature_services.py")))
    update_yaml(dir_files.get("feature_store.yaml", os.path.join(target_dir, "feature_store.yaml")))

    print(f"\n[COMPLETE] All files migrated successfully for {os.path.basename(target_dir)}.")
    print(f"           Original files safely preserved at: {actual_backup_dir}\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="One-time Feast 0.49+ repository migration with backup")
    parser.add_argument("paths", nargs="*", default=None, help="Target repo directory path(s) (default: auto-detected in current directory)")
    parser.add_argument("--backup-dir", default="./backup", help="Destination folder for backups (default: ./backup)")

    args = parser.parse_args()

    targets = resolve_target_directories(args.paths)
    print(f"Detected target repositories: {targets}")
    print(f"Backup base directory: {os.path.abspath(args.backup_dir)}")

    for path in targets:
        run_migration(path, args.backup_dir)
