#!/bin/bash

# ==========================================
# Configuration
# ==========================================
NAMESPACE="unifyai"
OUTPUT_DIR="./unifyai_k8s_backups"

# Create organized subdirectories
mkdir -p "$OUTPUT_DIR/deployments"
mkdir -p "$OUTPUT_DIR/services"
mkdir -p "$OUTPUT_DIR/helm"
mkdir -p "$OUTPUT_DIR/nodes"
mkdir -p "$OUTPUT_DIR/cluster_state"
mkdir -p "$OUTPUT_DIR/sdeps" 
mkdir -p "$OUTPUT_DIR/configmaps"
mkdir -p "$OUTPUT_DIR/secrets"
mkdir -p "$OUTPUT_DIR/jobs"

echo "Starting cluster backup for namespace: $NAMESPACE"
echo "Output directory: $OUTPUT_DIR"
echo "----------------------------------------------------"

# ==========================================
# 1. Back up Deployments
# ==========================================
DEPLOYMENTS=("core-engine-deployment" "ec-api" "pive-api" "feast-ui" "minio-deployment" "mlflow" "seldon-controller-manager" "hub" "proxy" "user-scheduler")

echo ">>> Backing up Deployments..."
for DEPLOY in "${DEPLOYMENTS[@]}"; do
    FILE_PATH="$OUTPUT_DIR/deployments/${DEPLOY}.yaml"
    if kubectl get deployment "$DEPLOY" -n "$NAMESPACE" -o yaml > "$FILE_PATH" 2>/dev/null; then
        echo "  [+] Saved: $DEPLOY"
    else
        echo "  [-] Failed to find/save: $DEPLOY (Skipping)"
        rm -f "$FILE_PATH" 
    fi
done

# ==========================================
# 2. Back up Services
# ==========================================
SERVICES=("core-engine-service" "feast-ui-service" "mlflow-service" "minio")

echo -e "\n>>> Backing up Services..."
for SVC in "${SERVICES[@]}"; do
    FILE_PATH="$OUTPUT_DIR/services/${SVC}.yaml"
    if kubectl get service "$SVC" -n "$NAMESPACE" -o yaml > "$FILE_PATH" 2>/dev/null; then
        echo "  [+] Saved: $SVC"
    else
        echo "  [-] Failed to find/save: $SVC (Skipping)"
        rm -f "$FILE_PATH" 
    fi
done

# ==========================================
# 3. Back up ConfigMaps (Dynamic)
# ==========================================
echo -e "\n>>> Backing up ConfigMaps..."
# Excludes the default kube-root-ca.crt
for CM in $(kubectl get cm -n "$NAMESPACE" --no-headers -o custom-columns=":metadata.name" | grep -v "kube-root-ca.crt"); do
    kubectl get cm "$CM" -n "$NAMESPACE" -o yaml > "$OUTPUT_DIR/configmaps/${CM}.yaml" 2>/dev/null
    echo "  [+] Saved CM: $CM"
done

# ==========================================
# 4. Back up Secrets (Dynamic)
# ==========================================
echo -e "\n>>> Backing up Secrets..."
# Excludes helm release tracking secrets to avoid conflicts during restore
for SEC in $(kubectl get secrets -n "$NAMESPACE" --no-headers -o custom-columns=":metadata.name" | grep -v "sh.helm.release"); do
    kubectl get secret "$SEC" -n "$NAMESPACE" -o yaml > "$OUTPUT_DIR/secrets/${SEC}.yaml" 2>/dev/null
    echo "  [+] Saved Secret: $SEC"
done

# ==========================================
# 5. Back up Jobs (Dynamic)
# ==========================================
echo -e "\n>>> Backing up Jobs..."
for JOB in $(kubectl get job -n "$NAMESPACE" --no-headers -o custom-columns=":metadata.name"); do
    kubectl get job "$JOB" -n "$NAMESPACE" -o yaml > "$OUTPUT_DIR/jobs/${JOB}.yaml" 2>/dev/null
    echo "  [+] Saved Job: $JOB"
done

# ==========================================
# 6. Fetch Helm Values for IDE
# ==========================================
echo -e "\n>>> Fetching Helm values for 'ide' release..."
if helm get values ide -n "$NAMESPACE" > "$OUTPUT_DIR/helm/ide-values.yaml" 2>/dev/null; then
    echo "  [+] Saved: ide Helm values"
else
    echo "  [-] Failed to fetch Helm values for 'ide'"
fi

# ==========================================
# 7. Fetch Node Information
# ==========================================
echo -e "\n>>> Fetching Node details..."
kubectl get nodes -o yaml > "$OUTPUT_DIR/nodes/all_nodes.yaml" 2>/dev/null && echo "  [+] Saved: Node manifests (YAML)"
kubectl describe nodes > "$OUTPUT_DIR/nodes/all_nodes_describe.txt" 2>/dev/null && echo "  [+] Saved: Node describe output (TXT)"

# ==========================================
# 8. Fetch All Pods (Wide Output)
# ==========================================
echo -e "\n>>> Fetching cluster-wide pod status..."
if kubectl get po -A -o wide > "$OUTPUT_DIR/cluster_state/all_pods_wide.txt" 2>/dev/null; then
    echo "  [+] Saved: All pods wide output (TXT)"
else
    echo "  [-] Failed to fetch pod status"
fi

# ==========================================
# 9. Back up Seldon Deployments (sdeps)
# ==========================================
SDEP_NAMESPACES=("pivc-ns" "early-claim-ns")

echo -e "\n>>> Backing up Seldon Deployments (sdeps)..."
for SDEP_NS in "${SDEP_NAMESPACES[@]}"; do
    FILE_PATH="$OUTPUT_DIR/sdeps/${SDEP_NS}_sdeps.yaml"
    if kubectl get sdep -n "$SDEP_NS" -o yaml > "$FILE_PATH" 2>/dev/null; then
        echo "  [+] Saved: sdeps in namespace '$SDEP_NS'"
    else
        echo "  [-] Failed to find/save sdeps in namespace '$SDEP_NS' (Skipping)"
        rm -f "$FILE_PATH"
    fi
done

echo "----------------------------------------------------"
echo "Backup complete! All files saved in: $OUTPUT_DIR"
