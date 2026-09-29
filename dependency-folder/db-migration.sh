# 1. Create the new target database first
kubectl exec -it -n unifyai postgres-0 -- psql -U postgres -d postgres -c "CREATE DATABASE <DB_NAME>;"

# 2. Extract and pipe the SQL directly into the new database
zcat <BACKUP_FILE.sql.gz> | kubectl exec -i -n unifyai postgres-0 -- psql -U postgres -d <DB_NAME>
