#!/usr/bin/env bash
#
# Template script to prepare (and upgrade) Rocky Linux 10 Official image by/for Proxmox VE 9.x LXC image.
#  - install and enable SSH server for remote access.
#  - a user named "itadmin" will be created and added to the wheel group for sudo access.
#  - progress and status messages will be displayed in color for better visibility.
#  - packages will be updated, and essential tools will be installed (e.g. vim, git, net-tools, dnsutils, etc..). 
#
# Init_Start
# Example Script Flow
# log_info "Initializing network configurations..."

# --- Color Definitions ---
# 1 = Bold text, 32/33/31/36 = Colors, 0m = Reset
C_SUCCESS='\033[1;32m'
C_WARNING='\033[1;33m'
C_ERROR='\033[1;31m'
C_INFO='\033[1;36m'
C_PROGRESS='\033[1;35m' # Magenta/Purple for active operations
C_RESET='\033[0m'

# --- Messaging Functions ---
log_success() { echo -e "${C_SUCCESS}[SUCCESS]${C_RESET} $1"; }
log_warning() { echo -e "${C_WARNING}[WARNING]${C_RESET} $1"; }
log_error()   { echo -e "${C_ERROR}[ERROR]${C_RESET} $1" >&2; }
log_info()    { echo -e "${C_INFO}[INFO]${C_RESET} $1"; }
log_progress_once()    { echo -e "${C_PROGRESS}[PROGRESS]${C_RESET} $1\r"; }

# Progress function uses '-ne' (no newline) and '\r' (return to line start)
log_progress() {
    echo -ne "${C_PROGRESS}[PROGRESS]${C_RESET} $1\r"
}

# Call this when an operation finishes to clear out any leftover progress text
log_progress_done() {
    echo -e "                                                                \r\c"
}
# Init_Ends

# Enables stricter error handling: it exits on command failures, rejects unset variables, and makes pipeline failures visible. 
set -euo pipefail

# --- CONFIGURATION ---

log_progress_once "=== Initiating Deployment ==="
echo ""
sleep 3
# 1. Verify we are NOT running as root
if [ "$EUID" != 0 ]; then
    log_error "ERROR: It is not running as root or in privileged user mode (sudo)." >&2
    exit 1
fi

# 2. Verify a working internet connection before proceeding
log_progress_once "Checking internet connectivity..."
if ! ping -c 2 -W 3 1.1.1.1 > /dev/null 2>&1 && ! ping -c 2 -W 3 8.8.8.8 > /dev/null 2>&1; then
    log_error "Error: No internet connection detected. Aborting sysprep to prevent an incomplete state."
    exit 1
fi
log_progress_once "Internet connection verified. Proceeding with sysprep..."

# Updating system
echo ""
log_progress_once "Running dnf update"
dnf update -y

# Installing essential tools
echo ""
log_info "Adding essential packages.."
sleep 3
dnf install -y openssh-server vim nano wget curl git unzip tar net-tools dnsutils bind-utils lsof # htop
echo ""

# Enabling SSH Server:
systemctl enable --now sshd

# Check if the user ITADMIN exists
#
USER="itadmin"
GROUP="wheel"
#
if id "$USER" &>/dev/null; then
    # log_info  "User '$USER' exists."
    
    # Check if the user is a member of the wheel group
    if id -nG "$USER" | grep -qw "$GROUP"; then
        log_info  "User '$USER' exists and is a member of the '$GROUP' group."
    else
        usermod -aG "$GROUP" "$USER"
        log_info "User '$USER' exists, and now added to the '$GROUP' group."
    fi
else
    useradd -m -G "$GROUP" "$USER"
    log_info "User '$USER' created, kindly set the password for it..."
    passwd "$USER"
fi

# Stop the system logging daemons so they do not write new log entries while trying to clean them up.
systemctl stop rsyslog.service systemd-journald.service

# Clear the primary systemd machine ID and link the D-Bus ID to it so both regenerate cleanly on the next boot.
#
log_info "Clearing the primary systemd machine ID and linking the D-Bus ID to it..."
truncate -s 0 /etc/machine-id
rm -f /var/lib/dbus/machine-id
# ln -s /etc/machine-id /var/lib/dbus/machine-id

# Delete the existing SSH host keys so cloned VM/LXC do not share the same cryptographic fingerprint.
log_info "Deleting existing SSH host keys..."
rm -f /etc/ssh/ssh_host_*

# Clean Package Caches and Temporary Files
log_info "Cleaning package caches and temporary files..."
dnf clean all
#.  - Clear temporary directories:
rm -rf /tmp/* /var/tmp/*

# Clear System Logs
#.  - Wipe existing log files and archived logs so cloned VMs start with a clean audit trail.
log_info "Wiping existing log files and archived logs..."
find /var/log -type f -exec truncate -s 0 {} \;
rm -rf /var/log/*.gz /var/log/*.[0-9] /var/log/journal/*

# Clear Command History and Shut Down
log_info "Clearing command history and shutting down..."
log_info "Once the VM is completely powered off, convert it into a template or take a snapshot in your hypervisor."
cat /dev/null > ~/.bash_history
history -c
# Self-Cleanup (rm -- "$0"): Deletes the sysprep.sh script "this script" itself right before shutting down so it isn't left behind on your cloned VMs.
rm -- "$0"
sleep 3
#
shutdown -h now
# poweroff
