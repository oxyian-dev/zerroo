#!/bin/bash

DB_NAME="zerroo"
DB_USER="postgres"
BACKUP_FILE="backup.sql"  # This is actually a custom-format .dump file

# Create the database
sudo -u postgres createdb $DB_NAME

# Restore using pg_restore
sudo -u postgres pg_restore -d $DB_NAME $BACKUP_FILE
