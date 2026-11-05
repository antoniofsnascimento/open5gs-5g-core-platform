#!/usr/bin/env bash
# Pre-flight environment check for 5G SA platform

set -euo pipefail

RED='\033[0;31m'
GREEN='\033[0;32m'
BLUE='\033[0;34m'
NC='\033[0m'

echo -e "${BLUE}5G SA Platform - Environment Verification${NC}"

ALL_CHECKS_PASSED=true

# 1. Check RAM Capacity (minimum 8 GB required for multi-NF stack)
echo -n "[1/5] Checking System Memory (RAM >= 8 GB)... "
TOTAL_RAM_GB=0
if [[ "$OSTYPE" == "darwin"* ]]; then
    TOTAL_RAM_BYTES=$(sysctl -n hw.memsize)
    TOTAL_RAM_GB=$((TOTAL_RAM_BYTES / 1024 / 1024 / 1024))
elif [[ "$OSTYPE" == "linux-gnu"* ]]; then
    TOTAL_RAM_KB=$(grep MemTotal /proc/meminfo | awk '{print $2}')
    TOTAL_RAM_GB=$((TOTAL_RAM_KB / 1024 / 1024))
fi

if [ "$TOTAL_RAM_GB" -ge 8 ]; then
    echo -e "${GREEN}PASS${NC} (${TOTAL_RAM_GB} GB available)"
else
    echo -e "${RED}FAIL${NC} (${TOTAL_RAM_GB} GB found, minimum 8 GB required)"
    ALL_CHECKS_PASSED=false
fi

# 2. Check Docker CLI
echo -n "[2/5] Checking Docker CLI... "
if command -v docker &> /dev/null; then
    DOCKER_VER=$(docker --version | awk '{print $3}' | tr -d ',')
    echo -e "${GREEN}PASS${NC} (v${DOCKER_VER})"
else
    echo -e "${RED}FAIL${NC} (Docker not found in PATH)"
    ALL_CHECKS_PASSED=false
fi

# 3. Check Docker Compose
echo -n "[3/5] Checking Docker Compose Plugin... "
if docker compose version &> /dev/null; then
    COMPOSE_VER=$(docker compose version --short)
    echo -e "${GREEN}PASS${NC} (v${COMPOSE_VER})"
else
    echo -e "${RED}FAIL${NC} (Docker Compose not found)"
    ALL_CHECKS_PASSED=false
fi

# 4. Check Docker Daemon Connectivity
echo -n "[4/5] Checking Docker Daemon Status... "
if docker info &> /dev/null; then
    echo -e "${GREEN}PASS${NC} (Daemon running and responsive)"
else
    echo -e "${RED}FAIL${NC} (Cannot reach Docker daemon. Please launch Docker Desktop.)"
    ALL_CHECKS_PASSED=false
fi

# 5. Run Ephemeral Test Container
echo -n "[5/5] Executing Test Container (Alpine Linux)... "
if docker run --rm alpine uname -s &> /dev/null; then
    CONTAINER_OS=$(docker run --rm alpine uname -m)
    echo -e "${GREEN}PASS${NC} (Container engine operational, Arch: ${CONTAINER_OS})"
else
    echo -e "${RED}FAIL${NC} (Failed to execute container)"
    ALL_CHECKS_PASSED=false
fi

if [ "$ALL_CHECKS_PASSED" = true ]; then
    echo -e "${GREEN}Environment verification completed successfully.${NC}"
    exit 0
else
    echo -e "${RED}Environment verification failed. Please check errors above.${NC}"
    exit 1
fi
