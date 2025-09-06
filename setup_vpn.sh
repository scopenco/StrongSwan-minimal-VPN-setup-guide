#!/bin/bash

# StrongSwan VPN Server Automated Setup Script
# This script automates the installation and configuration of a StrongSwan VPN server
# Based on the README.md guide

set -e  # Exit on any error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Logging function
log() {
    echo -e "${GREEN}[$(date '+%Y-%m-%d %H:%M:%S')] $1${NC}"
}

warn() {
    echo -e "${YELLOW}[WARNING] $1${NC}"
}

error() {
    echo -e "${RED}[ERROR] $1${NC}"
    exit 1
}

info() {
    echo -e "${BLUE}[INFO] $1${NC}"
}

# Check if running as root
check_root() {
    if [[ $EUID -ne 0 ]]; then
        error "This script must be run as root. Use: sudo $0"
    fi
}

# Check if running on supported OS
check_os() {
    if ! command -v apt-get &> /dev/null; then
        error "This script requires a Debian/Ubuntu system with apt-get"
    fi
    log "OS check passed"
}

# Detect network interface
detect_network_interface() {
    local interface=$(ip route | grep default | head -1 | awk '{print $5}')
    if [[ -z "$interface" ]]; then
        error "Could not detect network interface automatically"
    fi
    echo "$interface"
}

# Generate random password
generate_password() {
    local length=${1:-16}
    openssl rand -base64 $length | tr -d "=+/" | cut -c1-$length
}

# Backup existing configuration
backup_configs() {
    local backup_dir="/root/vpn_backup_$(date +%Y%m%d_%H%M%S)"
    mkdir -p "$backup_dir"
    
    if [[ -f /etc/ipsec.conf ]]; then
        cp /etc/ipsec.conf "$backup_dir/"
        log "Backed up existing ipsec.conf"
    fi
    
    if [[ -f /etc/ipsec.secrets ]]; then
        cp /etc/ipsec.secrets "$backup_dir/"
        log "Backed up existing ipsec.secrets"
    fi
    
    if [[ -f /etc/sysctl.conf ]]; then
        cp /etc/sysctl.conf "$backup_dir/"
        log "Backed up existing sysctl.conf"
    fi
    
    echo "$backup_dir" > /tmp/vpn_backup_location
    log "Configuration backed up to: $backup_dir"
}

# Validate IP range
validate_ip_range() {
    local ip_range="$1"
    if ! echo "$ip_range" | grep -E '^([0-9]{1,3}\.){3}[0-9]{1,3}/[0-9]{1,2}$' &> /dev/null; then
        return 1
    fi
    return 0
}

# Interactive configuration
get_user_config() {
    echo
    info "=== VPN Configuration Setup ==="
    echo
    
    # Server identifier
    read -p "Enter server identifier (default: my.lan): " SERVER_ID
    SERVER_ID=${SERVER_ID:-my.lan}
    
    # Pre-shared key
    echo
    info "Pre-shared key (PSK) - this is like a master password"
    read -p "Generate random PSK? (y/n, default: y): " GENERATE_PSK
    GENERATE_PSK=${GENERATE_PSK:-y}
    
    if [[ "$GENERATE_PSK" =~ ^[Yy]$ ]]; then
        PSK=$(generate_password 24)
        log "Generated PSK: $PSK"
    else
        while true; do
            read -s -p "Enter your PSK (minimum 16 characters): " PSK
            echo
            if [[ ${#PSK} -ge 16 ]]; then
                break
            else
                warn "PSK must be at least 16 characters long"
            fi
        done
    fi
    
    # IP range for VPN clients
    echo
    info "IP range for VPN clients (CIDR notation)"
    info "Default: 192.168.1.0/29 (provides 6 client IPs: 192.168.1.1-192.168.1.6)"
    read -p "Enter IP range (default: 192.168.1.0/29): " IP_RANGE
    IP_RANGE=${IP_RANGE:-192.168.1.0/29}
    
    while ! validate_ip_range "$IP_RANGE"; do
        warn "Invalid IP range format. Use CIDR notation (e.g., 192.168.1.0/29)"
        read -p "Enter IP range: " IP_RANGE
    done
    
    # DNS server
    read -p "Enter DNS server for clients (default: 8.8.8.8): " DNS_SERVER
    DNS_SERVER=${DNS_SERVER:-8.8.8.8}
    
    # Network interface
    DETECTED_INTERFACE=$(detect_network_interface)
    info "Detected network interface: $DETECTED_INTERFACE"
    read -p "Use detected interface? (y/n, default: y): " USE_DETECTED
    USE_DETECTED=${USE_DETECTED:-y}
    
    if [[ ! "$USE_DETECTED" =~ ^[Yy]$ ]]; then
        read -p "Enter network interface name: " NETWORK_INTERFACE
    else
        NETWORK_INTERFACE="$DETECTED_INTERFACE"
    fi
    
    # User accounts
    echo
    info "VPN User Accounts"
    read -p "How many user accounts to create? (default: 2): " USER_COUNT
    USER_COUNT=${USER_COUNT:-2}
    
    declare -g -A USERS
    for ((i=1; i<=USER_COUNT; i++)); do
        read -p "Enter username for user $i (default: user$i): " username
        username=${username:-user$i}
        
        read -p "Generate random password for $username? (y/n, default: y): " gen_pass
        gen_pass=${gen_pass:-y}
        
        if [[ "$gen_pass" =~ ^[Yy]$ ]]; then
            password=$(generate_password 12)
            log "Generated password for $username: $password"
        else
            while true; do
                read -s -p "Enter password for $username (minimum 8 characters): " password
                echo
                if [[ ${#password} -ge 8 ]]; then
                    break
                else
                    warn "Password must be at least 8 characters long"
                fi
            done
        fi
        
        USERS["$username"]="$password"
    done
}

# Install packages
install_packages() {
    log "Updating package lists..."
    apt-get update -qq
    
    log "Installing required packages..."
    apt-get install -y strongswan dnsutils net-tools iputils-ping tcpdump iptables-persistent
    
    log "Packages installed successfully"
}

# Configure system settings
configure_system() {
    log "Configuring IP forwarding and security settings..."
    
    cat > /etc/sysctl.conf << EOF
# IP Forwarding
net.ipv4.ip_forward=1
net.ipv6.conf.all.forwarding=1

# Security settings
net.ipv4.conf.all.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.all.log_martians = 1

# Disable ICMP redirect acceptance
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
EOF
    
    sysctl -p
    log "System configuration applied"
}

# Configure IPsec
configure_ipsec() {
    log "Creating IPsec configuration..."
    
    cat > /etc/ipsec.conf << EOF
# ipsec.conf - strongSwan IPsec configuration file
config setup
    charondebug="ike 1, knl 1, cfg 0"
    uniqueids=no

conn %default
    keyexchange=ikev1
    ikelifetime=60m
    keylife=20m
    rekeymargin=3m
    keyingtries=1
    compress=no
    
conn roadwarrior
    # Server (left) side configuration
    left=%any
    leftauth=psk
    leftid=@${SERVER_ID}
    leftsubnet=0.0.0.0/0,::/0
    leftfirewall=yes
    
    # Client (right) side configuration
    right=%any
    rightsourceip=${IP_RANGE}
    rightauth=psk
    rightauth2=xauth
    rightdns=${DNS_SERVER}
    auto=add
EOF

    log "IPsec configuration created"
}

# Configure secrets
configure_secrets() {
    log "Creating IPsec secrets file..."
    
    cat > /etc/ipsec.secrets << EOF
# /etc/ipsec.secrets - strongSwan IPsec secrets file

# Pre-Shared Key
${SERVER_ID} %any : PSK "${PSK}"

# User accounts (XAUTH)
EOF

    # Add user accounts
    for username in "${!USERS[@]}"; do
        echo "${username} : XAUTH \"${USERS[$username]}\"" >> /etc/ipsec.secrets
    done
    
    # Secure the secrets file
    chmod 600 /etc/ipsec.secrets
    
    log "IPsec secrets configured"
}

# Configure NAT
configure_nat() {
    log "Configuring NAT rules..."
    
    # Add NAT rule
    iptables -t nat -A POSTROUTING -s ${IP_RANGE} -o ${NETWORK_INTERFACE} -j MASQUERADE
    
    # Allow IPsec traffic
    iptables -I INPUT -p udp --dport 500 -j ACCEPT
    iptables -I INPUT -p udp --dport 4500 -j ACCEPT
    iptables -I FORWARD -s ${IP_RANGE} -j ACCEPT
    iptables -I FORWARD -d ${IP_RANGE} -j ACCEPT
    
    # Save iptables rules
    netfilter-persistent save
    
    log "NAT and firewall rules configured"
}

# Start services
start_services() {
    log "Starting and enabling IPsec service..."
    
    systemctl restart ipsec
    systemctl enable ipsec
    
    # Wait a moment for service to start
    sleep 2
    
    if systemctl is-active --quiet ipsec; then
        log "IPsec service started successfully"
    else
        error "Failed to start IPsec service"
    fi
}

# Verify installation
verify_installation() {
    log "Verifying installation..."
    
    # Check if service is running
    if ! systemctl is-active --quiet ipsec; then
        warn "IPsec service is not running"
        return 1
    fi
    
    # Check if IP forwarding is enabled
    if [[ $(cat /proc/sys/net/ipv4/ip_forward) != "1" ]]; then
        warn "IP forwarding is not enabled"
        return 1
    fi
    
    # Check ipsec status
    if ! ipsec status roadwarrior &> /dev/null; then
        warn "IPsec connection 'roadwarrior' is not loaded"
        return 1
    fi
    
    log "Installation verification completed successfully"
    return 0
}

# Generate client configuration info
generate_client_info() {
    local public_ip=$(curl -s ifconfig.me 2>/dev/null || curl -s ipinfo.io/ip 2>/dev/null || echo "YOUR_SERVER_IP")
    
    echo
    info "=== VPN Setup Complete! ==="
    echo
    echo "Server Configuration:"
    echo "  Server IP: $public_ip"
    echo "  Server ID: $SERVER_ID"
    echo "  Pre-Shared Key: $PSK"
    echo "  Client IP Range: $IP_RANGE"
    echo "  DNS Server: $DNS_SERVER"
    echo
    echo "User Accounts:"
    for username in "${!USERS[@]}"; do
        echo "  Username: $username | Password: ${USERS[$username]}"
    done
    echo
    echo "Client Connection Settings:"
    echo "  Connection Type: IPsec/IKEv1"
    echo "  Server Address: $public_ip"
    echo "  IPsec Identifier: $SERVER_ID"
    echo "  Pre-Shared Key: $PSK"
    echo "  Authentication: Username/Password (XAUTH)"
    echo
    echo "Firewall Ports (must be open):"
    echo "  UDP 500 (IKE)"
    echo "  UDP 4500 (IPsec NAT-T)"
    echo
    
    # Save configuration to file
    cat > /root/vpn_client_info.txt << EOF
VPN Server Information
=====================

Server IP: $public_ip
Server ID: $SERVER_ID
Pre-Shared Key: $PSK
Client IP Range: $IP_RANGE
DNS Server: $DNS_SERVER

User Accounts:
EOF
    
    for username in "${!USERS[@]}"; do
        echo "Username: $username | Password: ${USERS[$username]}" >> /root/vpn_client_info.txt
    done
    
    cat >> /root/vpn_client_info.txt << EOF

Client Configuration:
- Connection Type: IPsec/IKEv1
- Server Address: $public_ip  
- IPsec Identifier: $SERVER_ID
- Pre-Shared Key: $PSK
- Authentication: Username/Password (XAUTH)

Required Firewall Ports:
- UDP 500 (IKE)
- UDP 4500 (IPsec NAT-T)
EOF
    
    log "Client connection information saved to: /root/vpn_client_info.txt"
}

# Show status
show_status() {
    echo
    info "=== Service Status ==="
    systemctl status ipsec --no-pager -l
    echo
    info "=== IPsec Status ==="
    ipsec status
    echo
    info "=== Recent Logs ==="
    journalctl -u ipsec --no-pager -n 10
}

# Main installation function
main() {
    echo
    info "StrongSwan VPN Server Automated Setup"
    info "======================================"
    echo
    
    warn "This script will install and configure a VPN server on this machine."
    warn "Make sure you're running this on a VPS/cloud server, not your home computer."
    echo
    
    read -p "Do you want to continue? (y/n): " confirm
    if [[ ! "$confirm" =~ ^[Yy]$ ]]; then
        info "Installation cancelled"
        exit 0
    fi
    
    # Pre-flight checks
    check_root
    check_os
    
    # Backup existing configuration
    backup_configs
    
    # Get configuration from user
    get_user_config
    
    echo
    info "Starting installation with the following configuration:"
    echo "  Server ID: $SERVER_ID"
    echo "  IP Range: $IP_RANGE"
    echo "  DNS Server: $DNS_SERVER"
    echo "  Network Interface: $NETWORK_INTERFACE"
    echo "  User Count: ${#USERS[@]}"
    echo
    
    read -p "Proceed with installation? (y/n): " proceed
    if [[ ! "$proceed" =~ ^[Yy]$ ]]; then
        info "Installation cancelled"
        exit 0
    fi
    
    # Installation steps
    install_packages
    configure_system
    configure_ipsec
    configure_secrets
    configure_nat
    start_services
    
    # Verification
    if verify_installation; then
        generate_client_info
        show_status
        
        echo
        log "VPN server installation completed successfully!"
        log "Check /root/vpn_client_info.txt for connection details"
        echo
        info "To monitor connections: journalctl -u ipsec -f"
        info "To check status: ipsec status"
        info "To restart service: systemctl restart ipsec"
        
    else
        error "Installation completed but verification failed. Check logs with: journalctl -u ipsec"
    fi
}

# Run main function
main "$@"