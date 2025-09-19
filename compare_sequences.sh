#!/bin/bash

# PostgreSQL Sequence Comparison Script
# Compares sequences values on master and replica databases

# Configuration - Set your connection parameters
MASTER_DSN="host=master_host port=5432 dbname=db_name user=postgres password=***"
REPLICA_DSN="host=replica_host port=5432 dbname=db_name user=postgres password=***"

# Query to retrieve sequence information
SEQUENCE_QUERY=$(cat << EOF
SELECT
    n.nspname AS sequence_schema,
    c.relname AS sequence_name,
    s.seqstart AS start_value,
    s.seqincrement AS increment_by,
    pg_sequence_last_value(n.nspname || '.' || c.relname) AS last_value
FROM
    pg_sequence s
JOIN
    pg_class c ON s.seqrelid = c.oid
JOIN
    pg_namespace n ON c.relnamespace = n.oid
WHERE n.nspname = 'public'
ORDER BY
    sequence_schema, sequence_name;
EOF
)

# Temporary files
MASTER_OUT=$(mktemp)
REPLICA_OUT=$(mktemp)

# Execute query on master
echo "Retrieving sequences from master..."
psql "$MASTER_DSN" -t -c "$SEQUENCE_QUERY" > "$MASTER_OUT"

# Execute query on replica
echo "Retrieving sequences from replica..."
psql "$REPLICA_DSN" -t -c "$SEQUENCE_QUERY" > "$REPLICA_OUT"

# Compare results
echo -e "\nComparison Results:"
if diff -y --suppress-common-lines "$MASTER_OUT" "$REPLICA_OUT"; then
    echo -e "\n\033[32mSUCCESS: Sequences are identical\033[0m"
    EXIT_CODE=0
else
    echo -e "\n\033[31mWARNING: Sequence differences detected!\033[0m"
    echo "Master output: $MASTER_OUT"
    echo "Replica output: $REPLICA_OUT"
    EXIT_CODE=1
fi

# Cleanup
rm -f "$MASTER_OUT" "$REPLICA_OUT"

exit $EXIT_CODE
