#!/bin/bash

# Zerroo Application Backup Script
# This script creates backups of the database and application files

# Configuration
BACKUP_DIR="/opt/zerroo/backups"
DB_HOST="localhost"
DB_NAME="zerroo"
DB_USER="postgres"
APP_DIR="/opt/zerroo"
RETENTION_DAYS=30
DATE=$(date +%Y%m%d_%H%M%S)

# Google Cloud Storage bucket (optional)
GCS_BUCKET="gs://zerroo-backups"

# Logging
LOG_FILE="/var/log/zerroo-backup.log"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" | tee -a "$LOG_FILE"
}

error() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - ERROR: $1" | tee -a "$LOG_FILE"
    exit 1
}

# Create backup directory
mkdir -p "$BACKUP_DIR"

# Database backup
backup_database() {
    log "Starting database backup..."
    
    local db_backup_file="$BACKUP_DIR/zerroo_db_backup_$DATE.sql"
    
    # Create database dump
    if sudo -u postgres pg_dump -h "$DB_HOST" -U "$DB_USER" -d "$DB_NAME" > "$db_backup_file"; then
        log "Database backup created: $db_backup_file"
        
        # Compress backup
        gzip "$db_backup_file"
        log "Database backup compressed: ${db_backup_file}.gz"
        
        # Upload to Google Cloud Storage (if configured)
        if command -v gsutil &> /dev/null && [ -n "$GCS_BUCKET" ]; then
            if gsutil cp "${db_backup_file}.gz" "$GCS_BUCKET/database/"; then
                log "Database backup uploaded to Google Cloud Storage"
            else
                log "Failed to upload database backup to Google Cloud Storage"
            fi
        fi
        
        return 0
    else
        error "Failed to create database backup"
    fi
}

# Application files backup
backup_application() {
    log "Starting application files backup..."
    
    local app_backup_file="$BACKUP_DIR/zerroo_app_backup_$DATE.tar.gz"
    
    # Create application backup (excluding certain directories)
    if tar -czf "$app_backup_file" \
        --exclude="$APP_DIR/backups" \
        --exclude="$APP_DIR/logs" \
        --exclude="$APP_DIR/backend/target" \
        --exclude="$APP_DIR/frontend/node_modules" \
        --exclude="$APP_DIR/frontend/build" \
        -C "$(dirname $APP_DIR)" "$(basename $APP_DIR)"; then
        
        log "Application backup created: $app_backup_file"
        
        # Upload to Google Cloud Storage (if configured)
        if command -v gsutil &> /dev/null && [ -n "$GCS_BUCKET" ]; then
            if gsutil cp "$app_backup_file" "$GCS_BUCKET/application/"; then
                log "Application backup uploaded to Google Cloud Storage"
            else
                log "Failed to upload application backup to Google Cloud Storage"
            fi
        fi
        
        return 0
    else
        error "Failed to create application backup"
    fi
}

# Configuration backup
backup_configuration() {
    log "Starting configuration backup..."
    
    local config_backup_file="$BACKUP_DIR/zerroo_config_backup_$DATE.tar.gz"
    
    # Create configuration backup
    if tar -czf "$config_backup_file" \
        /etc/nginx/sites-available/zerroo \
        /etc/systemd/system/zerroo-backend.service \
        /etc/postgresql/*/main/postgresql.conf \
        /etc/postgresql/*/main/pg_hba.conf \
        /etc/letsencrypt/live/zerroo.in/ \
        2>/dev/null; then
        
        log "Configuration backup created: $config_backup_file"
        
        # Upload to Google Cloud Storage (if configured)
        if command -v gsutil &> /dev/null && [ -n "$GCS_BUCKET" ]; then
            if gsutil cp "$config_backup_file" "$GCS_BUCKET/configuration/"; then
                log "Configuration backup uploaded to Google Cloud Storage"
            else
                log "Failed to upload configuration backup to Google Cloud Storage"
            fi
        fi
        
        return 0
    else
        log "Warning: Some configuration files could not be backed up"
    fi
}

# Cleanup old backups
cleanup_old_backups() {
    log "Cleaning up old backups (older than $RETENTION_DAYS days)..."
    
    # Local cleanup
    find "$BACKUP_DIR" -name "*.gz" -type f -mtime +$RETENTION_DAYS -delete
    find "$BACKUP_DIR" -name "*.tar.gz" -type f -mtime +$RETENTION_DAYS -delete
    
    local cleaned_count=$(find "$BACKUP_DIR" -name "*backup*" -type f -mtime +$RETENTION_DAYS 2>/dev/null | wc -l)
    log "Cleaned up $cleaned_count old backup files"
    
    # Google Cloud Storage cleanup (if configured)
    if command -v gsutil &> /dev/null && [ -n "$GCS_BUCKET" ]; then
        local cutoff_date=$(date -d "$RETENTION_DAYS days ago" '+%Y-%m-%d')
        log "Cleaning up GCS backups older than $cutoff_date"
        
        # Note: This is a simplified cleanup. In production, you might want more sophisticated cleanup
        gsutil ls -l "$GCS_BUCKET/**" 2>/dev/null | \
        awk -v cutoff="$cutoff_date" '$1 < cutoff {print $3}' | \
        xargs -r gsutil rm 2>/dev/null || true
    fi
}

# Verify backup integrity
verify_backup() {
    local backup_file="$1"
    
    if [ -f "$backup_file" ]; then
        # Check if file is not empty
        if [ -s "$backup_file" ]; then
            # For gzipped files, test compression
            if [[ "$backup_file" == *.gz ]]; then
                if gzip -t "$backup_file" 2>/dev/null; then
                    log "Backup verification passed: $backup_file"
                    return 0
                else
                    error "Backup verification failed: $backup_file (corrupted gzip)"
                fi
            # For tar.gz files, test archive
            elif [[ "$backup_file" == *.tar.gz ]]; then
                if tar -tzf "$backup_file" >/dev/null 2>&1; then
                    log "Backup verification passed: $backup_file"
                    return 0
                else
                    error "Backup verification failed: $backup_file (corrupted tar.gz)"
                fi
            else
                log "Backup verification skipped: $backup_file (unknown format)"
                return 0
            fi
        else
            error "Backup verification failed: $backup_file (empty file)"
        fi
    else
        error "Backup verification failed: $backup_file (file not found)"
    fi
}

# Generate backup report
generate_backup_report() {
    local report_file="$BACKUP_DIR/backup_report_$DATE.txt"
    
    cat > "$report_file" << EOF
Zerroo Backup Report - $(date)

=== BACKUP SUMMARY ===
Backup Date: $(date)
Backup Directory: $BACKUP_DIR

=== CREATED BACKUPS ===
$(ls -lh "$BACKUP_DIR"/*"$DATE"*)

=== DISK USAGE ===
Backup Directory Size: $(du -sh "$BACKUP_DIR" | cut -f1)
Available Disk Space: $(df -h "$BACKUP_DIR" | tail -1 | awk '{print $4}')

=== BACKUP VERIFICATION ===
EOF

    # Verify each backup created today
    for backup in "$BACKUP_DIR"/*"$DATE"*; do
        if [ -f "$backup" ]; then
            if verify_backup "$backup" &>/dev/null; then
                echo "✓ $(basename "$backup") - VERIFIED" >> "$report_file"
            else
                echo "✗ $(basename "$backup") - FAILED" >> "$report_file"
            fi
        fi
    done
    
    echo "" >> "$report_file"
    echo "=== RETENTION STATUS ===" >> "$report_file"
    echo "Total backups: $(find "$BACKUP_DIR" -name "*backup*" -type f | wc -l)" >> "$report_file"
    echo "Retention period: $RETENTION_DAYS days" >> "$report_file"
    
    log "Backup report generated: $report_file"
    
    # Email report if mail is configured
    if command -v mail &> /dev/null; then
        mail -s "Zerroo Backup Report - $(date +%Y-%m-%d)" admin@zerroo.in < "$report_file" 2>/dev/null || true
    fi
}

# Main backup process
main() {
    log "=== Starting Zerroo backup process ==="
    
    # Check available disk space
    local available_space=$(df "$BACKUP_DIR" | tail -1 | awk '{print $4}')
    local required_space=1048576  # 1GB in KB
    
    if [ "$available_space" -lt "$required_space" ]; then
        error "Insufficient disk space for backup. Available: ${available_space}KB, Required: ${required_space}KB"
    fi
    
    # Perform backups
    backup_database
    backup_application
    backup_configuration
    
    # Verify backups
    log "Verifying created backups..."
    for backup in "$BACKUP_DIR"/*"$DATE"*; do
        if [ -f "$backup" ]; then
            verify_backup "$backup"
        fi
    done
    
    # Cleanup old backups
    cleanup_old_backups
    
    # Generate report
    generate_backup_report
    
    log "=== Backup process completed successfully ==="
}

# Execute based on command line arguments
case "${1:-full}" in
    "database")
        backup_database
        ;;
    "application")
        backup_application
        ;;
    "configuration")
        backup_configuration
        ;;
    "cleanup")
        cleanup_old_backups
        ;;
    "verify")
        if [ -n "$2" ]; then
            verify_backup "$2"
        else
            echo "Usage: $0 verify <backup_file>"
            exit 1
        fi
        ;;
    "full")
        main
        ;;
    *)
        echo "Usage: $0 {database|application|configuration|cleanup|verify|full}"
        echo "  database      - Backup only the database"
        echo "  application   - Backup only application files"
        echo "  configuration - Backup only configuration files"
        echo "  cleanup       - Clean up old backups"
        echo "  verify <file> - Verify a specific backup file"
        echo "  full          - Perform full backup (default)"
        exit 1
        ;;
esac
