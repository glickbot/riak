#!/bin/bash
set -e

# Sane defaults
: "${RIAK_NODE_NAME:=riak@$(hostname -i | awk '{print $1}')}"
: "${RIAK_PB_IP:=0.0.0.0}"
: "${RIAK_PB_PORT:=8087}"
: "${RIAK_HTTP_IP:=0.0.0.0}"
: "${RIAK_HTTP_PORT:=8098}"

CONFIG_FILE="/opt/riak/etc/riak.conf"

if [ ! -f "${CONFIG_FILE}" ]; then
    echo "Warning: ${CONFIG_FILE} not found. Creating a minimal one."
    mkdir -p /opt/riak/etc
    touch "${CONFIG_FILE}"
fi

# Update configuration using environment variables
echo "Configuring Riak node: ${RIAK_NODE_NAME}"

# Ensure nodename is set correctly
if grep -q "^nodename =" "${CONFIG_FILE}"; then
    sed -i "s/^nodename = .*/nodename = ${RIAK_NODE_NAME}/" "${CONFIG_FILE}"
else
    echo "nodename = ${RIAK_NODE_NAME}" >> "${CONFIG_FILE}"
fi

# Set listeners
for param in "listener.protobuf.internal" "listener.http.internal"; do
    val=""
    [ "$param" == "listener.protobuf.internal" ] && val="${RIAK_PB_IP}:${RIAK_PB_PORT}"
    [ "$param" == "listener.http.internal" ] && val="${RIAK_HTTP_IP}:${RIAK_HTTP_PORT}"
    
    if grep -q "^${param} =" "${CONFIG_FILE}"; then
        sed -i "s/^${param} = .*/${param} = ${val}/" "${CONFIG_FILE}"
    else
        echo "${param} = ${val}" >> "${CONFIG_FILE}"
    fi
done

# Handle storage backend
if [ -n "${RIAK_STORAGE_BACKEND}" ]; then
    if grep -q "^storage_backend =" "${CONFIG_FILE}"; then
        sed -i "s/^storage_backend = .*/storage_backend = ${RIAK_STORAGE_BACKEND}/" "${CONFIG_FILE}"
    else
        echo "storage_backend = ${RIAK_STORAGE_BACKEND}" >> "${CONFIG_FILE}"
    fi
fi

# Handle distributed cookie if provided
if [ -n "${RIAK_DISTRIBUTED_COOKIE}" ]; then
    VM_ARGS="/opt/riak/etc/vm.args"
    if [ -f "${VM_ARGS}" ]; then
        sed -i "s/^-setcookie .*/-setcookie ${RIAK_DISTRIBUTED_COOKIE}/" "${VM_ARGS}"
    else
         echo "-setcookie ${RIAK_DISTRIBUTED_COOKIE}" >> "${VM_ARGS}"
    fi
fi

# Start Riak in the background if we need to join a cluster
if [ "$1" = "riak" ]; then
    echo "Starting Riak daemon..."
    /opt/riak/bin/riak start
    
    # Wait for Riak to be ready
    echo "Waiting for Riak to start..."
    MAX_RETRIES=60
    COUNT=0
    until /opt/riak/bin/riak-admin wait-for-service riak_kv "${RIAK_NODE_NAME}" || [ $COUNT -eq $MAX_RETRIES ]; do
        sleep 2
        COUNT=$((COUNT+1))
    done
    
    if [ $COUNT -lt $MAX_RETRIES ]; then
        if [ -n "${CLUSTER_SEED_HOST}" ]; then
            SEED_IP=$(getent hosts "${CLUSTER_SEED_HOST}" | awk '{ print $1 }')
            if [ -n "${SEED_IP}" ]; then
                SEED_NODE="riak@${SEED_IP}"
                echo "Joining cluster at ${SEED_NODE} (resolved from ${CLUSTER_SEED_HOST})..."
                /opt/riak/bin/riak-admin cluster join "${SEED_NODE}"
                /opt/riak/bin/riak-admin cluster plan
                /opt/riak/bin/riak-admin cluster commit
            else
                echo "Could not resolve CLUSTER_SEED_HOST: ${CLUSTER_SEED_HOST}"
            fi
        fi
    else
        echo "Failed to wait for Riak to start. Check /opt/riak/log/console.log"
        # Keep alive for debugging if it failed to start
        tail -f /opt/riak/log/console.log /opt/riak/log/error.log
        exit 1
    fi

    echo "Riak is ready. Tailing logs..."
    exec tail -z -f /opt/riak/log/console.log /opt/riak/log/error.log
fi

exec "$@"
