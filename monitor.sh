#!/bin/bash

# Zerroo Application Monitoring Script
# This script monitors the health of the Zerroo application components

LOG_FILE="/var/log/zerroo-health.log"
NOTIFICATION_EMAIL="admin@zerroo.in"
SLACK_WEBHOOK_URL=""  # Add your Slack webhook URL if needed

# Health check functions
check_backend() {
    local status=$(curl -s -o /dev/null -w "%{http_code}" http://localhost:8080/health 2>/dev/null)
    if [ "$status" = "200" ]; then
        return 0
    else
        return 1
    fi
}

check_frontend() {
    local status=$(curl -s -o /dev/null -w "%{http_code}" http://localhost/ 2>/dev/null)
    if [ "$status" = "200" ]; then
        return 0
    else
        return 1
    fi
}

check_database() {
    local result=$(sudo -u postgres psql -d zerroo -t -c "SELECT 1;" 2>/dev/null | tr -d ' \n')
    if [ "$result" = "1" ]; then
        return 0
    else
        return 1
    fi
}

check_nginx() {
    if systemctl is-active --quiet nginx; then
        return 0
    else
        return 1
    fi
}

check_ssl_cert() {
    local days_until_expiry=$(openssl x509 -in /etc/letsencrypt/live/zerroo.in/cert.pem -noout -dates | grep notAfter | cut -d= -f2 | xargs -I {} date -d "{}" +%s)
    local current_date=$(date +%s)
    local days_left=$(( (days_until_expiry - current_date) / 86400 ))
    
    if [ $days_left -lt 30 ]; then
        return 1
    else
        return 0
    fi
}

# System resource checks
check_disk_space() {
    local usage=$(df / | tail -1 | awk '{print $5}' | sed 's/%//')
    if [ $usage -gt 80 ]; then
        return 1
    else
        return 0
    fi
}

check_memory() {
    local usage=$(free | grep Mem | awk '{printf "%.0f", $3/$2 * 100.0}')
    if [ $usage -gt 90 ]; then
        return 1
    else
        return 0
    fi
}

check_cpu() {
    local usage=$(top -bn1 | grep "Cpu(s)" | awk '{print $2}' | awk -F'%' '{print $1}')
    local cpu_int=${usage%.*}
    if [ $cpu_int -gt 80 ]; then
        return 1
    else
        return 0
    fi
}

# Notification functions
send_email() {
    local subject="$1"
    local message="$2"
    echo "$message" | mail -s "$subject" "$NOTIFICATION_EMAIL" 2>/dev/null || true
}

send_slack() {
    local message="$1"
    if [ -n "$SLACK_WEBHOOK_URL" ]; then
        curl -X POST -H 'Content-type: application/json' \
            --data "{\"text\":\"$message\"}" \
            "$SLACK_WEBHOOK_URL" 2>/dev/null || true
    fi
}

log_message() {
    local message="$1"
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $message" >> "$LOG_FILE"
}

# Main health check function
perform_health_check() {
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local errors=()
    local warnings=()
    
    # Check application components
    if ! check_backend; then
        errors+=("Backend service is not responding")
        systemctl restart zerroo-backend 2>/dev/null || true
    fi
    
    if ! check_frontend; then
        errors+=("Frontend is not accessible")
        systemctl restart nginx 2>/dev/null || true
    fi
    
    if ! check_database; then
        errors+=("Database is not responding")
        systemctl restart postgresql 2>/dev/null || true
    fi
    
    if ! check_nginx; then
        errors+=("Nginx service is down")
        systemctl restart nginx 2>/dev/null || true
    fi
    
    # Check SSL certificate
    if ! check_ssl_cert; then
        warnings+=("SSL certificate expires in less than 30 days")
    fi
    
    # Check system resources
    if ! check_disk_space; then
        warnings+=("Disk usage is above 80%")
    fi
    
    if ! check_memory; then
        warnings+=("Memory usage is above 90%")
    fi
    
    if ! check_cpu; then
        warnings+=("CPU usage is above 80%")
    fi
    
    # Generate report
    if [ ${#errors[@]} -gt 0 ] || [ ${#warnings[@]} -gt 0 ]; then
        local report="Zerroo Health Check Report - $timestamp\n\n"
        
        if [ ${#errors[@]} -gt 0 ]; then
            report+="CRITICAL ISSUES:\n"
            for error in "${errors[@]}"; do
                report+="- $error\n"
            done
            report+="\n"
        fi
        
        if [ ${#warnings[@]} -gt 0 ]; then
            report+="WARNINGS:\n"
            for warning in "${warnings[@]}"; do
                report+="- $warning\n"
            done
            report+="\n"
        fi
        
        # Add system information
        report+="SYSTEM INFORMATION:\n"
        report+="- CPU Usage: $(top -bn1 | grep "Cpu(s)" | awk '{print $2}')\n"
        report+="- Memory Usage: $(free -h | grep Mem | awk '{print $3 "/" $2}')\n"
        report+="- Disk Usage: $(df -h / | tail -1 | awk '{print $5 " used of " $2}')\n"
        report+="- Load Average: $(uptime | awk -F'load average:' '{print $2}')\n"
        
        # Log and send notifications
        log_message "Health check found issues: ${#errors[@]} errors, ${#warnings[@]} warnings"
        
        if [ ${#errors[@]} -gt 0 ]; then
            send_email "CRITICAL: Zerroo Application Issues" "$report"
            send_slack "🚨 CRITICAL: Zerroo application has ${#errors[@]} critical issues"
        elif [ ${#warnings[@]} -gt 0 ]; then
            send_email "WARNING: Zerroo Application Warnings" "$report"
            send_slack "⚠️ WARNING: Zerroo application has ${#warnings[@]} warnings"
        fi
        
        echo -e "$report"
    else
        log_message "Health check passed - all systems operational"
        echo "All systems are healthy"
    fi
}

# Performance monitoring
monitor_performance() {
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    local perf_log="/var/log/zerroo-performance.log"
    
    # Get system metrics
    local cpu_usage=$(top -bn1 | grep "Cpu(s)" | awk '{print $2}' | awk -F'%' '{print $1}')
    local mem_usage=$(free | grep Mem | awk '{printf "%.1f", $3/$2 * 100.0}')
    local disk_usage=$(df / | tail -1 | awk '{print $5}' | sed 's/%//')
    local load_avg=$(uptime | awk -F'load average:' '{print $2}' | tr -d ' ')
    
    # Get application metrics
    local backend_response=$(curl -s -o /dev/null -w "%{time_total}" http://localhost:8080/health 2>/dev/null || echo "0")
    local frontend_response=$(curl -s -o /dev/null -w "%{time_total}" http://localhost/ 2>/dev/null || echo "0")
    
    # Log metrics
    echo "$timestamp,CPU:$cpu_usage,MEM:$mem_usage,DISK:$disk_usage,LOAD:$load_avg,BACKEND:$backend_response,FRONTEND:$frontend_response" >> "$perf_log"
    
    # Rotate log if too large (keep last 1000 lines)
    if [ $(wc -l < "$perf_log") -gt 1000 ]; then
        tail -1000 "$perf_log" > "$perf_log.tmp" && mv "$perf_log.tmp" "$perf_log"
    fi
}

# Cleanup old logs
cleanup_logs() {
    # Clean logs older than 30 days
    find /var/log -name "zerroo-*.log" -mtime +30 -delete 2>/dev/null || true
    find /opt/zerroo/logs -name "*.log" -mtime +30 -delete 2>/dev/null || true
    
    # Rotate large log files
    for log_file in /var/log/zerroo-*.log; do
        if [ -f "$log_file" ] && [ $(stat --printf="%s" "$log_file") -gt 104857600 ]; then  # 100MB
            mv "$log_file" "${log_file}.old"
            touch "$log_file"
        fi
    done
}

# Generate daily report
generate_daily_report() {
    local yesterday=$(date -d "yesterday" '+%Y-%m-%d')
    local report_file="/var/log/zerroo-daily-report-$yesterday.txt"
    
    cat > "$report_file" << EOF
Zerroo Daily Report - $yesterday

=== SYSTEM SUMMARY ===
$(uptime)
$(free -h)
$(df -h /)

=== APPLICATION STATUS ===
Backend Service: $(systemctl is-active zerroo-backend)
Frontend Service: $(systemctl is-active nginx)
Database Service: $(systemctl is-active postgresql)

=== PERFORMANCE METRICS ===
$(tail -100 /var/log/zerroo-performance.log | tail -20)

=== ERROR SUMMARY ===
$(grep -c "ERROR" /var/log/zerroo-health.log 2>/dev/null || echo "0") errors found
$(grep -c "WARNING" /var/log/zerroo-health.log 2>/dev/null || echo "0") warnings found

=== TOP PROCESSES ===
$(ps aux --sort=-%mem | head -10)

=== NETWORK CONNECTIONS ===
$(netstat -tuln | grep -E ":80|:443|:8080|:5432")

=== RECENT LOG ENTRIES ===
$(tail -20 /var/log/zerroo-health.log)
EOF

    # Send daily report
    send_email "Zerroo Daily Report - $yesterday" "$(cat $report_file)"
}

# Main execution
case "${1:-health}" in
    "health")
        perform_health_check
        ;;
    "performance")
        monitor_performance
        ;;
    "cleanup")
        cleanup_logs
        ;;
    "daily-report")
        generate_daily_report
        ;;
    "all")
        perform_health_check
        monitor_performance
        cleanup_logs
        ;;
    *)
        echo "Usage: $0 {health|performance|cleanup|daily-report|all}"
        exit 1
        ;;
esac
