# Zerroo Application Deployment Guide for Google Cloud Compute Engine

## Overview
This guide provides step-by-step instructions to deploy the Zerroo application on Google Cloud Compute Engine VM instances. The application consists of:
- **Backend**: Spring Boot 2.4.2 with Java 8 (WAR deployment)
- **Frontend**: React 18.2.0 application
- **Database**: PostgreSQL

## Architecture
- **VM 1**: Application Server (Backend + Frontend)
- **VM 2**: Database Server (PostgreSQL)
- **Load Balancer**: Google Cloud Load Balancer (optional for high availability)

## Prerequisites
1. Google Cloud Platform account with billing enabled
2. Google Cloud SDK (gcloud) installed locally
3. Basic knowledge of Linux administration
4. Domain name configured (zerroo.in)

## VM Instance Specifications

### Application Server VM
```
Machine Type: e2-standard-2 (2 vCPUs, 8 GB RAM)
Boot Disk: Ubuntu 20.04 LTS (30 GB)
Additional Disk: 50 GB SSD for application data
Network Tags: http-server, https-server, ssh-server
```

### Database Server VM
```
Machine Type: e2-standard-2 (2 vCPUs, 8 GB RAM)
Boot Disk: Ubuntu 20.04 LTS (30 GB)
Additional Disk: 100 GB SSD for database
Network Tags: database-server, ssh-server
```

## Step 1: Create VM Instances

### 1.1 Create Database Server VM
```bash
gcloud compute instances create zerroo-db \
    --zone=us-central1-a \
    --machine-type=e2-standard-2 \
    --subnet=default \
    --network-tier=PREMIUM \
    --maintenance-policy=MIGRATE \
    --service-account=your-service-account@your-project.iam.gserviceaccount.com \
    --scopes=https://www.googleapis.com/auth/cloud-platform \
    --tags=database-server,ssh-server \
    --image-family=ubuntu-2004-lts \
    --image-project=ubuntu-os-cloud \
    --boot-disk-size=30GB \
    --boot-disk-type=pd-standard \
    --boot-disk-device-name=zerroo-db \
    --create-disk=size=100GB,type=pd-ssd,name=zerroo-db-data,device-name=db-data \
    --metadata=startup-script='#!/bin/bash
    apt-get update
    apt-get install -y wget ca-certificates
    wget --quiet -O - https://www.postgresql.org/media/keys/ACCC4CF8.asc | apt-key add -
    echo "deb http://apt.postgresql.org/pub/repos/apt/ focal-pgdg main" > /etc/apt/sources.list.d/pgdg.list
    apt-get update
    apt-get install -y postgresql-13 postgresql-client-13
    systemctl enable postgresql
    systemctl start postgresql'
```

### 1.2 Create Application Server VM
```bash
gcloud compute instances create zerroo-app \
    --zone=us-central1-a \
    --machine-type=e2-standard-2 \
    --subnet=default \
    --network-tier=PREMIUM \
    --maintenance-policy=MIGRATE \
    --service-account=your-service-account@your-project.iam.gserviceaccount.com \
    --scopes=https://www.googleapis.com/auth/cloud-platform \
    --tags=http-server,https-server,ssh-server \
    --image-family=ubuntu-2004-lts \
    --image-project=ubuntu-os-cloud \
    --boot-disk-size=30GB \
    --boot-disk-type=pd-standard \
    --boot-disk-device-name=zerroo-app \
    --create-disk=size=50GB,type=pd-ssd,name=zerroo-app-data,device-name=app-data \
    --metadata=startup-script='#!/bin/bash
    apt-get update
    apt-get install -y openjdk-8-jdk maven nodejs npm nginx
    curl -fsSL https://deb.nodesource.com/setup_16.x | bash -
    apt-get install -y nodejs
    systemctl enable nginx
    systemctl start nginx'
```

## Step 2: Configure Firewall Rules

```bash
# Allow HTTP traffic
gcloud compute firewall-rules create allow-http \
    --allow tcp:80 \
    --source-ranges 0.0.0.0/0 \
    --target-tags http-server

# Allow HTTPS traffic
gcloud compute firewall-rules create allow-https \
    --allow tcp:443 \
    --source-ranges 0.0.0.0/0 \
    --target-tags https-server

# Allow PostgreSQL access from app server
gcloud compute firewall-rules create allow-postgresql \
    --allow tcp:5432 \
    --source-tags http-server \
    --target-tags database-server

# Allow SSH access
gcloud compute firewall-rules create allow-ssh \
    --allow tcp:22 \
    --source-ranges 0.0.0.0/0 \
    --target-tags ssh-server

# Allow Spring Boot application port
gcloud compute firewall-rules create allow-spring-boot \
    --allow tcp:8080 \
    --source-ranges 0.0.0.0/0 \
    --target-tags http-server

# Allow React development server (if needed)
gcloud compute firewall-rules create allow-react-dev \
    --allow tcp:3000 \
    --source-ranges 0.0.0.0/0 \
    --target-tags http-server
```

## Step 3: Database Server Setup

### 3.1 SSH into Database Server
```bash
gcloud compute ssh zerroo-db --zone=us-central1-a
```

### 3.2 Configure PostgreSQL
```bash
# Mount additional disk
sudo mkfs.ext4 /dev/sdb
sudo mkdir /var/lib/postgresql/data
sudo mount /dev/sdb /var/lib/postgresql/data
sudo chown -R postgres:postgres /var/lib/postgresql/data

# Add to fstab for permanent mounting
echo '/dev/sdb /var/lib/postgresql/data ext4 defaults 0 2' | sudo tee -a /etc/fstab

# Configure PostgreSQL
sudo -u postgres psql -c "ALTER USER postgres PASSWORD 'admin123';"

# Edit PostgreSQL configuration
sudo nano /etc/postgresql/13/main/postgresql.conf
```

Update the following settings in `postgresql.conf`:
```
listen_addresses = '*'
max_connections = 200
shared_buffers = 128MB
```

Edit `pg_hba.conf`:
```bash
sudo nano /etc/postgresql/13/main/pg_hba.conf
```

Add the following line for app server access:
```
host    zerroo          postgres        10.128.0.0/20           md5
```

### 3.3 Create Database and User
```bash
sudo -u postgres createdb zerroo
sudo -u postgres createuser zerroo_user
sudo -u postgres psql -c "ALTER USER zerroo_user PASSWORD 'Zerroo@2025';"
sudo -u postgres psql -c "GRANT ALL PRIVILEGES ON DATABASE zerroo TO zerroo_user;"
```

### 3.4 Restart PostgreSQL
```bash
sudo systemctl restart postgresql
sudo systemctl enable postgresql
```

## Step 4: Application Server Setup

### 4.1 SSH into Application Server
```bash
gcloud compute ssh zerroo-app --zone=us-central1-a
```

### 4.2 Mount Additional Disk
```bash
sudo mkfs.ext4 /dev/sdb
sudo mkdir /opt/zerroo
sudo mount /dev/sdb /opt/zerroo
echo '/dev/sdb /opt/zerroo ext4 defaults 0 2' | sudo tee -a /etc/fstab
```

### 4.3 Install Required Software
```bash
# Update system
sudo apt update && sudo apt upgrade -y

# Install Java 8
sudo apt install -y openjdk-8-jdk maven

# Install Node.js 16
curl -fsSL https://deb.nodesource.com/setup_16.x | sudo -E bash -
sudo apt-get install -y nodejs

# Install Nginx
sudo apt install -y nginx

# Install PM2 for process management
sudo npm install -g pm2

# Verify installations
java -version
mvn -version
node -v
npm -v
```

## Step 5: Deploy the Application

### 5.1 Transfer Application Files
```bash
# Create application directory
sudo mkdir -p /opt/zerroo
sudo chown $USER:$USER /opt/zerroo

# Copy files from local machine (run from your local machine)
gcloud compute scp --recurse ./zerroo zerroo-app:/opt/zerroo/ --zone=us-central1-a
```

### 5.2 Configure Database Connection
```bash
# SSH back into app server
gcloud compute ssh zerroo-app --zone=us-central1-a

# Edit database configuration
cd /opt/zerroo/backend/src/main/resources/
sudo nano database.properties
```

Update with database server internal IP:
```properties
development.driver=org.postgresql.Driver
development.username=postgres
development.password=admin123
development.url=jdbc:postgresql://INTERNAL_IP_OF_DB_SERVER:5432/zerroo
```

### 5.3 Build and Deploy Backend
```bash
cd /opt/zerroo/backend

# Build the application
mvn clean package -DskipTests

# Copy WAR file to deployment directory
sudo mkdir -p /opt/zerroo/deploy
sudo cp target/zerroo.war /opt/zerroo/deploy/

# Create systemd service for Spring Boot
sudo nano /etc/systemd/system/zerroo-backend.service
```

Add the following content:
```ini
[Unit]
Description=Zerroo Backend Service
After=network.target

[Service]
Type=simple
User=ubuntu
WorkingDirectory=/opt/zerroo/backend
ExecStart=/usr/bin/java -jar target/zerroo.war
Restart=always
RestartSec=10
Environment=SPRING_PROFILES_ACTIVE=production

[Install]
WantedBy=multi-user.target
```

### 5.4 Build and Deploy Frontend
```bash
cd /opt/zerroo/frontend

# Install dependencies
npm install

# Build for production
npm run build

# Copy build files to nginx directory
sudo cp -r build/* /var/www/html/

# Create PM2 ecosystem file for serving React app
nano ecosystem.config.js
```

Add the following content:
```javascript
module.exports = {
  apps: [{
    name: 'zerroo-frontend',
    script: 'serve',
    args: '-s build -l 3000',
    env: {
      PM2_SERVE_PATH: './build',
      PM2_SERVE_PORT: 3000
    }
  }]
}
```

Install serve and start with PM2:
```bash
npm install -g serve
pm2 start ecosystem.config.js
pm2 startup
pm2 save
```

## Step 6: Configure Nginx

### 6.1 Create Nginx Configuration
```bash
sudo nano /etc/nginx/sites-available/zerroo
```

Add the following configuration:
```nginx
server {
    listen 80;
    server_name zerroo.in www.zerroo.in;

    # Frontend
    location / {
        root /var/www/html;
        try_files $uri $uri/ /index.html;
        
        # Enable gzip compression
        gzip on;
        gzip_types text/plain text/css application/json application/javascript text/xml application/xml application/xml+rss text/javascript;
    }

    # Backend API
    location /api/ {
        proxy_pass http://localhost:8080/;
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        
        # Handle CORS if needed
        add_header Access-Control-Allow-Origin *;
        add_header Access-Control-Allow-Methods "GET, POST, PUT, DELETE, OPTIONS";
        add_header Access-Control-Allow-Headers "Accept, Authorization, Cache-Control, Content-Type, DNT, If-Modified-Since, Keep-Alive, Origin, User-Agent, X-Requested-With";
    }

    # Static assets caching
    location ~* \.(js|css|png|jpg|jpeg|gif|ico|svg)$ {
        expires 1y;
        add_header Cache-Control "public, immutable";
    }
}
```

### 6.2 Enable Site and Restart Nginx
```bash
sudo ln -s /etc/nginx/sites-available/zerroo /etc/nginx/sites-enabled/
sudo nginx -t
sudo systemctl restart nginx
sudo systemctl enable nginx
```

## Step 7: SSL Configuration with Let's Encrypt

```bash
# Install Certbot
sudo apt install -y certbot python3-certbot-nginx

# Obtain SSL certificate
sudo certbot --nginx -d zerroo.in -d www.zerroo.in

# Auto-renewal setup
sudo crontab -e
```

Add the following line:
```
0 12 * * * /usr/bin/certbot renew --quiet
```

## Step 8: Start Services

### 8.1 Start Backend Service
```bash
sudo systemctl daemon-reload
sudo systemctl enable zerroo-backend
sudo systemctl start zerroo-backend

# Check status
sudo systemctl status zerroo-backend
```

### 8.2 Verify Frontend
```bash
pm2 status
pm2 logs zerroo-frontend
```

## Step 9: Database Restoration

### 9.1 Transfer Database Backup
```bash
# From local machine
gcloud compute scp ./db-backup/backup.sql zerroo-db:/tmp/ --zone=us-central1-a
gcloud compute scp ./db-backup/restore.sh zerroo-db:/tmp/ --zone=us-central1-a
```

### 9.2 Restore Database
```bash
# SSH into database server
gcloud compute ssh zerroo-db --zone=us-central1-a

# Make restore script executable and run
chmod +x /tmp/restore.sh
cd /tmp
sudo ./restore.sh
```

## Step 10: Monitoring and Logging

### 10.1 Setup Log Rotation
```bash
# Backend logs
sudo nano /etc/logrotate.d/zerroo-backend
```

Add:
```
/opt/zerroo/backend/logs/*.log {
    daily
    missingok
    rotate 30
    compress
    delaycompress
    notifempty
    copytruncate
}
```

### 10.2 Setup Monitoring
```bash
# Install monitoring tools
sudo apt install -y htop iotop nethogs

# Setup basic monitoring script
sudo nano /opt/zerroo/monitor.sh
```

Add:
```bash
#!/bin/bash
echo "=== System Status $(date) ===" >> /var/log/zerroo-monitor.log
echo "Memory Usage:" >> /var/log/zerroo-monitor.log
free -h >> /var/log/zerroo-monitor.log
echo "Disk Usage:" >> /var/log/zerroo-monitor.log
df -h >> /var/log/zerroo-monitor.log
echo "Backend Service Status:" >> /var/log/zerroo-monitor.log
systemctl is-active zerroo-backend >> /var/log/zerroo-monitor.log
echo "================================" >> /var/log/zerroo-monitor.log
```

Make executable and add to cron:
```bash
sudo chmod +x /opt/zerroo/monitor.sh
sudo crontab -e
```

Add:
```
*/5 * * * * /opt/zerroo/monitor.sh
```

## Step 11: Load Balancer Setup (Optional)

### 11.1 Create Instance Group
```bash
gcloud compute instance-groups unmanaged create zerroo-ig \
    --zone=us-central1-a

gcloud compute instance-groups unmanaged add-instances zerroo-ig \
    --instances=zerroo-app \
    --zone=us-central1-a
```

### 11.2 Create Health Check
```bash
gcloud compute health-checks create http zerroo-health-check \
    --port=80 \
    --request-path=/
```

### 11.3 Create Backend Service
```bash
gcloud compute backend-services create zerroo-backend-service \
    --protocol=HTTP \
    --health-checks=zerroo-health-check \
    --global

gcloud compute backend-services add-backend zerroo-backend-service \
    --instance-group=zerroo-ig \
    --instance-group-zone=us-central1-a \
    --global
```

### 11.4 Create Load Balancer
```bash
gcloud compute url-maps create zerroo-loadbalancer \
    --default-service=zerroo-backend-service

gcloud compute target-http-proxies create zerroo-http-proxy \
    --url-map=zerroo-loadbalancer

gcloud compute forwarding-rules create zerroo-http-rule \
    --global \
    --target-http-proxy=zerroo-http-proxy \
    --ports=80
```

## Step 12: Domain Configuration

### 12.1 Update DNS Records
Point your domain records to the external IP of your VM or load balancer:
```
A record: zerroo.in -> EXTERNAL_IP
A record: www.zerroo.in -> EXTERNAL_IP
```

## Step 13: Backup Strategy

### 13.1 Database Backup Script
```bash
sudo nano /opt/zerroo/backup-db.sh
```

Add:
```bash
#!/bin/bash
BACKUP_DIR="/opt/zerroo/backups"
DATE=$(date +%Y%m%d_%H%M%S)
DB_HOST="INTERNAL_IP_OF_DB_SERVER"

mkdir -p $BACKUP_DIR

# Create database backup
pg_dump -h $DB_HOST -U postgres -d zerroo -f "$BACKUP_DIR/zerroo_backup_$DATE.sql"

# Compress backup
gzip "$BACKUP_DIR/zerroo_backup_$DATE.sql"

# Upload to Google Cloud Storage (optional)
# gsutil cp "$BACKUP_DIR/zerroo_backup_$DATE.sql.gz" gs://your-backup-bucket/

# Clean old backups (keep last 7 days)
find $BACKUP_DIR -name "*.gz" -mtime +7 -delete
```

### 13.2 Schedule Backup
```bash
sudo chmod +x /opt/zerroo/backup-db.sh
sudo crontab -e
```

Add:
```
0 2 * * * /opt/zerroo/backup-db.sh
```

## Step 14: Security Hardening

### 14.1 Update System Security
```bash
# Enable automatic security updates
sudo apt install -y unattended-upgrades
sudo dpkg-reconfigure -plow unattended-upgrades

# Install fail2ban
sudo apt install -y fail2ban

# Configure SSH security
sudo nano /etc/ssh/sshd_config
```

Update SSH configuration:
```
PermitRootLogin no
PasswordAuthentication no
PubkeyAuthentication yes
Port 2222
```

### 14.2 Setup Firewall
```bash
sudo ufw enable
sudo ufw allow 2222/tcp  # SSH
sudo ufw allow 80/tcp    # HTTP
sudo ufw allow 443/tcp   # HTTPS
sudo ufw allow 8080/tcp  # Spring Boot (from internal network only)
```

## Troubleshooting

### Common Issues and Solutions

1. **Backend not starting:**
   ```bash
   sudo journalctl -u zerroo-backend -f
   # Check database connectivity
   telnet DB_SERVER_IP 5432
   ```

2. **Frontend not loading:**
   ```bash
   sudo nginx -t
   sudo systemctl status nginx
   pm2 logs zerroo-frontend
   ```

3. **Database connection issues:**
   ```bash
   # On database server
   sudo netstat -plnt | grep 5432
   sudo tail -f /var/log/postgresql/postgresql-13-main.log
   ```

4. **Performance issues:**
   ```bash
   htop
   iotop
   sudo systemctl status zerroo-backend
   ```

## Maintenance Commands

### Application Updates
```bash
# Update backend
cd /opt/zerroo/backend
git pull origin main  # if using git
mvn clean package -DskipTests
sudo systemctl restart zerroo-backend

# Update frontend
cd /opt/zerroo/frontend
git pull origin main  # if using git
npm run build
sudo cp -r build/* /var/www/html/
pm2 restart zerroo-frontend
```

### Database Maintenance
```bash
# Connect to database
psql -h DB_SERVER_IP -U postgres -d zerroo

# Vacuum and analyze
VACUUM ANALYZE;

# Check database size
SELECT pg_size_pretty(pg_database_size('zerroo'));
```

This comprehensive deployment guide ensures a production-ready deployment of the Zerroo application on Google Cloud Compute Engine with proper security, monitoring, and backup strategies.
