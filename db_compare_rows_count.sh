#!/bin/bash

# PostgreSQL Rows Count Comparison Script
# Compares rows count per each table for master and replica

MASTER_HOST="master_host"
REPLICA_HOST="replica_host"
USER="postgres"
DB="db_name"
SCHEMA="public"
PGPASSWORD="***"
export PGPASSWORD

# Define tables and columns to use for indexed column range comparison
# Format: "table_name:column_name"
RANGE_TABLES=(
    "rent:id"
    "rent_car_offer:created_at"
)

# Function to compare row counts using max value range
compare_with_range() {
    local table="$1"
    local column="$2"
    local mismatch=false
    
    # Get max value from replica
    echo -n "    - Getting max $column from replica... "
    max_val=$(psql -h "$REPLICA_HOST" -U "$USER" -d "$DB" -t \
        -c "SELECT MAX($column) FROM \"$SCHEMA\".\"$table\"")
    echo "done. Max value: ${max_val:-NULL}"
    
    if [ -z "$max_val" ] || [ "$max_val" = "" ]; then
        # Handle empty tables
        echo "    - Table is empty, comparing full counts..."
        count_master=$(psql -h "$MASTER_HOST" -U "$USER" -d "$DB" -t \
            -c "SELECT COUNT(*) FROM \"$SCHEMA\".\"$table\"" | tr -d '[:space:]')
        count_replica=$(psql -h "$REPLICA_HOST" -U "$USER" -d "$DB" -t \
            -c "SELECT COUNT(*) FROM \"$SCHEMA\".\"$table\"" | tr -d '[:space:]')
    else
        # Compare counts using max value range
        echo "    - Counting rows on replica (<= $max_val)... "
        count_replica=$(psql -h "$REPLICA_HOST" -U "$USER" -d "$DB" -t \
            -c "SELECT COUNT(*) FROM \"$SCHEMA\".\"$table\" WHERE $column <= '$max_val'" | tr -d '[:space:]')
        
        echo "    - Counting rows on master (<= $max_val)... "
        count_master=$(psql -h "$MASTER_HOST" -U "$USER" -d "$DB" -t \
            -c "SELECT COUNT(*) FROM \"$SCHEMA\".\"$table\" WHERE $column <= '$max_val'" | tr -d '[:space:]')
    fi

    # Compare counts
    if [ "$count_master" = "$count_replica" ]; then
        echo "    - Counts MATCH: Master=$count_master, Replica=$count_replica"
    else
        echo "    - Counts MISMATCH: Master=$count_master, Replica=$count_replica"
        mismatch=true
    fi
    
    $mismatch
}

# Function for simple row count comparison
compare_simple() {
    local table="$1"
    local mismatch=false
    
    echo "    - Counting rows using simple method..."
    count_master=$(psql -h "$MASTER_HOST" -U "$USER" -d "$DB" -t \
        -c "SELECT COUNT(*) FROM \"$SCHEMA\".\"$table\"" | tr -d '[:space:]')
    count_replica=$(psql -h "$REPLICA_HOST" -U "$USER" -d "$DB" -t \
        -c "SELECT COUNT(*) FROM \"$SCHEMA\".\"$table\"" | tr -d '[:space:]')

    # Compare counts
    if [ "$count_master" = "$count_replica" ]; then
        echo "    - Counts MATCH: Master=$count_master, Replica=$count_replica"
    else
        echo "    - Counts MISMATCH: Master=$count_master, Replica=$count_replica"
        mismatch=true
    fi
    
    $mismatch
}

# Fetch table list from master
echo "Fetching table list from master..."
TABLES=($(psql -h "$MASTER_HOST" -U "$USER" -d "$DB" -t \
    -c "SELECT table_name FROM information_schema.tables WHERE table_schema = '$SCHEMA' AND table_type = 'BASE TABLE' ORDER BY pg_total_relation_size(quote_ident(table_name)) ASC"))
TOTAL=${#TABLES[@]}
CURRENT=0
MISMATCHES=0

echo "Starting row count comparison for $TOTAL tables..."
echo "=============================================="

for table in "${TABLES[@]}"; do
    ((CURRENT++))
    echo "[$CURRENT/$TOTAL] Checking table: $table"
    
    # Find if table uses range comparison
    range_column=""
    for entry in "${RANGE_TABLES[@]}"; do
        if [[ "$entry" == "${table}:"* ]]; then
            range_column="${entry#*:}"
            break
        fi
    done

    # Choose comparison method
    if [ -n "$range_column" ]; then
        echo "  - Using RANGE comparison (column: $range_column)"
        if compare_with_range "$table" "$range_column"; then
            ((MISMATCHES++))
            echo "  => MISMATCH FOUND"
        else
            echo "  => Counts match"
        fi
    else
        echo "  - Using SIMPLE count comparison"
        if compare_simple "$table"; then
            ((MISMATCHES++))
            echo "  => MISMATCH FOUND"
        else
            echo "  => Counts match"
        fi
    fi
    
    echo "----------------------------------------------"
done

# Final report
if [ $MISMATCHES -eq 0 ]; then
    echo "SUCCESS: All row counts match!"
    exit 0
else
    echo "ERROR: $MISMATCHES tables have row count mismatches"
    exit 1
fi
