# Zerroo Server Configuration Guide - f1-micro Setup

## 🌍 Regional Configuration for US Regions

### Recommended Region Selection
For optimal performance and compliance, choose from these US regions only:

| Region | Location | Benefits |
|--------|----------|----------|
| `us-west1` | Oregon | Low latency for West Coast users, renewable energy |
| `us-central1` | Iowa | Balanced location, good for national coverage |
| `us-east1` | South Carolina | Low latency for East Coast users |

**Recommended:** `us-central1` for balanced national coverage

### Zone Selection Within Regions
- `us-central1-a` (Primary)
- `us-central1-b` (Secondary for HA)
- `us-central1-c` (Tertiary)

## 💻 Machine Type Configuration

### f1-micro Instance Specifications
```
Series: N1
Machine Type: f1-micro
vCPUs: 1 shared vCPU
Memory: 0.6 GB RAM
Network: Up to 1 Gbps
Boot Disk: 10-30 GB (recommended: 20 GB)
Additional Disk: 20-50 GB SSD (for application data)
```

### Cost Optimization
- **f1-micro** qualifies for Google Cloud Free Tier
- **Monthly cost**: ~$0-5 (within free tier limits)
- **Sustained use discounts**: Automatic 30% discount for continuous usage

## 🏗️ Architecture for f1-micro Deployment

### Single VM Setup (Cost Optimized)
```
┌─────────────────────────────────────┐
│          f1-micro VM                │
│  ┌─────────────┬─────────────────┐  │
│  │   Frontend  │     Backend     │  │
│  │   (React)   │  (Spring Boot)  │  │
│  │   Port 80   │    Port 8080    │  │
│  └─────────────┴─────────────────┘  │
│  ┌─────────────────────────────────┐ │
│  │        PostgreSQL               │ │
│  │        Port 5432                │ │
│  └─────────────────────────────────┘ │
└─────────────────────────────────────┘
```

### Dual VM Setup (Recommended for Production)
```
┌──────────────────────┐    ┌──────────────────────┐
│    f1-micro VM #1    │    │    f1-micro VM #2    │
│   Application        │    │     Database         │
│  ┌─────────────────┐ │    │  ┌─────────────────┐ │
│  │    Frontend     │ │    │  │   PostgreSQL    │ │
│  │    Backend      │◄┼────┼─►│   Port 5432     │ │
│  │   Nginx         │ │    │  │                 │ │
│  └─────────────────┘ │    │  └─────────────────┘ │
└──────────────────────┘    └──────────────────────┘
```

## 🚀 f1-micro Deployment Commands

### Create Application Server (f1-micro)
```bash
gcloud compute instances create zerroo-app-micro \
    --zone=us-central1-a \
    --machine-type=f1-micro \
    --subnet=default \
    --network-tier=STANDARD \
    --maintenance-policy=MIGRATE \
    --tags=http-server,https-server,ssh-server \
    --image-family=ubuntu-2004-lts \
    --image-project=ubuntu-os-cloud \
    --boot-disk-size=20GB \
    --boot-disk-type=pd-standard \
    --boot-disk-device-name=zerroo-app-micro \
    --create-disk=size=30GB,type=pd-standard,name=zerroo-app-data \
    --metadata=startup-script='#!/bin/bash
    apt-get update
    apt-get install -y openjdk-8-jdk maven nodejs npm nginx
    curl -fsSL https://deb.nodesource.com/setup_16.x | bash -
    apt-get install -y nodejs
    npm install -g pm2
    systemctl enable nginx
    systemctl start nginx'
```

### Create Database Server (f1-micro) - Optional
```bash
gcloud compute instances create zerroo-db-micro \
    --zone=us-central1-a \
    --machine-type=f1-micro \
    --subnet=default \
    --network-tier=STANDARD \
    --maintenance-policy=MIGRATE \
    --tags=database-server,ssh-server \
    --image-family=ubuntu-2004-lts \
    --image-project=ubuntu-os-cloud \
    --boot-disk-size=20GB \
    --boot-disk-type=pd-standard \
    --boot-disk-device-name=zerroo-db-micro \
    --create-disk=size=30GB,type=pd-standard,name=zerroo-db-data \
    --metadata=startup-script='#!/bin/bash
    apt-get update
    apt-get install -y postgresql postgresql-contrib
    systemctl enable postgresql
    systemctl start postgresql'
```

## ⚡ f1-micro Optimization Guide

### Memory Optimization (0.6 GB RAM)
```bash
# Reduce Java heap size for Spring Boot
export JAVA_OPTS="-Xms128m -Xmx256m -XX:+UseG1GC"

# Optimize PostgreSQL for low memory
sudo nano /etc/postgresql/*/main/postgresql.conf
```

Add these PostgreSQL optimizations:
```conf
# Memory Configuration for f1-micro
shared_buffers = 32MB
effective_cache_size = 128MB
work_mem = 1MB
maintenance_work_mem = 16MB
max_connections = 20
```

### Swap Configuration
```bash
# Create swap file for additional memory
sudo fallocate -l 1G /swapfile
sudo chmod 600 /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile
echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab

# Optimize swap usage
echo 'vm.swappiness=10' | sudo tee -a /etc/sysctl.conf
```

### Application Optimizations
```bash
# Frontend build optimizations
cd /opt/zerroo/frontend
npm run build -- --production

# Backend optimizations
cd /opt/zerroo/backend
mvn clean package -DskipTests -Dmaven.javadoc.skip=true
```

## 📋 f1-micro Deployment Script

Create `deploy-f1micro.sh`:

```bash
#!/bin/bash

# f1-micro specific deployment script
PROJECT_ID="your-gcp-project-id"
ZONE="us-central1-a"
INSTANCE_NAME="zerroo-f1micro"

# Create f1-micro instance
gcloud compute instances create $INSTANCE_NAME \
    --zone=$ZONE \
    --machine-type=f1-micro \
    --subnet=default \
    --network-tier=STANDARD \
    --tags=http-server,https-server,ssh-server \
    --image-family=ubuntu-2004-lts \
    --image-project=ubuntu-os-cloud \
    --boot-disk-size=20GB \
    --boot-disk-type=pd-standard \
    --create-disk=size=30GB,type=pd-standard,name=zerroo-data

# Wait for instance to be ready
echo "Waiting for instance to be ready..."
sleep 60

# Setup firewall rules
gcloud compute firewall-rules create allow-zerroo-http \
    --allow tcp:80,tcp:443,tcp:8080 \
    --source-ranges 0.0.0.0/0 \
    --target-tags http-server

# Deploy application
gcloud compute scp --recurse ./backend ./frontend $INSTANCE_NAME:/tmp/ --zone=$ZONE

# Configure instance
gcloud compute ssh $INSTANCE_NAME --zone=$ZONE --command="
    # Update system
    sudo apt update && sudo apt upgrade -y
    
    # Install Java 8
    sudo apt install -y openjdk-8-jdk maven
    
    # Install Node.js 16
    curl -fsSL https://deb.nodesource.com/setup_16.x | sudo -E bash -
    sudo apt-get install -y nodejs
    
    # Install PostgreSQL
    sudo apt install -y postgresql postgresql-contrib
    
    # Install Nginx
    sudo apt install -y nginx
    
    # Create application directory
    sudo mkdir -p /opt/zerroo
    sudo chown \$USER:\$USER /opt/zerroo
    
    # Move application files
    mv /tmp/backend /opt/zerroo/
    mv /tmp/frontend /opt/zerroo/
    
    # Configure PostgreSQL
    sudo -u postgres createdb zerroo
    sudo -u postgres psql -c \"ALTER USER postgres PASSWORD 'admin123';\"
    
    # Optimize PostgreSQL for f1-micro
    sudo tee -a /etc/postgresql/*/main/postgresql.conf > /dev/null <<EOF
shared_buffers = 32MB
effective_cache_size = 128MB
work_mem = 1MB
maintenance_work_mem = 16MB
max_connections = 20
EOF
    
    sudo systemctl restart postgresql
    
    # Create swap file
    sudo fallocate -l 1G /swapfile
    sudo chmod 600 /swapfile
    sudo mkswap /swapfile
    sudo swapon /swapfile
    echo '/swapfile none swap sw 0 0' | sudo tee -a /etc/fstab
    
    # Build backend with memory optimization
    cd /opt/zerroo/backend
    export MAVEN_OPTS='-Xmx256m'
    mvn clean package -DskipTests
    
    # Build frontend
    cd /opt/zerroo/frontend
    npm install --production
    npm run build
    
    # Deploy frontend
    sudo cp -r build/* /var/www/html/
    
    # Create optimized systemd service
    sudo tee /etc/systemd/system/zerroo-backend.service > /dev/null <<EOF
[Unit]
Description=Zerroo Backend Service
After=network.target

[Service]
Type=simple
User=\$USER
WorkingDirectory=/opt/zerroo/backend
ExecStart=/usr/bin/java -Xms64m -Xmx256m -XX:+UseG1GC -jar target/zerroo.war
Restart=always
RestartSec=30
Environment=SPRING_PROFILES_ACTIVE=production

[Install]
WantedBy=multi-user.target
EOF
    
    # Start services
    sudo systemctl daemon-reload
    sudo systemctl enable zerroo-backend
    sudo systemctl start zerroo-backend
    
    # Configure nginx for f1-micro
    sudo tee /etc/nginx/sites-available/zerroo > /dev/null <<EOF
server {
    listen 80;
    server_name _;

    # Optimize for low memory
    client_body_buffer_size 1K;
    client_header_buffer_size 1k;
    client_max_body_size 1m;
    large_client_header_buffers 2 1k;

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
        
        # Optimize for low memory
        proxy_buffering off;
        proxy_buffer_size 4k;
    }
}
EOF
    
    sudo ln -sf /etc/nginx/sites-available/zerroo /etc/nginx/sites-enabled/
    sudo rm -f /etc/nginx/sites-enabled/default
    sudo nginx -t
    sudo systemctl restart nginx
"

# Get external IP
EXTERNAL_IP=$(gcloud compute instances describe $INSTANCE_NAME \
    --zone=$ZONE \
    --format='get(networkInterfaces[0].accessConfigs[0].natIP)')

echo "Deployment completed!"
echo "External IP: $EXTERNAL_IP"
echo "Access your application at: http://$EXTERNAL_IP"
```

## 🔧 f1-micro Monitoring

### Lightweight Monitoring Script
```bash
#!/bin/bash
# f1-micro-monitor.sh

# Check memory usage
MEMORY_USAGE=$(free | grep Mem | awk '{printf "%.0f", $3/$2 * 100.0}')
if [ $MEMORY_USAGE -gt 85 ]; then
    echo "HIGH MEMORY USAGE: ${MEMORY_USAGE}%"
    # Restart services if memory is too high
    sudo systemctl restart zerroo-backend
fi

# Check disk usage
DISK_USAGE=$(df / | tail -1 | awk '{print $5}' | sed 's/%//')
if [ $DISK_USAGE -gt 80 ]; then
    echo "HIGH DISK USAGE: ${DISK_USAGE}%"
    # Clean up logs
    sudo journalctl --vacuum-time=7d
fi

# Check service status
if ! systemctl is-active --quiet zerroo-backend; then
    echo "Backend service is down, restarting..."
    sudo systemctl restart zerroo-backend
fi

if ! systemctl is-active --quiet nginx; then
    echo "Nginx service is down, restarting..."
    sudo systemctl restart nginx
fi
```

## 💾 f1-micro Backup Strategy

### Lightweight Backup Script
```bash
#!/bin/bash
# f1-micro-backup.sh

BACKUP_DIR="/opt/zerroo/backups"
DATE=$(date +%Y%m%d_%H%M%S)

mkdir -p $BACKUP_DIR

# Database backup (compressed)
sudo -u postgres pg_dump zerroo | gzip > "$BACKUP_DIR/db_$DATE.sql.gz"

# Configuration backup
tar -czf "$BACKUP_DIR/config_$DATE.tar.gz" \
    /etc/nginx/sites-available/zerroo \
    /etc/systemd/system/zerroo-backend.service \
    /opt/zerroo/backend/src/main/resources/application.properties

# Keep only last 5 backups (space optimization)
ls -t $BACKUP_DIR/*.gz | tail -n +6 | xargs -r rm
```

## 📊 f1-micro Performance Expectations

### Expected Performance Metrics
- **Concurrent Users**: 10-50 users
- **Response Time**: 2-5 seconds (depending on query complexity)
- **Uptime**: 99%+ with proper monitoring
- **Database**: Small to medium datasets (< 1GB)

### Performance Tuning
```bash
# JVM tuning for f1-micro
JAVA_OPTS="-Xms64m -Xmx256m -XX:+UseG1GC -XX:MaxGCPauseMillis=200"

# PostgreSQL connection pooling
max_connections = 10
shared_preload_libraries = 'pg_stat_statements'
```

## 🚨 f1-micro Limitations & Solutions

### Memory Limitations (0.6 GB)
**Problem**: Application may run out of memory
**Solution**: 
- Configure swap file (1GB)
- Optimize JVM heap size
- Use connection pooling
- Enable garbage collection optimization

### CPU Limitations (Shared vCPU)
**Problem**: CPU throttling during high load
**Solution**:
- Implement caching
- Optimize database queries
- Use asynchronous processing
- Consider upgrading to g1-small for production

### Storage Limitations
**Problem**: Limited disk space
**Solution**:
- Regular log cleanup
- Compress backups
- Use external storage (Google Cloud Storage)
- Monitor disk usage

## 💡 Cost Optimization Tips

1. **Use Standard Network Tier**: Save ~50% on network costs
2. **Sustained Use Discounts**: Automatic 30% discount for continuous usage
3. **Committed Use Discounts**: Additional savings for 1-3 year commitments
4. **Preemptible Instances**: 80% savings for development/testing
5. **Resource Monitoring**: Use Google Cloud Monitoring (free tier)

## 🔄 Upgrade Path

### When to Upgrade from f1-micro:
- **Memory usage consistently > 80%**
- **Response times > 5 seconds**
- **Concurrent users > 50**
- **Database size > 1GB**

### Recommended Upgrade: g1-small
```bash
# Stop instance
gcloud compute instances stop zerroo-f1micro --zone=us-central1-a

# Change machine type
gcloud compute instances set-machine-type zerroo-f1micro \
    --machine-type=g1-small \
    --zone=us-central1-a

# Start instance
gcloud compute instances start zerroo-f1micro --zone=us-central1-a
```

## ✅ f1-micro Deployment Checklist

- [ ] Choose US region (us-central1 recommended)
- [ ] Select f1-micro machine type from N1 series
- [ ] Configure 20GB boot disk + 30GB additional disk
- [ ] Enable HTTP/HTTPS traffic
- [ ] Deploy using optimized configuration
- [ ] Configure swap file (1GB)
- [ ] Optimize JVM settings (-Xmx256m)
- [ ] Configure PostgreSQL for low memory
- [ ] Set up lightweight monitoring
- [ ] Configure automated backups
- [ ] Test application performance
- [ ] Monitor resource usage
- [ ] Plan upgrade path if needed

This f1-micro configuration provides a cost-effective starting point for the Zerroo application with room for growth as your user base expands.
