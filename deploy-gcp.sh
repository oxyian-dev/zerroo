#!/bin/bash

# Zerroo Application Deployment Script for Google Cloud Platform
# This script automates the deployment process for production environment

set -e

# Configuration
PROJECT_ID="your-gcp-project-id"
ZONE="us-central1-a"
DB_INSTANCE_NAME="zerroo-db"
APP_INSTANCE_NAME="zerroo-app"
DB_PASSWORD="admin123"
APP_USER="ubuntu"

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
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

# Check if gcloud is installed and authenticated
check_gcloud() {
    if ! command -v gcloud &> /dev/null; then
        error "gcloud CLI is not installed. Please install it first."
    fi
    
    if ! gcloud auth list --filter=status:ACTIVE --format="value(account)" | grep -q .; then
        error "No active gcloud authentication found. Please run 'gcloud auth login'"
    fi
    
    log "gcloud CLI is properly configured"
}

# Set project
set_project() {
    log "Setting project to $PROJECT_ID"
    gcloud config set project $PROJECT_ID
}

# Create VM instances
create_instances() {
    log "Creating database server VM..."
    gcloud compute instances create $DB_INSTANCE_NAME \
        --zone=$ZONE \
        --machine-type=e2-standard-2 \
        --subnet=default \
        --network-tier=PREMIUM \
        --maintenance-policy=MIGRATE \
        --tags=database-server,ssh-server \
        --image-family=ubuntu-2004-lts \
        --image-project=ubuntu-os-cloud \
        --boot-disk-size=30GB \
        --boot-disk-type=pd-standard \
        --create-disk=size=100GB,type=pd-ssd,name=zerroo-db-data \
        --metadata=startup-script='#!/bin/bash
        apt-get update
        apt-get install -y postgresql postgresql-contrib
        systemctl enable postgresql
        systemctl start postgresql'

    log "Creating application server VM..."
    gcloud compute instances create $APP_INSTANCE_NAME \
        --zone=$ZONE \
        --machine-type=e2-standard-2 \
        --subnet=default \
        --network-tier=PREMIUM \
        --maintenance-policy=MIGRATE \
        --tags=http-server,https-server,ssh-server \
        --image-family=ubuntu-2004-lts \
        --image-project=ubuntu-os-cloud \
        --boot-disk-size=30GB \
        --boot-disk-type=pd-standard \
        --create-disk=size=50GB,type=pd-ssd,name=zerroo-app-data \
        --metadata=startup-script='#!/bin/bash
        apt-get update
        apt-get install -y openjdk-8-jdk maven nginx
        curl -fsSL https://deb.nodesource.com/setup_16.x | bash -
        apt-get install -y nodejs
        npm install -g pm2
        systemctl enable nginx'
}

# Configure firewall rules
setup_firewall() {
    log "Setting up firewall rules..."
    
    # Check if rules already exist
    if ! gcloud compute firewall-rules describe allow-http &>/dev/null; then
        gcloud compute firewall-rules create allow-http \
            --allow tcp:80 \
            --source-ranges 0.0.0.0/0 \
            --target-tags http-server
    fi
    
    if ! gcloud compute firewall-rules describe allow-https &>/dev/null; then
        gcloud compute firewall-rules create allow-https \
            --allow tcp:443 \
            --source-ranges 0.0.0.0/0 \
            --target-tags https-server
    fi
    
    if ! gcloud compute firewall-rules describe allow-postgresql &>/dev/null; then
        gcloud compute firewall-rules create allow-postgresql \
            --allow tcp:5432 \
            --source-tags http-server \
            --target-tags database-server
    fi
    
    if ! gcloud compute firewall-rules describe allow-spring-boot &>/dev/null; then
        gcloud compute firewall-rules create allow-spring-boot \
            --allow tcp:8080 \
            --source-ranges 0.0.0.0/0 \
            --target-tags http-server
    fi
}

# Get internal IP of database server
get_db_ip() {
    DB_INTERNAL_IP=$(gcloud compute instances describe $DB_INSTANCE_NAME \
        --zone=$ZONE \
        --format='get(networkInterfaces[0].networkIP)')
    log "Database server internal IP: $DB_INTERNAL_IP"
}

# Configure database server
setup_database() {
    log "Configuring database server..."
    
    # Wait for instance to be ready
    log "Waiting for database server to be ready..."
    sleep 60
    
    gcloud compute ssh $DB_INSTANCE_NAME --zone=$ZONE --command="
        sudo -u postgres psql -c \"ALTER USER postgres PASSWORD '$DB_PASSWORD';\"
        sudo -u postgres createdb zerroo
        
        # Configure PostgreSQL for remote connections
        sudo sed -i \"s/#listen_addresses = 'localhost'/listen_addresses = '*'/g\" /etc/postgresql/*/main/postgresql.conf
        echo 'host    all             all             10.128.0.0/20           md5' | sudo tee -a /etc/postgresql/*/main/pg_hba.conf
        
        sudo systemctl restart postgresql
    "
}

# Deploy application
deploy_application() {
    log "Deploying application to server..."
    
    # Wait for instance to be ready
    log "Waiting for application server to be ready..."
    sleep 60
    
    # Copy application files
    log "Copying application files..."
    gcloud compute scp --recurse ./backend ./frontend $APP_INSTANCE_NAME:/tmp/ --zone=$ZONE
    
    # Setup application
    gcloud compute ssh $APP_INSTANCE_NAME --zone=$ZONE --command="
        # Create application directory
        sudo mkdir -p /opt/zerroo
        sudo chown $APP_USER:$APP_USER /opt/zerroo
        
        # Move application files
        mv /tmp/backend /opt/zerroo/
        mv /tmp/frontend /opt/zerroo/
        
        # Update database configuration
        sed -i 's/localhost/$DB_INTERNAL_IP/g' /opt/zerroo/backend/src/main/resources/database.properties
        
        # Build backend
        cd /opt/zerroo/backend
        mvn clean package -DskipTests
        
        # Build frontend
        cd /opt/zerroo/frontend
        npm install
        npm run build
        
        # Deploy frontend to nginx
        sudo cp -r build/* /var/www/html/
        
        # Create systemd service for backend
        sudo tee /etc/systemd/system/zerroo-backend.service > /dev/null <<EOF
[Unit]
Description=Zerroo Backend Service
After=network.target

[Service]
Type=simple
User=$APP_USER
WorkingDirectory=/opt/zerroo/backend
ExecStart=/usr/bin/java -jar target/zerroo.war
Restart=always
RestartSec=10

[Install]
WantedBy=multi-user.target
EOF
        
        # Start services
        sudo systemctl daemon-reload
        sudo systemctl enable zerroo-backend
        sudo systemctl start zerroo-backend
        
        # Configure nginx
        sudo tee /etc/nginx/sites-available/zerroo > /dev/null <<EOF
server {
    listen 80;
    server_name _;

    location / {
        root /var/www/html;
        try_files \\\$uri \\\$uri/ /index.html;
    }

    location /api/ {
        proxy_pass http://localhost:8080/;
        proxy_set_header Host \\\$host;
        proxy_set_header X-Real-IP \\\$remote_addr;
        proxy_set_header X-Forwarded-For \\\$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \\\$scheme;
    }
}
EOF
        
        sudo ln -sf /etc/nginx/sites-available/zerroo /etc/nginx/sites-enabled/
        sudo rm -f /etc/nginx/sites-enabled/default
        sudo nginx -t
        sudo systemctl restart nginx
    "
}

# Restore database
restore_database() {
    if [ -f "./db-backup/backup.sql" ]; then
        log "Restoring database from backup..."
        gcloud compute scp ./db-backup/backup.sql $DB_INSTANCE_NAME:/tmp/ --zone=$ZONE
        gcloud compute ssh $DB_INSTANCE_NAME --zone=$ZONE --command="
            sudo -u postgres psql -d zerroo -f /tmp/backup.sql
        "
    else
        warn "No database backup found. Skipping database restoration."
    fi
}

# Get external IPs
get_external_ips() {
    APP_EXTERNAL_IP=$(gcloud compute instances describe $APP_INSTANCE_NAME \
        --zone=$ZONE \
        --format='get(networkInterfaces[0].accessConfigs[0].natIP)')
    
    log "Application server external IP: $APP_EXTERNAL_IP"
    log "Access your application at: http://$APP_EXTERNAL_IP"
}

# Main deployment process
main() {
    log "Starting Zerroo application deployment on Google Cloud Platform"
    
    check_gcloud
    set_project
    
    # Create instances
    create_instances
    
    # Setup firewall
    setup_firewall
    
    # Get database IP
    get_db_ip
    
    # Setup database
    setup_database
    
    # Deploy application
    deploy_application
    
    # Restore database
    restore_database
    
    # Get external IPs
    get_external_ips
    
    log "Deployment completed successfully!"
    log "Next steps:"
    log "1. Configure your domain DNS to point to $APP_EXTERNAL_IP"
    log "2. Setup SSL certificate using Let's Encrypt"
    log "3. Monitor application logs: gcloud compute ssh $APP_INSTANCE_NAME --zone=$ZONE"
}

# Run main function
main "$@"
