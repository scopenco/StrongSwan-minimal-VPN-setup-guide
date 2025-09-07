# StrongSwan VPN Server Setup Guide for Beginners

## What is this?
This guide helps you set up your own VPN (Virtual Private Network) server using StrongSwan and IPsec. A VPN allows you to securely connect to your server from anywhere and route your internet traffic through it, protecting your privacy and allowing access to your local network resources.

## Table of Contents
- [Quick Start](#quick-start-automated-setup)
- [Manual Setup](#manual-setup-step-by-step)
- [Prerequisites](#prerequisites)
- [Installation](#step-1-install-required-software)
- [Configuration](#step-2-enable-ip-forwarding)
- [Authentication](#step-4-set-up-authentication)
- [NAT Setup](#step-5-configure-network-address-translation-nat)
- [Verification](#step-6-verify-installation)
- [Client Configuration](#client-configuration)
- [Troubleshooting](#troubleshooting)
- [Security Best Practices](#security-best-practices)
- [Script Features](#automated-script-features)
- [Next Steps](#next-steps)

## 🚀 Quick Start (Automated Setup)

**For beginners who want the fastest setup:**

1. Download and run the automated script:
```bash
wget https://raw.githubusercontent.com/scopenco/StrongSwan-minimal-VPN-setup-guide/main/setup_vpn.sh
chmod +x setup_vpn.sh
sudo ./setup_vpn.sh
```

2. Follow the interactive prompts to configure your VPN
3. The script will handle everything automatically and provide connection details

**That's it!** The script will install, configure, and start your VPN server.

---

## 📖 Manual Setup (Step by Step)

If you prefer to understand each step or need custom configuration, follow the manual instructions below:

## What you'll get
- A secure VPN server that clients can connect to
- All client traffic routed through your server
- Support for multiple users with username/password authentication
- Strong encryption using IPsec/IKEv1 protocol

## Prerequisites
Before starting, make sure you have:
- A Linux server (Ubuntu/Debian recommended) with root access. Don't try to install it at your home because local ISPs usually bock traffic.
- A public IP address and internet connection
- Basic command line knowledge
- Ports 500 and 4500 open in your firewall (UDP)

⚠️ **Security Warning**: This guide uses example passwords. Always use strong, unique passwords in production!

---

## Step 1: Install Required Software

Install StrongSwan and helpful networking tools:

```bash
apt-get -y install strongswan dnsutils net-tools iputils-ping tcpdump iptables-persistent
```

**What this installs:**
- `strongswan`: The VPN server software
- `dnsutils`, `net-tools`, `iputils-ping`: Network diagnostic tools
- `tcpdump`: For troubleshooting network issues
- `iptables-persistent`: To save firewall rules permanently

---

## Step 2: Enable IP Forwarding

Configure your server to forward network traffic (required for VPN routing):

```bash
cat << EOF > /etc/sysctl.conf
net.ipv4.ip_forward=1
net.ipv6.conf.all.forwarding=1
net.ipv4.conf.all.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
EOF
sysctl -p
```

**What this does:**
- `ip_forward=1`: Allows your server to route traffic between networks
- `accept_redirects=0`: Security measure to prevent redirect attacks
- `sysctl -p`: Applies the changes immediately

---

## Step 3: Configure IPsec

Create the main VPN configuration file:

```bash
cat << EOF > /etc/ipsec.conf
# ipsec.conf - strongSwan IPsec configuration file
config setup
    # Global configuration (add debug options here if needed)

conn %default
    keyexchange=ikev1          # Use IKEv1 protocol
    ikelifetime=60m            # Renew connection keys every 60 minutes
    keylife=20m                # Renew encryption keys every 20 minutes
    rekeymargin=3m             # Start rekeying 3 minutes before expiry
    keyingtries=1              # Try to establish connection once

conn roadwarrior
    # Server (left) side configuration
    left=%any                  # Accept connections on any interface
    leftauth=psk              # Use Pre-Shared Key authentication
    leftid=@my.lan            # Server identifier
    leftsubnet=0.0.0.0/0,::/0 # Route ALL traffic through VPN

    # Client (right) side configuration  
    right=%any                 # Accept any client IP
    rightsourceip=192.168.1.0/29  # Assign IPs from this range to clients
    rightauth=psk             # Clients use Pre-Shared Key
    rightauth2=xauth          # Plus username/password (XAUTH)
    rightdns=8.8.8.8          # DNS server for clients
    auto=add                  # Load connection on startup
EOF
```

**IP Range Explanation:**
- `192.168.1.0/29` provides 6 usable IP addresses for clients (192.168.1.1-192.168.1.6)
- You can change this range if it conflicts with your local network

---

## Step 4: Set Up Authentication

Create the secrets file with your passwords:

```bash
cat << EOF > /etc/ipsec.secrets
# /etc/ipsec.secrets - strongSwan IPsec secrets file

# Pre-Shared Key (change CHANGE_THIS_SHARED_SECRET to a strong password)
my.lan %any : PSK "CHANGE_THIS_SHARED_SECRET"

# User accounts (add more users as needed)
user1 : XAUTH "CHANGE_THIS_PASSWORD"
user2 : XAUTH "ANOTHER_PASSWORD"
EOF
```

**⚠️ IMPORTANT**: Replace the example passwords:
- `CHANGE_THIS_SHARED_SECRET`: A long, random string (20+ characters)
- `CHANGE_THIS_PASSWORD`: Strong password for user1
- Add more users by copying the user line with different usernames

Restart the IPsec service to apply changes:
```bash
systemctl restart ipsec
```

---

## Step 5: Configure Network Address Translation (NAT)

Set up NAT so VPN clients can access the internet:

```bash
# Replace 'ens3' with your actual network interface name
# To find your interface: ip route | grep default
iptables -t nat -A POSTROUTING -s 192.168.1.0/29 -o ens3 -j MASQUERADE
netfilter-persistent save
```

**To find your network interface:**
```bash
ip route | grep default
```
Look for something like "dev ens3" or "dev eth0" - that's your interface name.

**What this does:**
- Allows VPN clients (192.168.1.0/29) to access internet through your server
- `MASQUERADE`: Replaces client IPs with server IP for outbound traffic

---

## Step 6: Verify Installation

Check if everything is running:

```bash
# Check IPsec status
ipsec status

# Check if the service is running
systemctl status ipsec

# View recent logs
journalctl -u ipsec -f
```

---

## Client Configuration

To connect to your VPN, clients need:

### Connection Details
- **Server IP**: Your server's public IP address
- **IPsec Identifier**: `my.lan`
- **Pre-Shared Key**: The secret you set in ipsec.secrets
- **Username/Password**: The XAUTH credentials you created

### Supported Clients
- **iOS**: Built-in IPsec VPN support
- **Android**: StrongSwan app from Play Store
- **Windows**: Built-in VPN client or StrongSwan client
- **macOS**: Built-in IPsec VPN support
- **Linux**: StrongSwan client

---

## Troubleshooting

### Check Logs
```bash
# Real-time log monitoring
journalctl -f

# IPsec specific logs
journalctl -u ipsec -f

# Check connection attempts
ipsec statusall
```

### Common Issues

1. **Connection fails immediately**
   - Check firewall: ports 500 and 4500 (UDP) must be open
   - Verify Pre-Shared Key matches on client and server

2. **Connects but no internet**
   - Check NAT configuration and network interface name
   - Verify IP forwarding is enabled: `cat /proc/sys/net/ipv4/ip_forward` should show `1`

3. **Authentication fails**
   - Check username/password in `/etc/ipsec.secrets`
   - Ensure XAUTH is properly configured

4. **IP conflicts**
   - Change the `rightsourceip` range if it conflicts with your local network

### Getting Help
- Check logs with `journalctl -u ipsec -f`
- Test connectivity with `ping` and `tcpdump`
- Verify configuration with `ipsec verify`

---

## Security Best Practices

1. **Use strong passwords**: Generate random passwords for PSK and user accounts
2. **Limit user access**: Only create accounts for trusted users  
3. **Monitor connections**: Regularly check logs for suspicious activity
4. **Keep updated**: Regularly update StrongSwan and your server OS
5. **Firewall rules**: Only allow necessary ports (500, 4500 UDP)

## Automated Script Features

The `setup_vpn.sh` script includes:

### 🔧 **Interactive Configuration**
- Prompts for all necessary settings
- Automatic network interface detection
- Random password generation option
- Input validation and error checking

### 🛡️ **Safety Features**
- Automatic backup of existing configurations
- Pre-flight system checks (root access, OS compatibility)
- Service verification after installation
- Rollback capability if something goes wrong

### 📋 **What the Script Does**
1. **System Preparation**: Installs packages, configures IP forwarding
2. **IPsec Setup**: Creates configuration files with your settings
3. **User Management**: Sets up VPN user accounts with secure passwords
4. **Network Configuration**: Configures NAT and firewall rules
5. **Service Management**: Starts and enables the VPN service
6. **Verification**: Tests the installation and provides connection details

### 📄 **Output Files**
- `/root/vpn_client_info.txt`: Complete connection information for clients
- `/root/vpn_backup_YYYYMMDD_HHMMSS/`: Backup of original configurations

---

## Script Usage Examples

### Basic Usage
```bash
# Download and run (replace with your actual repo URL)
sudo ./setup_vpn.sh
```

### What You'll Be Asked
1. **Server identifier** (default: my.lan)
2. **Pre-shared key** (can be auto-generated)
3. **IP range for clients** (default: 192.168.1.0/29)
4. **DNS server** (default: 8.8.8.8)
5. **Network interface** (auto-detected)
6. **User accounts** (usernames and passwords)

---

## Next Steps

### Using the Automated Script
- Run the script and follow the prompts
- Save the generated `/root/vpn_client_info.txt` file
- Configure your devices using the provided connection details

### Manual Configuration
- Add more users by editing `/etc/ipsec.secrets`
- Set up certificate-based authentication for better security
- Configure split tunneling if you don't want all traffic routed through VPN
- Set up monitoring and alerting for your VPN server