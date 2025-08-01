# Zerroo GCP Deployment Cost Analysis & Comparison

## 💰 Cost Breakdown by Deployment Option

### Option 1: f1-micro (FREE TIER)
| Component | Specification | Monthly Cost |
|-----------|---------------|--------------|
| **VM Instance** | f1-micro (0.6GB RAM, shared vCPU) | $0* |
| **Storage** | 20GB Boot + 30GB Data (pd-standard) | $4.00 |
| **Network** | Standard Tier (1TB transfer) | $0.08/GB |
| **External IP** | Static IP address | $2.88 |
| **Load Balancer** | Not included | $0 |
| **SSL Certificate** | Let's Encrypt (Free) | $0 |
| **Total Estimated** | | **$5-10/month*** |

*\*f1-micro qualifies for Google Cloud Free Tier (1 instance per month)*
*\*\*Additional costs for network transfer beyond free tier*

### Option 2: Standard Deployment (e2-standard-2)
| Component | Specification | Monthly Cost |
|-----------|---------------|--------------|
| **App Server VM** | e2-standard-2 (2 vCPUs, 8GB RAM) | $48.84 |
| **DB Server VM** | e2-standard-2 (2 vCPUs, 8GB RAM) | $48.84 |
| **Storage** | 60GB Boot + 150GB Data (pd-ssd) | $21.00 |
| **Network** | Premium Tier | $0.12/GB |
| **External IP** | 2 Static IP addresses | $5.76 |
| **Load Balancer** | HTTP(S) Load Balancer (optional) | $18.25 |
| **SSL Certificate** | Let's Encrypt (Free) | $0 |
| **Total Estimated** | | **$140-160/month** |

### Option 3: Hybrid (g1-small + Cloud SQL)
| Component | Specification | Monthly Cost |
|-----------|---------------|--------------|
| **App Server VM** | g1-small (1.7GB RAM, 1 vCPU) | $13.68 |
| **Cloud SQL** | db-f1-micro (PostgreSQL) | $7.50 |
| **Storage** | 30GB Boot + Cloud SQL 10GB | $6.00 |
| **Network** | Standard Tier | $0.08/GB |
| **External IP** | 1 Static IP address | $2.88 |
| **SSL Certificate** | Let's Encrypt (Free) | $0 |
| **Total Estimated** | | **$30-40/month** |

## 📊 Performance Comparison

| Metric | f1-micro | g1-small | e2-standard-2 |
|--------|----------|----------|---------------|
| **vCPUs** | 1 shared | 1 dedicated | 2 dedicated |
| **Memory** | 0.6 GB | 1.7 GB | 8 GB |
| **Concurrent Users** | 10-50 | 50-100 | 200-500 |
| **Response Time** | 3-6 seconds | 2-4 seconds | 1-2 seconds |
| **Database Size** | < 500MB | < 2GB | < 50GB |
| **Uptime SLA** | 99.5% | 99.5% | 99.9% |

## 🎯 Recommendation Matrix

### For Startups/Testing (Choose f1-micro)
```
Budget: < $10/month
Users: < 50 concurrent
Traffic: Low to moderate
Database: < 500MB
Priority: Cost optimization
```

### For Small Business (Choose g1-small + Cloud SQL)
```
Budget: $30-50/month
Users: 50-200 concurrent
Traffic: Moderate
Database: 500MB - 5GB
Priority: Balance of cost and performance
```

### For Growing Business (Choose e2-standard-2)
```
Budget: $100-200/month
Users: 200+ concurrent
Traffic: High
Database: 5GB+
Priority: Performance and reliability
```

## 🔧 f1-micro Specific Configuration

### Server Location & Setup
```bash
# Required Configuration for f1-micro
Region: us-central1 (Iowa) - Best free tier availability
Zone: us-central1-a
Machine Type: Series N1 → f1-micro
Network Tier: Standard (50% cost savings)
Boot Disk: 20GB pd-standard
Additional Disk: 30GB pd-standard
```

### Memory Optimization for f1-micro (0.6GB RAM)
```bash
# JVM Settings
JAVA_OPTS="-Xms64m -Xmx256m -XX:+UseG1GC"

# PostgreSQL Settings
shared_buffers = 32MB
effective_cache_size = 128MB
work_mem = 1MB
max_connections = 10

# Swap File (Essential for f1-micro)
sudo fallocate -l 1G /swapfile
sudo swapon /swapfile
```

### Performance Tuning
```bash
# Nginx Optimization
worker_processes 1;
worker_connections 512;
client_max_body_size 5m;

# Application Optimization
- Enable database connection pooling
- Use Redis for session management (if needed)
- Optimize React bundle size
- Enable gzip compression
```

## 📈 Scaling Path

### Phase 1: Start with f1-micro
- **Cost**: $5-10/month
- **Users**: 10-50
- **Perfect for**: MVP, testing, initial launch

### Phase 2: Upgrade to g1-small
```bash
# Stop instance
gcloud compute instances stop zerroo-f1micro --zone=us-central1-a

# Change machine type
gcloud compute instances set-machine-type zerroo-f1micro \
    --machine-type=g1-small --zone=us-central1-a

# Start instance
gcloud compute instances start zerroo-f1micro --zone=us-central1-a
```
- **Cost**: $15-25/month
- **Users**: 50-150
- **When**: Memory usage > 80% consistently

### Phase 3: Migrate to e2-standard-2 with separate DB
- **Cost**: $100-150/month
- **Users**: 200-500
- **When**: CPU throttling, response time > 5 seconds

### Phase 4: Auto-scaling with Load Balancer
- **Cost**: $200-500/month
- **Users**: 500+
- **When**: Need high availability and multi-region

## 💡 Cost Optimization Tips

### Free Tier Maximization
1. **Always-Free Limits**:
   - 1 f1-micro instance per month (US regions only)
   - 30GB standard persistent disk
   - 1GB egress per month

2. **12-Month Free Trial**:
   - $300 credit for new accounts
   - Can run larger instances temporarily

### Network Cost Optimization
```bash
# Use Standard Network Tier (50% savings)
--network-tier=STANDARD

# Optimize data transfer
- Enable gzip compression
- Use CDN for static assets
- Minimize API calls
```

### Storage Cost Optimization
```bash
# Use pd-standard instead of pd-ssd for development
--boot-disk-type=pd-standard

# Regular cleanup
find /var/log -name "*.log" -mtime +7 -delete
journalctl --vacuum-time=7d
```

## 🚨 f1-micro Limitations & Workarounds

### Memory Limitations (0.6GB)
**Issue**: Application may crash due to out-of-memory errors
**Solutions**:
```bash
# 1. Create swap file (1GB)
sudo fallocate -l 1G /swapfile
sudo mkswap /swapfile
sudo swapon /swapfile

# 2. Optimize JVM heap
JAVA_OPTS="-Xms64m -Xmx256m"

# 3. Database connection pooling
max_connections = 10
shared_buffers = 32MB

# 4. Monitor memory usage
free -h
ps aux --sort=-%mem | head -10
```

### CPU Limitations (Shared vCPU)
**Issue**: Performance throttling during high load
**Solutions**:
```bash
# 1. Enable database query optimization
CREATE INDEX ON frequently_queried_columns;

# 2. Use application-level caching
@Cacheable("userCache")

# 3. Optimize frontend bundle
npm run build -- --production

# 4. Monitor CPU usage
top -bn1 | grep "Cpu(s)"
```

### Storage Limitations
**Issue**: Limited disk space
**Solutions**:
```bash
# 1. Log rotation
sudo logrotate -f /etc/logrotate.conf

# 2. Temporary file cleanup
sudo apt autoremove
sudo apt autoclean

# 3. Application cleanup
find /opt/zerroo -name "*.tmp" -delete

# 4. Monitor disk usage
df -h
du -sh /opt/zerroo/*
```

## 📋 Deployment Checklist for f1-micro

### Pre-deployment
- [ ] Choose US region (us-central1, us-west1, or us-east1)
- [ ] Select N1 series → f1-micro machine type
- [ ] Configure 20GB boot disk + 30GB additional disk
- [ ] Enable HTTP/HTTPS traffic tags
- [ ] Set network tier to Standard

### During deployment
- [ ] Run `./deploy-f1micro.sh`
- [ ] Monitor deployment progress
- [ ] Verify memory and CPU optimization
- [ ] Test application functionality
- [ ] Configure domain DNS

### Post-deployment
- [ ] Setup SSL certificate with Let's Encrypt
- [ ] Configure monitoring and alerting
- [ ] Setup automated backups
- [ ] Monitor resource usage daily
- [ ] Plan scaling path based on growth

## 🔍 Monitoring Commands for f1-micro

### Resource Monitoring
```bash
# Memory usage
free -h
cat /proc/meminfo

# CPU usage
top -bn1 | grep "Cpu(s)"
uptime

# Disk usage
df -h
du -sh /opt/zerroo/*

# Network usage
iftop -i eth0
```

### Application Monitoring
```bash
# Backend service
sudo systemctl status zerroo-backend
sudo journalctl -u zerroo-backend -f

# Frontend/Nginx
sudo systemctl status nginx
sudo tail -f /var/log/nginx/access.log

# Database
sudo -u postgres psql -d zerroo -c "SELECT * FROM pg_stat_activity;"
```

### Performance Testing
```bash
# Load testing with curl
for i in {1..100}; do curl -s http://YOUR_IP/ > /dev/null; done

# Response time testing
curl -w "@curl-format.txt" -o /dev/null -s "http://YOUR_IP/"

# Database performance
sudo -u postgres psql -d zerroo -c "EXPLAIN ANALYZE SELECT * FROM your_table LIMIT 10;"
```

## 🎯 Success Metrics for f1-micro

### Performance Targets
- **Memory Usage**: < 80% (480MB)
- **CPU Load**: < 0.8 average
- **Response Time**: < 5 seconds
- **Uptime**: > 99.5%
- **Database Connections**: < 5 concurrent

### When to Scale Up
- Memory usage consistently > 85%
- Response times > 5 seconds
- CPU throttling messages in logs
- Concurrent users > 50
- Database size > 500MB

This f1-micro configuration provides an excellent starting point for the Zerroo application with minimal costs while maintaining acceptable performance for initial deployment and testing phases.
