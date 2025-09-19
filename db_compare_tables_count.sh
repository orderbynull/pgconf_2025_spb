#!/bin/bash

# PostgreSQL Tables Count Comparison Script
# Compares tables count and their owners on master and replica

# Master
psql -h master_host -U postgres -d db_name -c "SELECT tablename, tableowner FROM pg_catalog.pg_tables WHERE schemaname='public' ORDER BY tablename" > master_list.txt
# Replica
psql -h replica_host -U postgres -d db_name -c "SELECT tablename, tableowner FROM pg_catalog.pg_tables WHERE schemaname='public' ORDER BY tablename" > replica_list.txt

# Compare
if ! diff master_list.txt replica_list.txt; then
  echo "ERROR: Tables/owners differ!"
  exit 1
else
  echo "SUCCESS: Tables and owners match."
fi

rm master_list.txt replica_list.txt
