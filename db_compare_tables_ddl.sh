#!/bin/bash

# PostgreSQL Tables DDL Comparison Script
# Compares tables DDLs on master and replica

MASTER_HOST="master_host"
REPLICA_HOST="replica_host"
USER="postgres"
DB="db_name"
SCHEMA="public"
PGPASSWORD="***"
export PGPASSWORD

# Function to compare table elements
compare_table_elements() {
    local TABLE="$1"
    local MISMATCHES=0

    echo "  Comparing '$TABLE' structure:"

    # 1. Compare columns
    echo -n "    - Columns... "
    COLS_MASTER=$(psql -h "$MASTER_HOST" -U "$USER" -d "$DB" -t -c "SELECT column_name, data_type, is_nullable, column_default
        FROM information_schema.columns
        WHERE table_schema = '$SCHEMA' AND table_name = '$TABLE'
        ORDER BY ordinal_position")
    COLS_REPLICA=$(psql -h "$REPLICA_HOST" -U "$USER" -d "$DB" -t -c "SELECT column_name, data_type, is_nullable, column_default
        FROM information_schema.columns
        WHERE table_schema = '$SCHEMA' AND table_name = '$TABLE'
        ORDER BY ordinal_position")

    if ! diff -q <(echo "$COLS_MASTER") <(echo "$COLS_REPLICA") >/dev/null; then
        echo "MISMATCH"
        echo "      ***Master columns***:"
        echo "$COLS_MASTER" | sed 's/^/        /'
        echo "      ***Replica columns***:"
        echo "$COLS_REPLICA" | sed 's/^/        /'
        ((MISMATCHES++))
    else
        echo "OK"
    fi

    # 2. Compare constraints (on this table)
    echo -n "    - Constraints... "
    CONS_MASTER=$(psql -h "$MASTER_HOST" -U "$USER" -d "$DB" -t -c "SELECT conname, contype
        FROM pg_constraint
        WHERE conrelid = '\"$SCHEMA\".\"$TABLE\"'::regclass
        ORDER BY conname")
    CONS_REPLICA=$(psql -h "$REPLICA_HOST" -U "$USER" -d "$DB" -t -c "SELECT conname, contype
        FROM pg_constraint
        WHERE conrelid = '\"$SCHEMA\".\"$TABLE\"'::regclass
        ORDER BY conname")

    if ! diff -q <(echo "$CONS_MASTER") <(echo "$CONS_REPLICA") >/dev/null; then
        echo "MISMATCH"
        echo "      ***Master constraints***:"
        echo "$CONS_MASTER" | sed 's/^/        /'
        echo "      ***Replica constraints***:"
        echo "$CONS_REPLICA" | sed 's/^/        /'
        ((MISMATCHES++))
    else
        echo "OK"
    fi

    # 3. Compare indexes (excluding constraint-backed indexes)
    echo -n "    - Indexes... "
    IDX_MASTER=$(psql -h "$MASTER_HOST" -U "$USER" -d "$DB" -t -c "SELECT indexname, indexdef
        FROM pg_indexes
        WHERE schemaname = '$SCHEMA' AND tablename = '$TABLE'
          AND indexname NOT IN (
            SELECT conname
            FROM pg_constraint
            WHERE conrelid = '\"$SCHEMA\".\"$TABLE\"'::regclass
          )
        ORDER BY indexname")
    IDX_REPLICA=$(psql -h "$REPLICA_HOST" -U "$USER" -d "$DB" -t -c "SELECT indexname, indexdef
        FROM pg_indexes
        WHERE schemaname = '$SCHEMA' AND tablename = '$TABLE'
          AND indexname NOT IN (
            SELECT conname
            FROM pg_constraint
            WHERE conrelid = '\"$SCHEMA\".\"$TABLE\"'::regclass
          )
        ORDER BY indexname")

    if ! diff -q <(echo "$IDX_MASTER") <(echo "$IDX_REPLICA") >/dev/null; then
        echo "MISMATCH"
        echo "      ***Master indexes***:"
        echo "$IDX_MASTER" | sed 's/^/        /'
        echo "      ***Replica indexes***:"
        echo "$IDX_REPLICA" | sed 's/^/        /'
        ((MISMATCHES++))
    else
        echo "OK"
    fi

    # 4. Compare incoming foreign keys (references from other tables)
    echo -n "    - Incoming references... "
    REFS_MASTER=$(psql -h "$MASTER_HOST" -U "$USER" -d "$DB" -t -c "SELECT
            conname,
            conrelid::regclass AS referencing_table,
            pg_get_constraintdef(c.oid)
        FROM pg_constraint c
        WHERE confrelid = '\"$SCHEMA\".\"$TABLE\"'::regclass
          AND contype = 'f'
        ORDER BY conname")
    REFS_REPLICA=$(psql -h "$REPLICA_HOST" -U "$USER" -d "$DB" -t -c "SELECT
            conname,
            conrelid::regclass AS referencing_table,
            pg_get_constraintdef(c.oid)
        FROM pg_constraint c
        WHERE confrelid = '\"$SCHEMA\".\"$TABLE\"'::regclass
          AND contype = 'f'
        ORDER BY conname")

    if ! diff -q <(echo "$REFS_MASTER") <(echo "$REFS_REPLICA") >/dev/null; then
        echo "MISMATCH"
        echo "      ***Master incoming references***:"
        echo "$REFS_MASTER" | sed 's/^/        /'
        echo "      ***Replica incoming references***:"
        echo "$REFS_REPLICA" | sed 's/^/        /'
        ((MISMATCHES++))
    else
        echo "OK"
    fi

    return $MISMATCHES
}

# Get list of tables from master (with trimming)
TABLES=$(psql -h $MASTER_HOST -U $USER -d $DB -t -c "SELECT tablename FROM pg_tables WHERE schemaname = '$SCHEMA'" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')

# Exit if no tables found
if [ -z "$TABLES" ]; then
    echo "ERROR: No tables found in schema $SCHEMA"
    exit 1
fi

# Compare each table
TOTAL=$(echo "$TABLES" | wc -l)
COUNT=0
TOTAL_MISMATCHES=0

echo "Starting schema comparison for $TOTAL tables..."

while IFS= read -r TABLE; do
    # Trim whitespace from table name
    TABLE=$(echo "$TABLE" | xargs)

    ((COUNT++))
    echo "[$COUNT/$TOTAL] Table: '$TABLE'"

    # Compare table elements
    compare_table_elements "$TABLE"
    MISMATCHES=$?

    if [ $MISMATCHES -gt 0 ]; then
        echo "  => $MISMATCHES mismatches found in '$TABLE'"
        ((TOTAL_MISMATCHES++))
    else
        echo "  => All elements match"
    fi

    echo ""
done <<< "$TABLES"

if [ $TOTAL_MISMATCHES -eq 0 ]; then
    echo "SUCCESS: All table structures match!"
    exit 0
else
    echo "ERROR: Schema mismatches found in $TOTAL_MISMATCHES tables"
    exit 1
fi
