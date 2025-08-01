# Zerroo Quick Start Guide for Google Cloud Platform

## Prerequisites Checklist
- [ ] Google Cloud Platform account with billing enabled
- [ ] `gcloud` CLI installed and authenticated
- [ ] Domain `zerroo.in` configured to point to your GCP project
- [ ] Application files ready in `/home/alagendran/Downloads/zerroo/`

## 🚀 Quick Deployment Options

### Option 1: f1-micro Deployment (FREE TIER - Recommended for testing)
```bash
export PROJECT_ID="your-gcp-project-id"
cd /home/alagendran/Downloads/zerroo
./deploy-f1micro.sh
```

**f1-micro Benefits:**
- ✅ **FREE** - Qualifies for Google Cloud Free Tier
- ✅ Cost: $0-5/month (within free tier limits)
- ✅ Perfect for testing and low-traffic production
- ✅ Single VM deployment (all-in-one)
- ⚠️ Limited: 0.6GB RAM, shared vCPU

### Option 2: Standard Deployment (Production scale)
```bash
export PROJECT_ID="your-gcp-project-id"
cd /home/alagendran/Downloads/zerroo
./deploy-gcp.sh
```

**Standard Benefits:**
- ✅ Separate database and application servers
- ✅ Better performance (2 vCPUs, 8GB RAM each)
- ✅ Suitable for production workloads
- 💰 Cost: ~$100-150/month

Both scripts will:
- Create VM instances with optimal configuration
- Configure firewall rules
- Install required software
- Deploy the application
- Setup nginx with security headers

### Step 3: Update DNS (while deployment runs)
Point your domain to the external IP that will be displayed:
```
A record: zerroo.in -> EXTERNAL_IP_FROM_SCRIPT
A record: www.zerroo.in -> EXTERNAL_IP_FROM_SCRIPT
```

## 🎯 Which Option to Choose?

### Choose f1-micro if:
- 👨‍💻 You're testing or developing
- 💰 You want to minimize costs (FREE tier)
- 📊 Expected users: < 50 concurrent
- 🗄️ Database size: < 500MB
- ⏱️ Response time: 2-5 seconds is acceptable

### Choose Standard if:
- 🏢 You're running production workloads
- 📈 Expected users: > 50 concurrent
- 🗄️ Database size: > 1GB
- ⚡ Need faster response times (< 2 seconds)
- 🔄 Need high availability

## 🔧 Manual Setup (if you prefer control)

### 1. Create VMs manually
```bash
# Database VM
gcloud compute instances create zerroo-db \
    --zone=us-central1-a \
    --machine-type=e2-standard-2 \
    --image-family=ubuntu-2004-lts \
    --image-project=ubuntu-os-cloud \
    --tags=database-server,ssh-server

# Application VM  
gcloud compute instances create zerroo-app \
    --zone=us-central1-a \
    --machine-type=e2-standard-2 \
    --image-family=ubuntu-2004-lts \
    --image-project=ubuntu-os-cloud \
    --tags=http-server,https-server,ssh-server
```

### 2. Setup firewall rules
```bash
gcloud compute firewall-rules create allow-http --allow tcp:80 --target-tags http-server
gcloud compute firewall-rules create allow-https --allow tcp:443 --target-tags https-server  
gcloud compute firewall-rules create allow-postgresql --allow tcp:5432 --source-tags http-server --target-tags database-server
```

### 3. Configure database server
```bash
gcloud compute ssh zerroo-db --zone=us-central1-a
sudo apt update && sudo apt install -y postgresql postgresql-contrib
sudo -u postgres createdb zerroo
sudo -u postgres psql -c "ALTER USER postgres PASSWORD 'admin123';"
```

### 4. Deploy application
```bash
gcloud compute ssh zerroo-app --zone=us-central1-a
sudo apt update && sudo apt install -y openjdk-8-jdk maven nodejs npm nginx

# Copy your application files to the server
# Build and deploy following the main deployment guide
```

## 📋 Post-Deployment Tasks

### 1. SSL Certificate
```bash
gcloud compute ssh zerroo-app --zone=us-central1-a
sudo certbot --nginx -d zerroo.in -d www.zerroo.in
```

### 2. Setup monitoring
```bash
# Copy monitoring script
gcloud compute scp ./monitor.sh zerroo-app:/opt/zerroo/ --zone=us-central1-a

# Setup cron jobs
gcloud compute ssh zerroo-app --zone=us-central1-a
sudo crontab -e
# Add: */5 * * * * /opt/zerroo/monitor.sh health
```

### 3. Setup backups
```bash
# Copy backup script
gcloud compute scp ./backup.sh zerroo-app:/opt/zerroo/ --zone=us-central1-a

# Setup daily backups
gcloud compute ssh zerroo-app --zone=us-central1-a
sudo crontab -e
# Add: 0 2 * * * /opt/zerroo/backup.sh full
```

## 🔍 Verification Commands

### Check application status
```bash
# Backend
curl -I http://YOUR_EXTERNAL_IP:8080/health

# Frontend  
curl -I http://YOUR_EXTERNAL_IP/

# Database connection
gcloud compute ssh zerroo-db --zone=us-central1-a
sudo -u postgres psql -d zerroo -c "SELECT version();"
```

### View logs
```bash
gcloud compute ssh zerroo-app --zone=us-central1-a
sudo journalctl -u zerroo-backend -f
sudo tail -f /var/log/nginx/error.log
```

## 🚨 Troubleshooting

### Backend not starting
```bash
gcloud compute ssh zerroo-app --zone=us-central1-a
sudo systemctl status zerroo-backend
sudo journalctl -u zerroo-backend --no-pager
```

### Database connection issues
```bash
# Check if database is accessible from app server
gcloud compute ssh zerroo-app --zone=us-central1-a
telnet INTERNAL_DB_IP 5432
```

### SSL issues
```bash
gcloud compute ssh zerroo-app --zone=us-central1-a
sudo nginx -t
sudo certbot certificates
```

## 💰 Cost Optimization

### Shutdown VMs when not needed
```bash
gcloud compute instances stop zerroo-app zerroo-db --zone=us-central1-a
```

### Start VMs
```bash
gcloud compute instances start zerroo-app zerroo-db --zone=us-central1-a
```

### Use preemptible instances for development
```bash
# Add --preemptible flag to instance creation for 80% cost savings
```

## 📈 Scaling Options

### Vertical scaling (more resources)
```bash
gcloud compute instances set-machine-type zerroo-app --machine-type=e2-standard-4 --zone=us-central1-a
```

### Horizontal scaling (multiple instances)
- Create instance template
- Setup instance group
- Add load balancer
- Configure auto-scaling

## 🔐 Security Best Practices

1. **Enable OS Login**
```bash
gcloud compute project-info add-metadata --metadata enable-oslogin=TRUE
```

2. **Setup VPC firewall rules** (restrict access by IP)
3. **Enable audit logging**
4. **Regular security updates** (already configured in deployment)
5. **Database encryption at rest** (enabled by default)

## 📞 Support

- **GCP Console**: https://console.cloud.google.com
- **Logs**: Check `/var/log/zerroo-*.log` files
- **Monitoring**: Use Google Cloud Monitoring for advanced metrics
- **Backup**: Automatic backups are configured daily at 2 AM

## 🎯 Production Checklist

- [ ] SSL certificate installed and auto-renewal configured
- [ ] Monitoring scripts running
- [ ] Backup scripts configured
- [ ] Firewall rules properly configured
- [ ] Database tuned for production workload
- [ ] Log rotation configured
- [ ] Domain DNS properly configured
- [ ] Performance monitoring enabled
- [ ] Security headers configured in nginx
- [ ] Application health checks working
