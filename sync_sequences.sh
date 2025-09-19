#!/bin/bash

# PostgreSQL Sequences Sync Script
# Syncs sequences from master to replica

# Master
MASTER_HOST="master_host"
MASTER_PORT="5432"
MASTER_DB="db_name"
MASTER_USER="postgres"
MASTER_PASSWORD="***"

# Replica
REPLICA_HOST="replica_host"
REPLICA_PORT="5432"
REPLICA_DB="db_name"
REPLICA_USER="postgres"
REPLICA_PASSWORD="***"

# Exporting master password for psql
export PGPASSWORD="$MASTER_PASSWORD"

# Fetching all sequences and their current values on master
sequences=$(psql -h "$MASTER_HOST" -p "$MASTER_PORT" -U "$MASTER_USER" -d "$MASTER_DB" -Atc "
    SELECT sequence_schema || '.' || sequence_name, last_value
    FROM information_schema.sequences
    JOIN pg_sequences ON sequence_schema = schemaname AND sequence_name = sequencename AND last_value IS NOT NULL AND sequence_schema = 'public';
")

# Resetting master password
unset PGPASSWORD

# Exporting replica password for psql
export PGPASSWORD="$REPLICA_PASSWORD"

# Setting fetched sequences values on replica
while IFS="|" read -r seq_name last_value; do
    echo "Setting sequence $seq_name to $last_value on replica"
    psql -h "$REPLICA_HOST" -p "$REPLICA_PORT" -U "$REPLICA_USER" -d "$REPLICA_DB" -c "SELECT setval('$seq_name', $last_value, true);"
done <<< "$sequences"

# Resetting replica password
unset PGPASSWORD

echo "Sequence values have been synchronized from master to replica."
