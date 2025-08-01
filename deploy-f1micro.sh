#!/bin/bash

# Zerroo f1-micro Deployment Script for Google Cloud Platform
# Optimized for minimal resource usage and cost efficiency

set -e

# Configuration for f1-micro
PROJECT_ID="your-gcp-project-id"
REGION="us-central1"
ZONE="us-central1-a"
INSTANCE_NAME="zerroo-f1micro"
MACHINE_TYPE="f1-micro"
NETWORK_TIER="STANDARD"  # Cost optimization

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging function
log() {
    echo -e "${GREEN}[$(date +'%Y-%m-%d %H:%M:%S')] $1${NC}"
}

warn() {
    echo -e "${YELLOW}[$(date +'%Y-%m-%d %H:%M:%S')] WARNING: $1${NC}"
}

error() {
    echo -e "${RED}[$(date +'%Y-%m-%d %H:%M:%S')] ERROR: $1${NC}"
    exit 1
}

info() {
    echo -e "${BLUE}[$(date +'%Y-%m-%d %H:%M:%S')] INFO: $1${NC}"
}

# Check prerequisites
check_prerequisites() {
    log "Checking prerequisites for f1-micro deployment..."
    
    # Check gcloud
    if ! command -v gcloud &> /dev/null; then
        error "gcloud CLI is not installed. Please install it first."
    fi
    
    # Check authentication
    if ! gcloud auth list --filter=status:ACTIVE --format="value(account)" | grep -q .; then
        error "No active gcloud authentication found. Please run 'gcloud auth login'"
    fi
    
    # Check project
    if [ "$PROJECT_ID" = "your-gcp-project-id" ]; then
        error "Please set your PROJECT_ID in the script"
    fi
    
    # Check application files
    if [ ! -d "./backend" ] || [ ! -d "./frontend" ]; then
        error "Backend and frontend directories not found. Please run from zerroo root directory."
    fi
    
    log "Prerequisites check passed"
}

# Set project and region
configure_gcloud() {
    log "Configuring gcloud for project: $PROJECT_ID"
    gcloud config set project $PROJECT_ID
    gcloud config set compute/region $REGION
    gcloud config set compute/zone $ZONE
}

# Create f1-micro instance
create_instance() {
    log "Creating f1-micro instance: $INSTANCE_NAME"
    
    # Check if instance already exists
    if gcloud compute instances describe $INSTANCE_NAME --zone=$ZONE &>/dev/null; then
        warn "Instance $INSTANCE_NAME already exists. Skipping creation."
        return 0
    fi
    
    gcloud compute instances create $INSTANCE_NAME \
        --zone=$ZONE \
        --machine-type=$MACHINE_TYPE \
        --subnet=default \
        --network-tier=$NETWORK_TIER \
        --maintenance-policy=MIGRATE \
        --service-account=default \
        --scopes=https://www.googleapis.com/auth/cloud-platform \
        --tags=http-server,https-server,ssh-server \
        --image-family=ubuntu-2004-lts \
        --image-project=ubuntu-os-cloud \
        --boot-disk-size=20GB \
        --boot-disk-type=pd-standard \
        --boot-disk-device-name=$INSTANCE_NAME \
        --create-disk=size=30GB,type=pd-standard,name=${INSTANCE_NAME}-data,device-name=app-data \
        --metadata=startup-script='#!/bin/bash
        apt-get update
        # Install essential packages only
        apt-get install -y openjdk-8-jdk maven nginx postgresql postgresql-contrib
        # Install Node.js 16 (LTS)
        curl -fsSL https://deb.nodesource.com/setup_16.x | bash -
        apt-get install -y nodejs
        # Enable services
        systemctl enable nginx postgresql
        systemctl start nginx postgresql
        # Create swap file for memory optimization
        fallocate -l 1G /swapfile
        chmod 600 /swapfile
        mkswap /swapfile
        swapon /swapfile
        echo "/swapfile none swap sw 0 0" >> /etc/fstab
        echo "vm.swappiness=10" >> /etc/sysctl.conf'
    
    log "f1-micro instance created successfully"
}

# Configure firewall rules
setup_firewall() {
    log "Setting up firewall rules..."
    
    # Check and create HTTP rule
    if ! gcloud compute firewall-rules describe allow-http-f1micro &>/dev/null; then
        gcloud compute firewall-rules create allow-http-f1micro \
            --allow tcp:80,tcp:443 \
            --source-ranges 0.0.0.0/0 \
            --target-tags http-server \
            --description="Allow HTTP and HTTPS traffic for f1-micro instances"
    fi
    
    # Check and create Spring Boot rule
    if ! gcloud compute firewall-rules describe allow-spring-boot-f1micro &>/dev/null; then
        gcloud compute firewall-rules create allow-spring-boot-f1micro \
            --allow tcp:8080 \
            --source-ranges 0.0.0.0/0 \
            --target-tags http-server \
            --description="Allow Spring Boot access for f1-micro instances"
    fi
    
    log "Firewall rules configured"
}

# Wait for instance to be ready
wait_for_instance() {
    log "Waiting for instance to be ready..."
    
    local max_attempts=30
    local attempt=1
    
    while [ $attempt -le $max_attempts ]; do
        if gcloud compute ssh $INSTANCE_NAME --zone=$ZONE --command="echo 'Instance ready'" &>/dev/null; then
            log "Instance is ready"
            return 0
        fi
        
        info "Attempt $attempt/$max_attempts - Instance not ready yet, waiting 30 seconds..."
        sleep 30
        ((attempt++))
    done
    
    error "Instance failed to become ready after $((max_attempts * 30)) seconds"
}

# Mount additional disk
mount_additional_disk() {
    log "Mounting additional disk for application data..."
    
    gcloud compute ssh $INSTANCE_NAME --zone=$ZONE --command="
        # Format and mount additional disk
        sudo mkfs.ext4 /dev/sdb
        sudo mkdir -p /opt/zerroo
        sudo mount /dev/sdb /opt/zerroo
        
        # Add to fstab for permanent mounting
        echo '/dev/sdb /opt/zerroo ext4 defaults 0 2' | sudo tee -a /etc/fstab
        
        # Set ownership
        sudo chown \$USER:\$USER /opt/zerroo
    "
}

# Copy application files
copy_application_files() {
    log "Copying application files to instance..."
    
    # Create temporary archive to reduce transfer time
    tar -czf zerroo-app.tar.gz backend frontend
    
    # Copy archive to instance
    gcloud compute scp zerroo-app.tar.gz $INSTANCE_NAME:/tmp/ --zone=$ZONE
    
    # Extract on instance
    gcloud compute ssh $INSTANCE_NAME --zone=$ZONE --command="
        cd /opt/zerroo
        tar -xzf /tmp/zerroo-app.tar.gz
        rm /tmp/zerroo-app.tar.gz
    "
    
    # Clean up local archive
    rm zerroo-app.tar.gz
    
    log "Application files copied successfully"
}

# Configure database for f1-micro
configure_database() {
    log "Configuring PostgreSQL for f1-micro..."
    
    gcloud compute ssh $INSTANCE_NAME --zone=$ZONE --command="
        # Create database and user
        sudo -u postgres createdb zerroo
        sudo -u postgres psql -c \"ALTER USER postgres PASSWORD 'admin123';\"
        
        # Optimize PostgreSQL for f1-micro (0.6GB RAM)
        sudo tee -a /etc/postgresql/*/main/postgresql.conf > /dev/null <<EOF

# f1-micro optimizations
shared_buffers = 32MB
effective_cache_size = 128MB
work_mem = 1MB
maintenance_work_mem = 16MB
max_connections = 10
checkpoint_completion_target = 0.9
wal_buffers = 1MB
default_statistics_target = 100
random_page_cost = 1.1
effective_io_concurrency = 200
EOF
        
        # Restart PostgreSQL
        sudo systemctl restart postgresql
        
        # Verify database
        sudo -u postgres psql -d zerroo -c 'SELECT version();'
    "
    
    log "Database configured for f1-micro"
}

# Build and deploy backend
deploy_backend() {
    log "Building and deploying Spring Boot backend..."
    
    gcloud compute ssh $INSTANCE_NAME --zone=$ZONE --command="
        cd /opt/zerroo/backend
        
        # Set Maven memory options for f1-micro
        export MAVEN_OPTS='-Xmx256m -XX:+UseG1GC'
        
        # Build application
        mvn clean package -DskipTests -Dmaven.javadoc.skip=true -q
        
        # Create optimized systemd service
        sudo tee /etc/systemd/system/zerroo-backend.service > /dev/null <<EOF
[Unit]
Description=Zerroo Backend Service (f1-micro optimized)
After=network.target postgresql.service

[Service]
Type=simple
User=\$USER
WorkingDirectory=/opt/zerroo/backend
ExecStart=/usr/bin/java -Xms64m -Xmx256m -XX:+UseG1GC -XX:MaxGCPauseMillis=200 -Dspring.profiles.active=production -jar target/zerroo.war
Restart=always
RestartSec=30
StandardOutput=journal
StandardError=journal

# Resource limits for f1-micro
MemoryMax=300M
TasksMax=50

[Install]
WantedBy=multi-user.target
EOF
        
        # Start backend service
        sudo systemctl daemon-reload
        sudo systemctl enable zerroo-backend
        sudo systemctl start zerroo-backend
        
        # Wait for service to start
        sleep 30
        
        # Check service status
        sudo systemctl status zerroo-backend --no-pager
    "
    
    log "Backend deployed successfully"
}

# Build and deploy frontend
deploy_frontend() {
    log "Building and deploying React frontend..."
    
    gcloud compute ssh $INSTANCE_NAME --zone=$ZONE --command="
        cd /opt/zerroo/frontend
        
        # Install dependencies with memory optimization
        npm install --production --silent
        
        # Build frontend
        NODE_OPTIONS='--max-old-space-size=256' npm run build
        
        # Deploy to nginx
        sudo cp -r build/* /var/www/html/
        
        # Create f1-micro optimized nginx configuration
        sudo tee /etc/nginx/sites-available/zerroo > /dev/null <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;

    # f1-micro optimizations
    client_body_buffer_size 1K;
    client_header_buffer_size 1k;
    client_max_body_size 5m;
    large_client_header_buffers 2 1k;
    
    # Reduce worker connections for low memory
    worker_connections 512;

    # Frontend
    location / {
        root /var/www/html;
        index index.html index.htm;
        try_files \\\$uri \\\$uri/ /index.html;
        
        # Cache static assets
        location ~* \\.(js|css|png|jpg|jpeg|gif|ico|svg)$ {
            expires 30d;
            add_header Cache-Control \"public, no-transform\";
            access_log off;
        }
    }

    # Backend API
    location /api/ {
        proxy_pass http://localhost:8080/;
        proxy_set_header Host \\\$host;
        proxy_set_header X-Real-IP \\\$remote_addr;
        proxy_set_header X-Forwarded-For \\\$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \\\$scheme;
        
        # f1-micro proxy optimizations
        proxy_buffering off;
        proxy_buffer_size 4k;
        proxy_connect_timeout 60s;
        proxy_send_timeout 60s;
        proxy_read_timeout 60s;
    }

    # Health check
    location /health {
        access_log off;
        return 200 \"healthy\\n\";
        add_header Content-Type text/plain;
    }
}
EOF
        
        # Enable site and restart nginx
        sudo ln -sf /etc/nginx/sites-available/zerroo /etc/nginx/sites-enabled/
        sudo rm -f /etc/nginx/sites-enabled/default
        sudo nginx -t
        sudo systemctl restart nginx
    "
    
    log "Frontend deployed successfully"
}

# Setup monitoring for f1-micro
setup_monitoring() {
    log "Setting up lightweight monitoring for f1-micro..."
    
    # Copy monitoring script
    cat > f1micro-monitor.sh << 'EOF'
#!/bin/bash
# f1-micro monitoring script

LOG_FILE="/var/log/zerroo-f1micro.log"

log_message() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') - $1" >> "$LOG_FILE"
}

# Check memory usage (critical for f1-micro)
MEMORY_USAGE=$(free | grep Mem | awk '{printf "%.0f", $3/$2 * 100.0}')
if [ $MEMORY_USAGE -gt 85 ]; then
    log_message "HIGH MEMORY USAGE: ${MEMORY_USAGE}% - Restarting backend"
    systemctl restart zerroo-backend
fi

# Check disk usage
DISK_USAGE=$(df / | tail -1 | awk '{print $5}' | sed 's/%//')
if [ $DISK_USAGE -gt 80 ]; then
    log_message "HIGH DISK USAGE: ${DISK_USAGE}% - Cleaning logs"
    journalctl --vacuum-time=7d
    find /opt/zerroo -name "*.log" -mtime +7 -delete
fi

# Check services
if ! systemctl is-active --quiet zerroo-backend; then
    log_message "Backend service down - Restarting"
    systemctl restart zerroo-backend
fi

if ! systemctl is-active --quiet nginx; then
    log_message "Nginx service down - Restarting"
    systemctl restart nginx
fi

# Log system status
log_message "Memory: ${MEMORY_USAGE}%, Disk: ${DISK_USAGE}%, Load: $(uptime | awk -F'load average:' '{print $2}' | tr -d ' ')"
EOF

    gcloud compute scp f1micro-monitor.sh $INSTANCE_NAME:/tmp/ --zone=$ZONE
    
    gcloud compute ssh $INSTANCE_NAME --zone=$ZONE --command="
        sudo mv /tmp/f1micro-monitor.sh /opt/zerroo/
        sudo chmod +x /opt/zerroo/f1micro-monitor.sh
        
        # Setup cron job for monitoring (every 5 minutes)
        (crontab -l 2>/dev/null; echo '*/5 * * * * /opt/zerroo/f1micro-monitor.sh') | crontab -
    "
    
    rm f1micro-monitor.sh
    log "Monitoring setup completed"
}

# Get instance information
get_instance_info() {
    log "Getting instance information..."
    
    EXTERNAL_IP=$(gcloud compute instances describe $INSTANCE_NAME \
        --zone=$ZONE \
        --format='get(networkInterfaces[0].accessConfigs[0].natIP)')
    
    INTERNAL_IP=$(gcloud compute instances describe $INSTANCE_NAME \
        --zone=$ZONE \
        --format='get(networkInterfaces[0].networkIP)')
    
    info "Instance Information:"
    info "  Name: $INSTANCE_NAME"
    info "  Zone: $ZONE"
    info "  Machine Type: $MACHINE_TYPE"
    info "  External IP: $EXTERNAL_IP"
    info "  Internal IP: $INTERNAL_IP"
    info "  Network Tier: $NETWORK_TIER"
}

# Verify deployment
verify_deployment() {
    log "Verifying deployment..."
    
    # Wait for services to fully start
    sleep 30
    
    # Check backend health
    if curl -f "http://$EXTERNAL_IP:8080/health" &>/dev/null; then
        log "✓ Backend health check passed"
    else
        warn "✗ Backend health check failed"
    fi
    
    # Check frontend
    if curl -f "http://$EXTERNAL_IP/" &>/dev/null; then
        log "✓ Frontend health check passed"
    else
        warn "✗ Frontend health check failed"
    fi
    
    # Show service status
    gcloud compute ssh $INSTANCE_NAME --zone=$ZONE --command="
        echo 'Service Status:'
        systemctl is-active zerroo-backend nginx postgresql
        echo 'Memory Usage:'
        free -h
        echo 'Disk Usage:'
        df -h /
    "
}

# Provide next steps
show_next_steps() {
    log "Deployment completed successfully!"
    
    echo ""
    echo "🎉 Your Zerroo application is now running on f1-micro!"
    echo ""
    echo "📍 Access URLs:"
    echo "   Frontend: http://$EXTERNAL_IP"
    echo "   Backend:  http://$EXTERNAL_IP:8080"
    echo ""
    echo "🔧 Next Steps:"
    echo "   1. Configure DNS: Point zerroo.in to $EXTERNAL_IP"
    echo "   2. Setup SSL: ssh into instance and run 'sudo certbot --nginx -d zerroo.in'"
    echo "   3. Monitor resources: f1-micro has limited resources (0.6GB RAM)"
    echo "   4. Consider upgrading to g1-small if you need more resources"
    echo ""
    echo "📊 Monitoring:"
    echo "   SSH: gcloud compute ssh $INSTANCE_NAME --zone=$ZONE"
    echo "   Logs: sudo journalctl -u zerroo-backend -f"
    echo "   Resources: free -h && df -h"
    echo ""
    echo "💰 Cost Optimization:"
    echo "   - f1-micro qualifies for Google Cloud Free Tier"
    echo "   - Standard network tier saves ~50% on network costs"
    echo "   - Estimated monthly cost: \$0-5 (within free tier)"
    echo ""
    echo "⚠️  f1-micro Limitations:"
    echo "   - 0.6GB RAM (optimized with swap file)"
    echo "   - Shared vCPU (may throttle under load)"
    echo "   - Best for: Testing, development, low-traffic production"
    echo ""
}

# Main execution
main() {
    log "Starting f1-micro deployment for Zerroo application"
    
    check_prerequisites
    configure_gcloud
    create_instance
    setup_firewall
    wait_for_instance
    mount_additional_disk
    copy_application_files
    configure_database
    deploy_backend
    deploy_frontend
    setup_monitoring
    get_instance_info
    verify_deployment
    show_next_steps
}

# Handle script arguments
case "${1:-deploy}" in
    "deploy")
        main
        ;;
    "verify")
        get_instance_info
        verify_deployment
        ;;
    "info")
        get_instance_info
        ;;
    "clean")
        log "Deleting f1-micro instance..."
        gcloud compute instances delete $INSTANCE_NAME --zone=$ZONE --quiet
        log "Instance deleted"
        ;;
    *)
        echo "Usage: $0 {deploy|verify|info|clean}"
        echo "  deploy  - Deploy application to f1-micro instance (default)"
        echo "  verify  - Verify deployment status"
        echo "  info    - Show instance information"
        echo "  clean   - Delete the instance"
        exit 1
        ;;
esac
