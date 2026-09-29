mkdir -p ./pg_backups
cd ./pg_backups

DATABASES=("core_engine" "feast_registry" "feature_repo"  "mlflow" "postgres")

for DB in "${DATABASES[@]}"; do
  echo "Backing up database: $DB..."
  kubectl exec -i -n unifyai postgres-0 -- pg_dump -U postgres -d "$DB" -F p | gzip > "${DB}_$(date +%F).sql.gz"
  
  if [ $? -eq 0 ]; then
    echo "  [+] Successfully backed up $DB"
  else
    echo "  [-] Failed to back up $DB"
  fi
done
